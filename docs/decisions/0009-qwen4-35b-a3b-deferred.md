# ADR-0009: Qwen4-35B-A3B deferred until the host has an SSD (or a 2-bit trial passes)

- Status: Accepted (deferral)
- Date: 2026-12-22
- Deciders: donJorgito (Owner)

## Context

`Qwen/Qwen4-35B-A3B` was released on 2026-12-03 under Apache 2.0. It is a mixture-of-experts model with ~3B active parameters per token, so its compute per token is close to the 4B models we already run (ADR-0008), while its total size is 35B. That makes it the most promising candidate for better multi-step reliability on this hardware. Unsloth publishes GGUF quantizations (`unsloth/Qwen4-35B-A3B-GGUF`) and a desktop runner.

Facts checked on 2026-12-22 against the model card and the Unsloth documentation:

- It ships in one size only (35B-A3B). "Small" versions are just lower-bit quantizations.
- GGUF sizes: 1-bit 21.3 GB, 2-bit 23.4–27.7 GB, 3-bit 28.7–30.9 GB, 4-bit 32–36.2 GB.
- Unsloth's runner moves the model's *Engram* table (an n-gram embedding consulted every token) to **SSD**, which is how "3-bit on 18 GB RAM" is reached. The documentation assumes an SSD and gives no figures for spinning disks. It recommends `UD-IQ2_XXS` for 12 GB RAM+VRAM devices.
- No benchmark results were published yet ("being finalized").

hidra has 16 GB RAM + 4 GB VRAM (20 GB total) and **no SSD**: models live on a RAID10 of four 5400 rpm HDDs.

## Decision

Do not adopt Qwen4-35B-A3B now. Revisit when either:

1. a 2-bit trial (`UD-IQ2_XXS`, Engram kept in RAM) proves it fits in 20 GB and passes RQ008 and `bench-agentic.sh` faster than Nemotron Bolt; this first needs an Ollama or llama.cpp build that supports the `qwen4_moe` architecture, to be verified before downloading ~23 GB over WiFi; or
2. the host gets an SSD for the Engram offload path.

## Consequences

### Positive

- No 23+ GB download or experimental runner on the production homelab path without evidence it fits.
- Clear exit criteria, measurable with the existing tests and benchmarks.

### Negative

- The likely quality gain of a 35B MoE stays unrealized for now.

## Alternatives considered

- **Run through Ollama as-is** — Rejected: even the 1-bit file (21.3 GB) exceeds 20 GB of RAM+VRAM.
- **Engram on the HDD RAID** — Rejected without measurement: per-token random reads on 5400 rpm disks are expected to dominate latency.

## References

- [ADR-0008](0008-nemotron-bolt-default-qwen35-fast.md)
- [docs/roadmap.md](../roadmap.md)
