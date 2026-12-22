# ADR-0007: OpenCode as the agentic client, aider kept for simple edits

- Status: Accepted
- Date: 2026-12-22
- Deciders: donJorgito (Owner)
- Supersedes: [ADR-0003](0003-aider-as-cli-agent-not-opencode.md) (the rejection of OpenCode; aider stays supported)

## Context

ADR-0003 rejected OpenCode because every small model available in June 2026 returned tool calls serialized inside `content` instead of the structured `tool_calls[]` array, so OpenCode ended each step without applying edits. It said OpenCode would be revisited when a suitable model appeared.

That model generation now exists. Measured on hidra with Ollama 0.40.25 (2026-12-21/22):

- **Qwen3.5 4B and Nemotron 3.5 Bolt E4B return structured `tool_calls[]`** through both `/api/chat` and `/v1/chat/completions`. Qwen2.5-Coder 7B still does not (JSON inside `content`), so the original diagnosis was right.
- **OpenCode's system prompt plus tool definitions is ~23.6K tokens.** With the server default context of 16K the request overflows (`ContextOverflowError`) and OpenCode looks hung. With a 32K context it works.
- **End-to-end:** OpenCode 1.16.2 with Qwen3.5 4B created a module and its unittest, ran the tests and fixed a failing one in 97 s. On the harder two-phase task of `scripts/bench/bench-agentic.sh`, Nemotron Bolt finished with all tests passing (see [benchmarks](../benchmarks.md)).

## Decision

- **OpenCode is the primary agentic client** for multi-step work (create files, run commands, re-test). `scripts/07-configure-opencode.sh` writes its config: an OpenAI-compatible `ollama` provider at `${OLLAMA_BASE_URL}/v1` with the default and fast models from `.env`.
- OpenCode models are **32K-context variants** (`bolt-32k`, `q35-4b-32k`) created from `models/*.Modelfile` by `scripts/06-create-model-variants.sh`. The server-wide default stays at 16K so other clients do not pay the memory cost.
- **aider stays supported** (`scripts/04`, `scripts/05`) for single-file edits with Qwen2.5-Coder 7B, where its ~600-token prompt is an advantage.
- The contract is captured as requirement **RQ008** (structured tool calls + context ≥ 32768) with its test.

## Consequences

### Positive

- A Claude-Code-like workflow (plan, edit, run tests, fix) on a 4 GB GPU, entirely on the LAN.
- The client can verify its own work by running commands, which aider's edit formats cannot.
- RQ008 turns "does this model work with OpenCode?" into a 30-second check for any future model.

### Negative

- Slower per task than aider on simple edits: a 23.6K-token prompt has to be processed (~150–200 tok/s prompt eval on this GPU) before the first token.
- Two clients to document and keep configured.
- Small models still make mistakes in long tasks (e.g. Qwen3.5 4B skipped re-running tests after an edit); the operator reviews the result.

## Alternatives considered

- **Stay on aider only** — Rejected: no command execution, so no self-verification loop.
- **Raise the server default to 32K for every model** — Rejected: more KV cache memory for every request, including clients that do not need it.
- **Cline / Continue.dev** — Still IDE-bound; the target use case is a CLI on an old laptop (roadmap v1.0).

## References

- [scripts/06-create-model-variants.sh](../../scripts/06-create-model-variants.sh), [scripts/07-configure-opencode.sh](../../scripts/07-configure-opencode.sh)
- [requirements/homelab-llm-RQ008-agentic-client-tool-calls.md](../../requirements/homelab-llm-RQ008-agentic-client-tool-calls.md)
- [ADR-0003](0003-aider-as-cli-agent-not-opencode.md), [ADR-0006](0006-pinned-ollama-040-from-release-tarball.md), [ADR-0008](0008-nemotron-bolt-default-qwen35-fast.md)
