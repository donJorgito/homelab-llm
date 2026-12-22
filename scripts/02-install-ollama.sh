#!/usr/bin/env bash
# 02-install-ollama.sh — install a pinned Ollama release and apply the systemd override.
#
# Idempotent. Installs exactly OLLAMA_VERSION from the official GitHub release
# tarball, verified against OLLAMA_TARBALL_SHA256 (no `curl | sh`, no "latest";
# see ADR-0006). Re-running with the same version is a no-op apart from the
# override check.
#
# Steps:
#   1. Detect the installed Ollama version and service state.
#   2. If the version differs: download the tarball, verify SHA256, stop the
#      service, back up the model manifests and the current binary (rollback
#      path), extract to /usr/local.
#   3. Ensure the `ollama` system user and the base systemd unit exist.
#   4. Render override.conf from .env values; backup + replace if changed.
#   5. chown LV_MOUNT_POINT to ollama:ollama (mode 0750).
#   6. systemctl daemon-reload + restart ollama when something changed.
#   7. Verify /api/tags returns HTTP 200 and the reported version matches.
set -euo pipefail
IFS=$'\n\t'

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"

ENV_FILE="${HOMELAB_ENV_FILE:-${REPO_ROOT}/.env}"
if [[ -f "${ENV_FILE}" ]]; then
    # shellcheck disable=SC1090
    source "${ENV_FILE}"
fi

# Defaults.
OLLAMA_VERSION="${OLLAMA_VERSION:-0.40.25}"
OLLAMA_TARBALL_SHA256="${OLLAMA_TARBALL_SHA256:-48dae470e2cf4a5d42d36dcf8a9364facef4bd277bf2a7a5e7518a9991d4ef99}"
OLLAMA_TARBALL_URL="${OLLAMA_TARBALL_URL:-https://github.com/ollama/ollama/releases/download/v${OLLAMA_VERSION}/ollama-linux-amd64.tar.zst}"
OLLAMA_PREFIX="${OLLAMA_PREFIX:-/usr/local}"
OLLAMA_PORT="${OLLAMA_PORT:-11434}"
# OLLAMA_HOST in .env is the *server hostname*; the runtime listen var includes
# the bind address. Compose it explicitly so we never bake the host IP into a
# systemd unit.
OLLAMA_LISTEN="${OLLAMA_LISTEN:-0.0.0.0:${OLLAMA_PORT}}"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://${OLLAMA_HOST:-127.0.0.1}:${OLLAMA_PORT}}"
LV_MOUNT_POINT="${LV_MOUNT_POINT:-/var/lib/ollama}"
OLLAMA_MODELS_DIR="${OLLAMA_MODELS_DIR:-${LV_MOUNT_POINT}/models}"
OLLAMA_CONTEXT_LENGTH="${OLLAMA_CONTEXT_LENGTH:-16384}"
OLLAMA_KEEP_ALIVE="${OLLAMA_KEEP_ALIVE:-30m}"
OLLAMA_FLASH_ATTENTION="${OLLAMA_FLASH_ATTENTION:-1}"
OLLAMA_KV_CACHE_TYPE="${OLLAMA_KV_CACHE_TYPE:-q8_0}"
DRY_RUN="${DRY_RUN:-no}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [--dry-run] [--help]

Install Ollama ${OLLAMA_VERSION} from the official release tarball (SHA256
verified) and apply the systemd override that points OLLAMA_MODELS at the
dedicated LV plus runtime tuning. Idempotent; keeps the previous binary for
rollback when upgrading.

Options:
  --dry-run   Print every install/restart command without executing it.
  -h, --help  Show this help.

Env vars used:
  OLLAMA_VERSION          (default 0.40.25)
  OLLAMA_TARBALL_SHA256   (SHA256 of ollama-linux-amd64.tar.zst for that version)
  OLLAMA_TARBALL_URL      (default: GitHub release asset for OLLAMA_VERSION)
  OLLAMA_PREFIX           (default /usr/local)
  OLLAMA_PORT             (default 11434)
  OLLAMA_LISTEN           (default 0.0.0.0:\${OLLAMA_PORT})
  OLLAMA_BASE_URL         (default http://\${OLLAMA_HOST:-127.0.0.1}:\${OLLAMA_PORT})
  OLLAMA_MODELS_DIR       (default \${LV_MOUNT_POINT}/models)
  OLLAMA_CONTEXT_LENGTH   (default 16384)
  OLLAMA_KEEP_ALIVE       (default 30m)
  OLLAMA_FLASH_ATTENTION  (default 1)
  OLLAMA_KV_CACHE_TYPE    (default q8_0)
  LV_MOUNT_POINT          (default /var/lib/ollama)

Rollback after an upgrade:
  sudo systemctl stop ollama
  sudo mv \${OLLAMA_PREFIX}/bin/ollama-<old> \${OLLAMA_PREFIX}/bin/ollama
  sudo mv \${OLLAMA_PREFIX}/lib/ollama-<old> \${OLLAMA_PREFIX}/lib/ollama
  restore the manifests tarball from \${LV_MOUNT_POINT}/backup-<timestamp>/
  sudo systemctl start ollama
EOF
}

