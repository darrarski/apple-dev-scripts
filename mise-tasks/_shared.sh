#!/usr/bin/env bash

get_root_dir() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

sanitize_path_component() {
  printf '%s' "$1" | tr -cs '[:alnum:]._-' '-'
}

sanitize_variable_name_component() {
  printf '%s' "$1" | od -An -tx1 -v | tr -d '[:space:]'
}

require_env_var() {
  local variable_name="$1"
  local variable_value="${!variable_name:-}"

  if [[ -z "${variable_value}" ]]; then
    echo "Error: ${variable_name} is not set." >&2
    exit 1
  fi

  printf '%s\n' "${variable_value}"
}

get_build_root_dir() {
  printf '%s/build\n' "$(get_root_dir)"
}

get_derived_data_path() {
  local derived_data_dir
  local dirname=""
  local component
  local sanitized

  derived_data_dir="$(get_build_root_dir)/DerivedData"

  for component in "$@"; do
    [[ -n "${component}" ]] || continue

    sanitized="$(sanitize_path_component "${component}")"
    [[ -n "${sanitized}" ]] || continue

    if [[ -z "${dirname}" ]]; then
      dirname="${sanitized}"
    else
      dirname+="-${sanitized}"
    fi
  done

  if [[ -z "${dirname}" ]]; then
    dirname="default"
  fi

  printf '%s/%s\n' "${derived_data_dir}" "${dirname}"
}

get_result_bundle_path() {
  local results_dir
  local filename=""
  local component
  local sanitized

  results_dir="$(get_build_root_dir)/Results"
  mkdir -p "${results_dir}"

  for component in "$@"; do
    [[ -n "${component}" ]] || continue

    sanitized="$(sanitize_path_component "${component}")"
    [[ -n "${sanitized}" ]] || continue

    if [[ -z "${filename}" ]]; then
      filename="${sanitized}"
    else
      filename+="-${sanitized}"
    fi
  done

  printf '%s/%s.xcresult\n' "${results_dir}" "${filename}"
}

get_log_path() {
  local logs_dir
  local filename=""
  local component
  local sanitized

  logs_dir="$(get_build_root_dir)/Logs"
  mkdir -p "${logs_dir}"

  for component in "$@"; do
    [[ -n "${component}" ]] || continue

    sanitized="$(sanitize_path_component "${component}")"
    [[ -n "${sanitized}" ]] || continue

    if [[ -z "${filename}" ]]; then
      filename="${sanitized}"
    else
      filename+="-${sanitized}"
    fi
  done

  printf '%s/%s.log\n' "${logs_dir}" "${filename}"
}

retry_with_delay() {
  local retry_delay="$1"
  local description="$2"
  shift 2

  local attempt=1
  local status

  while true; do
    printf '%s (attempt %s)...\n' "${description}" "${attempt}"

    if "$@"; then
      printf '%s succeeded.\n' "${description}"
      return 0
    else
      status="$?"
    fi

    if (( status > 128 )); then
      return "${status}"
    fi

    printf '%s failed with status %s. Retrying in %s seconds...\n' \
      "${description}" \
      "${status}" \
      "${retry_delay}"
    sleep "${retry_delay}"
    attempt=$((attempt + 1))
  done
}

print_xcode_distribution_diagnostics() {
  local xcodebuild_log_path="$1"
  local xcodebuild_log_start_line="$2"
  local distribution_logs_path
  local distribution_diagnostic_log=""
  local candidate

  distribution_logs_path="$(
    sed -n "${xcodebuild_log_start_line},\$p" "${xcodebuild_log_path}" \
      | sed -n 's|.*Created bundle at path "\(.*\.xcdistributionlogs\)".*|\1|p' \
      | tail -n 1
  )"
  [[ -n "${distribution_logs_path}" && -d "${distribution_logs_path}" ]] || return 1

  printf 'distribution_diagnostics:\n' >&2
  printf '  distribution_logs_path: %s\n' "${distribution_logs_path}" >&2

  for candidate in \
    "${distribution_logs_path}/IDEDistributionPipeline.log" \
    "${distribution_logs_path}/IDEDistribution.standard.log" \
    "${distribution_logs_path}/ContentDelivery.log"
  do
    if [[ -f "${candidate}" ]]; then
      distribution_diagnostic_log="${candidate}"
      break
    fi
  done

  if [[ -z "${distribution_diagnostic_log}" ]]; then
    distribution_diagnostic_log="$(
      find "${distribution_logs_path}" -type f -name "*.log" \
        | sort \
        | head -n 1
    )"
  fi
  [[ -n "${distribution_diagnostic_log}" && -f "${distribution_diagnostic_log}" ]] || return 1

  printf '  diagnostic_log_path: %s\n' "${distribution_diagnostic_log}" >&2
  printf '  diagnostic_log_excerpt: |\n' >&2
  tail -n 80 "${distribution_diagnostic_log}" | sed 's/^/    /' >&2
}

tuist_install() {
  local root_dir
  local log_path
  local tuist_status

  root_dir="$(get_root_dir)"
  log_path="$(get_log_path tuist-install)"
  mkdir -p "$(dirname "${log_path}")"
  rm -f "${log_path}"

  printf 'Installing dependencies...\n'
  printf 'log_path: "%s"\n' "${log_path}"

  set +e

  mise x -- tuist install \
    --path "$root_dir" \
    --no-update \
    >"${log_path}" \
    2>&1

  tuist_status="$?"
  set -e

  if (( tuist_status == 0 )); then
    printf 'Done.\n'
    return 0
  fi

  printf 'Could not install dependencies.\n'
  print_log_excerpt "${log_path}" | sed 's/^/    /'

  return "${tuist_status}"
}

