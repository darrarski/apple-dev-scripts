#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091,SC2154
#MISE description="Gets the latest App Store Connect build or build upload number for one or every configured platform."
#USAGE flag "--platform <platform>" {
#USAGE   help "Platform. Defaults to every platform listed in XCODE_PLATFORMS; the task then prints the greatest build number across them."
#USAGE   choices "iOS" "macOS"
#USAGE }

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./_shared.sh
source "${script_dir}/_shared.sh"

platforms_list="$(get_task_platforms "${usage_platform:-}")"
read -r -a platforms <<< "${platforms_list}"
bundle_id="$(get_app_bundle_id)"
app_id="$(app_store_connect_get_app_id "${bundle_id}")"
latest_build_number=0

for platform in "${platforms[@]}"; do
  app_store_platform="$(app_store_connect_platform_name "${platform}")"

  latest_uploaded_build_number="$(
    app_store_connect_api GET "builds" \
      -G \
      --data-urlencode "filter[app]=${app_id}" \
      --data-urlencode "filter[preReleaseVersion.platform]=${app_store_platform}" \
      --data-urlencode "limit=1" \
      --data-urlencode "sort=-uploadedDate" \
      --data-urlencode "fields[builds]=uploadedDate,version" \
      | mise x -- jq -r '(.data[0].attributes.version // "0") | tonumber? // 0'
  )"

  latest_build_upload_number="$(
    app_store_connect_api GET "apps/${app_id}/buildUploads" \
      -G \
      --data-urlencode "filter[platform]=${app_store_platform}" \
      --data-urlencode "limit=1" \
      --data-urlencode "sort=-uploadedDate" \
      --data-urlencode "fields[buildUploads]=cfBundleVersion,uploadedDate" \
      | mise x -- jq -r '(.data[0].attributes.cfBundleVersion // "0") | tonumber? // 0'
  )"

  if (( latest_uploaded_build_number > latest_build_number )); then
    latest_build_number="${latest_uploaded_build_number}"
  fi
  if (( latest_build_upload_number > latest_build_number )); then
    latest_build_number="${latest_build_upload_number}"
  fi
done

printf '%s\n' "${latest_build_number}"
