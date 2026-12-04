#!/bin/sh
# The newest release of Marqius PDF to EPUB (marqius-pdftoepub) that this repository has published:
# its GitHub releases are tagged pdftoepub-<tag>, made by scripts/build-pdftoepub.sh from the release
# <tag> of marqiushq/marqius-pdftoepub. The repositories serve the newest one alone, beside
# marqius-wkhtmltopdf's, byte for byte as first published; the packages of earlier ones stay
# downloadable from their own releases here.
#
#   scripts/pdftoepub-newest.sh              prints its tag, such as v0.1.0-beta.1 (nothing if none yet)
#   scripts/pdftoepub-newest.sh DIR [TAG]    also downloads its six packages into DIR (with TAG, that
#                                            release's instead), each checked against its SHA256SUMS
#
# GitHub keeps no "~" in a file's name: marqius-pdftoepub_0.1.0~beta.1-1_amd64.deb is stored as
# marqius-pdftoepub_0.1.0.beta.1-1_amd64.deb. Each package gets back the name its SHA256SUMS lists,
# the name the repositories serve it under, and all six must then match it.
#
# Newest is by version: a preview sorts before its full release (v0.1.0-beta.1 before v0.1.0).
# Needs gh, signed in (GH_TOKEN in the workflow), GNU sort and sha256sum.
set -eu
[ $# -le 2 ] || { echo "usage: $0 [DIR [TAG]]" >&2; exit 2; }
if [ $# -eq 2 ]; then
    tag="$2"
else
    tag="$(gh release list --limit 1000 --exclude-drafts --json tagName --jq '.[].tagName' \
        | sed -n 's/^pdftoepub-\(v[0-9].*\)$/\1/p' | sed 's/-/~/' | sort -V | tail -n 1 | sed 's/~/-/')"
    [ -n "$tag" ] || exit 0
fi
if [ $# -ge 1 ]; then
    mkdir -p "$1"
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT INT TERM
    gh release download "pdftoepub-$tag" --dir "$work" --pattern 'marqius-pdftoepub*.deb' \
        --pattern 'marqius-pdftoepub*.rpm' --pattern 'marqius-pdftoepub*.apk' --pattern SHA256SUMS
    grep -E '\.(deb|rpm|apk)$' "$work/SHA256SUMS" | sed 's/ \*/  /' > "$work/packages.sums" || true
    listed="$(wc -l < "$work/packages.sums" | tr -d ' ')"
    [ "$listed" = 6 ] || { echo "the SHA256SUMS of release pdftoepub-$tag lists $listed packages, not six" >&2; exit 1; }
    for name in $(awk '{ print $2 }' "$work/packages.sums"); do
        stored="$(echo "$name" | tr '~' '.')"
        if [ ! -e "$work/$name" ] && [ -e "$work/$stored" ]; then mv "$work/$stored" "$work/$name"; fi
    done
    (cd "$work" && sha256sum --quiet -c packages.sums) \
        || { echo "the packages of release pdftoepub-$tag do not match its SHA256SUMS" >&2; exit 1; }
    held="$(ls "$work" | grep -cE '\.(deb|rpm|apk)$' || true)"
    [ "$held" = 6 ] || { echo "release pdftoepub-$tag holds $held packages; its SHA256SUMS lists six" >&2; exit 1; }
    for name in $(awk '{ print $2 }' "$work/packages.sums"); do mv "$work/$name" "$1/"; done
    echo "Marqius PDF to EPUB ${tag#v}: its six packages, each matching its SHA256SUMS" >&2
fi
echo "$tag"
