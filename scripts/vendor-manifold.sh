#!/bin/sh
# Rebuilds ThirdParty/manifold from the pinned Manifold tag, or with --check compares it with that tag.
set -eu
TAG=v4.0.0
COMMIT=2800e3b453e4c16b4c28530d8cdaa6451d423369
URL=https://github.com/elalish/manifold.git

cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$TAG" "$URL" "$TMP/upstream"
GOT=$(git -C "$TMP/upstream" rev-parse HEAD)
if [ "$GOT" != "$COMMIT" ]; then
  echo "Manifold $TAG is $GOT, expected $COMMIT" >&2
  exit 1
fi

NEW=$TMP/manifold
mkdir -p "$NEW/bindings"
cp -R "$TMP/upstream/src" "$TMP/upstream/include" "$NEW/"
cp -R "$TMP/upstream/bindings/c" "$NEW/bindings/"
cp "$TMP/upstream/LICENSE" "$TMP/upstream/AUTHORS" "$NEW/"
rm "$NEW/src/CMakeLists.txt" "$NEW/bindings/c/CMakeLists.txt"
# The one generated file: Manifold's CMake build fills in this template.
sed -e 's/@MANIFOLD_VERSION_MAJOR@/4/' -e 's/@MANIFOLD_VERSION_MINOR@/0/' -e 's/@MANIFOLD_VERSION_PATCH@/0/' \
  -e 's/@MANIFOLD_VERSION@@MANIFOLD_VERSION_SUFFIX@/4.0.0/' \
  "$TMP/upstream/cmake/version.h.in" > "$NEW/include/manifold/version.h"

if [ "${1:-}" = "--check" ]; then
  diff -r "$NEW" ThirdParty/manifold
  echo "ThirdParty/manifold matches Manifold $TAG ($COMMIT)"
else
  rm -rf ThirdParty/manifold
  mkdir -p ThirdParty
  cp -R "$NEW" ThirdParty/manifold
fi
