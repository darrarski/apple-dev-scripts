#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091,SC2154
#MISE description="Runs documentation and script checks, generates the workspace, and runs tests on one or every configured platform. Stops at the first failure."
#USAGE flag "--platform <platform>" {
#USAGE   help "Platform to test. Defaults to every platform listed in XCODE_PLATFORMS. The checks and the workspace generation run once for any platform."
#USAGE   choices "macOS" "iOS"
#USAGE }

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./_shared.sh
source "${script_dir}/_shared.sh"

# Check the platform before the first step, so a wrong value fails fast.
platforms="$(get_task_platforms "${usage_platform:-}")"
read -r -a platforms_to_test <<< "${platforms}"

run_step() {
  printf '\n==> mise run %s\n' "$*"
  mise run "$@"
}

run_step validate_docs
run_step lint_spelling
run_step lint_shell_scripts
run_step generate_workspace
for platform in "${platforms_to_test[@]}"; do
  run_step test --platform "${platform}"
done

printf '\nVerification passed.\n'
