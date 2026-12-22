# ADR-0006: Pinned Ollama 0.40 installed from the release tarball, with flash attention and q8_0 KV cache

- Status: Accepted
- Date: 2026-12-22
- Deciders: donJorgito (Owner)
- Supersedes: the installation method and the "runtime components not pinned" deviation of [ADR-0001](0001-ollama-as-inference-engine.md) (Ollama remains the engine)

## Context

ADR-0001 installed Ollama with the upstream `curl -fsSL https://ollama.com/install.sh | sh` one-liner and accepted that the binary could not be pinned. Six months later three things changed:

1. **A new generation of small models needs a newer Ollama.** Qwen3.5 4B and NVIDIA Nemotron 3.5 Bolt E4B (ADR-0008) are the first sub-8B models on this hardware that emit structured `tool_calls[]`, which is what unblocks OpenCode (ADR-0007).
2. **The upstream installer can upgrade the NVIDIA driver.** On a Maxwell GPU (GTX 970, cc 5.2) the 580 driver branch is the last one that supports the card. An installer that pulls a newer driver would silently drop GPU support.
3. **Ollama 0.40 still runs on cc 5.2.** Its `cuda_v13` backend only lists architectures ≥ 7.5, but the runtime falls back to `cuda_v12`, detects the card (cc 5.2, 3.9 GiB) and offloads layers. Verified on hidra with 0.40.25 on 2026-12-21 and re-verified on the systemd service on 2026-12-22.

Measured on hidra with the same prompt and a warm model (see [benchmarks](../benchmarks.md)): enabling `OLLAMA_FLASH_ATTENTION=1` plus `OLLAMA_KV_CACHE_TYPE=q8_0` raised Qwen3.5 4B generation from 6.3 to 12.0 tok/s and Nemotron Bolt from 7.0 to 9.7 tok/s, and the quantized KV cache is what lets a 32K context fit next to the model in 4 GB of VRAM.

## Decision

- `scripts/02-install-ollama.sh` installs **exactly** `OLLAMA_VERSION` (default `0.40.25`) from the official GitHub release asset `ollama-linux-amd64.tar.zst`, and refuses to install unless its SHA256 matches `OLLAMA_TARBALL_SHA256` (the digest GitHub publishes for that asset).
- The upstream `install.sh` is no longer used. The script creates the `ollama` system user and the base systemd unit itself when they are missing, so the driver is never touched.
- On upgrade, the script backs up the model manifests (Ollama 0.40 migrates them to a new layout, one-way) and keeps the previous binary and libraries as `ollama-<old version>` for rollback.
- The systemd override adds `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0`, both configurable through `.env`.

## Consequences

### Positive

- The Ollama binary is now pinned and integrity-checked like every other dependency (rule R7). The "runtime components not pinned" deviation is closed for Ollama.
- No more trust in a remote shell script, and no risk of an implicit driver upgrade.
- About 1.4–1.9× faster generation on the default models, and room for the 32K context that OpenCode needs.
- Rollback is a two-`mv` operation, documented in the script's `--help`.

### Negative

- Upgrades are manual: bump `OLLAMA_VERSION` and `OLLAMA_TARBALL_SHA256` in `.env` (and in the script defaults) after checking the release notes.
- The manifest migration is one-way; rolling back to a pre-0.40 binary also needs the manifests backup restored.
- The tarball is ~1.7 GB, downloaded over the host's WiFi link.

## Alternatives considered

- **Keep `install.sh`** — Rejected: unpinned, and it can change the NVIDIA driver.
- **Distribution package / snap** — Not offered upstream for this version; community packages lag behind.
- **Build llama.cpp directly** — Same reasoning as ADR-0001: too much hand-rolled operational tooling for a homelab.

## References

- [scripts/02-install-ollama.sh](../../scripts/02-install-ollama.sh)
- [docs/benchmarks.md](../benchmarks.md)
- [ADR-0001](0001-ollama-as-inference-engine.md), [ADR-0007](0007-opencode-as-agentic-client.md), [ADR-0008](0008-nemotron-bolt-default-qwen35-fast.md)
