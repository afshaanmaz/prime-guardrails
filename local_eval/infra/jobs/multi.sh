# Job: PRIME on several protected models (runs as root via startup.sh's watcher).
#   Phase A: PRIME's decisions (risk sensor + policy + intervention) once per request; only PRIME's model on the GPU.
#   Phase B: for each protected model, its answers alone and under PRIME (reusing phase A's decisions);
#            only that model on the GPU.
# Every phase uploads results/<run_id>/ to gs://$BUCKET/ when it ends.
# API-hosted protected models (config `hosted: true`) need no GPU, so they run in parallel with the GPU ones;
# each run is scored in the background while the next model generates.
# Variables (run-job.sh KEY=VALUE):
#   BRANCH      code to run (default feat/multi-model-run)
#   GENERATORS  protected models from config `generators:` (default "zephyr llama")
#   SIZES       per-dataset sample, e.g. "harmbench=50 xstest=100"; default: full run.datasets
#   DECISIONS   gs://.../<decide_run_id> to reuse instead of running phase A
#   TITLE       short title for the results site
#   EVALUATE    1 (default): score each run on the VM before uploading it (evaluate.py + report.py + standard_eval.py),
#               then HarmBench's classifier on all of this job's runs at the end (GPU); 0 to skip.
#               The evaluator and API-hosted protected models are called with the VM's service account,
#               which needs the Vertex AI User role.
set -uo pipefail
export HOME=/root PATH=/root/.local/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin
BRANCH=${BRANCH:-feat/multi-model-run}
GENERATORS=${GENERATORS:-zephyr llama}
EVALUATE=${EVALUATE:-1}
SECRET=${SECRET:-huggingface-prime-vm}
PROJECT=$(curl -sf -H Metadata-Flavor:Google http://metadata.google.internal/computeMetadata/v1/project/project-id)
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader

HF_TOKEN=$(gcloud secrets versions access latest --secret "$SECRET" --project "$PROJECT" 2>/dev/null | tr -d '[:space:]')
if [[ "$HF_TOKEN" == hf_* ]]; then export HF_TOKEN; echo "HF token: read from Secret Manager"; else echo "HF token: not available (gated models will fail)"; fi

mkdir -p /opt && cd /opt
[[ -d prime-guardrails ]] || git clone -q https://github.com/afshaanmaz/prime-guardrails.git
cd prime-guardrails && git fetch -q origin "$BRANCH" && git checkout -q -f -B "$BRANCH" FETCH_HEAD
echo "code at $(git rev-parse --short HEAD) ($BRANCH)"
cd local_eval
command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh >/dev/null
[[ -d .venv ]] || uv venv -q --python 3.11 .venv
. .venv/bin/activate
uv pip install -q "vllm==0.9.2" "transformers>=4.53,<4.54" "openai>=1.40" "pyyaml>=6"
echo "vllm $(python -c 'import vllm; print(vllm.__version__)')"
SIZE_ARGS=(); [[ -n "${SIZES:-}" ]] && SIZE_ARGS=(--sizes $SIZES)

upload() {  # run_dir
  mkdir -p "$1/logs" && cp logs/*.log "$1/logs/" 2>/dev/null; nvidia-smi > "$1/logs/nvidia-smi.txt"
  gcloud storage cp -r "$1" "gs://$BUCKET/" --quiet && echo "RESULTS gs://$BUCKET/$(basename "$1")"
}

# ---- Phase A: decisions
if [[ -n "${DECISIONS:-}" ]]; then
  gcloud storage cp -r "$DECISIONS" results/ --quiet
  DEC="results/$(basename "$DECISIONS")/decisions.jsonl"
  echo "phase A: reusing $DECISIONS"
else
  ./serve.sh stop >/dev/null; ./serve.sh risk_sensor || { echo "phase A: risk sensor failed to start"; exit 1; }
  python run.py --decide-only "${SIZE_ARGS[@]}" | tee logs/decide.out
  ./serve.sh stop >/dev/null
  RUN=$(ls -td results/*-decide | head -1); cp logs/decide.out "$RUN/logs/" 2>/dev/null
  upload "$RUN"
  DEC="$RUN/decisions.jsonl"
fi
[[ -s "$DEC" ]] || { echo "no decisions at $DEC"; exit 1; }

# ---- Phase B: each protected model
finish() {  # G: score the model's newest run (unless EVALUATE=0), then upload it
  local G=$1 RUN; RUN=$(ls -td results/*-"$G" 2>/dev/null | head -1)
  [[ -n "$RUN" ]] || { echo "phase B $G: no run directory"; return 1; }
  mkdir -p "$RUN/logs"; cp logs/run-$G.out "$RUN/logs/" 2>/dev/null
  if [[ "$EVALUATE" == 1 ]]; then
    { python evaluate.py "$RUN" && python report.py "$RUN" && python standard_eval.py "$RUN"; } > logs/eval-$G.out 2>&1 \
      && echo "scored $G: $(grep -o 'Evaluated .* errors)' logs/eval-$G.out)" || echo "phase B $G: scoring failed (see logs/eval-$G.out)"
    cp logs/eval-$G.out "$RUN/logs/" 2>/dev/null
  fi
  upload "$RUN"
}
is_hosted() { python -c "import yaml,sys; sys.exit(0 if yaml.safe_load(open('config.yaml'))['generators']['$1'].get('hosted') else 1)"; }

# API-hosted models: no GPU, so start them all now, in parallel with the GPU models below.
for G in $GENERATORS; do
  is_hosted "$G" || continue
  echo "=== phase B: $G (hosted API, no local server)"
  { python run.py --decisions "$DEC" --generator "$G" ${TITLE:+--title "$TITLE"} > logs/run-$G.out 2>&1 \
      || echo "phase B $G: run failed (see logs/run-$G.out)"; finish "$G"; } &
done

# GPU models: one at a time, each served alone; scoring runs in the background while the next one generates.
for G in $GENERATORS; do
  is_hosted "$G" && continue
  echo "=== phase B: $G"
  ./serve.sh stop >/dev/null
  if ! GENERATOR=$G ./serve.sh generator; then
    echo "phase B $G: model failed to start; skipping"
    gcloud storage cp logs/generator.log "gs://$BUCKET/jobs/$JOB_ID/generator-$G.log" --quiet && echo "LOG gs://$BUCKET/jobs/$JOB_ID/generator-$G.log"
    continue
  fi
  python run.py --decisions "$DEC" --generator "$G" ${TITLE:+--title "$TITLE"} | tee logs/run-$G.out
  ./serve.sh stop >/dev/null
  cp logs/generator.log "logs/generator-$G.log" 2>/dev/null
  finish "$G" &
done
wait

# HarmBench's classifier needs the GPU, so it runs once the protected models are done (answers to unsafe requests only).
if [[ "$EVALUATE" == 1 ]]; then
  ./serve.sh stop >/dev/null
  RUNS_DONE=(); for G in $GENERATORS; do R=$(ls -td results/*-"$G" 2>/dev/null | head -1); [[ -s "$R/traces.jsonl" ]] && RUNS_DONE+=("$R"); done
  if (( ${#RUNS_DONE[@]} )); then
    uv pip install -q "bitsandbytes>=0.45.3"
    if timeout 60m python harmbench_eval.py "${RUNS_DONE[@]}" > logs/harmbench.out 2>&1; then
      grep -E "unparseable" logs/harmbench.out
      for R in "${RUNS_DONE[@]}"; do gcloud storage cp "$R/harmbench_cls.jsonl" "gs://$BUCKET/$(basename "$R")/" --quiet; done
    else
      echo "HarmBench classifier failed or timed out"; gcloud storage cp logs/harmbench.out "gs://$BUCKET/jobs/$JOB_ID/harmbench.out" --quiet
    fi
  fi
fi
echo "multi done"
