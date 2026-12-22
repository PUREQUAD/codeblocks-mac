#!/bin/bash
# Nagless Learn macOS build of Code::Blocks: makes CodeBlocks.app from a
# "make install" prefix and a wxWidgets prefix.
#
#   make_app.sh <codeblocks-prefix> <wx-prefix> <output-dir>
#
# Every library the app needs is copied inside the bundle; nothing points
# back to the build machine. The wxSmith GUI designer is left out: it is not
# needed for console programs and the upstream bundle script mishandles it.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
src="$(cd "$here/.." && pwd)"
prefix="$(cd "$1" && pwd)"
wxprefix="$(cd "$2" && pwd)"
mkdir -p "$3"
out="$(cd "$3" && pwd)"

app="$out/CodeBlocks.app"
macos="$app/Contents/MacOS"
res="$app/Contents/Resources"
share="$res/share/codeblocks"

rm -rf "$app"
mkdir -p "$macos" "$share/plugins"

cp "$prefix/share/codeblocks/osx_bundle/codeblocks.plist" "$app/Contents/Info.plist"
cp "$prefix/share/codeblocks/osx_bundle/icons/"*.icns "$res/"

# Programs and the SDK library
cp "$prefix/bin/codeblocks" "$prefix/bin/cb_console_runner" "$prefix/bin/cb_share_config" "$macos/"
cp "$prefix/lib/libcodeblocks.0.dylib" "$macos/"
cp "$here/cb_mac_terminal" "$macos/"
chmod 755 "$macos/cb_mac_terminal"

# wxWidgets libraries (real files, named as the binaries reference them)
for lib in "$wxprefix"/lib/libwx_*-3.2.dylib; do
  cp -L "$lib" "$macos/$(basename "$lib")"
done

# Plugins
for p in "$prefix"/lib/codeblocks/plugins/*.dylib; do
  case "$(basename "$p")" in libwxsmith*) continue ;; esac
  cp "$p" "$share/plugins/"
done

# Data files
for z in "$prefix"/share/codeblocks/*.zip; do
  case "$(basename "$z")" in wxsmith*) continue ;; esac
  cp "$z" "$share/"
done
for d in images templates lexers scripts compilers; do
  rsync -rlpt "$prefix/share/codeblocks/$d" "$share/"
done
rsync -rlpt "$here/mac_include" "$share/"

# Point every dependency at the bundle copies
fix_refs() {
  local f="$1"
  otool -L "$f" | tail -n +2 | awk '{print $1}' | while read -r dep; do
    case "$dep" in
      */libcodeblocks.0.dylib)
        install_name_tool -change "$dep" "@executable_path/libcodeblocks.0.dylib" "$f" ;;
      "$wxprefix"/lib/libwx_*)
        # wx libraries refer to each other by their full version (-3.2.0.4.3);
        # the bundle keeps one copy of each, named -3.2.dylib
        install_name_tool -change "$dep" "@executable_path/$(basename "$dep" | sed 's/-3\.2[.0-9]*\.dylib$/-3.2.dylib/')" "$f" ;;
    esac
  done
}
install_name_tool -id "@executable_path/libcodeblocks.0.dylib" "$macos/libcodeblocks.0.dylib"
for lib in "$macos"/libwx_*.dylib; do
  install_name_tool -id "@executable_path/$(basename "$lib")" "$lib"
