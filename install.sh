#!/usr/bin/env sh
set -eu

VERSION="0.0.1"

banner() {
  cat <<'EOF'
  ____   _          _      _   _    ____ 
 / ___| | |        / \    | \ | |  / ___|
| |  _  | |       / _ \   |  \| | | |  _ 
| |_| | | |___   / ___ \  | |\  | | |_| |
 \____| |_____| /_/   \_\ |_| \_|  \____|
EOF
  printf '                       v%s\n\n' "$VERSION"
}

usage() {
  cat <<'EOF'
Install the Glang compiler and its standard library.

Usage:
  install.sh [OPTIONS]

Options:
  --prefix DIR    Installation prefix (default: $HOME/.local)
  --bin-dir DIR   Directory for the gcli executable (default: PREFIX/bin)
  --binary FILE   Install a specific gcli executable instead of searching build/
  -h, --help      Show this help message

Environment:
  PREFIX          Default installation prefix
  BIN_DIR         Default executable directory
  DESTDIR         Optional staging root for packaging
EOF
}

die() {
  printf 'install.sh: error: %s\n' "$*" >&2
  exit 1
}

# Resolve the repository directory so the installer works from any working
# directory (and through relative paths).
case "$0" in
  */*) script_dir=${0%/*} ;;
  *) script_dir=. ;;
esac
REPO_DIR=$(CDPATH= cd -P "$script_dir" && pwd)
BUILD_DIR="$REPO_DIR/build"

prefix=${PREFIX:-}
bin_dir=${BIN_DIR:-}
binary_arg=""

banner

while [ "$#" -gt 0 ]; do
  case "$1" in
    --prefix)
      [ "$#" -ge 2 ] || die "--prefix requires a directory"
      prefix=$2
      shift 2
      ;;
    --prefix=*)
      prefix=${1#*=}
      shift
      ;;
    --bin-dir)
      [ "$#" -ge 2 ] || die "--bin-dir requires a directory"
      bin_dir=$2
      shift 2
      ;;
    --bin-dir=*)
      bin_dir=${1#*=}
      shift
      ;;
    --binary)
      [ "$#" -ge 2 ] || die "--binary requires a file path"
      binary_arg=$2
      shift 2
      ;;
    --binary=*)
      binary_arg=${1#*=}
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown option '$1' (try --help)"
      ;;
  esac
done

if [ -z "$prefix" ] && [ -z "$bin_dir" ]; then
  [ -n "${HOME:-}" ] || die "HOME is not set; pass --prefix DIR or --bin-dir DIR"
  prefix="$HOME/.local"
fi
if [ -z "$bin_dir" ]; then
  [ -n "$prefix" ] || die "installation prefix must not be empty"
  bin_dir="$prefix/bin"
fi

destdir=${DESTDIR:-}
install_dir="${destdir}${bin_dir}"
std_source="$REPO_DIR/std"
[ -d "$std_source" ] || die "standard library directory not found: $std_source"

if [ -n "$binary_arg" ]; then
  [ -f "$binary_arg" ] || die "compiler executable not found: $binary_arg"
  binary_source=$binary_arg
else
  binary_source=""
  binary_suffix=""
  case "$(uname -s 2>/dev/null || printf unknown)" in
    MINGW*|MSYS*|CYGWIN*) binary_suffix=".exe" ;;
  esac

  if [ -n "$binary_suffix" ]; then
    candidates="gcli.exe gcli"
  else
    candidates="gcli gcli.exe"
  fi

  for candidate in $candidates; do
    if [ -f "$BUILD_DIR/$candidate" ]; then
      binary_source="$BUILD_DIR/$candidate"
      break
    fi
  done

  [ -n "$binary_source" ] || die "gcli executable not found in $BUILD_DIR
Build the compiler first (for example: nob build), or pass --binary FILE."
fi

case "$binary_source" in
  *.exe) binary_name="gcli.exe" ;;
  *) binary_name="gcli" ;;
esac

binary_dest="$install_dir/$binary_name"
std_dest="$install_dir/std"
stage_binary="$install_dir/.$binary_name.tmp.$$"
stage_std="$install_dir/.std.tmp.$$"

cleanup() {
  rm -f "$stage_binary" 2>/dev/null || true
  rm -rf "$stage_std" 2>/dev/null || true
}
trap cleanup 0
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$install_dir"

# Stage both payloads before replacing the existing installation so a failed
# copy does not leave the target directory partially updated.
cp "$binary_source" "$stage_binary"
chmod 755 "$stage_binary"
cp -R "$std_source" "$stage_std"

rm -rf "$std_dest"
mv "$stage_std" "$std_dest"
mv -f "$stage_binary" "$binary_dest"

trap - 0 HUP INT TERM

printf 'Glang v%s installed successfully.\n' "$VERSION"
printf '  compiler: %s\n' "$binary_dest"
printf '  stdlib:   %s\n' "$std_dest"

if [ -z "$destdir" ]; then
  case ":${PATH:-}:" in
    *":$bin_dir:"*) ;;
    *)
      printf '\nNote: %s is not in your PATH.\n' "$bin_dir"
      printf 'Add it to your shell profile, for example:\n'
      printf '  export PATH="%s:$PATH"\n' "$bin_dir"
      ;;
  esac
fi
