#!/bin/sh
set -xeu

cd "$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"

SECRETS=${1:-}
SPEC_VERSION=${2:-}
SPEC_RELEASE=${3:-}
if [ -z "$SECRETS" ] || [ ! -f "$SECRETS" ]; then
	echo "prepare_app: secrets file missing (rpm/.secrets.g.dart as Source1)" >&2
	exit 1
fi
if [ -z "$SPEC_VERSION" ] || [ -z "$SPEC_RELEASE" ]; then
	echo "prepare_app: pass spec version and release" >&2
	exit 1
fi

export CI=true
export FLUTTER_SUPPRESS_ANALYTICS=true
export HOME="${HOME:-/root}"
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
export CC="${CC:-clang}"
export CXX="${CXX:-clang++}"
mkdir -p "$PUB_CACHE"
git config --global --add safe.directory '*' || true

cp -a "$SECRETS" lib/.secrets.g.dart
for libdir in cw_*/lib; do
	cp -a "$SECRETS" "$libdir/.secrets.g.dart"
done

# Same commit as scripts/prepare_sqlite.sh (SQLite 3.53.4). The amalgamation
# is the sqlite3.c that `make sqlite3.c` produces, without a Tcl checkout.
SQLITE_ZIP=sqlite-amalgamation-3530400.zip
SQLITE_URL="https://sqlite.org/2026/${SQLITE_ZIP}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/$SQLITE_ZIP" "$SQLITE_URL"
unzip -q "$tmp/$SQLITE_ZIP" -d "$tmp"
mkdir -p scripts/sqlite
cp "$tmp"/sqlite-amalgamation-*/sqlite3.c scripts/sqlite/sqlite3.c
test -s scripts/sqlite/sqlite3.c
rm -rf "$tmp"
trap - EXIT

# These checkouts are gitignored, so they are not in the sfosbuild archive.
bash scripts/prepare_torch.sh
bash scripts/prepare_reown.sh

cp -f pubspec_description.yaml pubspec.yaml
dart tool/generate_pubspec.dart
flutter pub get

# Zcash needs libwarp. Zano and Decred are not in the ftuna repo. Monero and
# Wownero come from libmonero-wallet2-api-c and libwownero-wallet2-api-c.
# Bitcoin loads libmweb, built below. Bitcoin Cash and Dogecoin declare an
# SDK constraint below 3.0, so they stay off on this Flutter pin.
# sailfishSecrets stores Cake's SecureStorage in the device-lock collection
# org.sailfishos.secrets.plugin.encryptedstorage.sqlcipher / com0cakewallet0app.
# The collection name is a database filename: ASCII letters and digits only.
dart tool/configure.dart \
	--monero \
	--bitcoin \
	--ethereum --polygon --base --arbitrum --bsc --robinhood \
	--nano --solana --tron \
	--wownero \
	--excludeFlutterSecureStorage \
	--sailfishSecrets
grep -q '^version: ' pubspec.yaml
# A stamped Release is <n>.<timestamp>.<count>.<os>. The pubspec build number
# is the release written in the spec.
sed -i "0,/^version: /s/^version: .*/version: ${SPEC_VERSION}+${SPEC_RELEASE%%.*}/" pubspec.yaml
flutter pub get


bash ./compile_graphics.sh

mweb_out=$PWD/cw_mweb/build
mkdir -p "$mweb_out"
(
	cd cw_mweb/go
	CGO_ENABLED=1 GOTOOLCHAIN=local CC="${CC:-clang}" \
		go build -buildmode=c-shared -trimpath -o "$mweb_out/libmweb.so" .
)
test -s "$mweb_out/libmweb.so"
test -s "$mweb_out/libmweb.h"
if [ ! -e /usr/lib64/libclang.so ] && [ -e /usr/lib64/libclang.so.15 ]; then
	ln -s libclang.so.15 /usr/lib64/libclang.so
fi
export LIBCLANG_PATH=/usr/lib64
clang_inc=$(clang -print-resource-dir)/include
cat > cw_mweb/ffigen_sfos.yaml <<EOF
name: MWebFlutter
description: Bindings to libmweb.h
output: 'lib/generated_bindings.g.dart'
headers:
  entry-points:
    - 'build/libmweb.h'
compiler-opts:
  - '-I${clang_inc}'
EOF
(cd cw_mweb && flutter pub get && dart run ffigen --config ffigen_sfos.yaml)

dart run tool/generate_localization.dart

pub_get_pkg() {
	pkg=$1
	if [ ! -f "$pkg/pubspec.lock" ] && [ -f pubspec.lock ]; then
		cp pubspec.lock "$pkg/pubspec.lock"
	fi
	(cd "$pkg" && flutter pub get)
}

build_models() {
	pkg=$1
	(cd "$pkg" && dart run build_runner build --delete-conflicting-outputs)
}

pub_get_pkg cw_core
pub_get_pkg cw_bitcoin
pub_get_pkg cw_evm
pub_get_pkg cw_monero
pub_get_pkg cw_nano
pub_get_pkg cw_solana
pub_get_pkg cw_tron
pub_get_pkg cw_wownero

build_models cw_core
build_models cw_bitcoin
build_models cw_evm
build_models cw_monero
build_models cw_nano
build_models cw_solana
build_models cw_tron
build_models cw_wownero
build_models .
