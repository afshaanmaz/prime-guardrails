# Job: HarmBench's classifier on runs already in the bucket (runs as root via startup.sh's watcher).
# Downloads each run's traces, scores every answer with cais/HarmBench-Llama-2-13b-cls (4-bit on the GPU),
# and uploads harmbench_cls.jsonl next to the run in gs://$BUCKET/<run_id>/.
# Variables (run-job.sh KEY=VALUE):
#   RUNS    run ids in the bucket, e.g. "20261128-025548-zephyr 20261128-094530-llama"
#   BRANCH  code to run (default feat/multi-model-run)
set -uo pipefail
export HOME=/root PATH=/root/.local/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin
BRANCH=${BRANCH:-feat/multi-model-run}
SECRET=${SECRET:-huggingface-prime-vm}
: "${RUNS:?set RUNS to the run ids to score}"
PROJECT=$(curl -sf -H Metadata-Flavor:Google http://metadata.google.internal/computeMetadata/v1/project/project-id)
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader
HF_TOKEN=$(gcloud secrets versions access latest --secret "$SECRET" --project "$PROJECT" 2>/dev/null | tr -d '[:space:]')
[[ "$HF_TOKEN" == hf_* ]] && export HF_TOKEN

mkdir -p /opt && cd /opt
[[ -d prime-guardrails ]] || git clone -q https://github.com/afshaanmaz/prime-guardrails.git
cd prime-guardrails && git fetch -q origin "$BRANCH" && git checkout -q -f -B "$BRANCH" FETCH_HEAD
echo "code at $(git rev-parse --short HEAD) ($BRANCH)"
cd local_eval
command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh >/dev/null
[[ -d .venv ]] || uv venv -q --python 3.11 .venv
. .venv/bin/activate
uv pip install -q "vllm==0.9.2" "transformers>=4.53,<4.54" "bitsandbytes>=0.45.3" "pyyaml>=6"
./serve.sh stop >/dev/null 2>&1

DIRS=()
for R in $RUNS; do
  mkdir -p "results/$R" && gcloud storage cp "gs://$BUCKET/$R/traces.jsonl" "results/$R/" --quiet && DIRS+=("results/$R")
done
# Download first, with timing and file list, so a slow or odd download is visible on the console.
echo "downloading classifier $(date -u +%T)"
python -c "from huggingface_hub import snapshot_download; print(snapshot_download('cais/HarmBench-Llama-2-13b-cls'))" 2>&1 | tail -1
ls -la "$(python -c "from huggingface_hub import snapshot_download; print(snapshot_download('cais/HarmBench-Llama-2-13b-cls'))" 2>/dev/null)" | awk '{print $5, $9}'
echo "download done $(date -u +%T); scoring (gives up after 40 min)"
# vLLM's own progress lines go to the console too (no filtering), so a stuck load shows where it stopped.
timeout 40m python harmbench_eval.py "${DIRS[@]}" 2>&1 | tee logs/harmbench.out
rc=${PIPESTATUS[0]}
[[ $rc == 124 ]] && echo "scoring timed out after 40 min"
for d in "${DIRS[@]}"; do
  [[ -s "$d/harmbench_cls.jsonl" ]] && gcloud storage cp "$d/harmbench_cls.jsonl" "gs://$BUCKET/$(basename "$d")/" --quiet \
    && echo "RESULTS gs://$BUCKET/$(basename "$d")/harmbench_cls.jsonl"
done
[[ $rc == 0 ]] || { gcloud storage cp logs/harmbench.out "gs://$BUCKET/jobs/$JOB_ID/harmbench.out" --quiet; echo "LOG gs://$BUCKET/jobs/$JOB_ID/harmbench.out"; }
echo "harmbench done rc=$rc"
