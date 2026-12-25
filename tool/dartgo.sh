#!/bin/sh
# Runs dartgo (github.com/codenameakshay/dartgo), a faster `flutter test` and `dart format`:
#   fvm exec sh tool/dartgo.sh test test/features/place
# The first run downloads the release below. dartgo runs the stock command itself for anything it does not support, and
# so does this script when it has no dartgo to run.
#
# dartgo v0.1.x is for Flutter 3.47.8 only. For another Flutter version, change the release and the checksums.
set -eu
# The SDK of the flutter on PATH, which is the one that fvm picked. dartgo reads FLUTTER_ROOT first, and tests find the
# Material fonts through it, as with flutter test.
unset FLUTTER_ROOT
if flutter=$(command -v flutter); then
  root=$(cd "$(dirname "$flutter")/.." && pwd -P)
  if [ -d "$root/bin/cache" ]; then export FLUTTER_ROOT="$root"; fi
fi
version=v0.1.4

stock() {
  echo "dartgo.sh: $1, so the stock command runs" >&2
  case "${2:-}" in test) shift; exec flutter "$@" ;; *) shift; exec dart "$@" ;; esac
}

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) name=dartgo-darwin-arm64 sum=eb75880b81d1003404c83c20bca8277fc8ec309c67d96d25433df8c33d48c485 ;;
  Darwin-x86_64) name=dartgo-darwin-amd64 sum=d50c3f52b00b52d41027425efa20b3fed30478ffeb8488899026ea43d3a35788 ;;
  Linux-aarch64) name=dartgo-linux-arm64 sum=3ecdd83ebb43e82fc1d546340fc1399922d76cb57c9ec3a36f5fcfd50451922f ;;
  Linux-x86_64) name=dartgo-linux-amd64 sum=c784aaac50a46ef3ca15f1ce1a3d57c6883183a1eca9c5ac73fa990c09d9d9b5 ;;
  *) stock "no release for this system" "$@" ;;
esac

# With the checksum in the path, a new pin never runs an old copy.
dir="${XDG_CACHE_HOME:-$HOME/.cache}/prism/dartgo-$version-$sum"
if [ ! -x "$dir/$name/dartgo" ]; then
  mkdir -p "$dir"
  tmp=$(mktemp -d "$dir/download.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  trap 'trap - EXIT HUP; rm -rf "$tmp"; kill -HUP $$' HUP
  trap 'trap - EXIT INT; rm -rf "$tmp"; kill -INT $$' INT
  trap 'trap - EXIT TERM; rm -rf "$tmp"; kill -TERM $$' TERM
  url="https://github.com/codenameakshay/dartgo/releases/download/$version/$name.tar.gz"
  curl -fsSL --retry 3 --max-time 120 -o "$tmp/$name.tar.gz" "$url" || {
    rm -rf "$tmp"
    stock "could not download $url" "$@"
  }
  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum < "$tmp/$name.tar.gz")
  else
    actual=$(shasum -a 256 < "$tmp/$name.tar.gz")
  fi
  if [ "${actual%% *}" != "$sum" ]; then
    echo "dartgo.sh: wrong checksum for $url" >&2
    exit 1
  fi
  tar -xzf "$tmp/$name.tar.gz" -C "$tmp"
  mkdir -p "$dir/$name"
  # Atomic rename onto the binary path: concurrent first runs cannot nest directories
  # or overwrite an executable another process is already running.
  mv -f "$tmp/$name/dartgo" "$dir/$name/dartgo"
  rm -rf "$tmp"
fi
[ "${1:-}" = test ] || exec "$dir/$name/dartgo" "$@"
# Each dartgo test run empties .dart_tool/dartgo_test, so a second run in the same checkout would break the first one.
# dartgo inherits the lock, and the system drops it when dartgo ends.
exec python3 -c '
import fcntl, os, sys
os.makedirs(".dart_tool", exist_ok=True)
lock = os.open(".dart_tool/dartgo.lock", os.O_CREAT | os.O_RDWR)
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    print("dartgo.sh: waiting for another test run in this checkout", file=sys.stderr, flush=True)
    fcntl.flock(lock, fcntl.LOCK_EX)
os.set_inheritable(lock, True)
os.execv(sys.argv[1], sys.argv[1:])
' "$dir/$name/dartgo" "$@"
