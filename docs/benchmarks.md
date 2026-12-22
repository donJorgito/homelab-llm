# Benchmarks

Real benchmarks measured on hidra (i7-4770S, GTX 970 4 GB). Two campaigns:

- **2026-12-22 (current)** — Ollama 0.40.25, driver 580.196.07, `cuda_v12` fallback, flash attention + `q8_0` KV cache. New model generation with structured tool calls; OpenCode end-to-end.
- **2026-06-08 (historical)** — Ollama 0.30.6, driver 580.159.03. Kept below for comparison; it is the evidence behind ADR-0003/0004.

Methodology: `scripts/bench/bench-perf.sh`, `scripts/bench/bench-toolcall.sh` and `scripts/bench/bench-agentic.sh`.

## 2026-12-22 campaign

Same host and GPU as June; kernel 6.8.0-155, driver 580.196.07 (the last branch supporting Maxwell). Ollama 0.40.25 as a systemd service with `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0`. The OpenCode models are the 32K-context variants from `models/*.Modelfile`. The monthly RAID scrub was throttled to its minimum (`sync_speed_max=1000`) during the runs so model loads did not compete for the disks.

### Generation speed (`bench-perf.sh`, 3 prompts × 200 tokens, warm model)

| Model | Context | Placement (`ollama ps`) | Gen tok/s (avg) | TTFT | vs June |
|---|---:|---|---:|---:|---|
| `q35-4b-32k` (Qwen3.5 4B Q4_K_M) | 32768 | 35% CPU / 65% GPU | **11.9** | ~0.8 s | new |
| `bolt-32k` (Nemotron 3.5 Bolt E4B Q4_K_M) | 32768 | ~5% CPU / 95% GPU | **9.5** | ~0.8 s | new |
| `qwen2.5-coder:7b` | 16384 | split | **7.7** | ~1.1 s | 7.2 in June (+7%) |

Two runs a few minutes apart agreed within 0.2 tok/s. Cold loads from the HDD RAID: ~15–60 s for Qwen3.5 4B and ~45 s for Nemotron Bolt (7.2 GB on disk), depending on page cache.

### Effect of flash attention + q8_0 KV cache

Measured on 2026-12-21 with one prompt, warm model, 32K context, isolated test instance of 0.40.25:

| Model | 0.30.6 | 0.40.25 default | 0.40.25 + FA + q8_0 |
|---|---:|---:|---:|
| Qwen3.5 4B | 5.8 | 6.3 | **12.0** |
| Nemotron 3.5 Bolt E4B | 7.2 | 7.0 | **9.7** |

The upgrade alone changes little; the two runtime flags are what roughly double Qwen3.5 4B. That is why `02-install-ollama.sh` sets them by default (ADR-0006).

### Tool-use compatibility (`bench-toolcall.sh`, Ollama 0.40.25)

| Model | Verdict | Structured `tool_calls[]` |
|---|---|---|
| `qwen3.5:4b` | ✓ PASS | yes (1 call) |
| `hf.co/nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB:Q4_K_M` | ✓ PASS | yes (2 calls) |
| `granite3.3:2b` | ✓ PASS | yes (2 calls) |
| `qwen2.5-coder:7b` | △ PARTIAL | no — JSON inside `content` (unchanged since June) |
| `qwen2.5-coder:3b` | △ PARTIAL | no — JSON inside `content` (unchanged since June) |

`tests/test_RQ008_agentic_tool_calls.sh` checks the same thing through `/v1/chat/completions` (the path OpenCode uses) plus the 32K context budget: `bolt-32k` and `q35-4b-32k` pass; `qwen2.5-coder:7b` fails, as expected.

### Agentic task through OpenCode (`bench-agentic.sh`)

Two-phase task: create `calc.py` (add/sub/div, `ValueError` on division by zero) with unittest, run the tests and fix failures, then add `power()` (`ValueError` on negative exponents) with its tests and re-run everything until it passes. The script grades the result by running the tests itself, independently of what the model claims. Each model starts cold.

| Run | Model | Wall time | Tool calls | Shell runs | Final tests |
|---|---|---:|---:|---:|---|
| 1 | `bolt-32k` | 987 s | 11 | 3 | ✓ 6/6 pass |
| 1 | `q35-4b-32k` | 528 s | 5 | 1 | ✗ 4/6 — new import missing, tests not re-run |
| 2 | `bolt-32k` | 1126 s | 11 | 3 | ✓ 7/7 pass |
| 2 | `q35-4b-32k` | 1110 s | 1 | 0 | ✗ no test file written |

Run 1 used a Spanish-language prompt with the same task and an ad-hoc copy of the script; run 2 is `scripts/bench/bench-agentic.sh` exactly as committed.

