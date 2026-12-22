#!/usr/bin/env bash
# validate-scripts.sh — repo-level checks for every shell script under scripts/ and tests/.
#
#   1. `bash -n` syntax check on every *.sh file.
#   2. Every executable script (not the sourced libraries under */lib/) starts
#      with the `set -euo pipefail` safety prelude. Libraries must NOT set it,
#      because that would override the caller's options.
#
# Runs identically on a workstation and in CI (rule R5: the workflow only
# calls this script). Emits GitHub Actions ::error annotations, which are
# plain text outside Actions.
set -euo pipefail
IFS=$'\n\t'

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "${REPO_ROOT}"

fail=0

while IFS= read -r -d '' file; do
    if ! bash -n "${file}"; then
        echo "::error file=${file}::bash syntax error"
        fail=1
    fi
done < <(find scripts tests -type f -name '*.sh' -print0)

while IFS= read -r -d '' file; do
    if ! grep -qE '^set -[a-zA-Z]*e[a-zA-Z]*u[a-zA-Z]*o pipefail|^set -euo pipefail' "${file}"; then
        echo "::error file=${file}::missing 'set -euo pipefail' safety prelude"
        fail=1
    fi
done < <(find scripts tests -type f -name '*.sh' -not -path '*/lib/*' -print0)

if [[ "${fail}" -eq 0 ]]; then
    echo "All shell scripts passed syntax and safety-prelude checks."
fi
exit "${fail}"
