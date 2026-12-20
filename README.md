# Apple Dev Scripts

Reusable [Mise Tasks](https://mise.jdx.dev/tasks) for common iOS and macOS development workflows.

## 📖 Documentation

This repository contains common scripts I use for the development of native iOS and macOS applications. It's an example of development tools configuration, not a fully featured solution. The scripts have minimal dependencies on some basic bash utilities. They do not depend on Ruby, Fastlane, Match, and other heavy tools. I use the scripts to build apps, run tests, archive, and deploy to App Store Connect and TestFlight. It works locally on a development machine, as well as on CI runners (both self-hosted and ephemeral).

### Prerequisites

- Xcode is installed, and developer tools are active.
- [Mise](https://mise.jdx.dev) 2026.12.13 or newer is installed and available in `$PATH`. [`mise.toml`](mise.toml) enforces this version with `min_version`.
- [Tuist](https://github.com/tuist/tuist) 4.203.0 or newer is used to generate Xcode workspace and projects.
- App targets are configured to use automatic code signing.

### Dependencies

Script dependencies are managed with Mise and defined in [`mise.toml`](mise.toml) file.

- [crate-ci/typos](https://github.com/crate-ci/typos): Source code spell checker.
- [jdx/usage](https://github.com/jdx/usage): Spec and CLI for defining CLI tools.
- [jqlang/jq](https://github.com/jqlang/jq): Command-line JSON processor.
- [koalaman/shellcheck](https://github.com/koalaman/shellcheck): Static analysis tool for shell scripts.
- [rvben/rumdl](https://github.com/rvben/rumdl): Fast Markdown linter and formatter written in Rust.

### Usage

Copy Mise Tasks to your project repository and configure environment variables with Mise. Set `XCODE_PLATFORMS` to the platforms your app supports, so the same tasks work for iOS-only, macOS-only, and multiplatform apps.

## ⚙️ Environment

Repository-wide default environment variables are defined in [`mise.toml`](mise.toml):

|Variable|Description|
|:--|:--|
|`TUIST_CACHE_CONFIGURATION`|Tuist binary cache build configuration (eg. Debug, Release, etc.).|
|`TUIST_CACHE_PROFILE`|Tuist binary cache profile (eg. "only-external", or a custom profile defined by Tuist manifest).|
|`XCODE_APP_SCHEME`|Default app scheme used by deployment-oriented tasks such as `archive_app` when `--scheme` is not provided.|
|`XCODE_PLATFORMS`|Comma-separated platforms the app supports: `iOS`, `macOS`, or both (eg. "macOS, iOS"). Tasks with a `--platform` flag run once for each listed platform, in the listed order, when the flag is omitted. An explicit `--platform` must be listed.|
|`TESTFLIGHT_GROUPS`|Comma-separated default TestFlight groups used by `submit_to_testflight` and `deploy`.|

Optional environment variables:

|Variable|Description|
|:--|:--|
|`IOS_SIMULATOR_NAME`|Limits the iOS simulator that the `test` task selects automatically to one device name (eg. "iPhone 17 Pro"). Not set by default. Set it in a Git-ignored `mise.local.toml` file to change it on one machine, or in the shell for a single run.|

Build artifacts produced by repository tasks are stored under the repo-local `build/` directory, which is ignored by git.

Scripts that require access to App Store Connect use the following environment variables:

|Variable|Description|
|:--|:--|
|`APP_STORE_CONNECT_API_KEY_ID`|App Store Connect private key identifier.|
|`APP_STORE_CONNECT_API_ISSUER_ID`|App Store Connect private key issuer.|
|`APP_STORE_CONNECT_API_PRIVATE_KEY_PATH`|Path to App Store Connect private key file.|

Archives skip developer code signing and apply ad-hoc signatures that preserve target entitlements. The automatic distribution export replaces them using App Store Connect credentials and cloud-managed signing. The build machine does not require an Apple Account in Xcode or a local signing identity.

## 🏗️ Mise Tasks

This repository defines development tasks as executable scripts in [`mise-tasks/*`](mise-tasks). Do not run the scripts directly. You can invoke a task from the command line using `mise run`:

```sh-session
$ mise run <task>
```

To list all available tasks, run:

```sh-session
$ mise tasks
```

Tasks that accept `--platform` default to every platform listed in `XCODE_PLATFORMS`. When more than one platform is listed and the flag is omitted, the task runs itself once for each platform and stops at the first failure. Pass `--platform` to run for one platform only.

### ▶️ Generate Workspace

Uses Tuist to:

1. Install any remote content (e.g. dependencies) necessary to interact with the project.
2. Inspect implicit and redundant dependencies in projects, failing when issues are found.
3. Generate the Xcode workspace and projects.

|Flag|Description|
|:--|:--|
|`--no-inspect`|Skip inspecting implicit and redundant dependencies in Tuist projects.|
|`--no-install`|Skip installing any remote content (e.g. dependencies).|
|`--cache-profile <cache-profile>`|Tuist cache profile. Defaults to the value of `TUIST_CACHE_PROFILE` environment variable. Use `none` to build all targets from sources, as release archives require.|
|`--open`|Open generated workspace.|

Source: [`mise-tasks/generate_workspace.sh`](mise-tasks/generate_workspace.sh)

### ▶️ Warm Cache

Warms Tuist binary cache.

```sh-session
$ mise run warm_cache
```

|Argument|Description|
|:--|:--|
|`--configuration <configuration>`|Build configuration to warm (eg. Debug, Release). Defaults to the value of `TUIST_CACHE_CONFIGURATION` environment variable.|
|`--cache-profile <cache-profile>`|Tuist cache profile. Defaults to the value of `TUIST_CACHE_PROFILE` environment variable.|
|`--no-install`|Skip installing any remote content (e.g. dependencies).|

Source: [`mise-tasks/warm_cache.sh`](mise-tasks/warm_cache.sh)

### ▶️ Generate Workspace Graph

Uses Tuist to generate the workspace target dependency graph.

```sh-session
$ mise run generate_workspace_graph
```

Source: [`mise-tasks/generate_workspace_graph.sh`](mise-tasks/generate_workspace_graph.sh)

### ▶️ List Build Schemes

Lists all shared Xcode build schemes available in the workspace and project files.

```sh-session
$ mise run list_build_schemes
```

Source: [`mise-tasks/list_build_schemes.sh`](mise-tasks/list_build_schemes.sh)

### ▶️ Build

Builds the project using `tuist xcodebuild` and provided scheme for one or every configured platform.

```sh-session
$ mise run build [--scheme <scheme>] [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--scheme <scheme>`|Xcode scheme name. Defaults to `"{WorkspaceName}-Workspace"` derived from the generated workspace file name.|
|`--platform <platform>`|Platform. "macOS" or "iOS". Defaults to every platform listed in `XCODE_PLATFORMS`.|

The task expects the workspace is already generated. Derived data is written under the repo-local `build/DerivedData` directory.

Source: [`mise-tasks/build.sh`](mise-tasks/build.sh)

### ▶️ Test

Runs tests using `tuist xcodebuild` and provided scheme for one or every configured platform.

```sh-session
$ mise run test [--scheme <scheme>] [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--scheme <scheme>`|Xcode scheme name. Defaults to `"{WorkspaceName}-Workspace"` derived from the generated workspace file name.|
|`--platform <platform>`|Platform. "macOS" or "iOS". Defaults to every platform listed in `XCODE_PLATFORMS`.|

iOS tests run on an available iPhone simulator with a general iOS runtime. The task picks the newest iOS version, then a booted simulator, then the newest iPhone model, and prints its choice. Set `IOS_SIMULATOR_NAME` to limit the choice to simulators with one name:

```sh-session
$ IOS_SIMULATOR_NAME="iPhone 17 Pro" mise run test --platform iOS
```

The task expects the workspace is already generated. Derived data is written under the repo-local `build/DerivedData` directory.

Source: [`mise-tasks/test.sh`](mise-tasks/test.sh)

### ▶️ Set build number

Sets the app build number in the generated Xcode project without changing the Tuist manifest.

```sh-session
$ mise run set_build_number [<build_number>]
```

|Argument|Description|
|:--|:--|
|`<build_number>`|Build number. Defaults to the current build number plus one.|

Source: [`mise-tasks/set_build_number.sh`](mise-tasks/set_build_number.sh)

### ▶️ Get latest App Store Connect build number

Gets the latest uploaded or pending build number across all marketing versions. Without `--platform`, the task checks every platform listed in `XCODE_PLATFORMS` and prints the greatest build number.

```sh-session
$ mise run get_latest_app_store_build_number [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--platform <platform>`|`macOS` or `iOS`. Defaults to every platform listed in `XCODE_PLATFORMS`.|

Requires a generated workspace and App Store Connect credentials.

Source: [`mise-tasks/get_latest_app_store_build_number.sh`](mise-tasks/get_latest_app_store_build_number.sh)

### ▶️ Set next build number

Gets the latest build number from App Store Connect across every platform listed in `XCODE_PLATFORMS`, increments it, and applies the result to the generated Xcode project.

```sh-session
$ mise run set_next_build_number
```

Requires a generated workspace and App Store Connect credentials.

Source: [`mise-tasks/set_next_build_number.sh`](mise-tasks/set_next_build_number.sh)

### ▶️ Archive app

Archives the app for one or every configured platform.

```sh-session
$ mise run archive_app [--scheme <scheme>] [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--scheme <scheme>`|Xcode scheme. Defaults to `XCODE_APP_SCHEME`.|
|`--platform <platform>`|`macOS` or `iOS`. Defaults to every platform listed in `XCODE_PLATFORMS`.|

Requires a generated workspace. Generate it with `--cache-profile none` before archiving, because Tuist substitutes cached binaries regardless of the build configuration and the release archive would embed Debug binaries from a warmed cache. The archive step does not use App Store Connect credentials. It ad-hoc-signs the app and embedded products using entitlements resolved from targets in the app's generated Xcode project. Archives are written to `build/archives`.

Source: [`mise-tasks/archive_app.sh`](mise-tasks/archive_app.sh)

### ▶️ Upload archive

Exports and uploads the archived app for one or every configured platform to App Store Connect.

```sh-session
$ mise run upload_archive [--scheme <scheme>] [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--scheme <scheme>`|Xcode scheme. Defaults to `XCODE_APP_SCHEME`; use the value passed to `archive_app`.|
|`--platform <platform>`|`macOS` or `iOS`. Defaults to every platform listed in `XCODE_PLATFORMS`.|

Requires the matching archive and App Store Connect credentials. Export and upload failures are retried every 30 seconds without a script-level attempt limit; cancel a local run manually. The deployment workflow constrains the upload step to 40 minutes in total. The platforms share this limit, so a slow upload for one platform leaves less time for the next. Exported packages are written to `build/exports`.

Source: [`mise-tasks/upload_archive.sh`](mise-tasks/upload_archive.sh)

### ▶️ Get release metadata

Gets the marketing version, build number, and bundle identifier from the generated app build settings as compact JSON.

```sh-session
$ mise run get_release_metadata
```

Requires a generated workspace.

Source: [`mise-tasks/get_release_metadata.sh`](mise-tasks/get_release_metadata.sh)

### ▶️ Add release tag

Creates a local Git tag from the current marketing version and build number, such as `v1.2.3-456`.

```sh-session
$ mise run add_release_tag
```

The task fails when the tag already exists.

Source: [`mise-tasks/add_release_tag.sh`](mise-tasks/add_release_tag.sh)

### ▶️ Generate WhatToTest file

Generates TestFlight "What to Test" notes from commits since the previous release tag.

```sh-session
$ mise run generate_whattotest [--version <version>] [--build <build>]
```

|Argument|Description|
|:--|:--|
|`--version <version>`|Marketing version used in the release-tag URL. Defaults to the value in the generated workspace.|
|`--build <build>`|Build number used in the release-tag URL. Defaults to the value in the generated workspace.|

Requires full Git history and tags. A generated workspace is required only when version or build number is not provided explicitly.

Source: [`mise-tasks/generate_whattotest.sh`](mise-tasks/generate_whattotest.sh)

### ▶️ Submit to TestFlight

Submits an uploaded build to the groups selected by `--groups` or `TESTFLIGHT_GROUPS`. When any selected group is external, the task also submits the build for TestFlight App Review. If `TestFlight/WhatToTest.en-US.txt` exists, its contents become the `en-US` "What to Test" text. The task applies these notes as soon as the uploaded build is available. It retries build availability and states that may become ready without user interaction every 30 seconds without imposing its own timeout. Unknown states remain retryable for forward compatibility. Terminal states and states that require user interaction fail immediately. The caller controls the deadline; cancel a manual run with Ctrl+C.

```sh-session
$ mise run submit_to_testflight [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--platform <platform>`|`macOS` or `iOS`. Defaults to every platform listed in `XCODE_PLATFORMS`.|
|`--version <version>`|Marketing version. Defaults to the value in the generated workspace.|
|`--build <build>`|Build number. Defaults to the value in the generated workspace.|
|`--bundle-id <bundle_id>`|App bundle identifier. Defaults to the value in the generated workspace.|
|`--groups <groups>`|Comma-separated TestFlight groups. Defaults to `TESTFLIGHT_GROUPS`.|

Requires an uploaded build, at least one configured TestFlight group, and App Store Connect credentials. A generated workspace is required only when version, build number, or bundle identifier is not provided explicitly.

Source: [`mise-tasks/submit_to_testflight.sh`](mise-tasks/submit_to_testflight.sh)

### ▶️ Deploy

Runs the complete local release pipeline: generate the workspace from sources with cache profile `none`, select and set the next build number, archive and upload the app for every platform listed in `XCODE_PLATFORMS`, create a local release tag, generate "What to Test" notes, and submit every build to `TESTFLIGHT_GROUPS`.

The GitHub Actions deployment gives the archive-and-upload job 60 minutes and constrains each platform's retrying upload step to 20 minutes. It then passes the non-sensitive version, build number, bundle identifier, and configured platforms to independent TestFlight submission jobs, one for each platform, with a 30-minute limit per platform. The submission matrix runs at most one platform job at a time on the self-hosted runner, in the order of `XCODE_PLATFORMS`. Each submission job generates its own "What to Test" notes from the complete Git history; the jobs do not transfer archives or generate the workspace. A submission failure or workflow timeout fails only that platform's job without cancelling the other submission. Rerun the failed or specific platform job to regenerate the notes and retry submission without archiving or uploading again.

```sh-session
$ mise run deploy
```

Requires the release environment and App Store Connect credentials described above.

Source: [`mise-tasks/deploy.sh`](mise-tasks/deploy.sh)

### ▶️ Verify

Runs the local merge gate: `validate_docs`, `lint_spelling`, `lint_shell_scripts`, `generate_workspace`, and then `test` once for each platform. Stops at the first failure.

```sh-session
$ mise run verify [--platform <platform>]
```

|Argument|Description|
|:--|:--|
|`--platform <platform>`|`macOS` or `iOS`. Runs the tests for this platform only. Defaults to every platform listed in `XCODE_PLATFORMS`, in the listed order. An explicit platform must be listed in `XCODE_PLATFORMS`; the task checks this before the first step.|

The checks and the workspace generation do not depend on the platform, so they run once.

Source: [`mise-tasks/verify.sh`](mise-tasks/verify.sh)

### ▶️ Validate Documentation

Validates the repository's canonical Markdown and instruction surfaces:

1. Lints Markdown and verifies local links and heading fragments with the pinned `rumdl` version.
2. Verifies that every tracked or non-ignored untracked document in `docs/` is linked from the index of its directory. The configured documentation index covers `docs/` itself; each subdirectory, such as `docs/decisions/`, is indexed by its own `README.md`, which must be linked from the index of its parent directory.
3. Checks `mise run <task>` references across documentation, agent instructions, GitHub templates, and project skills.
4. Verifies that every repository task is documented in this file.
5. Verifies that every project skill in `.agents/skills` has a `SKILL.md` whose front matter `name` matches its directory name and whose `description` is not empty.
6. Verifies the `AGENTS.md`/`CLAUDE.md` and skill-directory symlink contracts.

```sh-session
$ mise run validate_docs
```

Variables at the top of the script configure the file that documents the tasks (`mise_tasks_doc_file`), the index of the `docs/` directory (`documentation_index`), Git pathspecs of Markdown files that the documentation index and `mise run` reference checks skip (`excluded_markdown_paths`), such as temporary plans in `docs/superpowers/plans`, and the symlinks to `.agents/skills` that the repository requires (`skill_directory_links`).

Source: [`mise-tasks/validate_docs.sh`](mise-tasks/validate_docs.sh)

### ▶️ Check Spelling

Checks spelling across the worktree with the pinned `typos` version and repository configuration. Hidden files are included; ignored and generated paths remain excluded. The task reports issues without rewriting files.

```sh-session
$ mise run lint_spelling
```

Source: [`mise-tasks/lint_spelling.sh`](mise-tasks/lint_spelling.sh)

### ▶️ Lint Shell Scripts

Runs `shellcheck` against tracked and unignored shell scripts, so local scratch files in ignored directories do not fail the check. Requires a Git working tree.

```sh-session
$ mise run lint_shell_scripts
```

Source: [`mise-tasks/lint_shell_scripts.sh`](mise-tasks/lint_shell_scripts.sh)

## 🔁 Continuous Integration

Mise tasks can be used on a CI server. You can find example GitHub Action workflow definitions below.

### ⚙️ CI action: Setup Mise

<details>
<summary><code>.github/actions/setup-mise/action.yml</code></summary>

```yaml
name: Setup Mise
description: Trust the repository and install its locked Mise tools.

runs:
  using: composite
  steps:
    - name: Install dependencies
      shell: bash
      run: |
        set -euo pipefail
        mise --version
        mise trust
        mise install --locked

```

</details>

### ⚙️ CI action: Setup App Store Connect API key

<details>
<summary><code>.github/actions/setup-asc-key/action.yml</code></summary>

```yaml
name: Setup App Store Connect API key
description: Materialize App Store Connect credentials for the current job.

inputs:
  app-store-connect-api-key-id:
    description: App Store Connect API key identifier.
    required: true
  app-store-connect-api-issuer-id:
    description: App Store Connect API key issuer identifier.
    required: true
  app-store-connect-api-private-key:
    description: App Store Connect API private key contents.
    required: true

runs:
  using: composite
  steps:
    - name: Configure App Store Connect API key
      shell: bash
      env:
        APP_STORE_CONNECT_API_KEY_ID: ${{ inputs.app-store-connect-api-key-id }}
        APP_STORE_CONNECT_API_ISSUER_ID: ${{ inputs.app-store-connect-api-issuer-id }}
        APP_STORE_CONNECT_API_PRIVATE_KEY: ${{ inputs.app-store-connect-api-private-key }}
      run: |
        set -euo pipefail

        private_key_path="$(mktemp "${RUNNER_TEMP}/app-store-connect-api-key.XXXXXX.p8")"
        printf '%s' "${APP_STORE_CONNECT_API_PRIVATE_KEY}" > "${private_key_path}"
        chmod 600 "${private_key_path}"

        {
          echo "APP_STORE_CONNECT_API_KEY_ID=${APP_STORE_CONNECT_API_KEY_ID}"
          echo "APP_STORE_CONNECT_API_ISSUER_ID=${APP_STORE_CONNECT_API_ISSUER_ID}"
          echo "APP_STORE_CONNECT_API_PRIVATE_KEY_PATH=${private_key_path}"
        } >> "${GITHUB_ENV}"

```

</details>

### 🧪 CI workflow: Test

Run the documentation, shell script, and spelling checks, then all tests defined in Xcode workspace on every platform listed in `XCODE_PLATFORMS`. The workflow reads the configured platforms first and fails when `XCODE_PLATFORMS` lists no platform or an unsupported one. Each platform has its own test step, so the log and duration of each platform are separate. The steps run in a fixed order, macOS and then iOS, and a platform that is not listed skips its step.

<details>
<summary><code>.github/workflows/test.yml</code></summary>

```yaml
name: Test

on:
  workflow_dispatch:
  pull_request:
    branches:
      - main
    types:
      - opened
      - ready_for_review
      - reopened
      - synchronize
  push:
    branches:
      - main

permissions:
  contents: read

concurrency:
  group: test-${{ github.event.pull_request.number || github.ref_name }}
  cancel-in-progress: true

jobs:
  test:
    runs-on: [self-hosted, macOS, ARM64]
    timeout-minutes: 30

    steps:
      - name: Checkout
        uses: actions/checkout@v6
        with:
          clean: true

      - name: Setup Mise
        uses: ./.github/actions/setup-mise

      - name: Read configured platforms
        id: platforms
        run: |
          set -euo pipefail
          # shellcheck disable=SC2016 # `$platform` is a jq variable.
          platforms="$(
            mise env --json \
              | mise x -- jq -c '
                .XCODE_PLATFORMS // ""
                | split(",")
                | map(gsub("^\\s+|\\s+$"; ""))
                | map(select(length > 0))
                | reduce .[] as $platform ([]; if any(.[]; . == $platform) then . else . + [$platform] end)
                | if length == 0 then error("XCODE_PLATFORMS lists no platform. Use iOS, macOS, or both.")
                  elif any(.[]; . != "iOS" and . != "macOS") then error("Unsupported platform in XCODE_PLATFORMS: \(map(select(. != "iOS" and . != "macOS")) | join(", ")). Use iOS, macOS, or both.")
                  else . end
              '
          )"
          printf 'platforms=%s\n' "${platforms}" >> "${GITHUB_OUTPUT}"

      - name: Validate documentation
        run: mise run validate_docs

      - name: Lint shell scripts
        run: mise run lint_shell_scripts

      - name: Check spelling
        run: mise run lint_spelling

      - name: Generate workspace
        run: mise run generate_workspace

      - name: Run tests (macOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'macOS') }}
        run: mise run test --platform macOS

      - name: Run tests (iOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'iOS') }}
        run: mise run test --platform iOS

      - name: Upload logs
        if: ${{ always() }}
        uses: actions/upload-artifact@v7
        with:
          name: logs
          path: build/Logs/*
          if-no-files-found: warn
          retention-days: 7

```

</details>

### 🚀 CI workflow: Deploy

Bump app build number, archive the app for every platform listed in `XCODE_PLATFORMS`, upload archives to App Store Connect, generate "What To Test" notes, and submit to TestFlight. Each platform has its own archive and upload steps, in a fixed order (macOS and then iOS), and a platform that is not listed skips them. The submission jobs run in the order of `XCODE_PLATFORMS`.

<details>
<summary><code>.github/workflows/deploy.yml</code></summary>

```yaml
name: Deploy

on:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: deploy-${{ github.ref_name }}
  cancel-in-progress: false

jobs:
  archive_and_upload:
    name: Archive and upload
    runs-on: [self-hosted, macOS, ARM64]
    timeout-minutes: 60
    permissions:
      contents: write
    outputs:
      marketing_version: ${{ steps.release_metadata.outputs.marketing_version }}
      build_number: ${{ steps.release_metadata.outputs.build_number }}
      bundle_id: ${{ steps.release_metadata.outputs.bundle_id }}
      platforms: ${{ steps.platforms.outputs.platforms }}

    steps:
      - name: Checkout
        uses: actions/checkout@v6
        with:
          clean: true
          fetch-depth: 0

      - name: Setup Mise
        uses: ./.github/actions/setup-mise

      - name: Read configured platforms
        id: platforms
        run: |
          set -euo pipefail
          # shellcheck disable=SC2016 # `$platform` is a jq variable.
          platforms="$(
            mise env --json \
              | mise x -- jq -c '
                .XCODE_PLATFORMS // ""
                | split(",")
                | map(gsub("^\\s+|\\s+$"; ""))
                | map(select(length > 0))
                | reduce .[] as $platform ([]; if any(.[]; . == $platform) then . else . + [$platform] end)
                | if length == 0 then error("XCODE_PLATFORMS lists no platform. Use iOS, macOS, or both.")
                  elif any(.[]; . != "iOS" and . != "macOS") then error("Unsupported platform in XCODE_PLATFORMS: \(map(select(. != "iOS" and . != "macOS")) | join(", ")). Use iOS, macOS, or both.")
                  else . end
              '
          )"
          printf 'platforms=%s\n' "${platforms}" >> "${GITHUB_OUTPUT}"

      - name: Setup App Store Connect API key
        uses: ./.github/actions/setup-asc-key
        with:
          app-store-connect-api-key-id: ${{ secrets.APP_STORE_CONNECT_API_KEY_ID }}
          app-store-connect-api-issuer-id: ${{ secrets.APP_STORE_CONNECT_API_ISSUER_ID }}
          app-store-connect-api-private-key: ${{ secrets.APP_STORE_CONNECT_API_PRIVATE_KEY }}

      - name: Generate workspace
        run: mise run generate_workspace --cache-profile none

      - name: Configure git identity
        run: |
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

      - name: Resolve and set build number
        run: mise run set_next_build_number

      - name: Archive app (macOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'macOS') }}
        run: mise run archive_app --platform macOS

      - name: Archive app (iOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'iOS') }}
        run: mise run archive_app --platform iOS

      - name: Upload archive (macOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'macOS') }}
        timeout-minutes: 20
        run: mise run upload_archive --platform macOS

      - name: Upload archive (iOS)
        if: ${{ contains(fromJSON(steps.platforms.outputs.platforms), 'iOS') }}
        timeout-minutes: 20
        run: mise run upload_archive --platform iOS

      - name: Create and push release tag
        run: |
          set -euo pipefail
          release_tag="$(mise run --output interleave --quiet add_release_tag)"
          git push origin "refs/tags/${release_tag}"

      - name: Export release metadata
        id: release_metadata
        run: |
          set -euo pipefail
          metadata="$(mise run --output interleave --quiet get_release_metadata)"

          {
            printf 'marketing_version=%s\n' "$(printf '%s' "${metadata}" | mise x -- jq -r '.marketing_version')"
            printf 'build_number=%s\n' "$(printf '%s' "${metadata}" | mise x -- jq -r '.build_number')"
            printf 'bundle_id=%s\n' "$(printf '%s' "${metadata}" | mise x -- jq -r '.bundle_id')"
          } >> "${GITHUB_OUTPUT}"

      - name: Upload logs
        if: ${{ always() }}
        uses: actions/upload-artifact@v7
        with:
          name: logs
          path: build/Logs/*
          if-no-files-found: warn
          retention-days: 7

      - name: Cleanup App Store Connect API key
        if: ${{ always() }}
        run: |
          if [[ -n "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH:-}" ]]; then
            rm -f "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}"
          fi

  submit_to_testflight:
    name: Submit to TestFlight (${{ matrix.platform }})
    needs: archive_and_upload
    runs-on: [self-hosted, macOS, ARM64]
    timeout-minutes: 30
    env:
      RELEASE_MARKETING_VERSION: ${{ needs.archive_and_upload.outputs.marketing_version }}
      RELEASE_BUILD_NUMBER: ${{ needs.archive_and_upload.outputs.build_number }}
      RELEASE_BUNDLE_ID: ${{ needs.archive_and_upload.outputs.bundle_id }}
    strategy:
      fail-fast: false
      max-parallel: 1
      matrix:
        platform: ${{ fromJSON(needs.archive_and_upload.outputs.platforms) }}

    steps:
      - name: Checkout
        uses: actions/checkout@v6
        with:
          clean: true
          fetch-depth: 0

      - name: Setup Mise
        uses: ./.github/actions/setup-mise

      - name: Setup App Store Connect API key
        uses: ./.github/actions/setup-asc-key
        with:
          app-store-connect-api-key-id: ${{ secrets.APP_STORE_CONNECT_API_KEY_ID }}
          app-store-connect-api-issuer-id: ${{ secrets.APP_STORE_CONNECT_API_ISSUER_ID }}
          app-store-connect-api-private-key: ${{ secrets.APP_STORE_CONNECT_API_PRIVATE_KEY }}

      - name: Generate WhatToTest
        run: |
          set -euo pipefail
          : "${RELEASE_MARKETING_VERSION:?Missing marketing version}"
          : "${RELEASE_BUILD_NUMBER:?Missing build number}"

          mise run generate_whattotest \
            --version "${RELEASE_MARKETING_VERSION}" \
            --build "${RELEASE_BUILD_NUMBER}"

      - name: Submit to TestFlight
        run: |
          set -euo pipefail

          : "${RELEASE_MARKETING_VERSION:?Missing marketing version}"
          : "${RELEASE_BUILD_NUMBER:?Missing build number}"
          : "${RELEASE_BUNDLE_ID:?Missing bundle identifier}"

          if [[ "${GITHUB_REF_NAME}" == "main" ]]; then
            testflight_groups="$(mise env --json | mise x -- jq -r '.TESTFLIGHT_GROUPS')"
          else
            testflight_groups="Internal"
          fi
          : "${testflight_groups:?Missing TestFlight groups}"

          mise run submit_to_testflight \
            --platform "${{ matrix.platform }}" \
            --version "${RELEASE_MARKETING_VERSION}" \
            --build "${RELEASE_BUILD_NUMBER}" \
            --bundle-id "${RELEASE_BUNDLE_ID}" \
            --groups "${testflight_groups}"

      - name: Cleanup App Store Connect API key
        if: ${{ always() }}
        run: |
          if [[ -n "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH:-}" ]]; then
            rm -f "${APP_STORE_CONNECT_API_PRIVATE_KEY_PATH}"
          fi

```

</details>

## ☕️ Do you like the project?

I would love to hear if you like my work. I can help you apply any of the solutions used in this repository in your app too! Feel free to reach out to me, or if you just want to say "thanks", you can buy me a coffee.

<a href="https://www.buymeacoffee.com/darrarski" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217" style="height: 60px !important;width: 217px !important;" ></a>

## 📄 License

Copyright © 2026 Dariusz Rybicki Darrarski

[MIT LICENSE](LICENSE)
