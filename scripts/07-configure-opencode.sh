#!/usr/bin/env bash
# 07-configure-opencode.sh — point the OpenCode client at the homelab Ollama server.
#
# Renders OPENCODE_CONFIG_FILE (default ~/.config/opencode/opencode.json) with
# an OpenAI-compatible "ollama" provider at ${OLLAMA_BASE_URL}/v1 and the 32K
# model variants (ADR-0007, ADR-0008). Idempotent: the file is rewritten only
# when the rendered content differs, and a timestamped backup is kept.
#
# OpenCode itself is installed by the operator (see README "Prerequisites");
# this script only configures it, then checks that the server lists the models.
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

OLLAMA_PORT="${OLLAMA_PORT:-11434}"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://${OLLAMA_HOST:-127.0.0.1}:${OLLAMA_PORT}}"
OPENCODE_MODEL="${OPENCODE_MODEL:-bolt-32k}"
OPENCODE_FAST_MODEL="${OPENCODE_FAST_MODEL:-q35-4b-32k}"
OPENCODE_CONFIG_FILE="${OPENCODE_CONFIG_FILE:-${HOME}/.config/opencode/opencode.json}"
DRY_RUN="${DRY_RUN:-no}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [--dry-run] [--help]

Write the OpenCode config so it uses the homelab Ollama server. Run on the
workstation (macOS or Linux) where OpenCode is installed.

Options:
  --dry-run   Print the rendered config without writing it.
  -h, --help  Show this help.

Env vars used:
  OLLAMA_BASE_URL       (default http://\${OLLAMA_HOST:-127.0.0.1}:\${OLLAMA_PORT})
  OPENCODE_MODEL        (default bolt-32k)
  OPENCODE_FAST_MODEL   (default q35-4b-32k)
  OPENCODE_CONFIG_FILE  (default ~/.config/opencode/opencode.json)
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

require_cmd curl jq

log_step "Step 1: Render config"
DESIRED="$(jq -n \
    --arg url "${OLLAMA_BASE_URL}/v1" \
    --arg main "${OPENCODE_MODEL}" \
    --arg fast "${OPENCODE_FAST_MODEL}" \
    '{
      "$schema": "https://opencode.ai/config.json",
      model: ("ollama/" + $main),
      provider: {
        ollama: {
          npm: "@ai-sdk/openai-compatible",
          name: "Ollama @ homelab",
          options: {baseURL: $url},
          models: {
            ($main): {name: ($main + " (default, 32K ctx)"), tools: true},
            ($fast): {name: ($fast + " (fast, 32K ctx)"), tools: true}
          }
        }
      }
    }')"

log_step "Step 2: Write ${OPENCODE_CONFIG_FILE}"
if [[ -f "${OPENCODE_CONFIG_FILE}" ]] \
    && [[ "$(jq -S . "${OPENCODE_CONFIG_FILE}")" == "$(jq -S . <<<"${DESIRED}")" ]]; then
    log_info "Config already up to date; skipping."
elif is_dry_run; then
    printf '%s[DRY]%s would write %s with content:\n%s\n' \
        "${__C_YELLOW}" "${__C_RESET}" "${OPENCODE_CONFIG_FILE}" "${DESIRED}"
else
    mkdir -p "$(dirname "${OPENCODE_CONFIG_FILE}")"
    if [[ -f "${OPENCODE_CONFIG_FILE}" ]]; then
        BACKUP="${OPENCODE_CONFIG_FILE}.bak.$(date -u +%Y%m%dT%H%M%SZ)"
        cp -p "${OPENCODE_CONFIG_FILE}" "${BACKUP}"
        log_info "Backed up previous config to ${BACKUP}"
    fi
    printf '%s\n' "${DESIRED}" >"${OPENCODE_CONFIG_FILE}"
    log_info "Wrote ${OPENCODE_CONFIG_FILE}"
fi

log_step "Step 3: Verify the server lists both models"
TAGS="$(curl -fsS "${OLLAMA_BASE_URL}/api/tags")" || die "Ollama not reachable at ${OLLAMA_BASE_URL}."
for m in "${OPENCODE_MODEL}" "${OPENCODE_FAST_MODEL}"; do
    if jq -e --arg m "${m}" '.models[] | select(.name == $m or .name == ($m + ":latest"))' <<<"${TAGS}" >/dev/null; then
        log_info "Model ${m} available."
    else
        log_warn "Model ${m} not found on the server; run 06-create-model-variants.sh there."
    fi
done

log_info "07-configure-opencode.sh complete."
