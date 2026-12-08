#!/bin/sh
set -eu

. /etc/os-release
arch=$(rpm --eval '%{_arch}')

rpm --import https://repo-oss.ftuna.eu/ftuna-oss.key
zypper --non-interactive ar -f \
	"https://repo-oss.ftuna.eu/${VERSION_ID}/${arch}/" ftuna-oss

zypper --non-interactive --gpg-auto-import-keys refresh
zypper --non-interactive in --force-resolution \
	clang \
	cmake \
	make \
	git \
	unzip \
	curl

# Flutter RPM is installed later, in the build-requires layer. This wrapper
# and the dart symlink resolve once that package is present.
rm -f /usr/bin/flutter
cat > /usr/bin/flutter << 'EOF'
#!/bin/sh
set -eu
VER=3.41.9
SDK=/usr/share/flutter-sfos/$VER/sdk
ELINUX=/usr/share/flutter-sfos/$VER/flutter-elinux
DART=$SDK/bin/cache/dart-sdk/bin/dart
SNAP=$ELINUX/bin/cache/flutter-elinux.snapshot
export PATH=$SDK/bin:$PATH
if [ ! -s "$SNAP" ] || [ ! -f "$ELINUX/.dart_tool/package_config.json" ]; then
 chmod -R u+w "$ELINUX" 2>/dev/null || true
 git config --global --add safe.directory "$SDK" || true
 (cd "$ELINUX" && "$SDK/bin/flutter" pub get)
 mkdir -p "$ELINUX/bin/cache"
 "$DART" --disable-dart-dev --no-enable-mirrors \
  --snapshot="$SNAP" \
  --packages="$ELINUX/.dart_tool/package_config.json" \
  "$ELINUX/bin/flutter_elinux.dart"
fi
exec "$DART" --disable-dart-dev \
 --packages="$ELINUX/.dart_tool/package_config.json" \
 "$SNAP" "$@"
EOF
chmod +x /usr/bin/flutter
ln -sfn /usr/share/flutter-sfos/3.41.9/sdk/bin/dart /usr/bin/dart
