#!/usr/bin/env -S usage bash
# shellcheck shell=bash disable=SC1091
#MISE description="Gets release metadata from the generated app build settings."
#USAGE

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./_shared.sh
source "${script_dir}/_shared.sh"

build_settings_json="$(show_app_build_settings)"

printf '%s\n' "${build_settings_json}" | mise x -- jq -ce '
  .[0].buildSettings
  | {
      marketing_version: (.MARKETING_VERSION // ""),
      build_number: (.CURRENT_PROJECT_VERSION // ""),
      bundle_id: (.PRODUCT_BUNDLE_IDENTIFIER // "")
    }
  | if any(.[]; . == "")
    then error("Required release metadata is missing from app build settings.")
    else .
    end
'
