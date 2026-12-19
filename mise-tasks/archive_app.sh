#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091,SC2154
#MISE description="Archives the app for one or every configured platform under the repo-local build directory."
#USAGE flag "--scheme <scheme>" {
#USAGE   help "Xcode scheme name. Defaults to XCODE_APP_SCHEME."
#USAGE }
#USAGE complete "scheme" run="mise run --output interleave --quiet list_build_schemes"
#USAGE flag "--platform <platform>" {
#USAGE   help "Platform. Defaults to every platform listed in XCODE_PLATFORMS."
#USAGE   choices "iOS" "macOS"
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
  run_task_for_each_platform archive_app "${platforms}" ${task_args[@]+"${task_args[@]}"}
  exit 0
fi

scheme="${usage_scheme:-$(get_app_scheme)}"
workspace_path="$(get_workspace_path)"
platform="${platforms}"
archive_path="$(get_archive_path "${platform}" "${scheme}")"
derived_data_path="$(get_derived_data_path archive "${platform}" "${scheme}")"
result_bundle_path="$(get_result_bundle_path archive "${platform}" "${scheme}")"
log_path="$(get_log_path archive "${platform}" "${scheme}")"

require_workspace
require_build_scheme "${scheme}"

destination="$(get_build_destination "${platform}")"

mkdir -p "$(dirname "${archive_path}")" "${derived_data_path}" "$(dirname "${result_bundle_path}")" "$(dirname "${log_path}")"
rm -rf "${archive_path}" "${result_bundle_path}" "${log_path}"
mkdir -p "$(dirname "${archive_path}")" "${derived_data_path}"

printf 'archive_path: %s\n' "${archive_path}"
printf 'derived_data_path: %s\n' "${derived_data_path}"
printf 'result_bundle_path: %s\n' "${result_bundle_path}"
printf 'log_path: %s\n' "${log_path}"

set +e

# The distribution export is cloud-signed with App Store Connect credentials.
# Keep the intermediate archive independent of local signing identities.
mise x -- tuist xcodebuild archive \
  -workspace "${workspace_path}" \
  -scheme "${scheme}" \
  -configuration "Release" \
  -destination "${destination}" \
  -archivePath "${archive_path}" \
  -derivedDataPath "${derived_data_path}" \
  -resultBundlePath "${result_bundle_path}" \
  CODE_SIGNING_ALLOWED=NO \
  >"${log_path}" \
  2>&1

xcodebuild_status="$?"
set -e
status=0
ad_hoc_sign_status=0

printf 'command_status:\n'
printf '  xcodebuild: %s\n' "${xcodebuild_status}"

if (( xcodebuild_status != 0 )); then
  status="${xcodebuild_status}"
elif xcresult_build_failed "${result_bundle_path}"; then
  status=65
else
  project_path="$(get_app_project_container_path "${scheme}" 2>> "${log_path}")"

  set +e
  ad_hoc_sign_archive \
    "${archive_path}" \
    "${platform}" \
    "Release" \
    "${project_path}" \
    >> "${log_path}" \
    2>&1
  ad_hoc_sign_status="$?"
  set -e

  printf '  ad_hoc_sign_archive: %s\n' "${ad_hoc_sign_status}"
  if (( ad_hoc_sign_status != 0 )); then
    status="${ad_hoc_sign_status}"
  fi
fi

print_xcodebuild_diagnostics \
  archive \
  "${result_bundle_path}" \
  "${log_path}"

exit "$status"
