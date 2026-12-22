# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Compliance checklist: R9 (branch protection) and R10 (tags + releases) marked ✓ after the v0.2.0 release — protection is active on `main` and v0.1.0/v0.2.0 are published.

See [`docs/roadmap.md`](docs/roadmap.md) for planned work (v0.2.1 housekeeping, v0.3 RPi gateway, v0.4+ Ethernet / WoL / model optimization).

## [0.2.0] - 2026-12-22

### Added

- OpenCode as the agentic client ([ADR-0007](docs/decisions/0007-opencode-as-agentic-client.md)): `scripts/07-configure-opencode.sh` renders `~/.config/opencode/opencode.json` (OpenAI-compatible provider at `${OLLAMA_BASE_URL}/v1`), keeps a timestamped backup and checks the server lists the models.
- 32K-context model variants: `models/bolt-32k.Modelfile`, `models/q35-4b-32k.Modelfile` and `scripts/06-create-model-variants.sh` (OpenCode's prompt is ~23.6K tokens; the server default stays at 16K).
- New default models ([ADR-0008](docs/decisions/0008-nemotron-bolt-default-qwen35-fast.md)): NVIDIA Nemotron 3.5 Bolt E4B (`bolt-32k`, OpenCode default) and Qwen3.5 4B (`q35-4b-32k`, fast option). Qwen2.5-Coder 7B remains the aider model.
- Requirement `RQ008` (structured `tool_calls[]` + context ≥ 32768 for the OpenCode models) and `tests/test_RQ008_agentic_tool_calls.sh`.
- `scripts/bench/bench-agentic.sh`: two-phase coding task through OpenCode, graded by running the produced tests independently.
- `HOMELAB_ENV_FILE`: every script and test can read a per-host env file instead of `.env`.
- `scripts/ci/install-hook-binaries.sh` and `scripts/ci/validate-scripts.sh` (logic moved out of the workflow).
- ADRs [0006](docs/decisions/0006-pinned-ollama-040-from-release-tarball.md) (pinned Ollama 0.40), [0007](docs/decisions/0007-opencode-as-agentic-client.md), [0008](docs/decisions/0008-nemotron-bolt-default-qwen35-fast.md) and [0009](docs/decisions/0009-qwen4-35b-a3b-deferred.md) (Qwen4-35B-A3B deferred until an SSD or a 2-bit trial passes).
- December 2026 benchmark campaign in `docs/benchmarks.md` and an "OpenCode revisited" section in the hidra case study.

### Changed

- `scripts/02-install-ollama.sh` installs exactly `OLLAMA_VERSION` (default 0.40.25) from the GitHub release tarball, verified against `OLLAMA_TARBALL_SHA256`, instead of piping `install.sh` into `sh` ([ADR-0006](docs/decisions/0006-pinned-ollama-040-from-release-tarball.md)). It creates the `ollama` user and base unit itself, never touches the NVIDIA driver, backs up the manifests and keeps the previous binary for rollback on upgrade, and checks the served version.
- The systemd override adds `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0` (about 2× generation speed for Qwen3.5 4B on the GTX 970).
- `scripts/03-pull-models.sh` default model set: `qwen3.5:4b`, Nemotron 3.5 Bolt E4B, `qwen2.5-coder:7b`.
- `scripts/99-uninstall.sh` removes the tarball layout (`lib/ollama`, rollback copies `ollama-<version>`, override backups, the unit when managed by this repo).
- `RQ003` covers every numbered script (`0[0-9]-*.sh`), including the new `06` and `07`.
- ADR-0001, 0003 and 0004 marked as superseded (fully or in part); roadmap renumbered (gateway → v0.3, Ethernet → v0.4, WoL → v0.5) with a new v0.2.1 housekeeping milestone.
- `docs/compliance-checklist.md` fully re-audited (all 10 rules).

### Fixed

- `RQ003` failed on `main` since v0.1.0: `00-prerequisites.sh` did not accept `--dry-run`. It now accepts it as a documented no-op (the script is read-only).
- `00-prerequisites.sh` failed on an already-bootstrapped host because an unprivileged `ss` cannot see that port 11434 belongs to `ollama`; it now checks with `sudo -n ss -p` and the service state, so re-running is a no-op as `RQ003` requires.
- `--dry-run` output printed one word per line (`"$*"` joined with `IFS=$'\n\t'`); it now prints the command on one line.
- CI fetched the dotenv-linter installer from the `master` branch (rule R7 violation); it now downloads the v4.0.0 release asset and verifies its SHA256.
- Compliance checklist: R5 and R6 were marked ✓ in v0.1.0 although the workflow had inline logic and installs tools at job time. R5 is now fixed; R6 is documented as a deviation.
- Documentation listed a `lychee` link-check hook that was never configured; the claim is removed.
- v0.1.0 was never tagged nor published as a GitHub Release (rule R10), so the `[0.1.0]` link was broken. Tag `v0.1.0` and its release are created retroactively on `165aae9` together with v0.2.0.
- `docs/benchmarks.md` exposed the full WiFi interface name (derived from the adapter's MAC); now masked like the rest of the docs.

### Security

- No more `curl | sh` of a remote installer on the inference host; the Ollama binary is integrity-checked before installation.

## [0.1.0] - 2026-06-08

### Added

- Initial scaffolding for the project's engineering practices: mandatory files in the first commit (`README.md`, `CHANGELOG.md`, `CONTRIBUTING.md`, `CLAUDE.md`, `LICENSE`, `SECURITY.md`, `CODEOWNERS`, `.gitignore`, `.pre-commit-config.yaml`, `.markdownlint.yaml`, `.yamllint.yaml`, `.github/workflows/ci.yml`, `.github/dependabot.yml`).
- Reproducible Ollama installation scripts: `scripts/00-prerequisites.sh`, `scripts/01-create-lvm-volume.sh`, `scripts/02-install-ollama.sh`, `scripts/03-pull-models.sh`, `scripts/99-uninstall.sh`. All scripts use `set -euo pipefail`; destructive operations support `--dry-run` and require interactive confirmation or `--force`.
- LVM-backed model storage with configurable volume name and size via `.env` (`LV_NAME`, `LV_SIZE`, `LV_MOUNTPOINT`). Default: `vg0/lv-ollama`, 128 GB, mounted at `/var/lib/ollama`.
- aider client install scripts for macOS (`scripts/04-install-aider-mac.sh`, Homebrew) and Linux (`scripts/05-install-aider-linux.sh`, pipx). Pre-configured for the Ollama-OpenAI-compatible endpoint with `AIDER_EDIT_FORMAT=whole`.
- 7 functional requirements with 1:1 test traceability (filename embeds the requirement ID, 1:1 with `requirements/`):
  - `RQ001` self-hosted inference endpoint responds.
  - `RQ002` aider CLI agent edits files end-to-end and resulting code passes `pytest`.
  - `RQ003` reproducible setup from a clean host.
  - `RQ004` no secrets committed (gitleaks gate).
  - `RQ005` multi-model switchable via `MODEL_TAGS` / `AIDER_MODEL`.
  - `RQ006` LVM bootstrap is idempotent once the LV exists.
  - `RQ007` `99-uninstall.sh` leaves no service, mount, fstab entry, or model artifacts.
- 5 critical Architecture Decision Records under `docs/decisions/` covering: choice of Ollama as the inference engine, dedicated LVM volume for model storage, aider as the CLI client (and OpenCode rejection due to non-structured `tool_calls`), Qwen2.5-Coder 7B as the default model, and Wake-on-LAN deferred due to the WiFi-USB current networking constraint.
- Documentation under `docs/`: architecture overview with a Mermaid diagram, hidra case study (anonymized to RFC 5737 documentation IPs), benchmarks for the four candidate models with tokens/second and tool-call verdicts, shakedown narrative for the 5-task end-to-end validation, compliance checklist covering 10 engineering rules with verdicts and evidence, roadmap to v1.0.
- Continuous Integration via GitHub Actions (`.github/workflows/ci.yml`): three parallel jobs — `secret-scan` (gitleaks), `lint` (`pre-commit run --all-files` covering markdownlint, yamllint, actionlint, shellcheck, shfmt, lychee, dotenv-linter, gitleaks), and `scripts-validate` (shellcheck and `bash -n` syntax check on `scripts/**/*.sh` and `tests/*.sh`). All third-party Actions and pre-commit hooks pinned to commit SHA per rule R7.
- Dependabot configuration (`.github/dependabot.yml`) for weekly auto-update of GitHub Actions, satisfying the minimal-viable automation surface for v0.1.0 (rule R10).
- Conventional Commits enforced as the commit-message convention; `Co-Authored-By: Claude <noreply@anthropic.com>` mandatory on AI-assisted commits per rule R10 (AI attribution).

[Unreleased]: https://github.com/donJorgito/homelab-llm/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/donJorgito/homelab-llm/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/donJorgito/homelab-llm/releases/tag/v0.1.0
