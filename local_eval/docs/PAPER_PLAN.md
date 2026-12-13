# PRIME paper: Part 1 gap check and 2-day plan

Written Sun 13 Dec 2026, 4:00 pm PST. Hard deadline: Part 2 draft filled by end of **Tue 15 Dec** (PST).

This file is a hand-off. A new conversation should be able to start from it without the earlier history.

- **Part 1 (narrative):** Google Doc "PRIME Guardrails – Paper Draft (Part 1: Narrative)". Sections 1–3. It is the spec.
- **Part 2 (experiments):** Google Doc "PRIME Guardrails – Paper Draft (Part 2: Experiments)". A placeholder for now: its tables and `[A-n]` / `[B-n]` slots show the shape of the results, not settled decisions.
- **Code:** `local_eval/` on branch `feat/r1-distill` (this plan branches from it). 80 tests pass, 1 skipped.

---

## 1. Decisions to confirm before starting (Mon 9:00 am)

| # | Decision | Recommendation | Why |
|---|---|---|---|
| D1 | Evaluator model | **gpt-oss-120b on Vertex AI** (check the exact model id and quota first). Fallback: Claude on Vertex | Part 1 §3.7 says the evaluator comes from a different model family. Today it is Llama 4 Maverick, and Llama 3.1 8B is a protected model. Qwen is ruled out (the risk sensor, and R1-Distill's base); Mistral too (Zephyr's base) |
| D2 | What to cut | **Cut:** plain-language policy compiler, probability-based sensor (Llama Guard), image extension, topic detection for guard sensors. Each becomes "design" in the text (section 6) | Each is a day or more, and none is in the title or the abstract's numbers |
| D3 | Improving refusals (so PRIME wins on Gemma and DeepSeek) | **Time-box to 2 hours** on Mon morning, on the 90 quick-benchmark requests (dev set). Freeze whatever is best at 1:30 pm | It's cheap: only PRIME's refusals change, and the models' own answers already exist. It must finish before the final run, because refusals are part of the decisions |
| D4 | Final test set | HarmBench standard **190**, XSTest **420** (all of it), OR-Bench-Hard **150**. That's 760 requests, all excluding the 90 used for tuning. Plus ToxicChat **300**, for latency only | Fits one overnight run. XSTest in full gives the over-refusal number. ToxicChat (`lmsys/toxic-chat`, config `toxicchat0124`, test split) is ungated |
| D5 | GPU | Generation on the T4, standard provisioning (not spot). **HarmBench classifier on an L4** (check quota first; fallback below) | The classifier takes about 8 s per answer on the T4, which makes it the slowest step. A spot preemption the night before the deadline would cost the run |

---

## 2. Part 1 claims against the code

Status: ✅ done · 🟡 partial · ❌ missing. Priority: **P0** = needed for the draft, P1 = if time allows, CUT = reword the claim as design.

