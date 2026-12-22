# ADR-0008: Nemotron 3.5 Bolt E4B as the default OpenCode model, Qwen3.5 4B as the fast option

- Status: Accepted
- Date: 2026-12-22
- Deciders: donJorgito (Owner)
- Supersedes (in part): [ADR-0004](0004-qwen25-coder-7b-as-default-model.md) — Qwen2.5-Coder 7B stays as the aider model

## Context

OpenCode (ADR-0007) needs a model that returns structured `tool_calls[]` and runs with a 32K context on a 4 GB GTX 970. Two candidates from the December 2026 generation meet both conditions (RQ008 passes for both):

- **Qwen3.5 4B** (`qwen3.5:4b`, Q4_K_M, 3.3 GB) — as `q35-4b-32k`.
- **NVIDIA Nemotron 3.5 Bolt E4B** (`hf.co/nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB:Q4_K_M`, 7.2 GB on disk, Gemma-4-E4B-based, OpenMDW licence) — as `bolt-32k`. Despite "4GB" in its name, the file does not fit in 4 GB of VRAM on its own; Ollama places ~95% on the GPU at runtime.

Measured on hidra, Ollama 0.40.25 with flash attention + `q8_0` KV cache ([benchmarks](../benchmarks.md)):

| | Qwen3.5 4B | Nemotron Bolt |
|---|---:|---:|
| Generation (warm, `bench-perf.sh`) | 11.9 tok/s | 9.5 tok/s |
| Two-phase agentic task, run 1 (2026-12-22 morning) | 528 s, 5 tool calls, **4/6 tests** | 987 s, 11 tool calls, **6/6 tests** |
| Two-phase agentic task, run 2 (`bench-agentic.sh`) | 1110 s, 1 tool call, **no tests written** | 1126 s, 11 tool calls, **7/7 tests** |

What happened in the failed runs:

- **Run 1, Qwen3.5:** it added `power()` and its tests correctly but did not update the test file's import and did not re-run the tests, so it reported success with two errors.
- **Run 2, Qwen3.5:** OpenCode's first, short request (649 tokens, the session title) sent Qwen3.5 into a 9,492-token reasoning loop for 15.5 minutes. Ollama serves one request at a time, so the main task waited behind it. When it finally ran, the model wrote `calc.py` and stopped.
- **Nemotron Bolt, both runs:** wrote a to-do list (`todowrite`), read files before editing them and ran the tests three times. It passed both times.

## Decision

- **Default OpenCode model: `bolt-32k`** (`OPENCODE_MODEL`). Reliability on multi-step tasks matters more than speed: a 16–19 minute run that ends green beats a faster one the operator has to redo.
- **Fast option: `q35-4b-32k`** (`OPENCODE_FAST_MODEL`) for short, single-step requests (explain this, write one function). Not for tasks that need a test loop.
- **aider keeps Qwen2.5-Coder 7B** (`AIDER_MODEL`): it does not need tool calls, and it is still the strongest coder of the three at this size.

## Consequences

### Positive

- Multi-step tasks finish with passing tests without human hints (2/2 runs).
- The choice is backed by a reproducible benchmark (`scripts/bench/bench-agentic.sh`), not by model cards.

### Negative

- Slower: ~9.5 tok/s, and each step first processes OpenCode's ~24–30K-token prompt (~2 minutes at ~215 tok/s prompt eval).
- Bolt is 7.2 GB on disk, so a cold load from the HDD RAID takes ~45 s.
- Two runs per model is a small sample. The conclusion is consistent across both, but re-run `bench-agentic.sh` before changing the default.

## Alternatives considered

- **Qwen3.5 4B as default** — Rejected: 0/2 agentic runs passed (skipped the re-test; runaway reasoning on a side request).
- **Qwen2.5-Coder 7B in OpenCode** — Rejected: no structured tool calls (RQ008 fails).
- **Granite 3.3 2B/8B** — Structured tool calls, but rejected in June as weak coders; not re-measured.
- **Qwen4-35B-A3B** — Deferred, see [ADR-0009](0009-qwen4-35b-a3b-deferred.md).

## References

- [docs/benchmarks.md](../benchmarks.md)
- [models/bolt-32k.Modelfile](../../models/bolt-32k.Modelfile), [models/q35-4b-32k.Modelfile](../../models/q35-4b-32k.Modelfile)
- [ADR-0004](0004-qwen25-coder-7b-as-default-model.md), [ADR-0007](0007-opencode-as-agentic-client.md)
