#!/bin/sh
# Lets this Mac run one TestFlight upload instead of waiting for a GitHub-hosted Mac.
#
# It registers this Mac as an *ephemeral* GitHub Actions runner labelled `pocketfire-mac`: the runner
# takes one job, then unregisters itself. Jobs only go to it while the repository variable
# TESTFLIGHT_RUNNER is `pocketfire-mac` (see RELEASING.md).
#
# Needs: the GitHub CLI signed in with admin access to the repo (`gh auth status`), and Xcode 27
# selected (`xcode-select -p`). The job uses the App Store Connect API key from the repo secrets, so
# nothing else needs to be set up here.
#
# Usage: scripts/self-hosted-runner.sh     (leave it running until the upload finishes)
set -eu

REPO="swaraj-khan/pocketfire"
LABEL="pocketfire-mac"
RUNNER_DIR="$HOME/.pocketfire-runner"

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo "This script is for Apple silicon Macs." >&2
    exit 1
fi
if ! xcodebuild -version 2>/dev/null | head -1 | grep -q '^Xcode 27\.'; then
    echo "Select Xcode 27 first: sudo xcode-select -s /Applications/Xcode.app" >&2
    exit 1
fi
gh auth status >/dev/null 2>&1 || { echo "Sign in to the GitHub CLI first: gh auth login" >&2; exit 1; }

# Download the latest runner once, and check it against the checksum GitHub publishes with it.
if [ ! -x "$RUNNER_DIR/run.sh" ]; then
    version=$(gh api repos/actions/runner/releases/latest --jq '.tag_name' | sed 's/^v//')
    package="actions-runner-osx-arm64-$version.tar.gz"
    expected=$(gh api repos/actions/runner/releases/latest --jq '.body' \
        | sed -n 's/.*<!-- BEGIN SHA osx-arm64 -->\([0-9a-f]*\)<!-- END SHA osx-arm64 -->.*/\1/p')
    mkdir -p "$RUNNER_DIR"
    echo "Downloading the GitHub Actions runner $version…"
    curl -fsSL -o "$RUNNER_DIR/$package" "https://github.com/actions/runner/releases/download/v$version/$package"
    actual=$(shasum -a 256 "$RUNNER_DIR/$package" | cut -d ' ' -f 1)
    if [ -z "$expected" ] || [ "$actual" != "$expected" ]; then
        echo "The runner download doesn't match its published checksum. Not installing it." >&2
        rm -f "$RUNNER_DIR/$package"
        exit 1
    fi
    tar -xzf "$RUNNER_DIR/$package" -C "$RUNNER_DIR"
    rm -f "$RUNNER_DIR/$package"
fi

cd "$RUNNER_DIR"
# A runner left over from an earlier run that never got a job is replaced.
if [ -f .runner ]; then
    ./config.sh remove --token "$(gh api -X POST "repos/$REPO/actions/runners/remove-token" --jq .token)" >/dev/null || true
fi
./config.sh --unattended --ephemeral --replace \
    --url "https://github.com/$REPO" \
    --token "$(gh api -X POST "repos/$REPO/actions/runners/registration-token" --jq .token)" \
    --name "$(scutil --get LocalHostName)-pocketfire" \
    --labels "$LABEL" \
    --work "_work"

echo
echo "Waiting for a TestFlight job. Push a version tag, or run the workflow from the Actions tab."
echo "Make sure the repository variable TESTFLIGHT_RUNNER is set to $LABEL."
echo "The runner stops by itself after one job. Press Ctrl-C to stop it sooner."
./run.sh
