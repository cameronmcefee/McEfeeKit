#!/bin/bash
# Copies mcefeekit-js's conformance pair at a tag into the test target, so the tests run offline and a bump is a
# reviewed diff. Usage: bin/update-conformance.sh <tag>
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "Usage: bin/update-conformance.sh <tag>, for example v1.0.1" >&2
  exit 64
fi

TAG="$1"
REPO="cameronmcefee/mcefeekit-js"
DESTINATION="$(cd "$(dirname "$0")/.." && pwd)/Tests/McEfeeKitPersistenceTests/Conformance"

# An annotated tag's own object isn't a commit, so ask for the commit the tag resolves to.
COMMIT="$(gh api "repos/$REPO/commits/$TAG" --jq .sha)"

mkdir -p "$DESTINATION"
for FILE in input.json canonical.json; do
  gh api "repos/$REPO/contents/conformance/$FILE?ref=$TAG" --jq .content | base64 --decode > "$DESTINATION/$FILE.new"
  mv "$DESTINATION/$FILE.new" "$DESTINATION/$FILE"
done

printf '%s\n%s\n' "$TAG" "$COMMIT" > "$DESTINATION/SOURCE"
echo "Copied $REPO conformance files at $TAG ($COMMIT) into $DESTINATION"
