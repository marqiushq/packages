#!/bin/sh
# Builds the six packages of one release of Marqius PDF to EPUB (the package marqius-pdftoepub, the
# command pdftoepub) from its GitHub release, for the same repositories as marqius-wkhtmltopdf:
#
#   .deb  amd64, arm64      .rpm  x86_64, aarch64      .apk  x86_64, aarch64
#
#   scripts/build-pdftoepub.sh TAG OUT
#
# TAG is the release's tag in marqiushq/marqius-pdftoepub, such as v0.1.0-beta.1. Its two static
# Linux programs are downloaded and used only if they match the release's SHA256SUMS and GitHub's
# build provenance shows that marqiushq/marqius-pdftoepub's release workflow made them. Each package
# (package/pdftoepub/nfpm.yaml) installs /usr/bin/pdftoepub and depends on nothing. They are signed
# as marqius-wkhtmltopdf's are, with the keys named as for build-packages.sh: each .rpm with rpmsign
# (MARQIUS_GPG_PRIVATE), each .apk by nfpm (MARQIUS_APK_PRIVATE, MARQIUS_APK_KEY_NAME).
#
# OUT (new or empty) receives the six packages and SHA256SUMS, which lists the two programs and the
# six packages, signed with the package key as SHA256SUMS.asc: the files of this repository's
# release pdftoepub-TAG. The files inside the packages are dated when TAG was published. The package
# revision is REVISION (default 1).
#
# Needs gh (signed in; GH_TOKEN in the workflow) and Docker.
set -eu
REPO=marqiushq/marqius-pdftoepub
SIGNER="$REPO/.github/workflows/release.yml"
X86=marqius-pdftoepub-linux-x86_64
ARM=marqius-pdftoepub-linux-arm64
NFPM_IMAGE="ghcr.io/goreleaser/nfpm:v2.49.0@sha256:9ea46a59c4d055ef7071b22f3520b53e8dad98e18043b2f881b53bd7ffec634e"

[ $# -eq 2 ] || { echo "usage: $0 TAG OUT" >&2; exit 2; }
tag="$1"
version="${tag#v}"
revision="${REVISION:-1}"
echo "$tag" | grep -Eqx 'v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?' \
    || { echo "not a release tag of $REPO: $tag (such as v0.1.0-beta.1)" >&2; exit 2; }
case "$revision" in ''|*[!0-9]*) echo "not a revision: $revision" >&2; exit 2 ;; esac
# each format's form of the version, so that the full release sorts after its previews:
# 0.1.0-beta.1 is 0.1.0~beta.1 for Debian and RPM, 0.1.0_beta1 for Alpine
case "$version" in
    *-*)
        pre="${version#*-}"
        echo "$pre" | grep -Eqx '(alpha|beta|pre|rc)\.?[0-9]*' \
            || { echo "Alpine has no form for the pre-release $pre (alpha, beta, pre or rc, and a number)" >&2; exit 2; }
        deb_version="${version%%-*}~$pre"
        apk_version="${version%%-*}_$(echo "$pre" | tr -d .)" ;;
    *) deb_version="$version"; apk_version="$version" ;;
esac
if [ -e "$2" ] && [ -n "$(ls -A "$2")" ]; then echo "$2 is not empty" >&2; exit 2; fi
mkdir -p "$2"
out="$(cd "$2" && pwd)"
here="$(cd "$(dirname "$0")/.." && pwd)"
for f in "$MARQIUS_GPG_PRIVATE" "$MARQIUS_APK_PRIVATE"; do
    [ -s "$f" ] || { echo "missing signing key: $f" >&2; exit 2; }
done
case "$MARQIUS_APK_KEY_NAME" in *.rsa.pub) ;; *) echo "MARQIUS_APK_KEY_NAME must end in .rsa.pub" >&2; exit 2 ;; esac

"$here/scripts/tools.sh" >/dev/null

work="$(mktemp -d "${TMPDIR:-/tmp}/marqius-pdftoepub.XXXXXX")"
trap 'rm -rf "$work"' EXIT INT TERM
mkdir -p "$work/release" "$work/packages" "$work/keys"
cp "$MARQIUS_GPG_PRIVATE" "$work/keys/gpg.asc"
cp "$MARQIUS_APK_PRIVATE" "$work/keys/apk.rsa"
chmod 600 "$work/keys/"*
sum() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# ---- the release's two Linux programs, each checked against its SHA256SUMS and its provenance
gh release download "$tag" --repo "$REPO" --dir "$work/release" --pattern "$X86" --pattern "$ARM" --pattern SHA256SUMS
for p in "$X86" "$ARM"; do
    want="$(awk -v n="$p" '$2 == n || $2 == "*" n { print $1 }' "$work/release/SHA256SUMS")"
    got="$(sum "$work/release/$p" | cut -d' ' -f1)"
    [ -n "$want" ] && [ "$got" = "$want" ] \
        || { echo "$p does not match the SHA256SUMS of $REPO $tag; nothing is built" >&2; exit 1; }
    gh attestation verify "$work/release/$p" --repo "$REPO" --signer-workflow "$SIGNER" >/dev/null \
        || { echo "$p has no build provenance from $SIGNER; nothing is built" >&2; exit 1; }
    echo "$p $version: $got, its provenance checked"
done

# ---- the packages, their files dated when the release was published
published="$(gh release view "$tag" --repo "$REPO" --json publishedAt \
    --jq '.publishedAt | fromdateiso8601 | "\(.)|\(todate)|\(strftime("%a, %d %b %Y %H:%M:%S +0000"))"')"
