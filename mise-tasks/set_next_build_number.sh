#!/usr/bin/env -S usage bash
# shellcheck shell=bash
#MISE description="Sets the next build number based on the latest App Store Connect builds for every configured platform."
#USAGE

set -euo pipefail

latest_build_number="$(mise run --output interleave --quiet get_latest_app_store_build_number)"
new_build_number=$((latest_build_number + 1))

echo "Resolved build number: ${new_build_number}"
mise run set_build_number "${new_build_number}"