What the server log shows for run 2 of Qwen3.5: OpenCode's first, short request (649 tokens, the session title) triggered a **9,492-token reasoning loop lasting 15.5 minutes**. Ollama serves one request at a time, so the main task waited behind it; it then processed the 29.7K-token agent prompt in 139 s (~214 tok/s), wrote `calc.py` and stopped. Nemotron Bolt behaved the same way in both runs: a to-do list first, reads before edits, three test runs, green at the end. Hence ADR-0008: Bolt is the default, Qwen3.5 4B the fast option for single-step requests.

## 2026-06-08 campaign (historical)

### Methodology

Two benchmark scripts drive every measurement in this document:

- `scripts/bench/bench-perf.sh <model>` — issues a warmup call (model load + 1 token) followed by three deterministic prompts of varying length (Python groupby, Go middleware, JS refactor). It reports per-prompt generated tokens, generation time, generation tok/s, prompt-eval tok/s, time-to-first-token (TTFT) and total wall time. VRAM usage and GPU utilization are sampled with `nvidia-smi` during the run.
- `scripts/bench/bench-toolcall.sh <model> [<model> ...]` — sends a single tool-use prompt with one declared function to each model via `/api/chat` and inspects whether the response contains a structured `tool_calls[]` array (OpenAI-spec compliant) or a JSON blob serialized inside `content`.

All numbers below are from runs on hidra on 2026-06-08, in a single Ollama session with `OLLAMA_KEEP_ALIVE=30m` so warmup amortizes across prompts. Network jitter between Mac client and hidra over WiFi USB ranged 21–106 ms during the session and is **not** included in the model TTFT figures (those measure server-side time only).

### Hardware under test

| Component | Value |
|---|---|
| Host | hidra |
| OS | Ubuntu 24.04.4 LTS, kernel 6.8.0-110 |
| CPU | Intel i7-4770S (Haswell, 4c/8t) |
| RAM | 16 GB + 8 GB swap |
| GPU | NVIDIA GTX 970 (Maxwell, compute capability 5.2, 4 GB VRAM, ~3.8 GB usable) |
| NVIDIA driver | 580.159.03 |
| CUDA runtime | Ollama 0.30.6 falls back to `cuda_v12` (binary `cuda_v13` requires cc ≥ 7.5) |
| Ollama storage | LV `vg0/lv-ollama` 128 GB mounted at `/var/lib/ollama` |
| Network | WiFi USB `wlx5091XXXXXXXX` (eno1 cabled is DOWN) |

### Performance benchmarks

#### Qwen2.5-Coder 3B (full GPU)

Warmup (load + 1 token): **25.5 s**. Once loaded, the model fits entirely in VRAM (2397 MiB used, 100% GPU offload).

| Prompt | Tokens generated | Time | tok/s | Prompt eval tok/s | TTFT | Total |
|---|---:|---:|---:|---:|---:|---:|
| 1 — Python groupby | 56 | 1.70 s | 33.0 | 189.9 | 0.31 s | 2.39 s |
| 2 — Go middleware | 200 | 6.17 s | 32.4 | 200.0 | 0.25 s | 6.82 s |
| 3 — JS refactor | 102 | 3.13 s | 32.6 | 265.3 | 0.30 s | 3.78 s |

GPU utilization during generation: **79%**.

#### Qwen2.5-Coder 7B (offload 51% CPU / 49% GPU)

Warmup (model partially cached): **6.7 s**. The 7B model does not fit in VRAM and runs split: 51% on CPU, 49% on GPU. VRAM use 3260 MiB.

| Prompt | Tokens generated | Time | tok/s | Prompt eval tok/s | TTFT | Total |
|---|---:|---:|---:|---:|---:|---:|
| 1 — Python groupby | 60 | 8.18 s | 7.3 | 61.0 | 0.95 s | 9.13 s |
| 2 — Go middleware | 200 | 27.56 s | 7.3 | 38.7 | 1.29 s | 28.85 s |
| 3 — JS refactor | 117 | 16.75 s | 7.0 | 80.3 | 1.00 s | 17.75 s |

GPU utilization during generation: **20%** (CPU is the bottleneck due to the offload split).

#### Comparison summary

| Model | Avg gen tok/s | TTFT | VRAM use | Split | UX assessment |
|---|---:|---:|---:|---|---|
| Qwen2.5-Coder 3B | 32.7 | ~0.3 s | 2397 MiB | 100% GPU | Excellent for chat / snippets |
| Qwen2.5-Coder 7B | 7.2 | ~1.0 s | 3260 MiB | 51% CPU / 49% GPU | Acceptable for aider edits, slow but usable |

### Tool-use compatibility benchmark

Six models were probed for structured tool-use support. The benchmark looks for a populated `tool_calls[]` array in the response (OpenAI-spec compliant) versus a JSON blob serialized inside the `content` string.

