#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091,SC2154
#MISE description="Uploads the archived app for one or every configured platform to App Store Connect from the repo-local build directory."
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
  run_task_for_each_platform upload_archive "${platforms}" ${task_args[@]+"${task_args[@]}"}
  exit 0
fi

app_store_connect_require_env

scheme="${usage_scheme:-$(get_app_scheme)}"
platform="${platforms}"
archive_path="$(get_archive_path "${platform}" "${scheme}")"
export_path="$(get_export_path "${platform}" "${scheme}")"
log_path="$(get_log_path upload_archive "${platform}" "${scheme}")"
build_temp_dir="$(get_build_temp_dir)"
mkdir -p "$(dirname "${export_path}")" "$(dirname "${log_path}")" "${build_temp_dir}"
rm -rf "${export_path}" "${log_path}"

printf 'archive_path: %s\n' "${archive_path}"
printf 'export_path: %s\n' "${export_path}"
printf 'log_path: %s\n' "${log_path}"

require_build_scheme "${scheme}"

app_build_settings_json="$(show_app_build_settings "${scheme}" 2>> "${log_path}")"
app_build_settings="$(
  printf '%s' "${app_build_settings_json}" \
    | mise x -- jq -c '.[0].buildSettings'
)"
bundle_id="$(printf '%s' "${app_build_settings}" | mise x -- jq -r '.PRODUCT_BUNDLE_IDENTIFIER // empty')"
marketing_version="$(printf '%s' "${app_build_settings}" | mise x -- jq -r '.MARKETING_VERSION // empty')"
build_number="$(printf '%s' "${app_build_settings}" | mise x -- jq -r '.CURRENT_PROJECT_VERSION // empty')"
team_id="$(printf '%s' "${app_build_settings}" | mise x -- jq -r '.DEVELOPMENT_TEAM // empty')"
app_id="$(app_store_connect_get_app_id "${bundle_id}" 2>> "${log_path}")"

if [[ ! -d "${archive_path}" ]]; then
  echo "Error: Archive not found: ${archive_path}. Run: mise run archive_app --scheme ${scheme} --platform ${platform}" >&2
  exit 1
fi

if [[ -z "${team_id}" ]]; then
  echo "Error: DEVELOPMENT_TEAM not found in generated Xcode project." >&2
  exit 1
fi

export_options_path="$(mktemp "${build_temp_dir}/upload_archive_export_options.XXXXXX.plist")"

cat > "${export_options_path}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>destination</key>
  <string>export</string>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
  <key>method</key>
  <string>app-store-connect</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>${team_id}</string>
  <key>uploadSymbols</key>
  <true/>
</dict>
</plist>
EOF

cleanup() {
  rm -f "${export_options_path}"
}

trap cleanup EXIT

system_tool_path="/usr/bin:/bin:/usr/sbin:/sbin"
retry_delay=30
exported_package_path=""

case "${platform}" in
  iOS)
    exported_package_pattern="*.ipa"
    altool_platform="ios"
    ;;
  macOS)
    exported_package_pattern="*.pkg"
    altool_platform="macos"
    ;;
esac

export_archive_once() {
  local log_start_line
  local status

  rm -rf "${export_path}"
  mkdir -p "${export_path}"
  printf '\n[xcodebuild -exportArchive]\n' >> "${log_path}"
  log_start_line="$(($(wc -l < "${log_path}") + 1))"

  PATH="${system_tool_path}" \
  xcodebuild \
    -exportArchive \
    -archivePath "${archive_path}" \
    -exportPath "${export_path}" \
    -exportOptionsPlist "${export_options_path}" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}" \
    -authenticationKeyID "${APP_STORE_CONNECT_API_KEY_ID}" \
    -authenticationKeyIssuerID "${APP_STORE_CONNECT_API_ISSUER_ID}" \
    >> "${log_path}" \
    2>&1
  status="$?"

  if (( status != 0 )); then
    if ! print_xcode_distribution_diagnostics "${log_path}" "${log_start_line}"; then
      print_log_excerpt "${log_path}" >&2
    fi
    return "${status}"
  fi

  exported_package_path="$(
    find "${export_path}" \
      -maxdepth 1 \
      -type f \
      -name "${exported_package_pattern}" \
      | head -n 1
  )"
  if [[ -z "${exported_package_path}" || ! -f "${exported_package_path}" ]]; then
    echo "Error: Exported package not found in ${export_path}" >&2
    find "${export_path}" -maxdepth 2 -print >&2
    return 1
  fi
}

upload_package_once() {
  xcrun altool \
    --upload-package "${exported_package_path}" \
    --platform "${altool_platform}" \
    --apple-id "${app_id}" \
    --bundle-id "${bundle_id}" \
    --bundle-version "${build_number}" \
    --bundle-short-version-string "${marketing_version}" \
    --p8-file-path "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}" \
    --api-key "${APP_STORE_CONNECT_API_KEY_ID}" \
    --api-issuer "${APP_STORE_CONNECT_API_ISSUER_ID}"
}

retry_with_delay \
  "${retry_delay}" \
  "Export archive" \
  export_archive_once

retry_with_delay \
  "${retry_delay}" \
  "Upload package" \
  upload_package_once