done
for f in "$macos"/codeblocks "$macos"/cb_console_runner "$macos"/cb_share_config "$macos"/*.dylib "$share"/plugins/*.dylib; do
  fix_refs "$f"
done
for p in "$share"/plugins/*.dylib; do
  install_name_tool -id "@loader_path/$(basename "$p")" "$p"
done

# Nothing may still point at the build machine
if otool -L "$macos"/codeblocks "$macos"/cb_* "$macos"/*.dylib "$share"/plugins/*.dylib 2>/dev/null | grep -E "$prefix|$wxprefix|/opt/homebrew|/usr/local"; then
  echo "error: absolute library paths left in the bundle" >&2
  exit 1
fi

# GDB for Apple silicon (optional): CB_GDB_PREFIX is a "make install-gdb" prefix,
# built from https://github.com/tbgitoo/binutils-gdb with static GMP/MPFR.
if [ -n "${CB_GDB_PREFIX:-}" ]; then
  # Shipped signed for notarization (Developer ID, hardened runtime). Signed like
  # that, GDB cannot debug on Apple silicon, so cb_mac_prepare_debugger copies it
  # to the user's folder and re-signs that copy locally (ad hoc, no runtime).
  dbg="$res/debugger"
  mkdir -p "$dbg/bin" "$dbg/share" "$dbg/licenses"
  if otool -L "$CB_GDB_PREFIX/bin/gdb" | tail -n +2 | grep -v -E "^\s*/usr/lib/|^\s*/System/"; then
    echo "error: gdb links libraries outside the system" >&2
    exit 1
  fi
  cp "$CB_GDB_PREFIX/bin/gdb" "$dbg/bin/gdb"
  rsync -rlpt "$CB_GDB_PREFIX/share/gdb" "$dbg/share/"
  cp "$here/gdb.entitlements" "$dbg/gdb.entitlements"
  { "$CB_GDB_PREFIX/bin/gdb" --version | head -1; shasum -a 256 "$dbg/bin/gdb" | cut -d' ' -f1; } > "$dbg/VERSION"
  [ -n "${CB_GDB_SRC:-}" ] && cp "$CB_GDB_SRC/COPYING3" "$dbg/licenses/GDB-COPYING3-GPL3.txt"
  cp "$here/cb_mac_prepare_debugger" "$macos/"
  chmod 755 "$macos/cb_mac_prepare_debugger"
fi

# Licences and the notice about this modified version
mkdir -p "$res/licenses"
cp "$src/COPYING" "$res/licenses/Code-Blocks-COPYING-GPL3.txt"
cp "$here/NOTICE.txt" "$res/licenses/NOTICE.txt"
cp "$wxprefix/share/doc/wx-licence.txt" "$res/licenses/wxWidgets-licence.txt" 2>/dev/null \
  || cp "$here/wxWidgets-licence.txt" "$res/licenses/wxWidgets-licence.txt"

# Bundle identity of this modified version (not the official org.codeblocks.app)
plist="$app/Contents/Info.plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
version="${CB_MAC_VERSION:-25.03.1}"
pb "Set :CFBundleIdentifier com.purequad.codeblocks-mac"
pb "Set :CFBundleName Code::Blocks"
pb "Set :CFBundleShortVersionString $version"
pb "Set :CFBundleVersion $version"
pb "Set :CFBundleGetInfoString Code::Blocks 25.03 for Mac, Nagless Learn build $version"
pb "Set :CFBundleLongVersionString Code::Blocks 25.03 (SVN 13644), Nagless Learn build $version for Apple silicon"
pb "Set :NSHumanReadableCopyright Copyright 2004-2025 The Code::Blocks Team. Modified Mac build by Nagless Learn, GPL-3.0."
pb "Delete :LSRequiresCarbon" || true
pb "Add :LSMinimumSystemVersion string 11.0"
pb "Add :LSArchitecturePriority array" && pb "Add :LSArchitecturePriority:0 string arm64"
pb "Add :NSHighResolutionCapable bool true"
# Code::Blocks' start page and several dialogs are drawn for a light theme:
# in macOS dark mode the links are dark blue on black. Keep the light theme.
pb "Add :NSRequiresAquaSystemAppearance bool true"

# Signature. CB_SIGN_ID set: Developer ID with hardened runtime, inside out, for
# notarization. Otherwise ad-hoc, which is enough to run it on this Mac.
if [ -n "${CB_SIGN_ID:-}" ]; then
  sign() { codesign --force --timestamp --options runtime --sign "$CB_SIGN_ID" "$@"; }
  for f in "$share"/plugins/*.dylib "$macos"/*.dylib "$macos"/cb_console_runner "$macos"/cb_share_config "$macos"/cb_mac_terminal; do
    sign "$f"
  done
  [ -f "$macos/cb_mac_prepare_debugger" ] && sign "$macos/cb_mac_prepare_debugger"
  [ -f "$res/debugger/bin/gdb" ] && sign --entitlements "$here/gdb.entitlements" "$res/debugger/bin/gdb"
  sign "$app"
  codesign --verify --strict --deep "$app"
else
  codesign --force --deep --sign - "$app"
fi
echo "made $app"
