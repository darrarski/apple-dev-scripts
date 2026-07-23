#!/usr/bin/env -S usage bash
# shellcheck shell=bash
#MISE description="Check repository spelling with the pinned typos configuration."
#USAGE

set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root_dir}"

mise x -- typos --format brief --force-exclude .
