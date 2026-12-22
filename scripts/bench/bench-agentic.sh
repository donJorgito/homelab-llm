#!/usr/bin/env bash
# bench-agentic.sh — multi-phase agentic coding benchmark through OpenCode.
#
# For each MODEL, run `opencode run` in a fresh scratch directory with a fixed
# two-phase task (calculator module + unittest, then extend with a new function
# and re-test), then grade the result *independently* by running the tests
# ourselves. Reported per model: wall time, number of tool calls, how many of
# them were shell runs (the model re-checking its own work), and the final
# unittest verdict.
#
# Each model is unloaded first (keep_alive=0) so every run starts cold and the
# comparison includes model load time on equal terms.
set -euo pipefail
IFS=$'\n\t'

# bench/* lives one level deeper than scripts/, so go up two levels.
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"

ENV_FILE="${HOMELAB_ENV_FILE:-${REPO_ROOT}/.env}"
if [[ -f "${ENV_FILE}" ]]; then
    # shellcheck disable=SC1090
    source "${ENV_FILE}"
fi

OLLAMA_PORT="${OLLAMA_PORT:-11434}"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://${OLLAMA_HOST:-127.0.0.1}:${OLLAMA_PORT}}"
OPENCODE_CONFIG_FILE="${OPENCODE_CONFIG_FILE:-${HOME}/.config/opencode/opencode.json}"
BENCH_TIMEOUT_S="${BENCH_TIMEOUT_S:-1800}"
BENCH_OUT_DIR="${BENCH_OUT_DIR:-$(mktemp -d -t bench-agentic.XXXXXX)}"

TASK="Create calc.py with functions add(a, b), sub(a, b) and div(a, b); div must raise ValueError when b is 0. \
Create test_calc.py with unittest covering the three functions and the division-by-zero case. \
Run python3 -m unittest -v and fix anything that fails. \
Then add to calc.py a function power(base, exp) that raises ValueError when exp is negative, \
add its tests to test_calc.py and run all the tests again until they pass."

usage() {
    cat <<EOF
Usage: $(basename "$0") MODEL [MODEL ...] [--help]

Run the two-phase agentic coding task through OpenCode once per MODEL (Ollama
model name, e.g. bolt-32k) and grade the result by running its tests.

Options:
  -h, --help  Show this help.

Env vars used:
  OLLAMA_BASE_URL       (default http://\${OLLAMA_HOST:-127.0.0.1}:\${OLLAMA_PORT})
  OPENCODE_CONFIG_FILE  (default ~/.config/opencode/opencode.json; needs an "ollama" provider,
                         see scripts/07-configure-opencode.sh)
  BENCH_TIMEOUT_S       (default 1800) — per-model time limit
  BENCH_OUT_DIR         (default: new temp dir) — scratch dirs and OpenCode event logs
EOF
}

MODELS=()
for arg in "$@"; do
    case "${arg}" in
        -h | --help)
            usage
            exit 0
            ;;
        --*)
            log_error "Unknown option: ${arg}"
            usage
            exit 2
            ;;
        *) MODELS+=("${arg}") ;;
    esac
done
if [[ ${#MODELS[@]} -eq 0 ]]; then
    log_error "No models provided."
    usage
    exit 2
fi

require_cmd opencode jq curl python3
# Array, not a string: IFS excludes spaces, so "timeout 1800" would not split.
TIMEOUT_ARGS=()
if command -v timeout >/dev/null 2>&1; then
    TIMEOUT_ARGS=(timeout "${BENCH_TIMEOUT_S}")
elif command -v gtimeout >/dev/null 2>&1; then
    TIMEOUT_ARGS=(gtimeout "${BENCH_TIMEOUT_S}")
else
    log_warn "No timeout/gtimeout found; runs are not time-limited."
fi

log_info "Output directory: ${BENCH_OUT_DIR}"
RESULTS=()
for model in "${MODELS[@]}"; do
    log_step "Model ${model}"
    work="${BENCH_OUT_DIR}/work-${model}"
    events="${BENCH_OUT_DIR}/events-${model}.jsonl"
    config="${BENCH_OUT_DIR}/opencode-${model}.json"
    mkdir -p "${work}"

    jq --arg m "ollama/${model}" '.model = $m' "${OPENCODE_CONFIG_FILE}" >"${config}"

    # Unload every resident model so each run starts cold.
    for resident in $(curl -fsS "${OLLAMA_BASE_URL}/api/ps" | jq -r '.models[].name'); do
        curl -fsS -o /dev/null "${OLLAMA_BASE_URL}/api/generate" \
            -d "$(jq -n --arg m "${resident}" '{model: $m, keep_alive: 0}')" || true
    done

    start="$(date +%s)"
    rc=0
    (cd "${work}" && OPENCODE_CONFIG="${config}" ${TIMEOUT_ARGS[@]+"${TIMEOUT_ARGS[@]}"} \
        opencode run --format json "${TASK}" >"${events}" 2>&1) || rc=$?
    secs=$(($(date +%s) - start))

    tools="$(grep -c '"type":"tool_use"' "${events}" || true)"
    shells="$(grep -c '"tool":"bash"' "${events}" || true)"
    tests_run="$(cd "${work}" && python3 -m unittest 2>&1 | grep -Eo '^Ran [0-9]+' | grep -Eo '[0-9]+' || echo 0)"
    if [[ "${tests_run}" -eq 0 ]]; then
        verdict="FAILED (no tests found)"
    else
        verdict="$(cd "${work}" && python3 -m unittest 2>&1 | tail -1 || true)"
    fi
    RESULTS+=("| \`${model}\` | ${secs} | ${tools} | ${shells} | ${tests_run} | ${verdict} | ${rc} |")
done

printf '\n| Model | Wall time (s) | Tool calls | Shell runs | Tests run | unittest verdict | opencode exit |\n'
printf '|---|---:|---:|---:|---:|---|---:|\n'
printf '%s\n' "${RESULTS[@]}"