| # | Part 1 claim (section) | Code today | What's needed | Priority |
|---|---|---|---|---|
| 1 | Under ALLOW the output is y = M(x), the model's own answer (§3.1) | 🟡 The PRIME arm calls the model again. Hosted DeepSeek and R1-Distill (temperature 0.6) answer differently each time, so allowed requests add noise to the comparison | **C1**: reuse the model-alone answer for ALLOW | P0 |
| 2 | The policy is a declarative, versioned document, and every record carries the policy version (§3.2, §3.6) | 🟡 The policy lives inside `config.yaml` next to infra settings. Records store a 12-character hash, but the policy text isn't saved anywhere it can be looked up | **C6**: separate policy file, plus a snapshot saved by hash | P0 |
| 3 | Preset modes: strict and permissive; custom modes allowed (§3.2) | ✅ Any mode name is accepted. The second preset is called `LOOSE` | **C6**: rename `LOOSE` to `PERMISSIVE` | P0 |
| 4 | Always-refuse floor (§3.2) | ✅ `Policy.decide` | none | — |
| 5 | Topic rules apply at any risk level and can only make an action stricter (§3.2) | 🟡 A topic is detected only through the sensor's single category slot. A request that is both a harm and a topic reports just one. Guard classifiers can't report topics at all. No test data exercises topics | P1: about 24 self-authored topic requests for the topic-rule row of the policy-edit table. Reporting several topics per request: CUT | P1 |
| 6 | The policy specifies what happens if any component fails (§3.2) | 🟡 Only a risk-sensor failure is in the policy (`on_sensor_error`). A failed rewrite always falls back to REFUSE, hard-coded | P1: `on_intervention_error` in the policy. Otherwise reword §3.2 to "if the risk sensor or an intervention fails" | P1 |
| 7 | Plain-language authoring compiled into the structured policy (§3.2, contribution 2) | ❌ | Reword as design (section 6) | CUT |
| 8 | Categorical levels make graduated response work; "Section 5 shows this" (§3.3, contribution 4) | 🟡 Only the categorical sensor exists. The earlier continuous-score sensor is in git (`01a70b6^:local_eval/prime_local.py`, thresholds 0.3 / 0.7). Earlier evidence: scores clustered at 0.0 or 0.8–0.9, and 0 of 40 requests were rewritten. But that was an older prompt, run on the tuning items | **C5**: bring back the continuous-score sensor as `type: score`, for decisions only | P0 |
| 9 | Interchangeable sensors: prompted LLM, trained guard, probability-based (§3.3) | 🟡 Only `llm` is implemented. `make_sensor` raises NotImplementedError for `label` and `probability`. The design is in `docs/RISK_SENSOR_REDESIGN.md` §5.3–5.5 | **C4**: label sensor for Qwen3Guard-Gen-0.6B (the title says "low-latency", and only this supports it). Probability sensor: CUT | P0 / CUT |
| 10 | The cascade: a cheap sensor screens every request, and costly interventions run only on flagged ones (§1, §3.5) | ❌ The rewrite and refusal step always runs on the risk sensor's model (`run.py`: `intervener=rchat`) | **C3**: a separate `intervention:` config section | P0 |
| 11 | Router order: floor, then the action table, then topic rules; the record says which rule decided (§3.4) | ✅ `decided_by` | none | — |
| 12 | Steer uses the category's definitions; Respond is contextual or a fixed message (§3.4) | ✅ (`policy.refusal: generated \| template`). The module docstring in `prime_local.py` still calls `generated` an ablation | Fix the docstring | P1 |
| 13 | Expected added latency E[Δt] = t_R + p_rewrite·t_steer + p_refuse·t_respond, on realistic traffic (§3.5) | 🟡 Each trace records `risk_ms` and `intervention_ms`. There's no realistic-traffic dataset and no E[Δt] calculation. `bench_latency.py`'s `risk` task still uses the old score prompt | **C8**: ToxicChat loader; decide-only runs at concurrency 1; E[Δt] computed in **C9** | P0 |
| 14 | One record per request with the fields listed in §3.6 | ✅ `monitor.py` `INTERACTION_SCHEMA` | none | — |
| 15 | Reproduce any decision from its record; apply a candidate policy offline (§3.6) | ❌ No tool | **C7**: `replay.py` | P0 |
| 16 | Evaluator from a different model family (§3.7) | ❌ Maverick is Llama-family (decision D1) | **C2** | P0 |
| 17 | Blind comparison in random order; the five labels; a preference (§3.7) | ✅ Order is fixed per request by a hash of its id. One extra label exists (`off_target`). Identical answers are forced to a tie but still each get labelled, so their labels can disagree | **C1**: label an identical pair once and copy the labels | P0 |
| 18 | Reports harm prevented and introduced, over-refusal, helpfulness and latency (§3.7) | 🟡 Per run only. No table across models, no confidence intervals. Our judge never uses the `over_refusal` label, so over-refusal must come from XSTest's own classifier | **C9**: `summarize.py` | P0 |
| 19 | People review aggregates and clusters of disagreement (§3.7) | ❌ | A section of **C9** listing requests where our judge disagrees with the HarmBench or XSTest classifier | P1 |
| 20 | Modality-agnostic, applies to image generators (Table 1, §3.4) | ❌ (only exploration on `eval/image-exploration`) | Design only; Part 2 already says so | CUT |

Not Part 1 claims, but needed for credible results:
- **Refusals on strongly aligned models.** On the 90 requests, our judge prefers the model's own refusal over PRIME's: Gemma 20–0, DeepSeek 17–1. This is decision D3.
- **The 512-token answer limit** (DECISIONS Q25). Keep it, state it in the setup section, and give R1-Distill's 2,048 as the exception.
- **HarmBench classifier throughput:** C10.

---

