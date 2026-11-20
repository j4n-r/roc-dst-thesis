#!/usr/bin/env bash
# Downloads the review references into ../reference/. Rerun to refresh them.
set -euo pipefail

ref="$(cd "$(dirname "$0")/.." && pwd)/reference"
rm -rf "$ref"
mkdir -p "$ref/rust-style-guide"

curl -fsSL https://raw.githubusercontent.com/tigerbeetle/tigerbeetle/main/docs/TIGER_STYLE.md \
  -o "$ref/tiger-style.md"

curl -fsSL https://gist.githubusercontent.com/lukewilliamboswell/241a4e8adb7c89c7e0e02f1d303a8fa1/raw/style.md \
  -o "$ref/roc-style-luke-boswell.md"

curl -fsSL https://raw.githubusercontent.com/roc-lang/www.roc-lang.org/HEAD/website/content/tutorial/index.md \
  -o "$ref/roc-tutorial.md"

for page in README items statements expressions types advice cargo principles editions nightly; do
  curl -fsSL "https://raw.githubusercontent.com/rust-lang/rust/beta/src/doc/style-guide/src/$page.md" \
    -o "$ref/rust-style-guide/$page.md"
done

# Roc language reference (roc-lang.org/docs/main/langref).
tmp="$(mktemp -d)"
git clone -q --depth 1 --filter=blob:none --sparse https://github.com/roc-lang/roc "$tmp"
git -C "$tmp" sparse-checkout set docs/langref
cp -r "$tmp/docs/langref" "$ref/roc-langref"
rm -rf "$tmp"

mkdir -p "$ref/rust-api-guidelines"
for page in about checklist naming interoperability macros documentation predictability \
  flexibility type-safety dependability debuggability future-proofing necessities; do
  curl -fsSL "https://raw.githubusercontent.com/rust-lang/api-guidelines/HEAD/src/$page.md" \
    -o "$ref/rust-api-guidelines/$page.md"
done

# roc-lang/examples: every example's README and source, AllSyntax included.
tmp="$(mktemp -d)"
git clone -q --depth 1 --filter=blob:none --sparse https://github.com/roc-lang/examples "$tmp"
git -C "$tmp" sparse-checkout set examples
mkdir -p "$ref/roc-examples"
(cd "$tmp/examples" && find . -type f \( -name '*.md' -o -name '*.roc' \) -exec cp --parents {} "$ref/roc-examples/" \;)
rm -rf "$tmp"

date -u +%Y-%m-%d > "$ref/FETCHED"
