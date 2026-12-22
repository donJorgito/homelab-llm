# Roadmap

Version-by-version plan from initial scaffolding (`v0.1.0`) to a working portátil-from-other-domicilio setup (`v1.0.0`).

## v0.1.0 — Initial scaffolding (released 2026-06-08)

Idempotent bootstrap scripts, Ollama on a dedicated LVM volume, Qwen2.5-Coder 7B as the default model, aider as the validated CLI client, the full set of mandatory files, CI with secret-scan + lint + script validation, and the architecture/case-study/benchmarks/shakedown documentation.

## v0.2.0 — New model generation + OpenCode + compliance hardening (current)

Pulled forward from the old v0.1.1, v0.5 and v0.6 milestones because a new generation of small models with structured tool calls made OpenCode viable on this GPU. See [CHANGELOG.md](../CHANGELOG.md) for the full entry.

- Ollama 0.40.25 pinned and SHA256-verified from the release tarball, flash attention + q8_0 KV cache ([ADR-0006](decisions/0006-pinned-ollama-040-from-release-tarball.md)).
- OpenCode as the agentic client with 32K-context model variants ([ADR-0007](decisions/0007-opencode-as-agentic-client.md)); Nemotron 3.5 Bolt as default, Qwen3.5 4B as the fast option ([ADR-0008](decisions/0008-nemotron-bolt-default-qwen35-fast.md)).
- RQ008 (structured tool calls + context budget) and the agentic benchmark `scripts/bench/bench-agentic.sh`.
- Compliance hardening from the old v0.1.1: branch protection on `main` (R9), CI logic moved out of the workflow (R5), the dotenv-linter install pinned by SHA256 (R7).
- Qwen4-35B-A3B evaluated and deferred with exit criteria ([ADR-0009](decisions/0009-qwen4-35b-a3b-deferred.md)).

## v0.2.1 — Housekeeping (no user-facing features)

- Add Renovate (or extend Dependabot) to keep pre-commit hook SHAs current; Dependabot already covers GitHub Actions.
- Automate tag + GitHub Release creation (`release-please` or equivalent; rule R10 escalation).
- New `docs/maintenance.md`: cleanup of obsolete NVIDIA packages on `hidra` (`nvidia-driver-550`, `libnvidia-compute-535-server`, stale firmware), RAID scrub schedule (`mdcheck`, first Sunday of the month, resumes on boot) and SMART long tests.
- Test a full upgrade path (`OLLAMA_VERSION` bump) of `02-install-ollama.sh` on a sandbox host, including the documented rollback.
- Keep OpenCode's side requests (session title, summaries) off the main model, or cap their output, so a reasoning loop there cannot block the agent (seen with Qwen3.5 4B, see [benchmarks](benchmarks.md)). Verify the OpenCode config option before relying on it.
- Re-run `bench-agentic.sh` a few more times per model to firm up ADR-0008 (two runs each so far).

## v0.3.0 — RPi 4 as gateway

Independent of the Ethernet work. Brings remote access without exposing `hidra` directly.

- Caddy on the RPi 4 with Let's Encrypt (HTTP-01 or DNS-01 depending on the ISP).
- LiteLLM in front of Ollama with API-key auth and per-key rate limits.
- Tailscale for remote access without opening WAN ports.
- Test plan: a client connecting from a different physical site exercises the full path end-to-end.

## v0.4.0 — Cable Ethernet for hidra

Replaces the USB WiFi dongle with a wired link.

- Run a cable to `eno1`; bring the interface up and disable the WiFi dongle.
- Re-measure latency and jitter; target ping jitter <5 ms versus the current 21-106 ms over WiFi.
- **Unblocks** WoL (v0.5) and the v1.0 acceptance criteria around remote latency.

## v0.5.0 — On-demand wake

**Depends on v0.4** (Ethernet must be in place; see [ADR-0005](decisions/0005-wol-deferred-due-to-wifi-usb.md)).

- Configure WoL on `eno1` (`ethtool -s eno1 wol g`, persist via systemd-networkd or NetworkManager).
- RPi 4 sends the magic packet on first request via the gateway, with a health-check loop until Ollama answers.
- `hidra` cron-driven auto-suspend after configurable idle period.
- New ADR to capture the wake-on-demand strategy in detail.

## v0.6.0 — Model optimization

- Qwen4-35B-A3B 2-bit trial (`UD-IQ2_XXS`) per the exit criteria in [ADR-0009](decisions/0009-qwen4-35b-a3b-deferred.md): verify `qwen4_moe` support first, then RQ008 + `bench-agentic.sh` against Nemotron Bolt.
- Decide on an SSD for the host (unblocks the Engram offload path of ADR-0009 and faster cold loads).
- Try `aider --architect` with a planner + editor pair; measure task completion time and quality.
- Re-run the shakedown matrix with whatever new defaults emerge.

## v0.7.0 — Other clients

Conditional, not date-driven. Each item ships only when the upstream stack is stable enough for local Ollama.

- Cline in VS Code pointed at `hidra`.
- Continue.dev as an alternative IDE-first client.
- OpenClaw once upstream offers a stable release with first-class Ollama support.

## v1.0.0 — Producto: portátil 2012-2014 desde otro domicilio funcionando

**Depends on v0.3 (gateway) + v0.4 (Ethernet).**

Acceptance criteria (measurable):

- Client connects via the gateway with auth in <10 s from a cold start.
- A typical aider task (single-file edit, <500 LOC project) completes in <60 s, and the `bench-agentic.sh` task passes with the default OpenCode model.
- 7 consecutive days with zero gateway downtime.

When all three pass simultaneously over a representative session, this repository ships its v1.0.0.

## Out of scope (no plans)

- Multi-GPU inference.
- Training or fine-tuning models.
- Kubernetes or Docker Swarm orchestration.
- Production-grade SLA or multi-tenant access.

---

This roadmap is a living document. Versions are released when their acceptance criteria pass; no fixed dates.
