#!/usr/bin/env bash
# Test for homelab-llm.RQ008 - Structured Tool Calls and Context Budget for Agentic Clients.
#
# For each OpenCode model (${OPENCODE_MODEL}, ${OPENCODE_FAST_MODEL}):
#   1. /v1/chat/completions with one declared tool returns a structured,
#      non-empty choices[0].message.tool_calls[] naming that tool, with
#      arguments that parse as JSON.
#   2. /api/show reports num_ctx >= MIN_CTX (default 32768).
#
# Non-destructive: only chat and show requests. Idempotent.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/assert.sh
source "${SCRIPT_DIR}/lib/assert.sh"

load_env

OLLAMA_HOST="${OLLAMA_HOST:-192.0.2.143}"
OLLAMA_PORT="${OLLAMA_PORT:-11434}"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://${OLLAMA_HOST}:${OLLAMA_PORT}}"
OPENCODE_MODEL="${OPENCODE_MODEL:-bolt-32k}"
OPENCODE_FAST_MODEL="${OPENCODE_FAST_MODEL:-q35-4b-32k}"
MIN_CTX="${MIN_CTX:-32768}"
PER_REQUEST_TIMEOUT="${PER_REQUEST_TIMEOUT:-300}"

command -v curl >/dev/null 2>&1 || fail "curl is required but not installed"
command -v jq >/dev/null 2>&1 || fail "jq is required but not installed"

check_model() {
  local model="$1"
  local base="${OLLAMA_BASE_URL%/}"

  # --- Context budget -------------------------------------------------------
  local show ctx
  show="$(curl --silent --show-error --fail --max-time 30 \
    -d "$(jq -nc --arg m "${model}" '{model: $m}')" "${base}/api/show")" \
    || fail "POST ${base}/api/show failed for model '${model}'"
  ctx="$(echo "${show}" | jq -r '.parameters // ""' | awk '$1 == "num_ctx" {print $2}')"
  if [ -z "${ctx}" ] || [ "${ctx}" -lt "${MIN_CTX}" ]; then
    fail "Model '${model}' num_ctx='${ctx:-unset}' is below ${MIN_CTX}"
  fi
  pass "Model '${model}' num_ctx=${ctx} (>= ${MIN_CTX})"

  # --- Structured tool call -------------------------------------------------
  local payload body
  payload="$(jq -nc --arg m "${model}" '{
    model: $m,
    stream: false,
    temperature: 0,
    messages: [{role: "user", content: "Use the get_weather tool to get the weather in Madrid."}],
    tools: [{
      type: "function",
      function: {
        name: "get_weather",
        description: "Get the current weather for a city",
        parameters: {
          type: "object",
          properties: {city: {type: "string", description: "City name"}},
          required: ["city"]
        }
      }
    }]
  }')"

  info "POST ${base}/v1/chat/completions (model=${model})"
  body="$(curl --silent --show-error --fail --max-time "${PER_REQUEST_TIMEOUT}" \
    -H 'Content-Type: application/json' -d "${payload}" \
    "${base}/v1/chat/completions")" \
    || fail "Chat completion request failed for model '${model}'"

  local n name args
  n="$(echo "${body}" | jq -r '.choices[0].message.tool_calls // [] | length')"
  if [ "${n}" -lt 1 ]; then
    fail "Model '${model}' returned no structured tool_calls[] (content: $(echo "${body}" | jq -r '.choices[0].message.content' | head -c 200))"
  fi
  name="$(echo "${body}" | jq -r '.choices[0].message.tool_calls[0].function.name')"
  args="$(echo "${body}" | jq -r '.choices[0].message.tool_calls[0].function.arguments')"
  [ "${name}" = "get_weather" ] || fail "Model '${model}' called '${name}', expected 'get_weather'"
  echo "${args}" | jq -e . >/dev/null 2>&1 || fail "Model '${model}' tool arguments are not valid JSON: ${args}"
  pass "Model '${model}' returned structured tool_calls[] -> ${name}(${args})"
}

check_model "${OPENCODE_MODEL}"
check_model "${OPENCODE_FAST_MODEL}"

info "RQ008 OK"
exit 0
