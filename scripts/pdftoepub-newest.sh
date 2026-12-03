#!/bin/sh
# The newest release of Marqius PDF to EPUB (marqius-pdftoepub) that this repository has published:
# its GitHub releases are tagged pdftoepub-<tag>, made by scripts/build-pdftoepub.sh from the release
# <tag> of marqiushq/marqius-pdftoepub. The repositories serve the newest one alone, beside
# marqius-wkhtmltopdf's, byte for byte as first published; the packages of earlier ones stay
# downloadable from their own releases here.
#
#   scripts/pdftoepub-newest.sh          prints its tag, such as v0.1.0-beta.1 (nothing if none yet)
#   scripts/pdftoepub-newest.sh DIR      also downloads its six packages into DIR, each checked
#                                        against its SHA256SUMS
#
# Newest is by version: a preview sorts before its full release (v0.1.0-beta.1 before v0.1.0).
# Needs gh, signed in (GH_TOKEN in the workflow), GNU sort and sha256sum.
set -eu
[ $# -le 1 ] || { echo "usage: $0 [DIR]" >&2; exit 2; }
tag="$(gh release list --limit 1000 --exclude-drafts --json tagName --jq '.[].tagName' \
    | sed -n 's/^pdftoepub-\(v[0-9].*\)$/\1/p' | sed 's/-/~/' | sort -V | tail -n 1 | sed 's/~/-/')"
[ -n "$tag" ] || exit 0
if [ $# -eq 1 ]; then
    mkdir -p "$1"
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT INT TERM
    gh release download "pdftoepub-$tag" --dir "$work" --pattern 'marqius-pdftoepub*.deb' \
        --pattern 'marqius-pdftoepub*.rpm' --pattern 'marqius-pdftoepub*.apk' --pattern SHA256SUMS
    (cd "$work" && sha256sum --ignore-missing --quiet -c SHA256SUMS)
    n="$(ls "$work" | grep -cE '\.(deb|rpm|apk)$' || true)"
    listed="$(grep -cE '\.(deb|rpm|apk)$' "$work/SHA256SUMS" || true)"
    [ "$n" = 6 ] && [ "$listed" = 6 ] \
        || { echo "release pdftoepub-$tag has $n packages; its SHA256SUMS lists $listed, and six are expected" >&2; exit 1; }
    mv "$work"/*.deb "$work"/*.rpm "$work"/*.apk "$1/"
    echo "Marqius PDF to EPUB ${tag#v}: its six packages, $(du -cm "$1"/marqius-pdftoepub* | tail -n 1 | cut -f1) MB" >&2
fi
echo "$tag"
