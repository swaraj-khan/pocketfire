#!/bin/sh
# Adds a beta tester's GitHub avatar to the "Beta testers" wall in README.md.
#
# Only add people who asked to be listed. Just their public GitHub avatar and username are shown.
#
# Usage: scripts/add-beta-tester.sh <github-username>
set -eu
cd "$(dirname "$0")/.."

USER_NAME="${1:-}"
USER_NAME="${USER_NAME#@}"
if [ -z "$USER_NAME" ]; then
    echo "Usage: scripts/add-beta-tester.sh <github-username>" >&2
    exit 1
fi
# GitHub usernames: letters, digits and single hyphens, up to 39 characters, not starting with a hyphen.
if ! printf '%s' "$USER_NAME" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9]|-[A-Za-z0-9]){0,38}$'; then
    echo "\"$USER_NAME\" isn't a valid GitHub username." >&2
    exit 1
fi
if ! grep -q 'BETA-TESTERS:END' README.md; then
    echo "README.md has no BETA-TESTERS markers." >&2
    exit 1
fi
if grep -qi "href=\"https://github.com/$USER_NAME\" title=" README.md; then
    echo "@$USER_NAME is already listed."
    exit 0
fi

ENTRY="<a href=\"https://github.com/$USER_NAME\" title=\"@$USER_NAME\"><img src=\"https://github.com/$USER_NAME.png?size=96\" width=\"48\" height=\"48\" alt=\"@$USER_NAME\"></a>"

# Drop the "Your profile could be first" placeholder, then add the avatar just before the end marker.
awk -v entry="$ENTRY" '
    /BETA-TESTERS:START/ { inside = 1; print; next }
    inside && /Your profile could be first/ { next }
    inside && /BETA-TESTERS:END/ { print entry; inside = 0 }
    { print }
' README.md > README.md.tmp
mv README.md.tmp README.md
echo "Added @$USER_NAME to the beta testers in README.md."
