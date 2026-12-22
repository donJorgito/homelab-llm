# homelab-llm

## Self-hosted LLM agentic stack — Ollama on a home GPU + OpenCode and aider as CLI clients (homelab automation, public personal repo)

![ci](https://github.com/donJorgito/homelab-llm/actions/workflows/ci.yml/badge.svg)

Quick links: [Architecture](docs/architecture.md) · [Compliance checklist](docs/compliance-checklist.md) · [Roadmap](docs/roadmap.md) · [Case study (hidra)](docs/case-study-hidra.md) · [Benchmarks](docs/benchmarks.md) · [Decisions](docs/decisions/)

## Quick start

```bash
git clone https://github.com/donJorgito/homelab-llm.git
cd homelab-llm
cp .env.example .env && $EDITOR .env       # adjust OLLAMA_HOST, LV_NAME, LV_SIZE, model tags
# Server side (run in order, on the inference host):
./scripts/00-prerequisites.sh
./scripts/01-create-lvm-volume.sh --dry-run     # review BEFORE without --dry-run
./scripts/02-install-ollama.sh
./scripts/03-pull-models.sh
./scripts/06-create-model-variants.sh           # 32K-context variants for OpenCode
# Client side (Mac or Linux workstation):
./scripts/07-configure-opencode.sh  # OpenCode (agentic, multi-step)
./scripts/04-install-aider-mac.sh   # or 05-install-aider-linux.sh (aider, single edits)
```

Several hosts? Point `HOMELAB_ENV_FILE` at a per-host env file instead of editing `.env`; every script and test honours it.

> **WARNING:** `scripts/01-create-lvm-volume.sh` creates LVM volumes and modifies `/etc/fstab`. Run with `--dry-run` first. NOT idempotent without the LV pre-existing — the bootstrap path assumes a clean target. See `tests/test_RQ006_lvm_bootstrap_idempotent.sh` for the idempotency contract once the LV exists.

## Introduction

`homelab-llm` provisions a personal, self-hosted LLM agentic stack: an Ollama inference server on commodity NVIDIA hardware, served on the LAN, plus CLI agents on the workstation that drive code edits against a real repository — OpenCode for multi-step work (edit, run tests, fix) and aider for single edits. The repo materializes the bootstrap, configuration, models pulled, validation tests, and architectural decisions into a reproducible scaffold so the setup can be rebuilt on another machine with any NVIDIA GPU of comparable VRAM.

The implementation orchestrates four operational tasks via shell scripts:

1. **Server bootstrap** (`scripts/00-03-*.sh`, `scripts/06-*.sh`) — verify prerequisites, carve a dedicated LVM volume for model storage, install a pinned Ollama release from its SHA256-verified tarball, render the systemd override (`OLLAMA_HOST`, `OLLAMA_MODELS`, `OLLAMA_CONTEXT_LENGTH`, `OLLAMA_KEEP_ALIVE`, `OLLAMA_FLASH_ATTENTION`, `OLLAMA_KV_CACHE_TYPE`), pull the configured model set and create the 32K-context variants.
2. **Client setup** (`scripts/04-05-*.sh`, `scripts/07-*.sh`) — configure OpenCode against the server, and install aider on macOS (Homebrew) or Linux (pipx).
3. **Uninstall** (`scripts/99-uninstall.sh`) — full rollback: stop the service, remove the binary and its rollback copies, unmount the LV, remove the fstab entry, purge `/var/lib/ollama`, with `--dry-run` and confirmation prompts.
4. **Benchmarks** (`scripts/bench/*.sh`) — tokens/second, tool-call behaviour and an end-to-end agentic task per model, for `docs/benchmarks.md`.

This repo follows the project's engineering practices: scripts are idempotent (where reasonable, see `RQ006`), versioned, and pass secret-scanning + linting gates on every push. It is a personal homelab project — no formal change-management workflow, no junit-format Test Reports — see [`docs/compliance-checklist.md`](docs/compliance-checklist.md) for the full set of engineering rules and where this repo applies them or deliberately scopes them down.

## Framework or Coding Technology

The implementation is shell-first: bash for orchestration scripts and tests, with Python as auxiliary tooling for benchmarks parsing. CI runs on GitHub Actions.

-----BEGIN TECH-----\
TECH-Main: bash\
TECH-Testing: bash\
TECH-Auxiliary: python\
TECH-CICD: github-actions\
-----END TECH-----

## Prerequisites

| **Prerequisite** | **Description** |
|:---:|:---:|
| NVIDIA GPU with ≥ 4 GB VRAM | Maxwell (cc 5.2) or newer. Verified on GTX 970; cc < 7.5 falls back to the legacy `cuda_v12` Ollama binary. |
| Ubuntu 24.04 LTS or newer | Kernel ≥ 6.8. Other distros likely work but are not validated by this repo. |
| NVIDIA proprietary driver ≥ 535 | `nvidia-smi` must report a healthy device before running `02-install-ollama.sh`. |
| `sudo` access on the inference host | Scripts use `sudo -n` where possible; document the sudoers timestamp policy in [`docs/case-study-hidra.md`](docs/case-study-hidra.md). |
| LVM volume group with ≥ 64 GB free | Models are stored on a dedicated LV (`vg0/lv-ollama` by default, size in `.env`). |
| LAN connectivity between server and clients | TCP/11434 reachable from the workstation. Adjust `OLLAMA_HOST` if exposing on different interfaces. |
| Workstation: macOS 13+ or Ubuntu 22.04+ | For the clients. aider via Homebrew (macOS) or pipx (Linux); OpenCode installed by the operator (verified 1.16.2). |
| `git`, `curl`, `jq` | Available on both server and workstation. |
| `zstd`, `sha256sum` | On the server, to verify and unpack the Ollama release tarball. |

## Execution methods

The repo is consumed as a set of ordered shell scripts, executed manually by the operator. There is no orchestration pipeline that targets the homelab — the inference host is not a CI-accessible runner. CI in this repo validates **the repo itself** (lint, secret-scan, scripts syntax), not the deployed infra.

| Method | Scripts | When |
|---|---|---|
| Server bootstrap | `scripts/00-prerequisites.sh` → `scripts/01-create-lvm-volume.sh` → `scripts/02-install-ollama.sh` → `scripts/03-pull-models.sh` | First-time install on a clean Ubuntu host. |
| Model variants | `scripts/06-create-model-variants.sh` | On the server, after `03-pull-models.sh`. |
| OpenCode client | `scripts/07-configure-opencode.sh` | On the workstation, after the server is reachable. |
| aider client (macOS) | `scripts/04-install-aider-mac.sh` | On the workstation, after the server is reachable. |
| aider client (Linux) | `scripts/05-install-aider-linux.sh` | On a Linux workstation. |
| Ollama upgrade | bump `OLLAMA_VERSION` + `OLLAMA_TARBALL_SHA256`, re-run `scripts/02-install-ollama.sh` | Keeps the previous binary as `ollama-<old>`; rollback steps in `--help`. |
| Uninstall / rollback | `scripts/99-uninstall.sh --dry-run` then `scripts/99-uninstall.sh --force` | When decommissioning the host or starting over. |
| Benchmarks | `scripts/bench/bench-perf.sh`, `scripts/bench/bench-toolcall.sh`, `scripts/bench/bench-agentic.sh` | After a model pull, to update [`docs/benchmarks.md`](docs/benchmarks.md). |
| Tests | `./tests/test_RQ00N_*.sh` (1:1 with `requirements/`) | Locally, against the inference host. CI runs only syntax + shellcheck. |

## Variables

All operator-tunable values live in `.env` (gitignored). The committed `.env.example` documents every variable with a sensible default. Key variables:

| Variable | Purpose | Example default |
|---|---|---|
| `OLLAMA_HOST` | Address Ollama listens on. `0.0.0.0:11434` to expose on the LAN. | `0.0.0.0:11434` |
| `OLLAMA_MODELS` | Filesystem path where Ollama stores models. Should point inside the dedicated LV mount. | `/var/lib/ollama/models` |
| `OLLAMA_CONTEXT_LENGTH` | Default context window in tokens. Tuned per VRAM budget. | `16384` |
| `OLLAMA_KEEP_ALIVE` | How long Ollama keeps a model resident in VRAM after last request. | `30m` |
| `OLLAMA_VERSION` / `OLLAMA_TARBALL_SHA256` | Pinned Ollama release and the digest of its tarball. | `0.40.25` / `48dae470…` |
| `OLLAMA_FLASH_ATTENTION` | Flash attention on/off. | `1` |
| `OLLAMA_KV_CACHE_TYPE` | KV cache quantization; `q8_0` lets a 32K context fit in 4 GB VRAM. | `q8_0` |
| `LV_NAME` | LVM logical volume name for model storage. | `vg0/lv-ollama` |
| `LV_SIZE` | Size of the LV created by `01-create-lvm-volume.sh`. | `128G` |
| `LV_MOUNTPOINT` | Where the LV is mounted; `OLLAMA_MODELS` should sit underneath. | `/var/lib/ollama` |
| `OLLAMA_MODELS` (in `.env`) | Comma-separated list of Ollama model tags to pull (the systemd path is `OLLAMA_MODELS_DIR`). | `qwen3.5:4b,hf.co/nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB:Q4_K_M,qwen2.5-coder:7b` |
| `OPENCODE_MODEL` / `OPENCODE_FAST_MODEL` | OpenCode default and fast models (32K variants). | `bolt-32k` / `q35-4b-32k` |
| `AIDER_MODEL` | Model the aider client uses by default. | `ollama_chat/qwen2.5-coder:7b` |
| `AIDER_EDIT_FORMAT` | Edit strategy. `whole` is validated end-to-end with Qwen2.5-Coder; `diff` works for some prompts. | `whole` |
| `OLLAMA_BASE_URL` | URL the clients and tests point at. | `http://192.0.2.143:11434` |

See [`.env.example`](.env.example) for the complete, commented set.

## External components

The "components" here are external software pulled at install time by the bootstrap scripts. **Ollama is pinned** by version and SHA256 (`.env`, [ADR-0006](docs/decisions/0006-pinned-ollama-040-from-release-tarball.md)). The two clients (aider, OpenCode) live on the operator's workstation and are tracked at upstream-stable; the repo records the versions verified end-to-end and bumps them via the changelog — a documented deviation, see [`docs/compliance-checklist.md`](docs/compliance-checklist.md). Models are referenced by concrete tags, never `:latest`.

| **Component** | **Version (verified)** | **Source** |
|:---:|:---:|:---:|
| Ollama | 0.40.25 (pinned, SHA256-verified) | GitHub release asset `ollama-linux-amd64.tar.zst` |
| OpenCode | 1.16.2 (verified, rolling) | Installed by the operator |
| aider | 0.86.2 (verified, rolling) | Homebrew (macOS) or pipx (Linux) |
| Nemotron 3.5 Bolt E4B Q4_K_M | `hf.co/nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB:Q4_K_M` → `bolt-32k` | `ollama pull` from Hugging Face |
| Qwen3.5 4B Q4_K_M | tag `qwen3.5:4b` → `q35-4b-32k` | `ollama pull` from registry |
| Qwen2.5-Coder 7B Q4_K_M | tag `qwen2.5-coder:7b` | `ollama pull` from registry |

GitHub Actions and pre-commit hooks **are** pinned to commit SHAs in `.github/workflows/ci.yml` and `.pre-commit-config.yaml` per the project's strict-pinning rule, since those affect repo correctness directly. Dependabot keeps the GitHub Actions SHAs current; Renovate for the pre-commit hook SHAs is on the roadmap (v0.2.1 in [`docs/roadmap.md`](docs/roadmap.md)).

## Environments

Personal homelab — a single inference server on a residential LAN, plus one or more workstations as clients. **Not a production environment.** No staging, no DR, no formal SLAs. See [ADR-0001](docs/decisions/0001-ollama-as-inference-engine.md) for the rationale and [`docs/compliance-checklist.md`](docs/compliance-checklist.md) for which engineering rules apply and which are scoped down.

## Tests

Tests live in [`/tests`](tests/) as POSIX shell scripts (`.sh`), with a strict 1:1 mapping to requirement files in [`/requirements`](requirements/) — the filename embeds the `RQ-ID`, so the traceability matrix is visible directly from the filesystem.

- Unit tests: small, focused checks — `set -euo pipefail`, exit 0 on pass, descriptive output on fail.
- Integration tests: cover the full server + client flow against the real inference host (e.g., `RQ002` runs aider end-to-end and asserts a generated file imports cleanly).
- **No junit reporter.** Tests are shell, run by the operator post-deploy, and produce human-readable output rather than a structured report. CI in this repo validates *script syntax and lint* only; functional tests run locally against the homelab because the inference host is not a CI-accessible runner. See [`docs/compliance-checklist.md`](docs/compliance-checklist.md) for the rationale.

## Deviations and Open Defects

The following deliberate exceptions to the project's engineering practices are tracked explicitly:

| Area | Deviation | Justification | Resolution |
|---|---|---|---|
| Test Report (junit + 80% coverage) | Tests are shell, no junit output, no coverage metric. | Personal homelab repo; coverage of shell scripts via shell tests is meaningful but not measurable in the canonical sense. | Documented in [`docs/compliance-checklist.md`](docs/compliance-checklist.md). |
| Automated dependency management + automated releases | `dependabot.yml` for GitHub Actions only; no Renovate, no release automation (tags and GitHub Releases are created by hand). | Single-maintainer repo; manual release takes minutes. | Scheduled for **v0.2.1** — see [`docs/roadmap.md`](docs/roadmap.md). |
| Strict pinning for client tools | aider and OpenCode are not pinned. | They run on the operator's workstation and update through its package managers; the repo records the verified versions. | Versions recorded in CHANGELOG per release. Ollama itself is pinned since v0.2.0 ([ADR-0006](docs/decisions/0006-pinned-ollama-040-from-release-tarball.md)). |
| Immutable CI environment (R6) | The `lint` job installs pre-commit, markdownlint-cli and dotenv-linter at job time on the stock `ubuntu-24.04` runner. | Building and maintaining a custom runner image is out of proportion for a personal repo. | Every tool is pinned (dotenv-linter by SHA256), and the install lives in `scripts/ci/install-hook-binaries.sh`. See [`docs/compliance-checklist.md`](docs/compliance-checklist.md). |
| RQ007 not run on the reference host | The clean-uninstall test deletes the model LV; it is guarded by `ALLOW_DESTRUCTIVE=yes` and only meant for a sandbox host. | Running it on hidra would destroy the working setup. | `99-uninstall.sh` plan output reviewed on hidra for v0.2.0. |

No open defects at v0.2.0.

## Author Information

Jorge Lazaro Molina (GitHub: `@donJorgito`). Personal project, not affiliated with any employer. Contact via GitHub issues; security reports per [`SECURITY.md`](SECURITY.md).