for arg in "$@"; do
    case "${arg}" in
        --dry-run) DRY_RUN="yes" ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown argument: ${arg}"
            usage
            exit 2
            ;;
    esac
done
export DRY_RUN

require_cmd sudo curl systemctl install mktemp sha256sum tar zstd
if is_dry_run; then
    log_warn "DRY_RUN=yes — no destructive command will execute."
fi

log_step "Step 1: Detect existing Ollama"
INSTALLED_VERSION="none"
ALREADY_ACTIVE="no"
SOMETHING_CHANGED="no"
if [[ -x "${OLLAMA_PREFIX}/bin/ollama" ]]; then
    # `ollama --version` prints "ollama version is X.Y.Z" (plus a client
    # warning when the server is down); keep only the semver.
    INSTALLED_VERSION="$("${OLLAMA_PREFIX}/bin/ollama" --version 2>/dev/null \
        | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | tail -1 || true)"
    INSTALLED_VERSION="${INSTALLED_VERSION:-unknown}"
    log_info "ollama ${INSTALLED_VERSION} present at ${OLLAMA_PREFIX}/bin/ollama"
fi
if systemctl is-active --quiet ollama 2>/dev/null; then
    ALREADY_ACTIVE="yes"
    log_info "ollama.service is active."
fi

log_step "Step 2: Install Ollama ${OLLAMA_VERSION} (if version differs)"
if [[ "${INSTALLED_VERSION}" == "${OLLAMA_VERSION}" ]]; then
    log_info "Ollama ${OLLAMA_VERSION} already installed; skipping download."
else
    SOMETHING_CHANGED="yes"
    WORKDIR="$(mktemp -d)"
    TARBALL="${WORKDIR}/ollama-linux-amd64.tar.zst"
    log_info "Downloading ${OLLAMA_TARBALL_URL}"
    dry_run_exec curl -fL --retry 3 -o "${TARBALL}" "${OLLAMA_TARBALL_URL}"
    if ! is_dry_run; then
        printf '%s  %s\n' "${OLLAMA_TARBALL_SHA256}" "${TARBALL}" | sha256sum -c - \
            || die "SHA256 mismatch for ${TARBALL}; refusing to install."
    fi

    if [[ "${ALREADY_ACTIVE}" == "yes" ]]; then
        dry_run_exec sudo systemctl stop ollama
    fi

    if [[ "${INSTALLED_VERSION}" != "none" ]]; then
        STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
        BACKUP_DIR="${LV_MOUNT_POINT}/backup-${STAMP}"
        log_info "Backing up manifests and current binary (rollback path) to ${BACKUP_DIR}"
        dry_run_exec sudo mkdir -p "${BACKUP_DIR}"
        # Ollama 0.40 migrates manifests to a new on-disk layout (one-way).
        # Keep a copy so an older binary can be restored.
        if sudo test -d "${OLLAMA_MODELS_DIR}/manifests"; then
            dry_run_exec sudo tar -czf "${BACKUP_DIR}/manifests.tar.gz" -C "${OLLAMA_MODELS_DIR}" manifests
        fi
        dry_run_exec sudo mv "${OLLAMA_PREFIX}/bin/ollama" "${OLLAMA_PREFIX}/bin/ollama-${INSTALLED_VERSION}"
        if sudo test -d "${OLLAMA_PREFIX}/lib/ollama"; then
            dry_run_exec sudo mv "${OLLAMA_PREFIX}/lib/ollama" "${OLLAMA_PREFIX}/lib/ollama-${INSTALLED_VERSION}"
        fi
    fi

    dry_run_exec sudo tar --zstd -xf "${TARBALL}" -C "${OLLAMA_PREFIX}"
    rm -rf -- "${WORKDIR}"
fi

