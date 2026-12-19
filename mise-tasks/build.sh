#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091,SC2154
#MISE description="Build using provided scheme for one or every configured platform with derived data under the repo-local build directory."
#USAGE flag "--scheme <scheme>" {
#USAGE   help "Xcode scheme name. Defaults to \"{WorkspaceName}-Workspace\" derived from the workspace file name."
#USAGE }
#USAGE complete "scheme" run="mise run --output interleave --quiet list_build_schemes"
#USAGE flag "--platform <platform>" {
#USAGE   help "Platform. Defaults to every platform listed in XCODE_PLATFORMS."
#USAGE   choices "macOS" "iOS"
#USAGE }

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./_shared.sh
source "${script_dir}/_shared.sh"

platforms="$(get_task_platforms "${usage_platform:-}")"
if [[ "${platforms}" == *" "* ]]; then
  task_args=()
  if [[ -n "${usage_scheme:-}" ]]; then
    task_args+=(--scheme "${usage_scheme}")
  fi
  run_task_for_each_platform build "${platforms}" ${task_args[@]+"${task_args[@]}"}
  exit 0
fi

workspace_path="$(get_workspace_path)"
scheme="${usage_scheme:-$(get_workspace_scheme)}"
platform="${platforms}"
derived_data_path="$(get_derived_data_path build "${platform}" "${scheme}")"
result_bundle_path="$(get_result_bundle_path build "${platform}" "${scheme}")"
log_path="$(get_log_path build "${platform}" "${scheme}")"

require_workspace
require_build_scheme "${scheme}"
destination="$(get_build_destination "${platform}")"

mkdir -p "${derived_data_path}" "$(dirname "${result_bundle_path}")" "$(dirname "${log_path}")"
rm -rf "${result_bundle_path}"
rm -rf "${log_path}"

printf 'derived_data_path: "%s"\n' "${derived_data_path}"
printf 'result_bundle_path: "%s"\n' "${result_bundle_path}"
printf 'log_path: "%s"\n' "${log_path}"

set +e

mise x -- tuist xcodebuild build \
  -workspace "$workspace_path" \
  -scheme "$scheme" \
  -destination "$destination" \
  -derivedDataPath "$derived_data_path" \
  -resultBundlePath "$result_bundle_path" \
  CODE_SIGNING_ALLOWED=NO \
  >"$log_path" \
  2>&1

xcodebuild_status="$?"
set -e
status=0

printf 'command_status:\n'
printf '  xcodebuild: %s\n' "${xcodebuild_status}"

if (( xcodebuild_status != 0 )); then
  status="${xcodebuild_status}"
elif xcresult_build_failed "${result_bundle_path}"; then
  status=65
fi

print_xcodebuild_diagnostics \
  build \
  "${result_bundle_path}" \
  "${log_path}"

exit "$status"