tuist_cache_warm() {
  local configuration="$1"
  local cache_profile="$2"
  local root_dir
  local log_path
  local tuist_status

  root_dir="$(get_root_dir)"
  log_path="$(get_log_path tuist-cache-warm "$configuration" "$cache_profile")"
  mkdir -p "$(dirname "${log_path}")"
  rm -f "${log_path}"

  printf 'Warming cache...\n'
  printf 'configuration: "%s"\n' "$configuration"
  printf 'cache_profile: "%s"\n' "$cache_profile"
  printf 'log_path: "%s"\n' "${log_path}"

  set +e

  mise x -- tuist cache warm \
    --path "${root_dir}" \
    --configuration "${configuration}" \
    --cache-profile "${cache_profile}" \
    >"${log_path}" \
    2>&1

  tuist_status="$?"
  set -e

  if (( tuist_status == 0 )); then
    printf 'Done.\n'
    return 0
  fi

  printf 'Cache warming failed.\n'
  print_log_excerpt "${log_path}" | sed 's/^/    /'

  return "${tuist_status}"
}

xcresult_build_failed() {
  local result_bundle_path="$1"
  local build_results_json

  [[ -d "${result_bundle_path}" ]] || return 1

  if ! build_results_json="$(
    xcrun xcresulttool get build-results \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 1
  fi

  if printf '%s\n' "${build_results_json}" \
    | mise x -- jq -e '((.status // "") != "succeeded") or ((.errorCount // 0) > 0)' \
    >/dev/null
  then
    return 0
  fi

  return 1
}

xcresult_tests_failed() {
  local result_bundle_path="$1"
  local test_results_json

  [[ -d "${result_bundle_path}" ]] || return 1

  if ! test_results_json="$(
    xcrun xcresulttool get test-results summary \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 1
  fi

  if printf '%s\n' "${test_results_json}" \
    | mise x -- jq -e '((.result // "") != "Passed") or ((.failedTests // 0) > 0)' \
    >/dev/null
  then
    return 0
  fi

  return 1
}