| Model | Avg tok/s | `tool_calls[]` structured | Verdict | Compatible clients |
|---|---:|---|---|---|
| `qwen2.5-coder:3b` | 31.9 | No (53 tokens, JSON in `content`) | △ Content-style (aider only) | aider |
| `qwen2.5-coder:7b` | 6.0 | No (72 tokens, JSON in `content`) | △ Content-style (aider only) | aider |
| `granite-code:3b` | n/a (0 tokens) | No — `does not support tools` | ✗ Tool-use unsupported | none |
| `granite-code:8b` | n/a (0 tokens) | No — `does not support tools` | ✗ Tool-use unsupported | none |
| `granite3.3:2b` | 24.7 | Yes (56 tokens) | ✓ Native (OpenAI-spec compliant) | OpenCode, Cline, Continue, aider |
| `granite3.3:8b` | 4.6 | Yes (43 tokens) | ✓ Native (OpenAI-spec compliant) | OpenCode, Cline, Continue, aider |

**Verdict legend:**

- `✓ Native (OpenAI-spec compliant)` — server returns a populated `tool_calls[]` array; works with any client that follows the OpenAI tool-calling contract.
- `△ Content-style (aider only)` — server returns the tool call serialized as JSON inside the `content` field. aider parses code/markdown blocks directly from `content` so it doesn't care, but OpenCode / Cline / Continue all expect the structured array and will silently end the step without applying edits.
- `✗ Tool-use unsupported` — Ollama reports the model's `capabilities` does not include `"tools"`; the request errors out with `does not support tools`.

The Qwen2.5-Coder family is the strongest *coder* at this size class, but at the time of measurement the Ollama shim serializes its tool calls into `content` rather than promoting them to the structured `tool_calls[]` field. For aider this is a non-issue — aider drives the model with `--edit-format whole`/`diff` and parses code blocks straight from `content`. For OpenCode / Cline / Continue it is a hard blocker. See [ADR-0003](decisions/0003-aider-as-cli-agent-not-opencode.md) for the full rationale (superseded by [ADR-0007](decisions/0007-opencode-as-agentic-client.md)).

### Findings and recommendations

- **Real coding-agent UX with a large system prompt (OpenCode tier).** You need both *native* tool-use and enough cognitive headroom to keep the system prompt coherent. On a GTX 970, none of the tested models meet both bars: the only models with native `tool_calls[]` (Granite 3.3 2B / 8B) saturate badly under OpenCode-class system prompts and aren't strong coders. The coder-strong models (Qwen2.5-Coder) speak content-style tool calls and are rejected by OpenCode.
- **aider with a minimalist system prompt.** Qwen2.5-Coder 7B is the sweet spot — usable agentic quality at ~7.2 tok/s with the 51/49 offload split. Each turn costs roughly 90–180 s, which is slow but workable for non-interactive edits.
- **Pure chat / snippet generation.** Qwen2.5-Coder 3B at ~33 tok/s is excellent and feels nearly local-LLM-native on this hardware.

### Reproducibility

Both scripts read configuration (model host, output paths) from `.env`. To reproduce the numbers above on hidra:

```bash
source .env && scripts/bench/bench-perf.sh qwen2.5-coder:7b
scripts/bench/bench-toolcall.sh qwen2.5-coder:3b qwen2.5-coder:7b granite3.3:2b granite3.3:8b
```

`bench-perf.sh` writes per-prompt JSON results next to the script; `bench-toolcall.sh` prints a verdict table to stdout and exits non-zero if any model errors out.

### Notes

- GTX 970 has compute capability 5.2, below the cc ≥ 7.5 threshold of the prebuilt `cuda_v13` binary in Ollama 0.30.6 (`archs="[750 800 ...]"`). Ollama silently falls back to the legacy `cuda_v12` runtime, which works but loses the tensor-core-aware paths. Effective throughput is roughly 50% of what an RTX 30xx would deliver on the same model.
- Effective VRAM is ~3.8 GB after Xorg/GNOME residency (~100 MiB). Qwen2.5-Coder 7B Q4_K_M needs ~6.0 GB total, hence the mandatory ~50% CPU offload.
- Network jitter on the Mac→hidra path during the session was 21–106 ms over WiFi USB. This is *not* included in the model TTFT figures above (those are server-side only) but it does affect end-to-end client UX.

## Reproducing the current campaign

```bash
export HOMELAB_ENV_FILE=/path/to/host.env   # or use .env
scripts/bench/bench-perf.sh q35-4b-32k
scripts/bench/bench-perf.sh bolt-32k
scripts/bench/bench-toolcall.sh qwen3.5:4b hf.co/nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB:Q4_K_M qwen2.5-coder:7b
scripts/bench/bench-agentic.sh bolt-32k q35-4b-32k      # needs OpenCode, see 07-configure-opencode.sh
```