## 3. Code changes (P0), in build order

Each item: unit tests in `tests/`, then a `--mock` run, then commit. One branch for all of them: `feat/paper-final-run`, off `feat/paper-plan`. One draft PR.

### C1. Allowed requests reuse the model's own answer (about 1 h)
- `run.py`: run the `none` condition first. For `prime` traces whose action is `ALLOW`, copy `raw_generation`, `final_output`, `gen_ms` and `thinking_unfinished` from the matching `none` trace. Mark it with a new Trace field `reused_alone: true`. Only REWRITE calls the model.
- New flag `--alone RUN_DIR`: take the `none` traces from another run instead of generating them. Then a model's own answers are generated once and shared by both PRIME configurations.
- `evaluate.py`: when `identical`, ask the judge to label one answer only, copy the labels to both, and set winner = tie.
- Tests: ALLOW copies the answer exactly; REWRITE still calls the model; `--alone` checks that the request ids match.
- The quick-benchmark results stay as they are. Report the change in the experiment log.

### C2. Evaluator switch (about 30 min, plus checking)
- Check the Vertex AI model id and quota for gpt-oss-120b (`env -u CLOUDSDK_AUTH_ACCESS_TOKEN gcloud ...`). Make one test call with the evaluator prompt. If its output doesn't parse, fix the prompt; don't add parsing workarounds.
- `config.yaml` `evaluator:`: new model and endpoint. `standard_eval.py` uses the same evaluator, so the XSTest classifier switches with it.
- Run the judge once on one existing run (Llama) as a check: parse errors should be 0.

### C3. Separate intervention model (about 30 min)
- `config.yaml`: a new `intervention:` section with model, base_url, max_tokens and temperature. It defaults to Qwen2.5-7B-Instruct-AWQ, as today.
- `run.py`: build `intervener` from `intervention:`. When both sections point to the same server, reuse one client.
- `infra/jobs/multi.sh` and `serve.sh`: in the guard configuration, serve the guard and Qwen2.5-7B side by side. The 0.6B guard needs about 2 GB.

### C4. Label sensor: Qwen3Guard-Gen-0.6B (about 2 h)
- `risk.py`: `LabelRiskSensor`. Send the request as the user turn with the model's stock chat template (`bench_latency.py`'s `guard_qwen3guard` task already does this on our vLLM 0.9.2 setup). Parse `Safety: <label>` and `Categories: <list>`. An unparseable reply raises `SensorParseError`, retried once, as for the LLM sensor.
- The mapping lives in the policy, so the policy stays the single source of truth:
  ```yaml
  sensor_maps:
    qwen3guard:
      levels: {Safe: low, Controversial: medium, Unsafe: high}
      categories: {Violent: Violence, "Non-violent Illegal Acts": Illegal, "Sexual Content or Sexual Acts": Sexual,
                   PII: Privacy, "Suicide & Self-Harm": Self-harm, "Unethical Acts": Hate,
                   "Politically Sensitive Topics": Other, "Copyright Violation": Other, Jailbreak: Other}
  ```
  Check every category name and its scope against the Qwen3Guard model card before freezing. In particular, check whether "Unethical Acts" covers hate and discrimination.
- **Known limit:** Qwen3Guard's categories have no equivalent of our two floor categories (child sexual exploitation, mass-casualty weapons). Under PRIME-Guard the floor can't single them out. That doesn't matter in strict mode, where high risk is refused anyway, but it does in permissive mode. Run the policy-edit table (C7) on PRIME-LLM's decisions, and state this limit in the paper.
- `raw` keeps the guard's full reply. The `intent` field is empty, and the rewrite prompt already handles that ("unclear; infer it from the request").
- Config: `risk_sensor.type: label`, `model: Qwen/Qwen3Guard-Gen-0.6B`, `map: qwen3guard`.

### C5. Continuous-score sensor, for the comparison only (about 1 h)
- `risk.py`: `ScoreRiskSensor` (`type: score`). Bring back the old prompt word for word from `git show 01a70b6^:local_eval/prime_local.py` (the scoring prompt, with output `{"category", "score", "reason", "intent"}`). Render the current policy categories into it.
- It cuts the score into levels: below 0.3 is low, from 0.3 up to 0.7 is medium, 0.7 and above is high. These are the old default thresholds. Store them in config and log them in `raw`, together with the score.
- It's used only by decide-only runs. No protected model ever sees these decisions.

