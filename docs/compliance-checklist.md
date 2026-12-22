# Compliance checklist

10 engineering rules this repository holds itself to. Rules are evaluated against the current tree on every minor release. The rules themselves are house standards informed by widely-adopted industry practices (Conventional Commits, Keep a Changelog, MADR, SemVer, OWASP secret-scanning); the audit *protocol* — every rule, every release — is a habit borrowed from regulated-software work and adapted for personal scope.

## Repo classification

This repository is a **homelab automation collection**: idempotent bootstrap scripts for personal infrastructure. It is not a reusable library, and it is not a regulated production system. The rules below are scaled to that scope: they apply where they make sense and are explicitly waived where they don't.

## The 10 rules

Re-audited for v0.2.0 on 2026-12-22, every rule checked against the tree (not carried over from v0.1.0). Two v0.1.0 verdicts were wrong and are corrected below: R5 and R6 were marked ✓ although the workflow carried inline logic and installed tools at job time.

| Rule | Verdict | Evidence | Action if ✗ or ⚠ |
|---|---|---|---|
| **R1: No external code committed** | ✓ | `git ls-files` contains only first-party scripts, docs, Modelfiles and config. Ollama, models and clients are downloaded on the target machine at install time. | — |
| **R2: No plaintext secrets** | ✓ | `gitleaks` runs as a pre-commit hook (pinned by SHA) and as the `secret-scan` CI job over the full history. `RQ004` asserts `.env` is gitignored and absent from history. | — |
| **R3: Separate credentials per environment** | N/A | Personal repo with a single homelab environment and no credentials (Ollama on the LAN has no auth yet; the gateway on the roadmap will introduce API keys). | Revisit with the v0.3 gateway. |
| **R4: No hardcoded values** | ✓ | Hosts, ports, paths, sizes, versions, digests and model names live in `.env.example` and are consumed as `${VAR:-default}`. `HOMELAB_ENV_FILE` selects a per-host file. Documentation uses RFC 5737 addresses (`192.0.2.0/24`). | — |
| **R5: No business logic in CI** | ✓ (fixed in v0.2.0) | Every workflow step is a single command: `pre-commit run`, `gitleaks-action`, `scripts/ci/install-hook-binaries.sh`, `scripts/ci/validate-scripts.sh`. The checks moved out of the YAML run identically on a workstation. | — |
| **R6: Immutable execution environment** | ⚠ deviation | The `lint` job installs `pre-commit==4.0.1`, `markdownlint-cli@0.48.0` and `dotenv-linter` 4.0.0 at job time on the stock `ubuntu-24.04` runner. All three are pinned (dotenv-linter by SHA256 since v0.2.0), so builds are reproducible but not image-immutable. | Accepted for personal scope (see "Justified exceptions"). |
| **R7: Deterministic versioning (SHA pinning)** | ✓ | GitHub Actions and pre-commit hooks pinned by SHA. Ollama pinned by version + SHA256 of the release tarball (ADR-0006). dotenv-linter in CI fetched as a release asset and SHA256-checked (v0.1.0 piped an installer from the `master` branch — fixed). Models referenced by concrete tags, never `:latest`. Client tools (aider, OpenCode) recorded, not pinned — see README "Deviations". | — |
| **R8: Documentation + linting** | ✓ | Mandatory files present (table below). `.pre-commit-config.yaml` runs `markdownlint`, `yamllint`, `actionlint`, `shellcheck`, `shfmt`, `dotenv-linter`, `gitleaks`, base hygiene hooks and Conventional Commits. (v0.1.0 docs also listed `lychee`, which was never configured — claim removed.) | — |
| **R9: Branch protection** | ⚠ pending | `main` is still unprotected (`gh api repos/donJorgito/homelab-llm/branches/main/protection` → 404). The target configuration is ready: required PR (0 approvals, single maintainer), the three CI checks required and up to date, enforced for admins, linear history, no force-push or deletion. | Apply it as part of the v0.2.0 release. |
| **R10: Automation + AI attribution** | ⚠ until the release is published | Conventional Commits enforced by a commit-msg hook. `Co-Authored-By` trailer on AI-assisted commits (`CONTRIBUTING.md`, `CLAUDE.md`). Dependabot updates GitHub Actions weekly. Each version gets a tag **and** a published GitHub Release — v0.1.0 missed both (no tags existed until v0.2.0); `v0.1.0` is tagged and released retroactively with v0.2.0. Release automation and Renovate scheduled for v0.2.1. | Verify `gh release list` shows v0.1.0 and v0.2.0 after the release. |

## Mandatory files

These files are present in the repository root because every reasonably-rigorous project I've worked with had them; the list is informed by `keepachangelog.com`, GitHub's recommended community standards, and personal habit.

| File | Present | Path |
|---|---|---|
| `README.md` | ✓ | `README.md` |
| `CHANGELOG.md` | ✓ | `CHANGELOG.md` |
| `CONTRIBUTING.md` | ✓ | `CONTRIBUTING.md` |
| `.gitignore` | ✓ | `.gitignore` |
| `CODEOWNERS` | ✓ | `.github/CODEOWNERS` |
| Pipeline config | ✓ | `.github/workflows/ci.yml` |
| `/requirements` folder | ✓ | `requirements/` (RQ001-RQ008) |
| `/tests` folder | ✓ | `tests/` (1:1 with requirements, RQ001-RQ008) |
| `.pre-commit-config.yaml` | ✓ | `.pre-commit-config.yaml` |
| `LICENSE` | ✓ | `LICENSE` (MIT) |
| `SECURITY.md` | ✓ | `SECURITY.md` |
| `CLAUDE.md` | ✓ | `CLAUDE.md` |

## Justified exceptions

- **No JUnit reporter** — Tests are shell, not Python; the operator runs them post-deploy. The repo is small enough that human-readable shell output is preferable to structured XML for diagnosis.
- **No 80% coverage metric** — Coverage tooling for shell is awkward (`kcov` / `bashcov` are fragile). The 8 RQ tests provide functional traceability (100% of requirements have a test), which is the actual goal. v0.2.0 run on the reference host: RQ001–RQ006 and RQ008 pass; RQ007 (destructive) is sandbox-only.
- **No ticketing / change-record automation** — This is a personal homelab. There is no ticketing system to integrate with.
- **No regulatory risk-assessment artifacts (threat models / formal review docs)** — Not applicable to personal scope. OWASP secret-scanning + the 10 rules cover what's reasonable for the threat surface.
- **No Renovate / release automation** — `dependabot.yml` covers GitHub Actions weekly; releases are cut by hand. Both scheduled for v0.2.1.
- **R6: tools installed at CI job time** — A custom, versioned runner image would satisfy R6 strictly, but maintaining one is out of proportion for a single-maintainer homelab repo. Mitigation: exact versions everywhere, SHA256 verification for the one binary download, and the install isolated in `scripts/ci/install-hook-binaries.sh`.

## Re-audit policy

This checklist MUST be re-evaluated before every minor release (`v0.X.0`). Patch releases (`v0.X.Y`) inherit the prior result unless they touch CI, secrets handling, or rules R1–R10 directly.

---

Last evaluated: 2026-12-22. Tree: v0.2.0 (branch `donJorgito-v0.2.0-ollama-040-opencode`).
