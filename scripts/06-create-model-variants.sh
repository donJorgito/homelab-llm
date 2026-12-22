#!/usr/bin/env bash
# 06-create-model-variants.sh — create the 32K-context model variants from models/*.Modelfile.
#
# OpenCode's system prompt plus tool definitions is ~23.6K tokens, so its
# models need num_ctx >= 32768 (see ADR-0007). The server-wide default
# (OLLAMA_CONTEXT_LENGTH=16384) stays lower to save memory for other clients;
# these variants raise the window only where it is needed.
#
# Each models/<name>.Modelfile becomes Ollama model "<name>". Idempotent:
# `ollama create` with an unchanged Modelfile reuses the existing layers.
# Base models must already be pulled (03-pull-models.sh).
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

MODEL_VARIANTS_DIR="${MODEL_VARIANTS_DIR:-models}"
DRY_RUN="${DRY_RUN:-no}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [--dry-run] [--help]

Create one Ollama model per Modelfile in \${MODEL_VARIANTS_DIR} (default: models/),
named after the file without the .Modelfile suffix. Run on the inference host.

Options:
  --dry-run   Print every 'ollama create' command without executing it.
  -h, --help  Show this help.

Env vars used:
  MODEL_VARIANTS_DIR  (default models, relative to the repo root)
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

require_cmd ollama awk

cd "${REPO_ROOT}"
shopt -s nullglob
MODELFILES=("${MODEL_VARIANTS_DIR}"/*.Modelfile)
if [[ ${#MODELFILES[@]} -eq 0 ]]; then
    die "No *.Modelfile found in ${MODEL_VARIANTS_DIR}."
fi

EXISTING_MODELS="$(ollama list 2>/dev/null | awk 'NR>1 {print $1}')"

for modelfile in "${MODELFILES[@]}"; do
    name="$(basename "${modelfile}" .Modelfile)"
    base="$(awk 'toupper($1)=="FROM" {print $2; exit}' "${modelfile}")"
    log_step "Variant ${name} (FROM ${base})"
    if ! printf '%s\n' "${EXISTING_MODELS}" | grep -Fxq -e "${base}" -e "${base}:latest"; then
        die "Base model '${base}' not present. Run 03-pull-models.sh first."
    fi
    dry_run_exec ollama create "${name}" -f "${modelfile}"
done

if ! is_dry_run; then
    ollama list
fi
log_info "06-create-model-variants.sh complete."
