#!/usr/bin/env bash
# install-hook-binaries.sh — install the two `language: system` pre-commit hook
# binaries on the CI runner (markdownlint-cli, dotenv-linter).
#
# Kept out of the workflow YAML so CI stays orchestration-only (rule R5).
# Both tools are pinned to exact versions; dotenv-linter is fetched as a
# release asset and verified against its SHA256 (rule R7). Installing them at
# job time is a documented deviation from rule R6 (immutable execution
# environment) — see docs/compliance-checklist.md.
set -euo pipefail
IFS=$'\n\t'

MARKDOWNLINT_CLI_VERSION="${MARKDOWNLINT_CLI_VERSION:-0.48.0}"
DOTENV_LINTER_VERSION="${DOTENV_LINTER_VERSION:-4.0.0}"
DOTENV_LINTER_SHA256="${DOTENV_LINTER_SHA256:-9e2f1f6eb88a71ac15ef209f78f5a68644db82f132d2677112b4f80ec2bd2127}"
DOTENV_LINTER_URL="https://github.com/dotenv-linter/dotenv-linter/releases/download/v${DOTENV_LINTER_VERSION}/dotenv-linter-linux-x86_64.tar.gz"
BIN_DIR="${BIN_DIR:-/usr/local/bin}"

sudo npm install -g "markdownlint-cli@${MARKDOWNLINT_CLI_VERSION}"

workdir="$(mktemp -d)"
trap 'rm -rf -- "${workdir}"' EXIT
curl -fsSL --retry 3 -o "${workdir}/dotenv-linter.tar.gz" "${DOTENV_LINTER_URL}"
printf '%s  %s\n' "${DOTENV_LINTER_SHA256}" "${workdir}/dotenv-linter.tar.gz" | sha256sum -c -
tar -xzf "${workdir}/dotenv-linter.tar.gz" -C "${workdir}" dotenv-linter
sudo install -m 0755 "${workdir}/dotenv-linter" "${BIN_DIR}/dotenv-linter"

markdownlint --version
dotenv-linter --version