print_xcresult_test_diagnostics() {
  local result_bundle_path="$1"
  local test_results_json

  [[ -d "${result_bundle_path}" ]] || return 0

  if ! test_results_json="$(
    xcrun xcresulttool get test-results summary \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 0
  fi

  printf '%s\n' "${test_results_json}" | mise x -- jq -r '
    def test_failures:
      if .testFailures == null then
        []
      elif (.testFailures | type) == "array" then
        .testFailures
      elif (.testFailures | type) == "object" then
        [.testFailures]
      else
        []
      end;

    "  test_results:",
    "    result: \(.result // "unknown")",
    "    total_tests: \(.totalTestCount // 0)",
    "    passed_tests: \(.passedTests // 0)",
    "    failed_tests: \(.failedTests // 0)",
    "    skipped_tests: \(.skippedTests // 0)",
    (
      if (test_failures | length) > 0 then
        "    failures[\(test_failures | length)]:",
        (
          test_failures[] |
          "      - target: \(.targetName // "unknown")",
          "        test: \(.testIdentifierString // .testName // "unknown")",
          (
            if ((.failureText // "") | length) > 0 then
              "        message: |",
              (.failureText | tostring | split("\n")[] | "          \(.)")
            else
              empty
            end
          )
        )
      else
        empty
      end
    )
  '
}

print_xcresult_build_diagnostics() {
  local result_bundle_path="$1"
  local build_results_json

  [[ -d "${result_bundle_path}" ]] || return 0

  if ! build_results_json="$(
    xcrun xcresulttool get build-results \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 0
  fi

  printf '%s\n' "${build_results_json}" | mise x -- jq -r '
    def issue_details:
      "      - message: \(.message // "unknown")",
      (
        if ((.issueType // "") | length) > 0 then
          "        type: \(.issueType)"
        else
          empty
        end
      ),
      (
        if ((.sourceURL // "") | length) > 0 then
          "        source: \(.sourceURL)"
        else
          empty
        end
      );

    "  build_results:",
    "    status: \(.status // "unknown")",
    "    errors: \(.errorCount // ((.errors // []) | length))",
    "    warnings: \(.warningCount // ((.warnings // []) | length))",
    (
      if ((.errors // []) | length) > 0 then
        "    error_details[\((.errors // []) | length)]:",
        ((.errors // [])[] | issue_details)
      else
        empty
      end
    ),
    (
      if ((.warnings // []) | length) > 0 then
        "    warning_details[\((.warnings // []) | length)]:",
        ((.warnings // [])[] | issue_details)
      else
        empty
      end
    )
  '
}

print_xcresult_github_actions_build_issues() {
  local action="$1"
  local result_bundle_path="$2"
  local build_results_json

  [[ "${GITHUB_ACTIONS:-}" == "true" ]] || return 0
  [[ -d "${result_bundle_path}" ]] || return 0

  if ! build_results_json="$(
    xcrun xcresulttool get build-results \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 0
  fi

  # shellcheck disable=SC2016
  printf '%s\n' "${build_results_json}" \
    | mise x -- jq -r --arg action "${action}" '
      def command_data:
        gsub("%"; "%25")
        | gsub("\\r"; "%0D")
        | gsub("\\n"; "%0A");

      [
        (.errors // [])[] | {
          level: "error",
          message: ((.message // "") | tostring)
        }
      ] + [
        (.warnings // [])[] | {
          level: "warning",
          message: ((.message // "") | tostring)
        }
      ]
      | map(select(.message | length > 0))
      | unique_by([.level, .message])[]
      | "::\(.level) title=Xcode \($action) \(.level)::\(.message | command_data)"
    '
}

print_xcresult_github_actions_test_failures() {
  local result_bundle_path="$1"
  local test_results_json

  [[ "${GITHUB_ACTIONS:-}" == "true" ]] || return 0
  [[ -d "${result_bundle_path}" ]] || return 0

  if ! test_results_json="$(
    xcrun xcresulttool get test-results summary \
      --path "${result_bundle_path}" \
      --compact \
      2>/dev/null
  )"; then
    return 0
  fi

  printf '%s\n' "${test_results_json}" \
    | mise x -- jq -r '
      def command_data:
        gsub("%"; "%25")
        | gsub("\\r"; "%0D")
        | gsub("\\n"; "%0A");

      def test_failures:
        if .testFailures == null then
          []
        elif (.testFailures | type) == "array" then
          .testFailures
        elif (.testFailures | type) == "object" then
          [.testFailures]
        else
          []
        end;

      [
        test_failures[] | {
          target: (.targetName // "unknown"),
          test: (.testIdentifierString // .testName // "unknown"),
          message: ((.failureText // "") | tostring)
        }
      ]
      | unique_by([.target, .test, .message])[]
      | "\(.target) — \(.test)" +
        (if (.message | length) > 0 then ": \(.message)" else "" end)
      | "::error title=Failed test::\(. | command_data)"
    '
}

print_log_excerpt() {
  local log_path="$1"

  [[ -f "${log_path}" ]] || return 0

  printf 'log_excerpt:\n'
  tail -n 40 "${log_path}" | sed 's/^/  /'
}

print_xcodebuild_diagnostics() {
  local action="$1"
  local result_bundle_path="$2"
  local log_path="$3"

  if [[ -d "${result_bundle_path}" ]]; then
    printf 'xcresult_diagnostics:\n'
    if [[ "${action}" == "test" ]]; then
      print_xcresult_test_diagnostics "${result_bundle_path}"
    fi
    print_xcresult_build_diagnostics "${result_bundle_path}"
    if [[ "${action}" == "test" ]]; then
      print_xcresult_github_actions_test_failures "${result_bundle_path}"
    fi
    print_xcresult_github_actions_build_issues "${action}" "${result_bundle_path}"
  else
    print_log_excerpt "${log_path}"
  fi
}

get_build_temp_dir() {
  printf '%s/tmp\n' "$(get_build_root_dir)"
}

get_workspace_path() {
  if [[ -n "${WORKSPACE_PATH_CACHE:-}" ]]; then
    printf '%s\n' "${WORKSPACE_PATH_CACHE}"
    return
  fi

  local root_dir
  local workspaces=()
  local workspace_path

  root_dir="$(get_root_dir)"

  while IFS= read -r workspace_path; do
    [[ -n "${workspace_path}" ]] && workspaces+=("${workspace_path}")
  done < <(find "${root_dir}" -maxdepth 1 -type d -name '*.xcworkspace' | sort)

  if (( ${#workspaces[@]} == 0 )); then
    echo "Error: Xcode workspace not found. Generate the workspace by running: mise run generate_workspace" >&2
    exit 1
  fi

  if (( ${#workspaces[@]} > 1 )); then
    echo "Error: Multiple Xcode workspaces found under repository root:" >&2
    printf '%s\n' "${workspaces[@]}" >&2
    exit 1
  fi

  WORKSPACE_PATH_CACHE="${workspaces[0]}"
  printf '%s\n' "${WORKSPACE_PATH_CACHE}"
}

get_workspace_name() {
  local workspace_path

  workspace_path="$(get_workspace_path)"
  printf '%s\n' "${workspace_path##*/}" | sed 's/\.xcworkspace$//'
}

get_workspace_scheme() {
  printf '%s-Workspace\n' "$(get_workspace_name)"
}

get_app_scheme() {
  local app_scheme="${1:-${XCODE_APP_SCHEME:-}}"

  if [[ -z "${app_scheme}" ]]; then
    echo "Error: XCODE_APP_SCHEME is not set." >&2
    exit 1
  fi

  printf '%s\n' "${app_scheme}"
}

require_workspace() {
  get_workspace_path >/dev/null
}

show_app_build_settings() {
  local app_scheme="${1:-$(get_app_scheme)}"
  local cache_variable_name
  local derived_data_path
  local platforms
  local destination
  local app_build_settings_json

  cache_variable_name="APP_BUILD_SETTINGS_JSON_$(sanitize_variable_name_component "${app_scheme}")"
  if [[ -n "${!cache_variable_name:-}" ]]; then
    printf '%s\n' "${!cache_variable_name}"
    return
  fi

  require_workspace
  require_build_scheme "${app_scheme}"

  derived_data_path="$(get_derived_data_path build "${app_scheme}")"
  mkdir -p "${derived_data_path}"

  # NB: Without a destination, `xcodebuild` warns about multiple matching destinations.
  platforms="$(get_configured_platforms)" || exit 1
  destination="$(get_build_destination "${platforms%% *}")"

  app_build_settings_json="$(
    xcodebuild \
      -workspace "$(get_workspace_path)" \
      -scheme "${app_scheme}" \
      -configuration "Release" \
      -destination "${destination}" \
      -derivedDataPath "${derived_data_path}" \
      -showBuildSettings \
      -json
  )"

  printf -v "${cache_variable_name}" '%s' "${app_build_settings_json}"
  printf '%s\n' "${app_build_settings_json}"
}

get_app_build_setting() {
  local setting_name="$1"
  local app_scheme="${2:-$(get_app_scheme)}"

  # shellcheck disable=SC2016
  show_app_build_settings "${app_scheme}" | mise x -- jq -r --arg setting_name "${setting_name}" '.[0].buildSettings[$setting_name] // empty'
}

get_app_project_container_path() {
  local app_scheme="${1:-$(get_app_scheme)}"
  local project_container_path

  project_container_path="$(get_app_build_setting "PROJECT_FILE_PATH" "${app_scheme}")"
  if [[ -z "${project_container_path}" ]]; then
    echo "Error: PROJECT_FILE_PATH not found in app build settings." >&2
    exit 1
  fi

  if [[ "${project_container_path}" != /* ]]; then
    project_container_path="$(get_root_dir)/${project_container_path}"
  fi

  printf '%s\n' "${project_container_path}"
}

get_project_path() {
  local app_scheme="${1:-$(get_app_scheme)}"

  printf '%s/project.pbxproj\n' "$(get_app_project_container_path "${app_scheme}")"
}

require_project() {
  local project_path

  project_path="$(get_project_path)"
  if [[ ! -f "${project_path}" ]]; then
    echo "Error: Xcode project not found at ${project_path}." >&2
    exit 1
  fi
}

get_app_bundle_id() {
  local app_scheme="${1:-$(get_app_scheme)}"

  get_app_build_setting "PRODUCT_BUNDLE_IDENTIFIER" "${app_scheme}"
}

get_marketing_version() {
  local app_scheme="${1:-$(get_app_scheme)}"

  get_app_build_setting "MARKETING_VERSION" "${app_scheme}"
}

get_build_number() {
  local app_scheme="${1:-$(get_app_scheme)}"

  get_app_build_setting "CURRENT_PROJECT_VERSION" "${app_scheme}"
}

get_build_tag() {
  printf 'v%s-%s' "$(get_marketing_version)" "$(get_build_number)"
}

get_development_team() {
  local app_scheme="${1:-$(get_app_scheme)}"

  get_app_build_setting "DEVELOPMENT_TEAM" "${app_scheme}"
}

get_product_build_settings_matches() {
  local target_build_settings="$1"
  local product_bundle_id="$2"
  local product_name="$3"

  # shellcheck disable=SC2016
  printf '%s' "${target_build_settings}" \
    | mise x -- jq -c \
      --arg product_bundle_id "${product_bundle_id}" \
      --arg product_name "${product_name}" \
      '[.[] | select(
        .buildSettings.PRODUCT_BUNDLE_IDENTIFIER == $product_bundle_id
        and .buildSettings.FULL_PRODUCT_NAME == $product_name
      ) | .buildSettings] | unique'
}

ad_hoc_sign_archive() {
  local archive_path="$1"
  local platform="$2"
  local configuration="$3"
  shift 3

  local -a project_paths=("$@")
  local sdk
  local target_build_settings="[]"
  local project_path
  local project_build_settings
  local -a app_paths=()
  local app_path
  local -a embedded_dylib_paths=()
  local -a embedded_framework_paths=()
  local -a embedded_product_paths=()
  local product_path
  local product_name
  local product_info_plist_path
  local product_bundle_id
  local product_build_settings_matches
  local product_build_settings_count
  local product_build_settings
  local project_dir
  local entitlements_path
  local -a codesign_arguments

  case "${platform}" in
    macOS)
      sdk="macosx"
      ;;
    iOS)
      sdk="iphoneos"
      ;;
    *)
      echo "Error: Unsupported archive platform: ${platform}" >&2
      return 1
      ;;
  esac

  if (( ${#project_paths[@]} == 0 )); then
    echo "Error: At least one Xcode project is required to resolve archived product entitlements." >&2
    return 1
  fi

  for project_path in "${project_paths[@]}"; do
    if [[ ! -d "${project_path}" ]]; then
      echo "Error: Xcode project not found: ${project_path}" >&2
      return 1
    fi

    if ! project_build_settings="$(
        xcodebuild \
          -project "${project_path}" \
          -alltargets \
          -configuration "${configuration}" \
          -sdk "${sdk}" \
          -showBuildSettings \
          -json \
          CODE_SIGNING_ALLOWED=NO
      )"
    then
      echo "Error: Failed to read target build settings from ${project_path}." >&2
      return 1
    fi

    target_build_settings="$(
      printf '%s\n%s\n' "${target_build_settings}" "${project_build_settings}" \
        | mise x -- jq -sc 'add'
    )"
  done

  while IFS= read -r -d '' app_path; do
    app_paths+=("${app_path}")
  done < <(find "${archive_path}/Products/Applications" -mindepth 1 -maxdepth 1 -type d -name "*.app" -print0)

  if (( ${#app_paths[@]} != 1 )); then
    echo "Error: Expected one archived app, found ${#app_paths[@]}." >&2
    return 1
  fi
  app_path="${app_paths[0]}"

  while IFS= read -r -d '' product_path; do
    embedded_dylib_paths+=("${product_path}")
  done < <(find "${app_path}" -type f -name "*.dylib" -print0)

  if (( ${#embedded_dylib_paths[@]} > 0 )); then
    for product_path in "${embedded_dylib_paths[@]}"; do
      if ! /usr/bin/codesign --force --sign - "${product_path}"; then
        echo "Error: Failed to ad-hoc-sign embedded library: ${product_path}" >&2
        return 1
      fi
    done
  fi

  while IFS= read -r -d '' product_path; do
    embedded_framework_paths+=("${product_path}")
  done < <(find "${app_path}" -depth -type d -name "*.framework" -print0)

  if (( ${#embedded_framework_paths[@]} > 0 )); then
    for product_path in "${embedded_framework_paths[@]}"; do
      if ! /usr/bin/codesign --force --sign - "${product_path}"; then
        echo "Error: Failed to ad-hoc-sign embedded framework: ${product_path}" >&2
        return 1
      fi
    done
  fi

  while IFS= read -r -d '' product_path; do
    embedded_product_paths+=("${product_path}")
  done < <(
    find "${app_path}" \
      -depth \
      -type d \
      \( -name "*.appex" -o -name "*.xpc" -o -name "*.app" \) \
      ! -path "${app_path}" \
      -print0
  )

  embedded_product_paths+=("${app_path}")

  for product_path in "${embedded_product_paths[@]}"; do
    product_name="${product_path##*/}"
    if [[ -f "${product_path}/Info.plist" ]]; then
      product_info_plist_path="${product_path}/Info.plist"
    elif [[ -f "${product_path}/Contents/Info.plist" ]]; then
      product_info_plist_path="${product_path}/Contents/Info.plist"
    else
      product_info_plist_path=""
    fi
    if [[ -z "${product_info_plist_path}" ]]; then
      echo "Error: Info.plist not found for archived product: ${product_path}" >&2
      return 1
    fi
    product_bundle_id="$(
      plutil -extract CFBundleIdentifier raw "${product_info_plist_path}" 2>/dev/null \
        || true
    )"
    if [[ -z "${product_bundle_id}" ]]; then
      echo "Error: Bundle identifier not found for archived product: ${product_path}" >&2
      return 1
    fi

    product_build_settings_matches="$(
      get_product_build_settings_matches \
        "${target_build_settings}" \
        "${product_bundle_id}" \
        "${product_name}"
    )"
    product_build_settings_count="$(
      printf '%s' "${product_build_settings_matches}" \
        | mise x -- jq -r 'length'
    )"

    if (( product_build_settings_count != 1 )); then
      echo "Error: Expected one build-settings match for ${product_name} (${product_bundle_id}), found ${product_build_settings_count}." >&2
      return 1
    fi
    product_build_settings="$(
      printf '%s' "${product_build_settings_matches}" \
        | mise x -- jq -c '.[0]'
    )"

    project_dir="$(printf '%s' "${product_build_settings}" | mise x -- jq -r '.PROJECT_DIR // empty')"
    entitlements_path="$(printf '%s' "${product_build_settings}" | mise x -- jq -r '.CODE_SIGN_ENTITLEMENTS // empty')"
    codesign_arguments=(--force --sign - --generate-entitlement-der)

    if [[ -n "${entitlements_path}" ]]; then
      if [[ "${entitlements_path}" != /* ]]; then
        entitlements_path="${project_dir}/${entitlements_path}"
      fi
      if [[ ! -f "${entitlements_path}" ]]; then
        echo "Error: Entitlements file not found for ${product_name}: ${entitlements_path}" >&2
        return 1
      fi
      codesign_arguments+=(--entitlements "${entitlements_path}")
    fi

    if ! /usr/bin/codesign "${codesign_arguments[@]}" "${product_path}"; then
      echo "Error: Failed to ad-hoc-sign archived product: ${product_path}" >&2
      return 1
    fi
  done

  /usr/bin/codesign --verify --deep --strict --verbose=2 "${app_path}"
}

get_archive_path() {
  local platform="$1"
  local app_scheme="${2:-$(get_app_scheme)}"

  printf '%s/archives/%s/%s.xcarchive\n' \
    "$(get_build_root_dir)" \
    "$(sanitize_path_component "${platform}")" \
    "$(sanitize_path_component "${app_scheme}")"
}

get_export_path() {
  local platform="$1"
  local app_scheme="${2:-$(get_app_scheme)}"

  printf '%s/exports/%s/%s\n' \
    "$(get_build_root_dir)" \
    "$(sanitize_path_component "${platform}")" \
    "$(sanitize_path_component "${app_scheme}")"
}

require_archive() {
  local platform="$1"
  local archive_path

  archive_path="$(get_archive_path "${platform}")"
  if [[ ! -d "${archive_path}" ]]; then
    echo "Error: Archive not found: ${archive_path}. Run: mise run archive_app --platform ${platform}" >&2
    exit 1
  fi
}

list_available_build_schemes() {
  mise run --output interleave --quiet list_build_schemes
}

require_build_scheme() {
  local expected_scheme="$1"
  local available_schemes=()
  local scheme

  while IFS= read -r scheme; do
    [[ -n "${scheme}" ]] && available_schemes+=("${scheme}")
  done < <(list_available_build_schemes)

  # NB: Bash 3.2 treats "${array[@]}" of an empty array as unbound under `set -u`.
  if (( ${#available_schemes[@]} > 0 )); then
    for scheme in "${available_schemes[@]}"; do
      if [[ "${scheme}" == "${expected_scheme}" ]]; then
        return
      fi
    done
  fi

  echo "Error: Scheme \"${expected_scheme}\" not found." >&2
  if (( ${#available_schemes[@]} > 0 )); then
    echo "Available schemes:" >&2
    printf '%s\n' "${available_schemes[@]}" >&2
  else
    echo "No build schemes found. Generate the workspace by running: mise run generate_workspace" >&2
  fi
  exit 1
}

# Prints the platforms listed in XCODE_PLATFORMS on one line, separated by spaces, in the configured order.
# Fails when the variable is empty or lists a platform other than iOS or macOS.
get_configured_platforms() {
  local configured_platforms
  local entries=()
  local entry
  local platforms=()
  local platform

  configured_platforms="$(require_env_var "XCODE_PLATFORMS")" || exit 1
  IFS=',' read -r -a entries <<< "${configured_platforms}"

  for entry in ${entries[@]+"${entries[@]}"}; do
    entry="${entry#"${entry%%[![:space:]]*}"}"
    entry="${entry%"${entry##*[![:space:]]}"}"
    [[ -n "${entry}" ]] || continue

    case "${entry}" in
      iOS | macOS)
        ;;
      *)
        echo "Error: Unsupported platform in XCODE_PLATFORMS: \"${entry}\". Use iOS, macOS, or both." >&2
        exit 1
        ;;
    esac

    for platform in ${platforms[@]+"${platforms[@]}"}; do
      if [[ "${platform}" == "${entry}" ]]; then
        continue 2
      fi
    done
    platforms+=("${entry}")
  done

  if (( ${#platforms[@]} == 0 )); then
    echo "Error: XCODE_PLATFORMS lists no platform. Use iOS, macOS, or both." >&2
    exit 1
  fi

  printf '%s\n' "${platforms[*]}"
}

# Prints the platforms a task runs for on one line, separated by spaces.
# With an argument, prints that platform. It must be listed in XCODE_PLATFORMS.
# Without an argument, prints every platform listed in XCODE_PLATFORMS.
get_task_platforms() {
  local requested_platform="${1:-}"
  local configured_platforms
  local platforms=()
  local platform

  configured_platforms="$(get_configured_platforms)" || exit 1

  if [[ -z "${requested_platform}" ]]; then
    printf '%s\n' "${configured_platforms}"
    return
  fi

  read -r -a platforms <<< "${configured_platforms}"
  for platform in "${platforms[@]}"; do
    if [[ "${platform}" == "${requested_platform}" ]]; then
      printf '%s\n' "${requested_platform}"
      return
    fi
  done

  echo "Error: Platform \"${requested_platform}\" is not listed in XCODE_PLATFORMS (${configured_platforms})." >&2
  exit 1
}

# Runs `mise run <task> --platform <platform> [<argument>...]` once for each platform, in order.
# Arguments: the task name, the platforms separated by spaces, then the task arguments.
# Stops at the first failure.
run_task_for_each_platform() {
  local task="$1"
  local platforms_list="$2"
  shift 2
  local platforms=()
  local platform

  read -r -a platforms <<< "${platforms_list}"
  for platform in "${platforms[@]}"; do
    mise run "${task}" --platform "${platform}" "$@"
  done
}

get_build_destination() {
  case "$1" in
    macOS)
      printf 'generic/platform=macOS'
      ;;
    iOS)
      printf 'generic/platform=iOS'
      ;;
    *)
      echo "Error: Unsupported platform: $1" >&2
      exit 1
      ;;
  esac
}

# Selects one iPhone simulator. Reads `xcrun simctl list devices available --json` from stdin.
# Arguments: an optional simulator name (empty for any name) and `xcrun simctl list devicetypes --json`.
# Prints `<udid>\t<name>\t<iOS version>`, or nothing if no simulator matches.
# Prefers the newest iOS runtime, then a booted simulator, then the newest device type.
# Skips device-specific runtimes, for example `SimRuntime.iOS-27-2-iPhone19-4`.
select_ios_simulator() {
  local name="$1"
  local device_types_json="$2"
  # shellcheck disable=SC2016 # `$name`, `$device_types`, and others are jq variables.
  mise x -- jq -r --arg name "${name}" --argjson device_types "${device_types_json}" '
    # `simctl` lists device types from the newest to the oldest.
    (
      $device_types.devicetypes
      | map(select(.productFamily == "iPhone"))
      | to_entries
      | map({key: .value.identifier, value: .key})
      | from_entries
    ) as $iphone_type_age
    | [
      .devices
      | to_entries[]
      | (.key | capture("\\.SimRuntime\\.iOS-(?<version>[0-9]+(-[0-9]+)*)$").version) as $version
      | .value[]
      | select($iphone_type_age[.deviceTypeIdentifier] != null)
      | select($name == "" or .name == $name)
      | {
        udid,
        name,
        version: ($version | gsub("-"; ".")),
        runtime: ($version | split("-") | map(tonumber)),
        booted: (if .state == "Booted" then 1 else 0 end),
        type_age: $iphone_type_age[.deviceTypeIdentifier]
      }
    ]
    | sort_by([.runtime, .booted, -.type_age, .udid])
    | last
    | if . == null then empty else "\(.udid)\t\(.name)\t\(.version)" end
  '
}

# Prints `<udid>\t<name>\t<iOS version>` of one available iPhone simulator.
# The optional argument limits the choice to simulators with that name.
get_ios_simulator() {
  local name="${1:-}"
  local devices_json
  local device_types_json
  local simulator

  # NB: Callers run this in a command substitution, where `set -e` may not apply, so check each step explicitly.
  if ! devices_json="$(xcrun simctl list devices available --json)"; then
    echo "Error: Could not list iOS simulators." >&2
    exit 1
  fi
  if ! device_types_json="$(xcrun simctl list devicetypes --json)"; then
    echo "Error: Could not list iOS simulator device types." >&2
    exit 1
  fi
  if ! simulator="$(printf '%s' "${devices_json}" | select_ios_simulator "${name}" "${device_types_json}")"; then
    echo "Error: Could not select an iOS simulator." >&2
    exit 1
  fi

  if [[ -z "${simulator}" ]]; then
    if [[ -n "${name}" ]]; then
      echo "Error: No available iPhone simulator named \"${name}\". Change or unset IOS_SIMULATOR_NAME, or create the simulator in Xcode." >&2
    else
      echo "Error: No available iPhone simulator. Install an iOS simulator runtime in Xcode." >&2
    fi
    exit 1
  fi

  printf '%s\n' "${simulator}"
}

get_test_destination() {
  case "$1" in
    macOS)
      printf 'platform=macOS'
      ;;
    iOS)
      local udid="${2:-}"
      if [[ -z "${udid}" ]]; then
        echo "Error: iOS test destination needs a simulator UDID." >&2
        exit 1
      fi
      printf 'platform=iOS Simulator,id=%s' "${udid}"
      ;;
    *)
      echo "Error: Unsupported platform: $1" >&2
      exit 1
      ;;
  esac
}

get_testflight_groups() {
  local env_value
  local groups

  if [[ -n "${1:-}" ]]; then
    env_value="$1"
  else
    env_value="$(require_env_var "TESTFLIGHT_GROUPS")"
  fi
  groups="$(printf '%s' "${env_value}" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | sed '/^$/d')"

  if [[ -z "${groups}" ]]; then
    echo "Error: TESTFLIGHT_GROUPS does not define any TestFlight groups." >&2
    exit 1
  fi

  printf '%s\n' "${groups}"
}

app_store_connect_require_env() {
  local missing=()
  local variable_value

  for variable_name in \
    APP_STORE_CONNECT_API_KEY_ID \
    APP_STORE_CONNECT_API_ISSUER_ID \
    APP_STORE_CONNECT_API_PRIVATE_KEY_PATH \
  ; do
    variable_value="$(printenv "${variable_name}" || true)"
    if [[ -z "${variable_value}" ]]; then
      missing+=("$variable_name")
    fi
  done

  if (( ${#missing[@]} > 0 )); then
    echo "Error: Missing required App Store Connect environment variables:" >&2
    printf '%s\n' "${missing[@]}" >&2
    exit 1
  fi

  if [[ ! -f "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}" ]]; then
    echo "Error: App Store Connect private key file not found: ${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}" >&2
    exit 1
  fi
}

app_store_connect_base64url() {
  openssl base64 -e -A | tr '+/' '-_' | tr -d '='
}

app_store_connect_der_parse_length() {
  local offset="$1"
  local first_byte
  first_byte=$((16#${APP_STORE_CONNECT_DER_BYTES[$offset]}))

  if (( (first_byte & 0x80) == 0 )); then
    APP_STORE_CONNECT_DER_LENGTH="${first_byte}"
    APP_STORE_CONNECT_DER_LENGTH_BYTES=1
    return
  fi

  local length_of_length=$((first_byte & 0x7F))
  local value=0
  local index
  for ((index = 1; index <= length_of_length; index++)); do
    value=$(( (value << 8) + 16#${APP_STORE_CONNECT_DER_BYTES[$((offset + index))]} ))
  done

  APP_STORE_CONNECT_DER_LENGTH="${value}"
  APP_STORE_CONNECT_DER_LENGTH_BYTES=$((length_of_length + 1))
}

app_store_connect_der_integer_to_jose_hex() {
  local component_hex=("$@")

  while (( ${#component_hex[@]} > 32 )) && [[ "${component_hex[0]}" == "00" ]]; do
    component_hex=("${component_hex[@]:1}")
  done

  if (( ${#component_hex[@]} > 32 )); then
    echo "Error: DER integer is too large to convert to ES256 JOSE signature." >&2
    exit 1
  fi

  local hex=""
  local byte
  for byte in "${component_hex[@]}"; do
    hex+="${byte}"
  done

  printf '%064s' "${hex}" | tr ' ' '0'
}

app_store_connect_create_jwt() (
  app_store_connect_require_env

  local now expiration_time header payload header_base64 payload_base64 signing_input
  now="$(date -u +%s)"
  expiration_time="$((now + 1200))"

  # shellcheck disable=SC2016
  header="$(mise x -- jq -cn --arg key_id "${APP_STORE_CONNECT_API_KEY_ID}" '{alg:"ES256", kid:$key_id, typ:"JWT"}')"
  # shellcheck disable=SC2016
  payload="$(mise x -- jq -cn \
    --arg issuer_id "${APP_STORE_CONNECT_API_ISSUER_ID}" \
    --argjson issued_at "${now}" \
    --argjson expiration_time "${expiration_time}" \
    '{iss:$issuer_id, iat:$issued_at, exp:$expiration_time, aud:"appstoreconnect-v1"}')"

  header_base64="$(printf '%s' "${header}" | app_store_connect_base64url)"
  payload_base64="$(printf '%s' "${payload}" | app_store_connect_base64url)"
  signing_input="${header_base64}.${payload_base64}"

  APP_STORE_CONNECT_DER_SIGNATURE_FILE="$(mktemp "${TMPDIR:-/tmp}/app-store-connect-jwt-signature.XXXXXX")"
  trap 'rm -f "${APP_STORE_CONNECT_DER_SIGNATURE_FILE:-}"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP

  printf '%s' "${signing_input}" \
    | openssl dgst -binary -sha256 -sign "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}" \
    > "${APP_STORE_CONNECT_DER_SIGNATURE_FILE}"

  APP_STORE_CONNECT_DER_BYTES=()
  local byte
  while IFS= read -r byte; do
    if [[ -n "${byte}" ]]; then
      APP_STORE_CONNECT_DER_BYTES+=("${byte}")
    fi
  done < <(od -An -tx1 -v "${APP_STORE_CONNECT_DER_SIGNATURE_FILE}" | tr -s '[:space:]' '\n')

  if (( ${#APP_STORE_CONNECT_DER_BYTES[@]} < 8 )) || [[ "${APP_STORE_CONNECT_DER_BYTES[0]}" != "30" ]]; then
    echo "Error: Invalid DER-encoded ECDSA signature." >&2
    exit 1
  fi

  local offset=1
  app_store_connect_der_parse_length "${offset}"
  offset=$((offset + APP_STORE_CONNECT_DER_LENGTH_BYTES))

  if [[ "${APP_STORE_CONNECT_DER_BYTES[$offset]}" != "02" ]]; then
    echo "Error: Invalid DER signature format for R component." >&2
    exit 1
  fi

  offset=$((offset + 1))
  app_store_connect_der_parse_length "${offset}"
  offset=$((offset + APP_STORE_CONNECT_DER_LENGTH_BYTES))

  local r_length="${APP_STORE_CONNECT_DER_LENGTH}"
  local r_bytes=("${APP_STORE_CONNECT_DER_BYTES[@]:${offset}:${r_length}}")
  offset=$((offset + r_length))

  if [[ "${APP_STORE_CONNECT_DER_BYTES[$offset]}" != "02" ]]; then
    echo "Error: Invalid DER signature format for S component." >&2
    exit 1
  fi

  offset=$((offset + 1))
  app_store_connect_der_parse_length "${offset}"
  offset=$((offset + APP_STORE_CONNECT_DER_LENGTH_BYTES))

  local s_length="${APP_STORE_CONNECT_DER_LENGTH}"
  local s_bytes=("${APP_STORE_CONNECT_DER_BYTES[@]:${offset}:${s_length}}")

  local jose_signature_escaped=""

  local normalized_r_hex normalized_s_hex
  normalized_r_hex="$(app_store_connect_der_integer_to_jose_hex "${r_bytes[@]}")"
  normalized_s_hex="$(app_store_connect_der_integer_to_jose_hex "${s_bytes[@]}")"

  local index hex_pair
  for ((index = 0; index < ${#normalized_r_hex}; index += 2)); do
    hex_pair="${normalized_r_hex:${index}:2}"
    jose_signature_escaped+="\\x${hex_pair}"
  done
  for ((index = 0; index < ${#normalized_s_hex}; index += 2)); do
    hex_pair="${normalized_s_hex:${index}:2}"
    jose_signature_escaped+="\\x${hex_pair}"
  done

  printf '%s.%s\n' \
    "${signing_input}" \
    "$(printf '%b' "${jose_signature_escaped}" | app_store_connect_base64url)"
)

app_store_connect_api() {
  local method="$1"
  local endpoint="$2"
  shift 2

  local jwt_token
  local response
  local curl_status
  jwt_token="$(app_store_connect_create_jwt)"

  curl_status=0
  response="$(
    curl --fail-with-body --silent --show-error \
      -X "${method}" \
      -H "Authorization: Bearer ${jwt_token}" \
      -H "Accept: application/json" \
      -H "Content-Type: application/json" \
      "https://api.appstoreconnect.apple.com/v1/${endpoint}" \
      "$@"
  )" || curl_status=$?

  if (( curl_status != 0 )); then
    [[ -n "${response}" ]] && printf '%s\n' "${response}" >&2
    return "${curl_status}"
  fi

  printf '%s' "${response}"
}

app_store_connect_get_all_pages() {
  local endpoint="$1"
  shift

  local request_args=("$@")
  local response page_data next_url all_data_json
  all_data_json='[]'

  while :; do
    response="$(app_store_connect_api GET "${endpoint}" ${request_args[@]+"${request_args[@]}"})"
    page_data="$(printf '%s' "${response}" | mise x -- jq -c '.data // []')"
    all_data_json="$(printf '%s\n%s\n' "${all_data_json}" "${page_data}" | mise x -- jq -sc '.[0] + .[1]')"

    next_url="$(printf '%s' "${response}" | mise x -- jq -r '.links.next // empty')"
    if [[ -z "${next_url}" ]]; then
      break
    fi

    endpoint="${next_url#https://api.appstoreconnect.apple.com/v1/}"
    # The next URL already carries the query. NB: Bash 3.2 treats "${array[@]}" of an empty array as unbound under `set -u`.
    request_args=()
  done

  # shellcheck disable=SC2016
  mise x -- jq -cn --argjson data "${all_data_json}" '{data:$data}'
}

app_store_connect_platform_name() {
  case "$1" in
    iOS)
      printf 'IOS'
      ;;
    macOS)
      printf 'MAC_OS'
      ;;
    *)
      echo "Error: Unsupported platform: $1" >&2
      exit 1
      ;;
  esac
}

app_store_connect_lookup_app_id() {
  local bundle_id="$1"

  app_store_connect_api GET "apps" \
    -G \
    --data-urlencode "filter[bundleId]=${bundle_id}" \
    --data-urlencode "limit=1" \
    | mise x -- jq -r '.data[0].id // empty'
}

app_store_connect_get_app_id() {
  local bundle_id
  local app_id

  if (( $# > 0 )); then
    bundle_id="$1"
  else
    bundle_id="$(get_app_bundle_id)"
  fi

  app_id="$(app_store_connect_lookup_app_id "${bundle_id}")"
  if [[ -z "${app_id}" ]]; then
    echo "Error: App not found in App Store Connect for bundle identifier ${bundle_id}" >&2
    exit 1
  fi

  printf '%s\n' "${app_id}"
}

app_store_connect_lookup_build() {
  local app_id="$1"
  local platform="$2"
  local marketing_version="$3"
  local build_number="$4"

  app_store_connect_api GET "builds" \
    -G \
    --data-urlencode "filter[app]=${app_id}" \
    --data-urlencode "filter[preReleaseVersion.platform]=${platform}" \
    --data-urlencode "filter[preReleaseVersion.version]=${marketing_version}" \
    --data-urlencode "filter[version]=${build_number}" \
    --data-urlencode "limit=1" \
    --data-urlencode "fields[builds]=processingState,uploadedDate,version" \
    | mise x -- jq -c '.data[0] // {}'
}

app_store_connect_lookup_build_beta_detail() {
  local build_id="$1"

  app_store_connect_api GET "buildBetaDetails" \
    -G \
    --data-urlencode "filter[build]=${build_id}" \
    --data-urlencode "limit=1" \
    --data-urlencode "fields[buildBetaDetails]=internalBuildState,externalBuildState" \
    | mise x -- jq -c '.data[0] // {}'
}

app_store_connect_probe_build_beta_detail() {
  local build_id="$1"
  local response
  local build_beta_detail_json

  if ! response="$(
    app_store_connect_api GET "builds/${build_id}/buildBetaDetail" \
      -G \
      --data-urlencode "fields[buildBetaDetails]=internalBuildState,externalBuildState"
  )"; then
    return 1
  fi

  if ! build_beta_detail_json="$(printf '%s' "${response}" | mise x -- jq -c '.data // {}')" \
    || [[ -z "${build_beta_detail_json}" ]]
  then
    return 1
  fi

  printf '%s' "${build_beta_detail_json}"
}

app_store_connect_build_beta_detail_status_for_groups() {
  local build_beta_detail_json="$1"
  local requires_internal_readiness="$2"
  local requires_external_readiness="$3"
  local build_beta_detail_id
  local internal_build_state
  local external_build_state
  local status="ready"

  build_beta_detail_id="$(printf '%s' "${build_beta_detail_json}" | mise x -- jq -r '.id // empty')"
  internal_build_state="$(printf '%s' "${build_beta_detail_json}" | mise x -- jq -r '.attributes.internalBuildState // empty')"
  external_build_state="$(printf '%s' "${build_beta_detail_json}" | mise x -- jq -r '.attributes.externalBuildState // empty')"

  if [[ -z "${build_beta_detail_id}" ]]; then
    printf 'waiting'
    return
  fi

  if [[ "${requires_internal_readiness}" == "true" ]]; then
    case "${internal_build_state}" in
      READY_FOR_BETA_TESTING | IN_BETA_TESTING)
        ;;
      PROCESSING_EXCEPTION | MISSING_EXPORT_COMPLIANCE | EXPIRED)
        printf 'failed'
        return
        ;;
      *)
        status="waiting"
        ;;
    esac
  fi

  if [[ "${requires_external_readiness}" == "true" ]]; then
    case "${external_build_state}" in
      READY_FOR_BETA_SUBMISSION \
        | WAITING_FOR_BETA_REVIEW \
        | IN_BETA_REVIEW \
        | BETA_APPROVED \
        | READY_FOR_BETA_TESTING \
        | IN_BETA_TESTING)
        ;;
      PROCESSING_EXCEPTION \
        | MISSING_EXPORT_COMPLIANCE \
        | EXPIRED \
        | BETA_REJECTED \
        | NOT_APPLICABLE)
        printf 'failed'
        return
        ;;
      *)
        status="waiting"
        ;;
    esac
  fi

  printf '%s' "${status}"
}
