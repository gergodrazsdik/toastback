# toastback: build Windows binaries from WSL with cargo-xwin.

set shell := ["bash", "-euo", "pipefail", "-c"]

import? 'local.just'

target := "x86_64-pc-windows-msvc"
host := "x86_64-unknown-linux-gnu"
exe := "target/" + target + "/release/toastback.exe"

# List recipes
[private]
default:
    @just --list --unsorted

# One-time setup: target + pre-download the MSVC CRT/SDK (accepts Microsoft's license)
[group('dev')]
setup:
    rustup target add {{ target }}
    command -v cargo-xwin >/dev/null || { echo "install cargo-xwin first: cargo install --locked cargo-xwin"; exit 1; }
    cargo xwin cache xwin

# Build the Windows release binary
[group('dev')]
build:
    cargo xwin build --release --target {{ target }}

# Build and run the Windows binary from WSL (args go to the exe, as they are)
[group('dev')]
[positional-arguments]
run *args: build
    {{ exe }} "$@"

# Everything CI checks before the tests: rustfmt, clippy for the Windows target (warnings as errors), the linters
[group('dev')]
check: && lint
    cargo fmt --check
    cargo xwin clippy --release --target {{ target }} --all-targets -- -D warnings

# Unit tests: platform-neutral code on the host, then the Windows build through WSL interop
[group('dev')]
test:
    cargo test --target {{ host }}
    CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUNNER=/usr/bin/env cargo xwin test --target {{ target }}
    cargo xwin build --target {{ target }}
    target/{{ target }}/debug/toastback.exe validate examples/*.json

# Format the code
[group('dev')]
fmt:
    cargo fmt

# Check that the development tools are installed and print install hints
[group('meta')]
tools:
    #!/bin/sh
    missing=0
    check() {
      if command -v "$1" >/dev/null 2>&1; then
        printf '  ok       %s\n' "$1"
      else
        printf '  MISSING  %-22s %s\n' "$1" "$2"
        missing=1
      fi
    }
    optional() {
      if command -v "$1" >/dev/null 2>&1; then
        printf '  ok       %s\n' "$1"
      else
        printf '  -        %-22s %s\n' "$1" "$2"
      fi
    }
    echo "Build and test:"
    check git                  "https://git-scm.com/downloads"
    check just                 "https://just.systems/man/en/packages.html"
    check rustup               "https://rustup.rs"
    check cargo-xwin           "cargo install --locked cargo-xwin"
    check clang                "your distro's clang package"
    check lld-link             "your distro's lld package (the unversioned name must be on PATH)"
    check llvm-rc              "your distro's llvm package (the unversioned name must be on PATH)"
    echo "Linters:"
    check lefthook             "https://lefthook.dev/installation/"
    check shellcheck           "https://github.com/koalaman/shellcheck#installing"
    check yamllint             "pipx install yamllint (or uv tool install yamllint)"
    check actionlint           "https://github.com/rhysd/actionlint/blob/main/docs/install.md"
    check zizmor               "pipx install zizmor (or uv tool install zizmor), https://docs.zizmor.sh/installation/"
    check pinact               "https://github.com/suzuki-shunsuke/pinact#install"
    check markdownlint-cli2    "npm install -g markdownlint-cli2"
    check typos                "cargo install typos-cli, or https://github.com/crate-ci/typos#install"
    check editorconfig-checker "https://github.com/editorconfig-checker/editorconfig-checker#installation"
    check gitleaks             "https://github.com/gitleaks/gitleaks#installing"
    echo "Recommended:"
    optional gh                "https://cli.github.com/"
    optional claude            "https://code.claude.com/docs/en/setup"
    echo "Git hooks:"
    if [ -f "$(git rev-parse --git-path hooks)/pre-commit" ]; then
      echo "  ok       installed"
    else
      echo "  MISSING  git hooks              just hooks"
      missing=1
    fi
    exit "$missing"

# Which linter versions pinned outside Dependabot's reach have newer releases, and when each update is due (7-day cooldown); read-only
[group('meta')]
tool-updates:
    scripts/tool-updates.sh

# Install the git hooks (lefthook)
[group('meta')]
hooks:
    lefthook install

# Run every linter (a missing tool is skipped with a message; CI requires them all)
[group('lint')]
lint: lint-md lint-yaml lint-actions zizmor pinact-check lint-sh typos editorconfig gitleaks spdx

# Lint Markdown (markdownlint-cli2)
[group('lint')]
lint-md:
    git ls-files -z '*.md' | xargs -0 scripts/with-tool.sh markdownlint-cli2

# Lint YAML (yamllint)
[group('lint')]
lint-yaml:
    scripts/with-tool.sh yamllint --strict .

# Lint GitHub Actions workflows (actionlint)
[group('lint')]
lint-actions:
    scripts/with-tool.sh actionlint

# Audit GitHub Actions workflows for security problems (zizmor, offline audits)
[group('lint')]
zizmor:
    scripts/with-tool.sh zizmor --offline --no-progress .github/workflows

# Check that every action is pinned to a full commit SHA (pinact)
[group('lint')]
pinact-check:
    scripts/with-tool.sh pinact run --check

# Pin workflow actions to full commit SHAs (pinact)
[group('lint')]
pin:
    pinact run

# Lint the shell scripts and the shim template (shellcheck)
[group('lint')]
lint-sh:
    git ls-files -z '*.sh' | xargs -0 scripts/with-tool.sh shellcheck
    scripts/with-tool.sh shellcheck -s sh res/shim.sh.tmpl res/notify-send.sh.tmpl

# Check spelling (typos)
[group('lint')]
typos:
    scripts/with-tool.sh typos

# Check files against .editorconfig (editorconfig-checker)
[group('lint')]
editorconfig:
    git ls-files -z | xargs -0 scripts/with-tool.sh editorconfig-checker

# Scan the git history for secrets (gitleaks)
[group('lint')]
gitleaks:
    scripts/with-tool.sh gitleaks git --redact --no-banner

# Check that every source file starts with its license identifier (SPDX)
[group('lint')]
spdx:
    scripts/check-spdx.sh

# Build and install for this distro and on the Windows PATH (the normal dev loop)
[group('dev')]
install: build
    {{ exe }} install --wsl "$WSL_DISTRO_NAME" --distro "$WSL_DISTRO_NAME" --user "$(id -un)" --add-to-path

# Remove the installation (keeps logs; `toastback uninstall --purge` removes those too)
[group('dev')]
uninstall:
    toastback uninstall

# Show every example notification
[group('try')]
demo:
    for f in examples/*.json; do toastback "$f"; sleep 1; done

# Recent toastback events
[group('try')]
log n="20":
    toastback log -n {{ n }}

# Check the installation (registration, notifications, WSL shim)
[group('try')]
doctor:
    toastback doctor

# Check winget, wingetcreate and the settings the other winget recipes need
[group('winget')]
winget-setup:
    scripts/winget.sh setup

# Render and validate the manifest of a published release
[group('winget')]
winget-manifest version:
    scripts/winget.sh manifest {{ version }}

# Install this build through winget from a local manifest, check it, uninstall it, then reinstall it as before
[group('winget')]
[confirm('This uninstalls toastback on this machine, tests winget, then reinstalls this build as it was installed. Continue? [y/N]')]
winget-test: build
    scripts/keep-install.sh save
    status=0; scripts/winget.sh test-local || status=$?; scripts/keep-install.sh restore {{ exe }}; exit "$status"

# The same with a published release, before submitting it
[group('winget')]
[confirm('This uninstalls toastback on this machine, tests winget, then reinstalls this build as it was installed. Continue? [y/N]')]
winget-test-release version: build
    scripts/keep-install.sh save
    status=0; scripts/winget.sh test-release {{ version }} || status=$?; scripts/keep-install.sh restore {{ exe }}; exit "$status"

# First submission only: open the PR that adds the package to microsoft/winget-pkgs
[group('winget')]
[confirm('Open a public pull request on microsoft/winget-pkgs? [y/N]')]
winget-submit version:
    scripts/winget.sh submit {{ version }}

# After each later release: open the PR that adds this version to microsoft/winget-pkgs
[group('winget')]
[confirm('Open a public pull request on microsoft/winget-pkgs? [y/N]')]
winget-update version:
    scripts/winget.sh update {{ version }}

# Step 1 of a release: on a new branch, bump Cargo.toml, date the changelog, push and open a PR
[group('release')]
[confirm('Create the release branch for this version, push it and open a PR? [y/N]')]
[positional-arguments]
bump version:
    #!/usr/bin/env bash
    set -euo pipefail
    test -z "$(git status --porcelain --untracked-files=no)" || { echo "working tree not clean"; exit 1; }
    git switch main
    git pull --ff-only
    scripts/bump.sh --check "$1" # before the branch exists, so a bad version leaves nothing behind
    git switch -c "release-v$1"
    scripts/bump.sh "$1"
    git commit -am "Release v$1"
    git push -u origin "release-v$1"
    gh pr create --title "Release v$1" --body "Bumps the version and dates the changelog. After merging: just release $1"

# Step 2, after the bump PR is merged: tag the bump commit on main and push the tag; the release workflow publishes it
[group('release')]
[confirm('Tag the release commit on main and push the tag? This publishes the release. [y/N]')]
[positional-arguments]
release version:
    #!/usr/bin/env bash
    set -euo pipefail
    v=$1
    [[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: just release X.Y.Z"; exit 1; }
    test -z "$(git status --porcelain --untracked-files=no)" || { echo "working tree not clean"; exit 1; }
    git switch main
    git pull --ff-only
    # the [package] version at a commit
    pkg_version() { git show "$1:Cargo.toml" | sed -n '/^\[package\]/,/^\[/ s/^version = "\(.*\)"/\1/p'; }
    [ "$(pkg_version HEAD)" = "$v" ] || { echo "main isn't at $v: merge the 'just bump' PR first"; exit 1; }
    grep -qF "## [$v] - " CHANGELOG.md || { echo "CHANGELOG.md has no [$v] section"; exit 1; }
    # The commit that set the version, not main's head: PRs merged after it wait for the next release.
    # Walk back through the commits that changed Cargo.toml while its package version is still $v.
    commit=
    while read -r c; do
        [ "$(pkg_version "$c")" = "$v" ] || break
        commit=$c
    done < <(git log --format=%H -- Cargo.toml)
    [ -n "$commit" ] || { echo "no commit sets version $v in Cargo.toml"; exit 1; }
    if [ "$commit" != "$(git rev-parse HEAD)" ]; then
        # the confirmation above was for main's head: ask again for the commit that gets the tag
        echo "the commit that set $v: $(git log -1 --format='%h %s' "$commit")"
        echo "the $(git rev-list --count "$commit..HEAD") commit(s) merged after it go into the next release"
        read -rp "Tag that commit as v$v and push the tag? [y/N] " answer
        [[ $answer == [yY]* ]] || { echo "not tagged"; exit 1; }
    fi
    git tag -a "v$v" -m "v$v" "$commit"
    git push origin "v$v"
    # the run for this tag; it can take a while to be queued
    run=
    for _ in $(seq 24); do
        run=$(gh run list --workflow release.yml --branch "v$v" --event push --limit 1 --json databaseId -q '.[0].databaseId') || run=
        [ -n "$run" ] && break
        sleep 5
    done
    [ -n "$run" ] || { echo "no release run for v$v yet: see https://github.com/gergodrazsdik/toastback/actions"; exit 1; }
    gh run watch "$run" --exit-status

# Apply the repository settings and rulesets to <owner/repo> (--no-required-checks on a new repo)
[group('maintainer')]
github-settings repo *flags:
    scripts/github-settings.sh {{ flags }} {{ repo }}

# Read the repository settings of <owner/repo> back and report differences
[group('maintainer')]
github-settings-check repo:
    scripts/github-settings.sh --check {{ repo }}

# Check that scoop works from WSL
[group('scoop')]
scoop-setup:
    scripts/scoop.sh setup

# Render the manifest of a published release for the bucket (dist/scoop/toastback.json), check it against Scoop's schema
[group('scoop')]
scoop-manifest version:
    scripts/scoop.sh manifest {{ version }}

# Install this build through scoop from a local manifest, update it, uninstall it, then reinstall it as before
[group('scoop')]
[confirm('This uninstalls toastback on this machine, tests scoop, then reinstalls this build as it was installed. Continue? [y/N]')]
scoop-test: build
    scripts/keep-install.sh save
    status=0; scripts/scoop.sh test-local || status=$?; scripts/keep-install.sh restore {{ exe }}; exit "$status"
