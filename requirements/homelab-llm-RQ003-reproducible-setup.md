### homelab-llm.RQ003 - Reproducible Setup Across Fresh Hosts

**Description:**

The setup scripts under `scripts/` MUST be reproducible across fresh Ubuntu 24.04 LTS installs equipped with an NVIDIA GPU and a working CUDA driver. Reproducibility means: an operator who clones the repository, copies `.env.example` to `.env`, and runs the numbered server scripts `00-` through `03-` and then `06-` in order obtains a working Ollama service serving the configured models (including the 32K-context variants) on the LAN, with no manual editing of scripts. Re-running any script on an already-bootstrapped machine MUST be a safe no-op.

**Parent Requirement:** N/A (personal homelab repository).

**Acceptance Criteria:**

- Each numbered setup script `scripts/0[0-9]-*.sh` (server: `00`–`03`, `06`; clients: `04`, `05`, `07`) is executable shell with `set -euo pipefail` at the top.
- Each of those scripts supports a `--dry-run` flag (string match) that prints intended actions without applying them.
- Each script passes `bash -n` (syntax check) without errors.
- Running the scripts a second time on an already-bootstrapped host completes with exit code `0` and does not duplicate state (no second LV with the same name, no duplicate `/etc/fstab` entry, no error from `ollama pull` of an already-present model).
- The list of scripts and their order is documented in `README.md`.
