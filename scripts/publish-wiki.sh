#!/usr/bin/env bash
# Publish the Markdown pages in wiki/ to the GitHub wiki repository.
#
# The wiki must already be enabled for the repository and have at least one
# page, otherwise the .wiki.git remote does not exist yet. Override the target
# with WIKI_REMOTE when the origin remote is not the wiki's parent repository:
#
#   WIKI_REMOTE=git@github.com:USER/REPO.wiki.git ./scripts/publish-wiki.sh
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_DIR="$ROOT_DIR/wiki"

if [[ ! -f "$SOURCE_DIR/Home.md" ]]; then
  echo "Missing $SOURCE_DIR/Home.md" >&2
  exit 1
fi

if [[ -z "${WIKI_REMOTE:-}" ]]; then
  origin="$(git -C "$ROOT_DIR" remote get-url origin)"
  WIKI_REMOTE="${origin%.git}.wiki.git"
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/matrix-wiki.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

if ! git clone --depth 1 "$WIKI_REMOTE" "$tmp/wiki"; then
  cat >&2 <<EOF

Could not clone $WIKI_REMOTE.

Enable the wiki in the GitHub repository settings and create the first page
in the web UI, then run this script again. To publish somewhere else:

  WIKI_REMOTE=git@github.com:USER/REPO.wiki.git ./scripts/publish-wiki.sh
EOF
  exit 1
fi

# Copy every page. Pages that only exist in the wiki are left untouched.
cp "$SOURCE_DIR"/*.md "$tmp/wiki/"

git -C "$tmp/wiki" add --all
if git -C "$tmp/wiki" diff --cached --quiet; then
  echo "Wiki is already up to date."
  exit 0
fi

git -C "$tmp/wiki" commit -m "Update wiki from $(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo local)"
git -C "$tmp/wiki" push

echo "Published $(find "$SOURCE_DIR" -maxdepth 1 -name '*.md' | wc -l) pages to $WIKI_REMOTE"
