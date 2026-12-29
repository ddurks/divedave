#!/usr/bin/env bash
#
# Copy divedave-web into an output folder, tagging every script URL with a
# version. Scripts are served with a year-long immutable cache, so a release
# only reaches returning players if each module's URL changes. All modules get
# the same tag: mixed tags would load GameState twice, as separate singletons.
# CloudFront keys its cache on ?v= through the divedave-script-version policy.
#
# Usage: tools/build-web.sh <new-output-dir> <version>
set -euo pipefail

OUT="$1"
VERSION="$2"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/divedave-web"

mkdir "$OUT"
rsync -a --exclude node_modules --exclude .DS_Store "$SRC/" "$OUT/"

find "$OUT/src" -name '*.js' -exec \
  perl -pi -e 's{(from\s+"\.{1,2}/[^"?]+\.js)"}{$1?v='"$VERSION"'"}g' {} +
perl -pi -e 's{(src="src/[^"?]+\.js)"}{$1?v='"$VERSION"'"}g' "$OUT/index.html"
