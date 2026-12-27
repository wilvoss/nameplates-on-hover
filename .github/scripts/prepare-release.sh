#!/usr/bin/env bash
# Stops a release that isn't ready, then leaves only its own entry in CHANGELOG.md (in the workflow's copy).
# Needs TAG. CF_TOKEN_SET is "true" once the repo has the CF_API_TOKEN secret.
set -euo pipefail

toc=NameplatesOnHover/NameplatesOnHover.toc
fail() { echo "::error::$1"; exit 1; }

version=$(sed -n 's/^## Version:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$toc")
[ "$TAG" = "$version" ] || fail "The tag is $TAG, but the add-on's version is $version."
grep -qE '^## X-Curse-Project-ID: *[0-9]+' "$toc" || fail "The .toc has no X-Curse-Project-ID, so there's nowhere to upload to."
[ "${CF_TOKEN_SET:-}" = "true" ] || fail "The repo has no CF_API_TOKEN secret, so CurseForge would refuse the upload."

entry=$(awk -v heading="## $version " 'index($0, heading) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md)
[ -n "${entry//[[:space:]]/}" ] || fail "CHANGELOG.md has no entry for $version."
printf '%s\n' "$entry" | sed '/./,$!d' > CHANGELOG.md
echo "Releasing $version with this changelog:"
cat CHANGELOG.md
