#!/bin/sh
# Techbox installer for Techfolk staff. Fetches the current release from the
# private Techfolk bucket using your own Google identity, verifies it, and
# installs it under ~/.local/share/techbox. No GitHub access is required.
#
#   curl -fsSL https://raw.githubusercontent.com/Techfolk-AS/homebrew-tap/main/dist/install.sh | sh
#   curl -fsSL .../install.sh | sh -s -- --vertex    # EU-only default instead
#
# Prerequisites: macOS, Google Cloud CLI signed in as your techfolk.no
# account, Node.js 22.19+, Docker Desktop or Colima for the first launch.
set -eu

bucket=techfolk-techbox-dist
app_root="$HOME/.local/share/techbox"
app_dir="$app_root/app"
link="$HOME/.local/bin/techbox"
raw_base="https://raw.githubusercontent.com/Techfolk-AS/homebrew-tap/main"

flag=''
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != --vertex ] && [ "$1" != --managed ]; }; then
  echo "Usage: install.sh [--vertex|--managed]" >&2
  exit 1
fi
[ "$#" -eq 1 ] && flag="$1"

if [ "$(uname -s)" != Darwin ]; then
  echo 'Techbox targets macOS.' >&2
  exit 1
fi

if ! command -v gcloud >/dev/null 2>&1; then
  echo 'Google Cloud CLI is required to download Techbox.' >&2
  echo 'Install it with: brew install --cask gcloud-cli' >&2
  echo 'Then sign in with: gcloud auth login' >&2
  exit 1
fi

# The company bucket only serves techfolk.no Google accounts. A billing
# project keeps gcloud from probing for one on first use.
manifest="$(CLOUDSDK_CORE_PROJECT=techfolk-techbox gcloud storage cat "gs://$bucket/dist/latest.json" 2>/dev/null)" \
  || { echo 'Could not read the Techbox release manifest.' >&2
       echo 'Sign in with: gcloud auth login' >&2
       exit 1; }

version="$(printf '%s' "$manifest" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
sha="$(printf '%s' "$manifest" | sed -n 's/.*"sha256"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
tarball="$(printf '%s' "$manifest" | sed -n 's/.*"tarball"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
case "$version" in *[!0-9.]|'') echo 'Invalid release manifest.' >&2; exit 1;; esac
case "$sha" in *[!0-9a-f]*) echo 'Invalid release manifest.' >&2; exit 1;; esac
case "$tarball" in *[!A-Za-z0-9._-]*|*..*|.*|'') echo 'Invalid release manifest.' >&2; exit 1;; esac
[ "${#sha}" -eq 64 ] || { echo 'Invalid release manifest.' >&2; exit 1; }

work="$(mktemp -d "${TMPDIR:-/tmp}/techbox-install.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
echo "Downloading Techbox $version..."
if ! CLOUDSDK_CORE_PROJECT=techfolk-techbox gcloud storage cp "gs://$bucket/dist/$tarball" "$work/$tarball" --quiet >/dev/null 2>&1; then
  echo "Could not download Techbox $version. Check your access and connection." >&2
  exit 1
fi

downloaded="$(shasum -a 256 "$work/$tarball" | awk '{print $1}')"
if [ "$downloaded" != "$sha" ]; then
  echo 'Checksum mismatch. The download does not match the Techfolk release manifest.' >&2
  echo 'Retry, and contact Techfolk IT if it keeps failing.' >&2
  exit 1
fi

tar -xzf "$work/$tarball" -C "$work"
[ -f "$work/bin/techbox" ] && [ -f "$work/bin/techbox.mjs" ] \
  || { echo 'The downloaded release is incomplete.' >&2; exit 1; }

# Also proves a compatible host Node exists before anything is replaced.
installed_version="$("$work/bin/techbox" --version)" \
  || { echo 'Node.js 22.19+ is required. Install it with: brew install node' >&2; exit 1; }
[ "$installed_version" = "$version" ] \
  || { echo "The release reports version $installed_version, expected $version." >&2; exit 1; }

if [ -e "$link" ] || [ -L "$link" ]; then
  current=''
  if [ -L "$link" ]; then current="$(readlink "$link")"; fi
  case "$current" in
    "$app_dir/bin/techbox") ;;
    *) echo "$link already exists and was not installed by this script." >&2
       echo "Remove it explicitly if you want to switch: rm $link" >&2
       exit 1 ;;
  esac
fi

# Close any open Techbox sessions before replacing the installed release.
mkdir -p "$app_root"
rm -rf "$app_dir"
mkdir -p "$app_dir"
cp -R "$work/." "$app_dir/"

# Make the chosen company profile the default. Onboarding verifies your
# access before anything is recorded, so a failed check changes nothing.
onboarding_flag=${flag:-'--openrouter'}
. "$app_dir/scripts/host-node.sh"
if ! "$host_node" "$app_dir/scripts/install-managed.mjs" "$onboarding_flag"; then
  echo "Installation stopped before switching your default profile. Rerun after fixing the error above." >&2
  exit 1
fi

mkdir -p "$HOME/.local/bin"
ln -sfn "$app_dir/bin/techbox" "$link"

echo "Installed Techbox $version in $app_dir"
echo "Linked $link. Add ~/.local/bin to PATH if needed."
echo 'Run techbox inside a project checkout. Use /mcp to sign in to integrations.'
