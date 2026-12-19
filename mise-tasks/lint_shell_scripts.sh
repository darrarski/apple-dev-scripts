#!/usr/bin/env -S usage bash
# shellcheck shell=bash
#MISE description="Lint tracked and unignored shell scripts using shellcheck."
#USAGE

set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root_dir}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Error: lint_shell_scripts requires a Git working tree." >&2
  exit 1
fi

# Tracked and new unignored scripts only, so local scratch files in ignored directories do not fail the check.
# NUL-separated output keeps paths with spaces, quotes, or non-ASCII characters unquoted.
shell_scripts=()
while IFS= read -r -d '' shell_script; do
  [[ -f "${shell_script}" ]] && shell_scripts+=("${shell_script}")
done < <(
  git ls-files -z --cached --others --exclude-standard -- '*.sh' \
    | sort -z -u
)

if (( ${#shell_scripts[@]} == 0 )); then
  echo "No shell scripts found."
  exit 0
fi

mise x -- shellcheck --shell=bash "${shell_scripts[@]}"
