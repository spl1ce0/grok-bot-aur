# grok-bot-aur

Automated GitHub Actions updater for the [`grok-bot`](https://aur.archlinux.org/packages/grok-bot) AUR package.

## How it works

Every 30 minutes (or on manual dispatch), `.github/workflows/update-aur.yml`:

1. Clones `grok-bot` directly from the AUR (so the AUR remains the single source of truth).
2. Queries the upstream update feed for the latest stable version and commit hash.
3. If a newer version is available:
   - Downloads the `amd64` and `arm64` `.deb` packages and computes their SHA-256 checksums.
   - Updates `PKGBUILD` and regenerates `.SRCINFO` via `makepkg --printsrcinfo`.
   - Runs `makepkg --nodeps --clean` to verify the package extracts and packages cleanly.
   - Commits and pushes the update to the AUR.

## Setup

1. Add the dedicated CI SSH public key to your AUR account at <https://aur.archlinux.org/account/spl1ce0/edit/>.
2. Store the corresponding private key in this repository's Actions secrets as `AUR_SSH_PRIVATE_KEY`.
