#!/usr/bin/env -S usage bash
# shellcheck shell=bash
#MISE description="Runs documentation and script checks, generates the workspace, and runs tests on every configured platform. Stops at the first failure."
#USAGE

set -euo pipefail

run_step() {
  printf '\n==> mise run %s\n' "$*"
  mise run "$@"
}

run_step validate_docs
run_step lint_spelling
run_step lint_shell_scripts
run_step generate_workspace
run_step test

printf '\nVerification passed.\n'
