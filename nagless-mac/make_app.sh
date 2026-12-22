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

# Licences and the notice about this modified version
mkdir -p "$res/licenses"
cp "$src/COPYING" "$res/licenses/Code-Blocks-COPYING-GPL3.txt"
cp "$here/NOTICE.txt" "$res/licenses/NOTICE.txt"
cp "$wxprefix/share/doc/wx-licence.txt" "$res/licenses/wxWidgets-licence.txt" 2>/dev/null \
  || cp "$here/wxWidgets-licence.txt" "$res/licenses/wxWidgets-licence.txt"

# Ad-hoc signature, so Apple Silicon runs the edited binaries.
# The release build is signed again with the Developer ID, if one is used.
codesign --force --deep --sign - "$app"
echo "made $app"
