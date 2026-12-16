#!/usr/bin/env bash
set -euo pipefail

FEED_URL="https://api2.cursor.sh/updates/api/update/linux-x64/sand/0.0.0/00000000-0000-0000-0000-000000000000/stable"
PKGNAME="grok-bot"
DRY_RUN="${DRY_RUN:-false}"
BUILD_USER="${BUILD_USER:-}"

run_as_builder() {
    if [[ -n "$BUILD_USER" && "$(id -u)" -eq 0 ]]; then
        runuser -u "$BUILD_USER" -- "$@"
    else
        "$@"
    fi
}

echo "Fetching upstream update feed..."
FEED_JSON="$(curl -fsSL --retry 3 "$FEED_URL")"

NEW_VER="$(jq -r '.version // empty' <<< "$FEED_JSON")"
NEW_URL="$(jq -r '.url // empty' <<< "$FEED_JSON")"
NEW_COMMIT="$(sed -nE 's#.*/grokbot/stable/([0-9a-f]{40})/.*#\1#p' <<< "$NEW_URL")"

if [[ ! "$NEW_VER" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "Error: unexpected upstream version format: '${NEW_VER}'" >&2
    exit 1
fi

if [[ ! "$NEW_COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Error: could not extract 40-char commit hash from URL: '${NEW_URL}'" >&2
    exit 1
fi

CUR_VER="$(sed -nE 's/^pkgver=(.+)$/\1/p' PKGBUILD)"
CUR_PKGREL="$(sed -nE 's/^pkgrel=(.+)$/\1/p' PKGBUILD)"
CUR_COMMIT="$(sed -nE 's/^_commit=(.+)$/\1/p' PKGBUILD)"

echo "Current AUR : version=${CUR_VER}-${CUR_PKGREL} commit=${CUR_COMMIT}"
echo "Upstream    : version=${NEW_VER} commit=${NEW_COMMIT}"

if [[ "$NEW_VER" == "$CUR_VER" && "$NEW_COMMIT" == "$CUR_COMMIT" ]]; then
    echo "Package is already up to date. Nothing to do."
    exit 0
fi

CMP="$(vercmp "$NEW_VER" "$CUR_VER")"
if (( CMP < 0 )); then
    echo "Warning: upstream version (${NEW_VER}) is older than current pkgver (${CUR_VER}). Skipping downgrade."
    exit 0
elif (( CMP == 0 )); then
    NEW_PKGREL="$((CUR_PKGREL + 1))"
else
    NEW_PKGREL="1"
fi

DEB_NAME_X64="${PKGNAME}_${NEW_VER}_amd64.deb"
DEB_URL_X64="https://downloads.cursor.com/grokbot/stable/${NEW_COMMIT}/linux/x64/${DEB_NAME_X64}"
DEB_NAME_ARM64="${PKGNAME}_${NEW_VER}_arm64.deb"
DEB_URL_ARM64="https://downloads.cursor.com/grokbot/stable/${NEW_COMMIT}/linux/arm64/${DEB_NAME_ARM64}"

echo "Downloading ${DEB_URL_X64}..."
curl -fsSL --retry 3 -o "$DEB_NAME_X64" "$DEB_URL_X64"
DEB_SHA256_X64="$(sha256sum "$DEB_NAME_X64" | awk '{print $1}')"
echo "Computed x86_64 sha256 : ${DEB_SHA256_X64}"

echo "Downloading ${DEB_URL_ARM64}..."
curl -fsSL --retry 3 -o "$DEB_NAME_ARM64" "$DEB_URL_ARM64"
DEB_SHA256_ARM64="$(sha256sum "$DEB_NAME_ARM64" | awk '{print $1}')"
echo "Computed aarch64 sha256: ${DEB_SHA256_ARM64}"

sed -i -E "s/^pkgver=.+$/pkgver=${NEW_VER}/" PKGBUILD
sed -i -E "s/^pkgrel=.+$/pkgrel=${NEW_PKGREL}/" PKGBUILD
sed -i -E "s/^_commit=.+$/_commit=${NEW_COMMIT}/" PKGBUILD
sed -i -E "s/^sha256sums_x86_64=\('[0-9a-f]{64}'\)/sha256sums_x86_64=('${DEB_SHA256_X64}')/" PKGBUILD
sed -i -E "s/^sha256sums_aarch64=\('[0-9a-f]{64}'\)/sha256sums_aarch64=('${DEB_SHA256_ARM64}')/" PKGBUILD

if ! grep -q "$DEB_SHA256_X64" PKGBUILD || ! grep -q "$DEB_SHA256_ARM64" PKGBUILD; then
    echo "Error: failed to update sha256sums in PKGBUILD" >&2
    exit 1
fi

if [[ -n "$BUILD_USER" && "$(id -u)" -eq 0 ]]; then
    chown -R "${BUILD_USER}:${BUILD_USER}" .
    git config --global --add safe.directory "$PWD"
fi

echo "Regenerating .SRCINFO..."
run_as_builder makepkg --printsrcinfo > .SRCINFO

echo "Verifying package build..."
run_as_builder makepkg --nodeps --clean --noconfirm

rm -f -- *.deb *.pkg.tar.*

echo "Diff:"
git diff -- PKGBUILD .SRCINFO

if [[ "$DRY_RUN" == "true" ]]; then
    echo "DRY_RUN=true; skipping commit and push."
    exit 0
fi

git add PKGBUILD .SRCINFO
git commit -m "Update to ${NEW_VER}"
git push origin HEAD:master
if [[ -n "${UPDATED_VERSION_FILE:-}" ]]; then
    printf '%s-%s\n' "${NEW_VER}" "${NEW_PKGREL}" > "$UPDATED_VERSION_FILE"
fi
echo "Successfully pushed ${PKGNAME} ${NEW_VER}-${NEW_PKGREL} to AUR."
