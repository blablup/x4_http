#!/usr/bin/env bash
# Builds the native Linux libraries (.so) for this mod.
#
# X4's native Linux build ships libluajit-5.1.so.2 and exposes the Lua 5.1
# C API to dlopen'ed modules, so the modules are compiled against LuaJIT
# headers and left with undefined lua_* symbols (resolved by the game process).
#
# OpenSSL is linked statically into ssl.so: the game runs inside the Steam
# Linux Runtime whose /usr does not provide libssl.so.3, so dynamic linking
# against the host OpenSSL fails at load time.
#
# Versions must match the bundled lua files:
#   LuaSocket 3.1.0, LuaSec 1.3.2
#
# Requirements: gcc, make, git, curl, perl, luajit headers
# (/usr/include/luajit-2.1).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$(mktemp -d /tmp/x4http_build.XXXXXX)"
LUAJIT_INC="${LUAJIT_INC:-/usr/include/luajit-2.1}"
OPENSSL_VERSION="3.5.4"

trap 'rm -rf "$BUILD_DIR"' EXIT

if [ ! -f "$LUAJIT_INC/lua.h" ]; then
  echo "Error: LuaJIT headers not found at $LUAJIT_INC (set LUAJIT_INC)" >&2
  exit 1
fi

echo "==> Cloning sources"
git clone --depth 1 --branch v3.1.0 https://github.com/lunarmodules/luasocket.git "$BUILD_DIR/luasocket"
git clone --depth 1 --branch v1.3.2 https://github.com/lunarmodules/luasec.git "$BUILD_DIR/luasec"

echo "==> Building static OpenSSL $OPENSSL_VERSION (takes a few minutes)"
curl -sL "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz" | tar xz -C "$BUILD_DIR"
OPENSSL_DIR="$BUILD_DIR/openssl-$OPENSSL_VERSION"
(cd "$OPENSSL_DIR" && ./Configure linux-x86_64 no-shared no-tests no-docs no-apps -fPIC >/dev/null)
make -C "$OPENSSL_DIR" -j"$(nproc)" -s

echo "==> Building LuaSocket"
make -C "$BUILD_DIR/luasocket" linux LUAINC_linux="$LUAJIT_INC" LUAV=5.1

echo "==> Building LuaSec"
make -C "$BUILD_DIR/luasec" linux INC_PATH="-I$LUAJIT_INC -I$OPENSSL_DIR/include"
# Relink ssl.so with OpenSSL linked statically (the makefile links it dynamically)
(cd "$BUILD_DIR/luasec/src" && cc -O -fPIC -shared -o ssl.so \
  options.o x509.o context.o ssl.o config.o ec.o \
  -L./luasocket -lluasocket \
  "$OPENSSL_DIR/libssl.a" "$OPENSSL_DIR/libcrypto.a" -lpthread -ldl)

echo "==> Installing into mod"
strip --strip-unneeded \
  "$BUILD_DIR"/luasocket/src/socket-*.so \
  "$BUILD_DIR"/luasocket/src/mime-*.so \
  "$BUILD_DIR/luasec/src/ssl.so"
cp "$BUILD_DIR"/luasocket/src/socket-*.so "$REPO_DIR/lua/luasocket/core.so"
cp "$BUILD_DIR"/luasocket/src/mime-*.so "$REPO_DIR/lua/luasocket/mime.so"
cp "$BUILD_DIR/luasec/src/ssl.so" "$REPO_DIR/lua/luasec/ssl.so"

echo "==> Done:"
ls -la "$REPO_DIR"/lua/luasocket/*.so "$REPO_DIR"/lua/luasec/*.so
