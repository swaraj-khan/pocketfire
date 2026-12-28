#!/bin/sh
# Adds a beta tester's GitHub avatar to the "Beta testers" wall in README.md and on the website
# (docs/index.html).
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
README_ENTRY="<a href=\"https://github.com/$USER_NAME\" title=\"@$USER_NAME\"><img src=\"https://github.com/$USER_NAME.png?size=96\" width=\"48\" height=\"48\" alt=\"@$USER_NAME\"></a>"
SITE_ENTRY="<a href=\"https://github.com/$USER_NAME\" title=\"@$USER_NAME\"><img src=\"https://github.com/$USER_NAME.png?size=96\" alt=\"@$USER_NAME\" loading=\"lazy\"></a>"

# add_to <file> <entry>: drops the "Your profile could be first" placeholder and adds the avatar just
# before the end marker, unless the person is already listed.
add_to() {
    file="$1"
    entry="$2"
    if grep -qi "href=\"https://github.com/$USER_NAME\" title=" "$file"; then
        echo "@$USER_NAME is already listed in $file."
        return
    fi
    awk -v entry="$entry" '
        /BETA-TESTERS:START/ { inside = 1; print; next }
        inside && /Your profile could be first/ { next }
        inside && /BETA-TESTERS:END/ { print entry; inside = 0 }
        { print }
    ' "$file" > "$file.tmp"
    mv "$file.tmp" "$file"
    echo "Added @$USER_NAME to $file."
}

# Check both files first, so a missing marker can't leave one list updated and the other not.
for file in README.md docs/index.html; do
    if ! grep -q 'BETA-TESTERS:END' "$file"; then
        echo "$file has no BETA-TESTERS markers." >&2
        exit 1
    fi
done

add_to README.md "$README_ENTRY"
add_to docs/index.html "$SITE_ENTRY"