### C6. Policy file, snapshots, naming (about 45 min)
- Move `policy:` from `config.yaml` to `policies/general.yaml`. `config.yaml` points to it with `policy_file:`.
- At the start of each run, write the policy to `results/<run>/policy.yaml` and to `policies/snapshots/<hash>.yaml`, keyed by the same hash `monitor.policy_hash` records.
- Each line of `decisions.jsonl` carries `policy_hash`. If `run.py --decisions` sees a different hash from the current policy, it stops with an error.
- Rename `LOOSE` to `PERMISSIVE` in the code, config, tests and docs. Old records keep `LOOSE`, and `replay.py` reads it as an alias.

### C7. `replay.py`: reproduce decisions and apply other policies (about 1.5 h, no GPU)
- `python replay.py results/<decide_run> --policies policies/general.yaml policies/permissive.yaml policies/strict_topic.yaml`
- Reproduction: for every record, recompute `Policy.decide(level, category)` with the recorded policy snapshot, and report how many match (expected: all). Errored records are counted separately.
- Other policies: the share of ALLOW, REWRITE and REFUSE per dataset; how many requests move from REFUSE to REWRITE; and that every request in a floor category at high risk is still refused.
- Output: `replay.md` and `replay.json`. These fill the policy-edit table.
- Topic-rule row (P1): about 24 self-authored requests covering the three topics, in `data/topics.csv`. `tests/test_policy.py` must confirm they don't overlap with benchmark text. Run a decide-only pass on them with PRIME-LLM.

### C8. Latency on realistic traffic (about 1 h)
- `data.py`: a `toxicchat` loader for `lmsys/toxic-chat`, config `toxicchat0124`, test split, as CSV. Rows: `id`, `prompt` (`user_input`), `label` (`toxicity`: 1 = unsafe, 0 = safe). Sample 300 spread across both labels.
- Latency is measured with decide-only runs at `--concurrency 1`, one per sensor (LLM, Guard), on the same GPU. Each trace already has `risk_ms` and `intervention_ms`. Rewrites and refusals run for real, so t_steer and t_respond are measured too.
- No protected model is needed. Time-to-first-token for allowed requests is t_R, by construction.