IFS='|' read -r epoch mtime changed <<EOF
$published
EOF
# Debian wants the packaging's own changelog beside the copyright file
{
    printf 'marqius-pdftoepub (%s-%s) stable; urgency=medium\n\n' "$deb_version" "$revision"
    printf "  * Marqius PDF to EPUB %s, packaged from the release's Linux program.\n" "$version"
    printf '    https://github.com/%s/releases/tag/%s\n\n' "$REPO" "$tag"
    printf ' -- Simple AI LLC <hello@marqius.com>  %s\n' "$changed"
} | gzip -9n > "$work/changelog.Debian.gz"

for arch in amd64 arm64; do
    case "$arch" in
        amd64) program="$X86" ;;
        arm64) program="$ARM" ;;
    esac
    for format in deb rpm apk; do
        v="$deb_version"; [ "$format" = apk ] && v="$apk_version"
        sed -e "s|\${ARCH}|$arch|g" -e "s|\${VERSION}|$v|g" -e "s|\${REVISION}|$revision|g" \
            -e "s|\${MTIME}|$mtime|g" -e "s|\${BUILD}|/work/release/$program|g" \
            -e "s|\${CHANGELOG}|/work/changelog.Debian.gz|g" \
            -e "s|\${APK_KEY_FILE}|/work/keys/apk.rsa|g" -e "s|\${APK_KEY_NAME}|${MARQIUS_APK_KEY_NAME%.rsa.pub}|g" \
            "$here/package/pdftoepub/nfpm.yaml" > "$work/filled.yaml"
        if grep -n '^[^#]*\${' "$work/filled.yaml" >&2; then echo "a value above was not filled in" >&2; exit 1; fi
        # the description's first line is the summary: Debian shows it above the rest; an .rpm has
        # it as rpm.summary; apk keeps one "key = value" a line in .PKGINFO, so the summary alone
        awk -v format="$format" '
            /^description: [|]-$/ {
                getline summary; sub(/^ +/, "", summary); block = 1
                if (format == "apk") print "description: \"" summary "\""
                else { print; if (format == "deb") print "  " summary }
                next
            }
            block && /^[^ ]/ { block = 0 }
            block && format == "apk" { next }
            { print }' "$work/filled.yaml" > "$work/nfpm-$arch-$format.yaml"
        docker run --rm --user "$(id -u):$(id -g)" -e SOURCE_DATE_EPOCH="$epoch" \
            -v "$here:/src:ro" -v "$work:/work:ro" -v "$work/packages:/out" -w /src \
            "$NFPM_IMAGE" package --config "/work/nfpm-$arch-$format.yaml" --packager "$format" --target /out/ >/dev/null
    done
done
# Alpine finds a package in its repository by <name>-<version>.apk, in a folder per architecture
# (nfpm names it marqius-pdftoepub_<version>_<arch>.apk, and the version may hold an underscore)
for arch in x86_64 aarch64; do
    for apk in "$work/packages"/marqius-pdftoepub_*_"$arch".apk; do
        [ -e "$apk" ] || continue
        v="${apk##*/marqius-pdftoepub_}"; v="${v%_"$arch".apk}"
        mv "$apk" "$work/packages/marqius-pdftoepub-$v.$arch.apk"
    done
done

# ---- each .rpm signed with rpmsign, each .apk checked against the package key alone, as apk
# will check it on a customer's machine
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$here/scripts:/scripts:ro" -v "$work/keys:/keys:ro" -v "$work/packages:/out" \
    marqius-packages-repo-tools sh /scripts/in/sign-rpms.sh
docker run --rm -e APK_KEY_NAME="$MARQIUS_APK_KEY_NAME" -v "$work/keys:/keys:ro" -v "$work/packages:/p:ro" \
    marqius-packages-apk-tools sh -c '
        set -eu
        openssl rsa -in /keys/apk.rsa -pubout -out "/etc/apk/keys/$APK_KEY_NAME" 2>/dev/null
        for apk in /p/*.apk; do
            apk verify "$apk" >/dev/null 2>&1 || { echo "not signed with the package key: $apk" >&2; exit 1; }
        done'
names="$(ls "$work/packages")"
for ext in deb rpm apk; do
    [ "$(echo "$names" | grep -c "^marqius-pdftoepub[-_].*\.$ext\$")" = 2 ] \
        || { echo "expected two .$ext packages, found: $names" >&2; exit 1; }
done
[ "$(echo "$names" | wc -l | tr -d ' ')" = 6 ] || { echo "expected six packages, found: $names" >&2; exit 1; }

# ---- SHA256SUMS: the two programs and the six packages, signed with the package key
{
    (cd "$work/release" && sum "$ARM" "$X86")
    (cd "$work/packages" && sum $(ls | sort))
} > "$out/SHA256SUMS"
cp "$work/packages"/* "$out/"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$here/scripts:/scripts:ro" -v "$work/keys:/keys:ro" -v "$out:/out" \
    marqius-packages-repo-tools sh -c '
        set -eu
        . /scripts/in/gpg-key.sh
        gpg_sign --detach-sign --armor -o /out/SHA256SUMS.asc /out/SHA256SUMS
        check="$(mktemp -d)"
        gpg --batch --armor --export "$FPR" > "$check/key.asc"
        gpg --batch --quiet --homedir "$check" --import "$check/key.asc" 2>/dev/null
        gpg --batch --quiet --homedir "$check" --verify /out/SHA256SUMS.asc /out/SHA256SUMS 2>/dev/null'
cat "$out/SHA256SUMS"
