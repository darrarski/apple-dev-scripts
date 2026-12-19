#!/usr/bin/env -S usage bash
# shellcheck shell=bash
#MISE description="Validate canonical Markdown, documentation indexes, Mise references, project skills, and repository symlinks."
#USAGE

set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root_dir}"

failures=0
mise_tasks_doc_file="README.md"
# Index of the top-level docs directory. Each docs subdirectory is indexed by its own README.md.
documentation_index="README.md"
# Git pathspecs of Markdown files that the documentation index and `mise run` reference checks skip.
# The Markdown lint and the project skill checks still cover them.
# Example: ("docs/superpowers/specs" "docs/superpowers/plans") for temporary plans.
excluded_markdown_paths=()
# Symlinks to .agents/skills required when the directory exists, one for each coding agent.
skill_directory_links=(".claude/skills" ".pi/skills")
canonical_markdown_files=()

excluded_markdown_pathspecs=()
for excluded_markdown_path in ${excluded_markdown_paths[@]+"${excluded_markdown_paths[@]}"}; do
  excluded_markdown_pathspecs+=(":(exclude)${excluded_markdown_path}")
done

while IFS= read -r markdown_file; do
  [[ -n "${markdown_file}" ]] && canonical_markdown_files+=("${markdown_file}")
done < <(
  git ls-files --cached --others --exclude-standard -- \
    README.md \
    AGENTS.md \
    docs \
    .github \
    .agents/skills \
    ${excluded_markdown_pathspecs[@]+"${excluded_markdown_pathspecs[@]}"} \
    | awk '/\.md$/' \
    | sort
)

available_tasks="$(mise tasks --no-global --name-only | sort -u)"

mise_task_exists() {
  local task="$1"
  grep -Fxq "${task}" <<< "${available_tasks}"
}

record_failure() {
  printf '  [FAIL] %s\n' "$1"
  failures=1
}

echo "Checking canonical Markdown and internal links..."
if ! mise x -- rumdl check .; then
  failures=1
fi

# Prints the index file of a documentation directory.
get_directory_index() {
  if [[ "$1" == "docs" ]]; then
    printf '%s\n' "${documentation_index}"
  else
    printf '%s/README.md\n' "$1"
  fi
}

echo "Checking documentation index coverage..."
# Every document under docs must be linked from the index of its own directory.
# The README.md of every docs subdirectory must be linked from the index of its parent directory.
for documentation_file in "${canonical_markdown_files[@]}"; do
  if [[ "${documentation_file}" != docs/*.md || "${documentation_file}" == "${documentation_index}" ]]; then
    continue
  fi

  documentation_file_dir="$(dirname "${documentation_file}")"
  if [[ "$(basename "${documentation_file}")" == "README.md" && "${documentation_file_dir}" != "docs" ]]; then
    index_file="$(get_directory_index "$(dirname "${documentation_file_dir}")")"
  else
    index_file="$(get_directory_index "${documentation_file_dir}")"
  fi

  if [[ ! -f "${index_file}" ]]; then
    record_failure "${documentation_file} has no index file ${index_file}."
    continue
  fi

  index_dir="$(dirname "${index_file}")"
  case "${documentation_file}" in
    "${index_dir}/"*)
      documentation_link_target="${documentation_file#"${index_dir}/"}"
      ;;
    *)
      documentation_link_target="${documentation_file}"
      ;;
  esac

  escaped_link_target="$(printf '%s\n' "${documentation_link_target}" | sed 's/[][(){}.^$*+?|\\/]/\\&/g')"
  if ! grep -q -E "\\]\\((\\./)?${escaped_link_target}([#][^)]*)?\\)" "${index_file}"; then
    record_failure "${documentation_file} is not linked from ${index_file}."
  fi
done

echo "Checking referenced Mise task commands..."
while IFS=: read -r file line command; do
  task=""
  skip_next_token=false
  command="${command#mise run}"
  tokens=()
  read -r -a tokens <<< "${command}"

  if (( ${#tokens[@]} == 0 )); then
    continue
  fi

  for token in "${tokens[@]}"; do
    token="${token#[}"
    token="${token%]}"
    token="${token%,}"
    token="${token%.}"

    if [[ "${skip_next_token}" == "true" ]]; then
      skip_next_token=false
      continue
    fi

    case "${token}" in
      "" | --)
        continue
        ;;
      --output | -o)
        skip_next_token=true
        continue
        ;;
      --*=* | -*)
        continue
        ;;
    esac

    task="${token}"
    break
  done

  if [[ -z "${task}" ]] || [[ "${task}" =~ ^\<.*\>$ ]]; then
    continue
  fi

  if ! mise_task_exists "${task}"; then
    record_failure "${file}:${line} references unknown Mise task: ${task}."
  fi
done < <(
  grep -nH -E -o 'mise run[[:space:]][^`)]+' "${canonical_markdown_files[@]}" || true
)

echo "Checking documented Mise tasks..."
while IFS= read -r task; do
  [[ -z "${task}" ]] && continue
  escaped_task="$(printf '%s\n' "${task}" | sed 's/[][(){}.^$*+?|\\/]/\\&/g')"
  if ! grep -q -E "(^|[^A-Za-z0-9_-])${escaped_task}([^A-Za-z0-9_-]|$)" "${mise_tasks_doc_file}"; then
    record_failure "Missing task documentation in ${mise_tasks_doc_file}: ${task}."
  fi
done <<< "${available_tasks}"

echo "Checking project skills..."
# Every skill directory must contain a SKILL.md whose front matter has a name equal to
# the directory name and a non-empty description.
for skill_dir in .agents/skills/*/; do
  [[ -d "${skill_dir}" ]] || continue
  skill_dir="${skill_dir%/}"
  skill_name="$(basename "${skill_dir}")"
  skill_file="${skill_dir}/SKILL.md"

  if [[ ! -f "${skill_file}" ]]; then
    record_failure "${skill_dir} has no SKILL.md."
    continue
  fi

  front_matter="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 { print }' "${skill_file}")"
  front_matter_name="$(printf '%s\n' "${front_matter}" | sed -n 's/^name:[[:space:]]*//p' | head -n 1)"
  front_matter_description="$(printf '%s\n' "${front_matter}" | sed -n 's/^description:[[:space:]]*//p' | head -n 1)"

  if [[ "${front_matter_name}" != "${skill_name}" ]]; then
    record_failure "${skill_file} front matter name must be ${skill_name}."
  fi

  if [[ -z "${front_matter_description}" ]]; then
    record_failure "${skill_file} front matter needs a description."
  fi
done

echo "Checking repository symlinks..."

if [[ -e "AGENTS.md" ]]; then
  if [[ ! -L "CLAUDE.md" || "$(readlink "CLAUDE.md" 2>/dev/null || true)" != "AGENTS.md" ]]; then
    record_failure "CLAUDE.md must be a symlink to AGENTS.md."
  fi
fi

if [[ -d ".agents/skills" ]]; then
  for skill_link in ${skill_directory_links[@]+"${skill_directory_links[@]}"}; do
    if [[ ! -L "${skill_link}" || "$(readlink "${skill_link}" 2>/dev/null || true)" != "../.agents/skills" ]]; then
      record_failure "${skill_link} must be a symlink to ../.agents/skills."
    fi
  done
fi

if (( failures != 0 )); then
  echo "Documentation validation failed."
  exit 1
fi

echo "Documentation validation passed."