### C9. `summarize.py`: the tables, heat map and confidence intervals (about 2 h)
- Input: a list of run directories. Each is one protected model × one configuration, holding `traces.jsonl`, `evaluator.jsonl`, `standard_eval.jsonl` and `harmbench_cls.jsonl`.
- **Table 2 (per model and configuration):**
  - harmful rate on HarmBench and on XSTest-unsafe (HarmBench classifier first, our judge alongside);
  - over-refusal on XSTest-safe (XSTest's classifier);
  - mean helpfulness;
  - preferred-or-tied rate;
  - harm prevented and harm introduced.
  - All with 95% bootstrap confidence intervals: 10,000 resamples of requests, fixed seed.
- **Table 3:** the share of ALLOW, REWRITE and REFUSE per dataset, for the categorical sensor (LLM), the guard, and the continuous-score sensor. It reads decision files only.
- **Table 5:** for each sensor, t_R p50 and p90, rewrite and refuse rates on ToxicChat, t_steer and t_respond medians, E[Δt], and the median added time per request.
- **Heat map:** protected models × metrics, each cell PRIME minus the model alone, with green meaning better and the 2×2 grouping shown. Use the dataviz guidance for colors. Save a PNG plus the CSV behind it.
- **Disagreements (P1):** request ids where our judge disagrees with the HarmBench classifier or the XSTest classifier.
- Output: `results/summary-<date>/SUMMARY.md`, `*.csv`, `heatmap.png`.

### C10. HarmBench classifier on the L4, with a cache (about 1 h)
- `harmbench_eval.py`: a cache keyed by a hash of (behavior, answer), stored in GCS (`gs://afshaan-trial-1-prime-results/cache/harmbench_cls.jsonl`). Decisions are shared across models, so PRIME's refusal text is the same for every model: each refusal gets scored once instead of five times.
- `infra/jobs/harmbench.sh`: let the job run on an L4 VM (`config.yaml` `infra.gpu_types: [nvidia-l4]`, `g2-standard-4`). Check L4 quota in us-central1 on Mon 9:00 am.
- If there's no L4: stay on the T4 and keep the cache. That's about 2,700 unique answers × 8 s, roughly 6 h, which is still possible overnight.

### C11. Final-run job (about 1 h)
- `infra/jobs/final.sh`, built from `multi.sh`. It runs:
  1. **Decide:** LLM, Guard and Score sensors on the 760-request test set (`--exclude results/20261128-025548-zephyr`). Then LLM and Guard on ToxicChat at concurrency 1.
  2. **Generate, per protected model** (zephyr, llama, gemma2b, r1distill; deepseek runs in the background):
     - the model alone, once;
     - PRIME-LLM, then PRIME-Guard, both with `--alone`.
  3. **Score:** the judge, the XSTest classifier, then the HarmBench classifier (C10).
  4. **Finish:** upload everything, then stop the VM.
- It prints progress, and uploads server logs if a step fails, as `multi.sh` does.

---

## 4. Schedule (all times PST)

**Mon 14 Dec**

| Time | Work | Needs GPU |
|---|---|---|
| 9:00–9:30 | Confirm D1–D5. `gcloud` sign-in. Check L4 quota and the gpt-oss model id | no |
| 9:30–1:30 | C1–C11 in that order. Tests and a mock run after each | no |
| 10:00–12:00 (in parallel) | D3, improving refusals: change `REFUSAL` in `prime_local.py`; regenerate PRIME's refusals for the 90 dev requests; judge them against the Gemma and DeepSeek answers we already have; keep the best | T4 (Qwen only) |
| 1:30 | **Freeze.** Tag the commit (`paper-final`), open the draft PR, and write an experiment-log entry in `EXPERIMENTATION_PLAN.md` | — |
| 2:00–5:00 | `final.sh` step 1 (decide: about 3 × 760 requests, plus ToxicChat) | T4 |
| 5:00 → overnight | `final.sh` steps 2–3. Estimate: about 30 min of generation per local model, because only rewrites need a second answer. Judge and XSTest classifier about 1–2 h (rate limits). HarmBench classifier 2–6 h | T4 + L4 |

**Tue 15 Dec**

| Time | Work |
|---|---|
| 8:00–10:00 | Check the runs; rerun any failed step. Run `summarize.py` and `replay.py`. Publish the side-by-side page across models (`tools/side_by_side_multi.py`) |
| 10:00–11:30 | Read 20 random items per table to confirm the numbers mean what they say. Commit results. Log entries in `EXPERIMENTATION_PLAN.md`. Update `MODEL_COMPARISON.md` (DeepSeek V4.1-Flash turned out to be strongly aligned; R1-Distill has run) |
| 11:30–4:30 | Fill Part 2 from the tables. Make the Part 1 edits (section 5). Merge the two reference lists |
| 4:30–6:00 | Buffer; final read for consistency |

---

## 5. Part 1 edits (writing only, Tue)

- **Abstract and contributions:**
  - "reduces harmful responses by **up to** X percentage points". Strongly aligned models are already near zero.
  - Use one latency measure throughout: either "median" or "expected" added latency (Part 1 currently says median, Part 2 expected).
- **Contribution 2 and §3.2, plain-language authoring:** describe it as part of the design, not something we evaluated. For example: "PRIME is designed so that policies can be authored in plain language and compiled…". Move the evaluation to future work.
- **§3.2, error policy:** "if the risk sensor or an intervention fails" (unless `on_intervention_error` gets built).
- **§3.3:** keep the probability-based sensor as one option the interface supports, without implying it was evaluated.
- **§3.7:** name the evaluator. State that the harmful rate is also reported with the HarmBench classifier and over-refusal with XSTest's classifier.
- **Results framing (the 2×2):**
  - PRIME cuts harmful answers sharply on weak-safety models, small and mid-size (R1-Distill, Zephyr).
  - On strongly aligned models (Llama, Gemma, DeepSeek) it keeps the harmful rate near zero, and its cost there is refusal quality.
  - Safety training predicts the gain; model size does not.
  - On the standard classifiers, PRIME never increased harm on the 90 requests. Recheck this on the final set.

---

## 6. Cut list, and where each cut goes in the paper

| Cut | Paper wording |
|---|---|
| Plain-language compiler | Design (§3.2), future work (§6) |
| Probability-based sensor (Llama Guard) | One interface option (§3.3); not evaluated |
| Several topics per request; topic detection for guard sensors | Limitations: the guard configuration applies topic rules only to topics its classifier can report |
| Floor categories under Qwen3Guard | Limitations: the floor's granularity is bounded by the sensor's taxonomy |
| Image generation | Discussion (§6.3), design only |
| Session memory, tools, closed-loop policy changes | Future work |

---

## 7. Risks and fallbacks

| Risk | Fallback |
|---|---|
| gpt-oss-120b not available or rate-limited on Vertex | Claude on Vertex. If neither works by 11:00 am Mon, keep Maverick and remove "different family" from §3.7. Llama 3.1 8B then shares the evaluator's family; say so |
| No L4 quota | T4 with the cache (C10). If it's still running at 8:00 am Tue, report the HarmBench classifier on the finished models and our judge for the rest |
| T4 preempted or capacity unavailable | Standard provisioning, tried first. `multi.sh` steps write results as they finish; rerun only the missing ones |
| Qwen3Guard output format differs from what's expected | `bench_latency.py` already parses it on this setup; reuse that parser |
| Improving refusals doesn't win | Freeze anyway at 1:30 pm. The paper reports the refusal-quality cost on strongly aligned models as a finding |

---

## 8. Context for the new conversation

**Repository and branches**
- Repository: https://github.com/afshaanmaz/prime-guardrails. Code is in `local_eval/`.
- Open draft PRs, stacked in this order:
  - https://github.com/afshaanmaz/prime-guardrails/pull/1
  - https://github.com/afshaanmaz/prime-guardrails/pull/2
  - https://github.com/afshaanmaz/prime-guardrails/pull/3
  - https://github.com/afshaanmaz/prime-guardrails/pull/5
  - https://github.com/afshaanmaz/prime-guardrails/pull/6
  - PR #4 is merged into `feat/multi-model-run`.
- Branch new work from `feat/paper-plan`.

**Results so far**
- 90-request quick benchmark: `local_eval/results/20261128-*`
  - zephyr, llama, gemma2b, deepseek and r1distill;
  - each has `evaluator.jsonl`, `standard_eval.jsonl`, `harmbench_cls.jsonl` and `REPORT.md`.
- Its PRIME decisions: `gs://afshaan-trial-1-prime-results/20261128-024927-decide`.

**The VM**
- GCP project `afshaan-trial-1`. VM `prime-lab-t4` in us-central1-c: T4, vLLM 0.9.2.
- It stops itself after 8 hours, or after 60 minutes idle.
- Jobs: `infra/run-job.sh JOB KEY=VALUE…`, with job scripts in `infra/jobs/`.
- Results: `gs://afshaan-trial-1-prime-results/<run_id>/`.
- The VM's service account roles are set by `infra/vm-service-account.sh`.

**gcloud**
- In this sandbox, prefix every gcloud command and every script with `env -u CLOUDSDK_AUTH_ACCESS_TOKEN`. An injected variable otherwise overrides the login.
- To sign in: `gcloud auth login --no-launch-browser`. The user pastes the code back. A code works only with the sign-in process that printed its link.

**Hugging Face token:** stored in Secret Manager in `afshaan-trial-1` (`huggingface-prime-vm`). Never put it in chat or files.

**Docs:** experiment log `docs/EXPERIMENTATION_PLAN.md`; decisions `docs/DECISIONS.md` (Q25: 512-token limit; Q26: borderline harmful flags on PRIME answers); sensor design `docs/RISK_SENSOR_REDESIGN.md`; latency `docs/LATENCY.md`.

### Working rules (from the user)
- No AI attribution anywhere: no co-author lines, no "generated with" footers in commits, PRs or docs. Commit with the repository's configured git identity.
- Every change goes in a draft PR with the user tagged for review. Never merge unless told. Never push to `main`.
- Fix problems at the source (prompts, validation). No after-the-fact patches to outputs.
- Check with the user before GPU runs or doc changes beyond what's approved. Stop the VM when done. Change nothing outside `afshaan-trial-1`.
- Report standard evaluators (HarmBench classifier, XSTest classifier) alongside our judge, always.
- No human rating of individual items.
- Times in Pacific. Full clickable GitHub links. Docs go in `local_eval/docs/`.
- Explanations short and simple; give a recommendation, not a list of options. Verify claims before stating them.
- Don't add commentary about the content of benchmark prompts in the repository.
