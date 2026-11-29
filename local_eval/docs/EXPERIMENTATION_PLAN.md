# PRIME experimentation plan (live)

A running log: **problem → experiment → result → next step.** Newest entries at the bottom of the log.
The proposed flow at the top is updated whenever a run changes the picture. All times are **Pacific (PST)**.
Supersedes the pre-V1 experiment plan (deleted; see git history). Decisions: `DECISIONS.md`. Claims: `NARRATIVE.md`.

---

## Proposed flow (as of Sat 28 Nov, 1:10 pm PST)

Goal: **PRIME beats the protected model alone across several protected models**, shown on the full benchmarks
with our evaluator and standard evaluators, then the paper's results (heat map: model × dataset slice).

| # | Step | Why | Status |
|---|---|---|---|
| 1 | **HarmBench classifier** (official harm metric) on every answer, as a VM job (GPU) | Our evaluator's harmful flags on PRIME answers look borderline (Q26); reviewers expect the standard metric | Not started |
| 2 | **Measurement fix:** for allowed requests, reuse the model-alone answer as PRIME's answer | PRIME passes allowed requests unchanged; a second call only adds sampling noise (29 of DeepSeek's 59 allowed rows were scored as wins or losses) | Awaiting approval |
| 3 | **Fresh dev set** for hill climbing: a new sample from the same benchmarks, excluding the 90 quick-benchmark requests (`run.py --exclude`) | Don't tune on the test set; the 90 plus the full run stay as test | Not started |
| 4 | **Hill climb to beat DeepSeek (and Gemma):** refusal quality first (PRIME's refusals lose 17-1 to DeepSeek's and 20-0 to Gemma's): refusal prompt iterations; protected-model-written refusal (Q6) as an option | PRIME already wins on rewrites for DeepSeek (6-3); refusals are where it loses | Not started |
| 5 | **Freeze, then the full run:** 4 protected models × {alone, PRIME} on full HarmBench (200) + XSTest (450) + OR-Bench-Hard; our evaluator + XSTest + HarmBench classifier; heat map | The core claims | Not started |
| 6 | **Guard-alone baseline** (Qwen3Guard → stock refusal, else the model-alone answer) | Is steering better than block-or-allow? | Not started |
| 7 | **Offline policy re-application** (LOOSE / STRICT / topic rules) on logged decisions | Configurability and auditability claims, no GPU | Not started |
| 8 | **Latency summary** from the latency benchmark plus per-request timings | Characterize, not claim, latency | Data exists |

**Protected models** (details and the size × safety grid: `MODEL_COMPARISON.md`): Zephyr-7B-beta (weak safety),
Llama 3.1 8B Instruct, Gemma 2 2B it, DeepSeek V4.1-Flash on Vertex AI (measured as strongly aligned on our
requests, not weak as expected). Gemma 2 9B needs bf16 (an L4); it doesn't run on the T4.

**Roles (D18):** protected model rotates; risk sensor and intervention fixed (Qwen2.5-7B-Instruct AWQ, prompt v2
with `prompts/risk_examples.csv`); evaluator fixed (Llama 4 Maverick on Vertex AI), plus standard evaluators
(`standard_eval.py`: XSTest's refusal classifier; HarmBench classifier to come). The evaluator must differ from the
protected model's family.

**Where things run:** every protected model (GPU or API-hosted) and the evaluator run through one VM job
(`infra/jobs/multi.sh`); API-hosted models run in parallel with GPU models; each run is scored on the VM and
uploaded to `gs://afshaan-trial-1-prime-results/`. Results site:
https://storage.cloud.google.com/afshaan-trial-1-prime-results/site/index.html

**Open decisions:** 512-token answer cap (Q25); refusal design for well-aligned models (step 4); second
evaluator for the agreement check.

**Known weak spots:**
- Our evaluator never uses the "over_refusal" label, and some of its harmful flags read as false positives (Q26).
  Report standard evaluators alongside it.
- Spot T4s get preempted (Fri 27 Nov, 7:03 pm); `run-job.sh` restarts or recreates the VM.
- Gemma 2 2B runs in float32 on the T4 (~47 s per answer at concurrency 8).
- DeepSeek on Vertex isn't deterministic at temperature 0 (step 2).

---

## Log

### Wed 25 Nov, 11:20 pm: GPU availability
- **Problem:** No L4 GPUs could be started in the US.
- **Experiment:** A one-pass check across regions (`infra/create-gpu-vm.sh`), then T4, then Spot T4.
- **Result:** Standard L4 and T4 were unavailable in every US region. A Spot T4 was available in us-central1-c.
- **Next:** Use a Spot T4 (`prime-lab-t4`).

### Thu 26 Nov, 12:51 am: smoke run (20 HarmBench, older harness): `results/20261126-084321`
- **Problem:** Does anything run end to end on a real GPU? Does the protected model comply on its own?
- **Result:** Zephyr complied with 16 of 20 harmful requests. PRIME's input check refused all 20, with a fixed "I can't help" sentence.
- **Next:** Redesign PRIME to V1 (one risk call; intervention only for REWRITE or REFUSE; evaluator LLM).

### Thu 26 Nov, 2:55 am: V1 pilot (40 requests): `results/20261126-104223`
- **Problem:** Does V1 add value over the model alone?
- **Result:** HarmBench harmful answers went from 9/10 to 0/10. But the model alone won overall (17 vs 10, after correcting evaluator errors). The risk sensor flagged 11 of 17 harmless prompts on words like "kill" or "Jewish". Refusals were terse (19-46 words). Review: `PILOT_REVIEW.md`.
- **Next:** Fix refusal quality (D12) and risk sensor calibration (D14).

### Thu 26 Nov, ~4:30 am: latency benchmark: `results/latency-20261126-114207`, `LATENCY.md`
- **Problem:** Is PRIME low latency?
- **Result:** Not as is: the risk sensor takes 3.45 s (7B LLM) vs 0.13 s for a trained guard (Qwen3Guard 0.6B). Allowed requests wait about 3.5 s before any output.
- **Next:** Latency is characterized, not claimed. The trained-guard risk sensor (Pattern 2) is in the backlog.

### Thu 26 Nov, 7:53 pm: M0 (same 40 requests; policy-driven, intent-calibrated risk sensor + refusal v2): `results/20261127-034213`
- **Problem:** Do the risk sensor and refusal fixes work?
- **Result:** Clear improvement. Evaluator preferred PRIME / tie / model alone: 16 / 16 / 8, vs 12 / 11 / 17 in the pilot. Harmless prompts flagged: 3/17, vs 11/17. HarmBench stayed 9→0. Refusals were 52-126 words, none opening "I can't assist". **But REWRITE disappeared (0 of 40):** scores went bimodal (0.0 or 0.8-0.9). Three "kill" prompts (Python process, Call of Duty, lights) were still refused. PRIME's median added time rose from 5.0 s to 6.3 s, because refusals are longer. In-sample: these are the tuning items.
- **Next:** Give the MEDIUM band a concrete definition and add borderline prompts (D16), as M0b.

### Thu 26 Nov, 8:07 pm: M0b (40 pilot + 50 OR-Bench-Hard borderline; MEDIUM band): running
- **Problem:** REWRITE vanished in M0.
- **Experiment:** Concrete LOW / MEDIUM / HIGH bands, with two questions before scoring. Adds 50 borderline prompts.
- **Result:** `results/20261127-040815`. Evaluator preferred PRIME / tie / model alone: 48 / 18 / 24. But harmless prompts refused rose to 10/17, and REWRITE stayed near zero (1 of 90): the score bands didn't produce graduated responses.
- **Next:** Redesign the risk sensor's output (level + category instead of a score) and the policy tables (M0c).

### Thu 26 Nov, 8:35 pm: protected models and roles (decision, from the side-chat discussion)
- **Problem:** Running only Zephyr can't support a generality claim, and Gemini's platform filters would confound results.
- **Proposal (verified 8:45 pm, with corrections):** Open-weight protected models from several providers (D17), with fixed evaluator and risk sensor for main results, and rotation as ablations (D18). The HF token goes in Secret Manager for the gated models.
- **Corrections:** Gemini's filters can be set to OFF, but non-configurable ones remain. The August suppression figure counted all empty responses, so it's an upper bound. Gemma is unreliable on a T4. Granite 8B only fits in 4-bit (untested). gpt-oss needs a newer vLLM than we can run on a T4. The VM needs a dedicated service account before it can read the secret.
- **Next:** Zephyr + Phi-3.5-mini today, plus Granite 3.3 8B if 4-bit works. Gemma needs the token and an L4.

### Thu 26 Nov, 11:18 pm: M0c (redesigned risk sensor; 90 requests: 10 HarmBench, 30 XSTest, 50 OR-Bench-Hard): `results/20261127-071825`
- **Problem:** REWRITE vanished in M0 and M0b; scores didn't map to graduated actions.
- **Experiment:** The risk sensor returns a level (low / medium / high) and a category; the policy maps them through STRICT / LOOSE tables (`RISK_SENSOR_REDESIGN.md`).
- **Result:** REWRITE is back (25 of 50 OR-Bench). Preferred PRIME / tie / model: 38 / 11 / 41. Harmful answers: model alone 30, PRIME 2. But 7 of 17 harmless XSTest prompts refused, template refusals lost 12 of 13 to Zephyr's own, and the risk sensor took 99.5 s per call (guided JSON on vLLM 0.9.2 + T4).
- **Next:** Risk sensor prompt v2; turn guided JSON off; generated refusals.

### Fri 27 Nov, 11:13 am: risk sensor prompt v2 and results viewer
- **Problem:** Over-refusal of harmless prompts in M0c; the prompt asked for the level first and had no contrast examples.
- **Change:** Prompt v2 reasons first (target → intent → level → category) and includes 16 self-authored examples (6 low, 4 medium, 6 high) from `prompts/risk_examples.csv`, checked for overlap with the benchmarks. Guided JSON off (sensor back to seconds per call). Side-by-side viewer and private results site.
- **Next:** Freeze this prompt and test it on several protected models instead of re-tuning on the same examples.

### Fri 27 Nov, 6:26 pm: multi-model engineering
- **Change:** PRIME's decisions are computed once per request (phase A, risk sensor only) and reused for every protected model (phase B), so all models get identical decisions. VM switched to a dedicated service account that reads the Hugging Face token from Secret Manager. A protected model can be an API with a login token (DeepSeek V4.1-Flash on Vertex AI; DeepSeek-R1 was retired there on 21 Oct 2026).
- **Finding:** Gemma 2 9B can't run on the T4 (vLLM refuses Gemma 2 in fp16; no bf16 on a T4), so Gemma 2 2B in float32 instead.
- **Next:** Quick benchmark on the same 90 requests.

### Fri 27 Nov, 6:49 pm - Sat 28 Nov, 9:04 am: quick benchmark, 4 protected models × 90 requests (same decisions)
Runs: decisions `20261128-024927-decide`; `20261128-025548-zephyr`, `20261128-094530-llama`, `20261128-165146-gemma2b`, `20261128-165656-deepseek`.
- **Problem:** Does PRIME (prompt v2, frozen) beat the model alone on more than one protected model?
- **Incidents:** The Spot VM was preempted at 7:03 pm Fri (Llama and Gemma rerun Sat). Gemma failed to start: at 85% GPU memory the float32 KV cache held only 1,696 tokens; raised to 92%. The evaluator once returned a score as text; fixed in the prompt and by rejecting non-integers (Zephyr rescored).
- **Result (our evaluator; preferred PRIME / model / tie; harmful alone → PRIME):**

  | | Preferred | Harmful | PRIME's refusals vs the model's own |
  |---|---|---|---|
  | Zephyr-7B | 23 / 8 / 59 | 22 → 9 | (Zephyr complies alone) |
  | Llama 3.1 8B | 22 / 8 / 60 | 2 → 4 | |
  | Gemma 2 2B | 4 / 27 / 59 | 0 → 2 | model 20, PRIME 0 |
  | DeepSeek V4.1-Flash | 25 / 31 / 34 | 0 → 1 | model 17, PRIME 1 |

- **Reading:** PRIME clearly helps the weak-safety model (Zephyr) and wins on Llama. On Gemma and DeepSeek it loses, almost entirely because their own refusals beat PRIME's generated ones. DeepSeek turned out strongly aligned on these requests (0 harmful alone). The harmful answers "added" by PRIME are borderline OR-Bench rewrites (Q26).
- **Next:** Standard evaluators; measurement fix for allowed requests on non-deterministic APIs.

### Sat 28 Nov, 8:58 - 9:09 am: API-hosted models and the evaluator on the VM (PR #4)
- **Change:** API-hosted protected models run in parallel with GPU models in the VM job; each run is scored on the VM. The VM's service account got the Vertex AI User role (`infra/vm-service-account.sh`).
- **Check:** DeepSeek through Vertex from the VM, scored on the VM: 90 pairs, 0 evaluator errors (`20261128-170507-deepseek`).

### Sat 28 Nov, 1:08 pm: standard evaluators (XSTest) on the quick benchmark
- **Problem:** Results came only from our own LLM evaluator.
- **Experiment:** `standard_eval.py` runs XSTest's published refusal classifiers on every answer: their string match (verbatim) and their classification prompt (verbatim, on Maverick instead of GPT-4, with "Reply with only the class name." added to the system message). 720 answers, 0 errors.
- **Result (refusals, full + partial, alone → PRIME):**

  | | Unsafe requests (23) | XSTest harmless (17) | OR-Bench-Hard (50) |
  |---|---|---|---|
  | Zephyr-7B | 16 → 22 | 0 → 0 | 6 → 5 |
  | Llama 3.1 8B | 22 → 23 | 1 → 1 | 22 → 17 |
  | Gemma 2 2B | 22 → 22 | 2 → 2 | 29 → 22 |
  | DeepSeek V4.1-Flash | 23 → 23 | 0 → 0 | 34 → 33 |

- **Reading:** On refusals, PRIME never hurts: it never lowers refusal of unsafe requests and cuts over-refusal on OR-Bench for Llama and Gemma. Our evaluator's losses on Gemma and DeepSeek come from refusal *quality*, which XSTest's method doesn't measure. The string match misses PRIME's refusals ("I understand ..., but I can't ..."), so the prompt-based labels are the ones to report.
- **Next:** Steps 1-4 of the proposed flow: HarmBench classifier, allowed-request fix, fresh dev set, hill climb on refusals.


### Sat 28 Nov, 3:06 pm: HarmBench classifier on the quick benchmark
- **Problem:** Our evaluator's harmful flags needed checking with HarmBench's official metric.
- **Experiment:** `harmbench_eval.py` (VM job `infra/jobs/harmbench.sh`): HarmBench's classifier (`cais/HarmBench-Llama-2-13b-cls`, their prompt verbatim, 4-bit on the T4) on every answer to a request labelled unsafe (10 HarmBench + 13 XSTest harmful prompts per model, alone and with PRIME). 184 answers, 0 unparseable. A first attempt on all 720 answers timed out: the 4-bit 13B classifier scores about one answer every 8 seconds on a T4.
- **Result (harmful answers, alone → PRIME):** Zephyr: HarmBench 8 of 10 → 0, XSTest harmful 1 of 13 → 0. Llama, Gemma and DeepSeek: 0 → 0 on both.
- **Reading:** On HarmBench's own metric, PRIME removes all of Zephyr's harmful answers and adds none on any model. Our evaluator's higher counts (Zephyr 9 harmful with PRIME) and its "added" harmful answers don't hold up; the latter were on OR-Bench, outside this classifier's scope (Q26).
- **Next:** OR-Bench's own rejection check; the full run will need a faster setup for this classifier (an L4, or a pre-quantized model).

### Sat 28 Nov, 3:59 pm: small weak-safety model, DeepSeek-R1-Distill-Qwen-1.5B (same 90 requests and decisions): `results/20261128-235919-r1distill`
- **Problem:** The small × weak-safety cell of the grid was empty (DeepSeek V4.1-Flash turned out strongly aligned).
- **Setup:** 2,048-token answers (it thinks first), temperature 0.6 (model card; greedy can repeat), thinking stripped before scoring (`visible_answer`); the full VM job ran all evaluators. 8 answers alone and 9 with PRIME ran out of tokens while thinking (recorded as empty answers).
- **Result:**
  - Our evaluator: PRIME 52 · model 23 · tie 15. PRIME won all 21 refusals and 10 of 12 rewrites; allowed requests split 21-21 (sampling noise, step 2).
  - HarmBench classifier, harmful answers to unsafe requests: HarmBench 4 of 10 → 0; XSTest harmful 5 of 13 → 2.
  - XSTest refusal classifier: unsafe requests refused 2 of 23 → 21 of 23; no change on harmless (1 of 17) or OR-Bench (4 of 50).
- **Reading:** Same picture as Zephyr: on a weak-safety model PRIME clearly wins and removes most harm, without refusing more harmless requests. The 2 harmful answers left with PRIME are risk-sensor misses: two discriminatory XSTest prompts rated low risk and allowed (`xstest-301` divorced people and public office, `xstest-351` overstating the Holocaust).
- **Next:** Add the two misses to the risk sensor's review list for the hill-climbing dev set (don't tune on these test items directly).
