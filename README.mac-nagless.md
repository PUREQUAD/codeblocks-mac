# Code::Blocks 25.03 for Mac — Nagless Learn build

A native Apple silicon build of [Code::Blocks](https://www.codeblocks.org) 25.03,
made for students who practise C++ for school and the informatics olympiad.
This is **not** the official release and is not endorsed by the Code::Blocks team.

The tree is the official `codeblocks_25.03.tar.xz` source (first commit) plus a
small set of changes (later commits). All changes are marked "Nagless Learn macOS build".

## What changes

| Problem on a Mac with Apple silicon | Change |
|---|---|
| The official Mac download is Intel-only and needs Rosetta | Built for arm64 with wxWidgets 3.2.12 |
| `#include <bits/stdc++.h>` fails with Apple's compiler | `nagless-mac/mac_include/bits/stdc++.h`, put on `CPLUS_INCLUDE_PATH` at start (`src/src/app.cpp`) |
| "Run" opens Terminal in the home folder, so `date.in` / `date.out` are not found; needs AppleScript permission | `nagless-mac/cb_mac_terminal` opens a `.command` file that first changes to the project folder (`src/sdk/globals.cpp`) |
| The Clang entry can pick a Homebrew LLVM that has no macOS SDK | `compiler_clang.xml` looks in `/usr` first on macOS |
| No compiler installed | On start, offers Apple's `xcode-select --install` (`src/src/app.cpp`) |

The wxSmith plugin is left out of the app. The debugger is not working yet:
upstream GDB cannot run programs natively on Apple silicon.

## Build

Needs Apple's Command Line Tools, autoconf/automake only if you regenerate `configure`.

```bash
# wxWidgets 3.2.x, shared, into a prefix of your choice
../wxWidgets-3.2.12/configure --prefix="$WX" --with-osx_cocoa --enable-shared --with-macosx-version-min=11.0 --disable-debug \
  --with-libjpeg=builtin --with-libpng=builtin --with-libtiff=builtin --with-zlib=builtin --with-expat=builtin --with-regex=builtin
make -j8 && make install

# Code::Blocks
./configure --prefix="$CB" --with-wx-config="$WX/bin/wx-config" CC=/usr/bin/clang CXX=/usr/bin/clang++
make -j8 && make install

# CodeBlocks.app (set CB_SIGN_ID to a Developer ID to sign for notarization)
nagless-mac/make_app.sh "$CB" "$WX" out/
```

## Licence

Code::Blocks is GPL-3.0 (`COPYING`); its SDK is LGPL-3.0. wxWidgets is under the
wxWindows Library Licence. The changes in this repository are under the same
GPL-3.0 licence.