log_step "Step 3: Ensure ollama user and base systemd unit"
if ! id ollama >/dev/null 2>&1; then
    SOMETHING_CHANGED="yes"
    dry_run_exec sudo useradd -r -s /bin/false -U -m -d /usr/share/ollama ollama
    for grp in render video; do
        if getent group "${grp}" >/dev/null; then
            dry_run_exec sudo usermod -a -G "${grp}" ollama
        fi
    done
else
    log_info "User 'ollama' exists."
fi

UNIT_FILE="/etc/systemd/system/ollama.service"
if sudo test -f "${UNIT_FILE}"; then
    log_info "${UNIT_FILE} exists."
else
    SOMETHING_CHANGED="yes"
    UNIT_CONTENT="$(
        cat <<EOF
# Managed by homelab-llm scripts/02-install-ollama.sh
[Unit]
Description=Ollama Service
After=network-online.target

[Service]
ExecStart=${OLLAMA_PREFIX}/bin/ollama serve
User=ollama
Group=ollama
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOF
    )"
    write_root_file "${UNIT_FILE}" "${UNIT_CONTENT}"
fi

log_step "Step 4: Render systemd override"
OVERRIDE_DIR="/etc/systemd/system/ollama.service.d"
OVERRIDE_FILE="${OVERRIDE_DIR}/override.conf"
dry_run_exec sudo mkdir -p "${OVERRIDE_DIR}"

DESIRED_OVERRIDE="$(
    cat <<EOF
# Managed by homelab-llm scripts/02-install-ollama.sh — do not edit by hand.
# Edits will be overwritten on next run; change the values via .env instead.
[Service]
Environment="OLLAMA_HOST=${OLLAMA_LISTEN}"
Environment="OLLAMA_MODELS=${OLLAMA_MODELS_DIR}"
Environment="OLLAMA_CONTEXT_LENGTH=${OLLAMA_CONTEXT_LENGTH}"
Environment="OLLAMA_KEEP_ALIVE=${OLLAMA_KEEP_ALIVE}"
Environment="OLLAMA_FLASH_ATTENTION=${OLLAMA_FLASH_ATTENTION}"
Environment="OLLAMA_KV_CACHE_TYPE=${OLLAMA_KV_CACHE_TYPE}"
EOF
)"

if sudo test -f "${OVERRIDE_FILE}" && [[ "$(sudo cat "${OVERRIDE_FILE}")" == "${DESIRED_OVERRIDE}" ]]; then
    log_info "${OVERRIDE_FILE} already up to date; skipping."
else
    SOMETHING_CHANGED="yes"
    write_root_file "${OVERRIDE_FILE}" "${DESIRED_OVERRIDE}"
fi

log_step "Step 5: chown mount point to ollama:ollama"
if id ollama >/dev/null 2>&1 || is_dry_run; then
    dry_run_exec sudo chown -R ollama:ollama "${LV_MOUNT_POINT}"
    dry_run_exec sudo chmod 0750 "${LV_MOUNT_POINT}"
else
    log_warn "User 'ollama' does not exist; skipping chown."
fi

log_step "Step 6: Reload systemd + restart ollama"
dry_run_exec sudo systemctl daemon-reload
if [[ "${SOMETHING_CHANGED}" == "yes" || "${ALREADY_ACTIVE}" != "yes" ]]; then
    dry_run_exec sudo systemctl restart ollama
else
    log_info "Nothing changed and service already active; skipping restart."
fi
dry_run_exec sudo systemctl enable ollama

log_step "Step 7: Verify Ollama API responds with the pinned version"
if is_dry_run; then
    log_info "[DRY] would curl ${OLLAMA_BASE_URL}/api/version"
else
    for _ in $(seq 1 30); do
        if curl -fsS -o /dev/null "${OLLAMA_BASE_URL}/api/tags"; then
            break
        fi
        sleep 1
    done
    SERVED_VERSION="$(curl -fsS "${OLLAMA_BASE_URL}/api/version" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' || echo "none")"
    if [[ "${SERVED_VERSION}" == "${OLLAMA_VERSION}" ]]; then
        log_info "Ollama ${SERVED_VERSION} serving at ${OLLAMA_BASE_URL} (HTTP 200)."
    else
        log_error "Expected Ollama ${OLLAMA_VERSION}, server reports '${SERVED_VERSION}'."
        log_error "Check 'sudo journalctl -u ollama -n 200' for details."
        exit 1
    fi
fi

log_info "02-install-ollama.sh complete."
