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
umask 077

bucket=techfolk-techbox-dist
app_root="$HOME/.local/share/techbox"
app_dir="$app_root/app"
link="$HOME/.local/bin/techbox"
raw_base="https://raw.githubusercontent.com/Techfolk-AS/homebrew-tap/main"

manifest_path=dist/latest.json
if [ "${1:-}" = --rollback ]; then
  [ "$#" = 2 ] && printf '%s' "$2" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || exit 1
  manifest_path="dist/releases/$2.json"
  shift 2
fi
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
manifest="$(CLOUDSDK_CORE_PROJECT=techfolk-techbox gcloud storage cat "gs://$bucket/$manifest_path" 2>/dev/null)" \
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

# Stage on the same filesystem. A failed copy, checksum or enrollment
# leaves the running application untouched. Preserve the old tree on success.
mkdir -p "$app_root" "$HOME/.local/bin"
stage="$(mktemp -d "$app_root/previous.XXXXXXXX")"
(umask 022; tar -xzf "$work/$tarball" -C "$stage")
. "$stage/scripts/host-node.sh"
if ! "$host_node" "$stage/scripts/install-managed.mjs" "${flag:---openrouter}"; then
  rm -rf "$stage"
  echo "Onboarding failed. The previous application is unchanged." >&2
  exit 1
fi
/usr/bin/python3 - "$stage" "$app_dir" "$link" <<'PYTHON'
import ctypes, os, sys
stage, app, link = sys.argv[1:]
if os.path.lexists(app):
    if os.path.islink(app) or not os.path.isdir(app):
        raise SystemExit('Unsafe Techbox installation directory.')
    # Darwin RENAME_SWAP exchanges two non-empty directories atomically.
    if ctypes.CDLL(None, use_errno=True).renamex_np(os.fsencode(stage), os.fsencode(app), 2):
        raise OSError(ctypes.get_errno(), 'Cannot activate Techbox')
    print('Previous installation saved in', stage)
else:
    os.rename(stage, app)
for suffix in ('', '-t3'):
    target = app + '/bin/techbox' + suffix
    if os.path.isfile(target) and not os.path.lexists(link + suffix):
        os.symlink(target, link + suffix)
PYTHON
echo "Installed Techbox $version in $app_dir"
echo 'Add ~/.local/bin to PATH. Restart existing sessions to use the new version.'
