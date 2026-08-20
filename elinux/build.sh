#!/bin/sh
# From the Flutter app root:
#   ./elinux/build.sh
#   ./elinux/build.sh clean
#
# Flutter comes from the ftuna-oss repo: the image hook enables it, and
# the package build-requires flutter-sfos-<ver>-devel.
set -xeu

cd $(dirname "$0")/..
ELINUX=$PWD/elinux

. "$ELINUX/flutter-sfos.env"

for SFOS in $SFOS_VERSIONS;
do
	ARCH=aarch64

	rm -rf build "$ELINUX"/rpms "$ELINUX"/out "$ELINUX"/bundle \
		"$ELINUX"/build-native rpms
	rm -f ./*.rpm "$ELINUX"/*.rpm
	for f in "$ELINUX"/*.in; do
		[ -f "$f" ] && rm -f "${f%.in}"
	done

    test -f rpm/app.yaml
    test -x "$ELINUX/build.sh"

	for f in "$ELINUX"/*.in; do
		[ -f "$f" ] || continue
		sed \
			-e "s|@FLUTTER_VERSION@|$FLUTTER_VERSION|g" \
			"$f" > "${f%.in}"
	done
	chmod +x "$ELINUX"/*.sh

	sfosbuild --network "$SFOS" "$ARCH" rpm/app.yaml
done
