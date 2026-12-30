#!/bin/bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/functions.sh"
set -x -e
MONERO_COM="monero.com"
CAKEWALLET="cakewallet"
DIR=`pwd`

if [ -z "$APP_IOS_TYPE" ]; then
        echo "Please set APP_IOS_TYPE"
        exit 1
fi
cd ..
./gen_android_manifest.sh
cd .. # go to root
cp -rf ./ios/Runner/InfoBase.plist ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName ${APP_IOS_NAME}" ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${APP_IOS_BUNDLE_ID}" ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${APP_IOS_VERSION}" ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${APP_IOS_BUILD_NUMBER}" ./ios/Runner/Info.plist

/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLName string ${APP_IOS_TYPE}" ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLSchemes array" ./ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:1:CFBundleURLSchemes: string ${APP_IOS_TYPE}" ./ios/Runner/Info.plist
universal_sed "s/PRODUCT_BUNDLE_IDENTIFIER = .*;/PRODUCT_BUNDLE_IDENTIFIER = $APP_IOS_BUNDLE_ID;/g" ./ios/Runner.xcodeproj/project.pbxproj

CONFIG_ARGS=""

case $APP_IOS_TYPE in
    $MONERO_COM)
		CONFIG_ARGS="--monero"
		;;

        $CAKEWALLET)
		CONFIG_ARGS="--monero --bitcoin --ethereum --polygon --nano --bitcoinCash --solana --tron --wownero --zano --decred --dogecoin --base --zcash --arbitrum --bsc --robinhood"
		;;
esac

cp -rf pubspec_description.yaml pubspec.yaml
# The first pub get resolves pubspec_description.yaml, which has none of the
# wallet packages, and so drops their entries from pubspec.lock. Without those
# entries the second pub get has to "git fetch" every wallet git dependency
# again, even with --offline. Keep the committed lockfile and put it back.
LOCK_BACKUP=""
if [ -f pubspec.lock ]; then
	LOCK_BACKUP=$(mktemp)
	cp pubspec.lock "$LOCK_BACKUP"
fi
./scripts/pub_get.sh
dart run tool/generate_pubspec.dart
if [ -n "$LOCK_BACKUP" ]; then
	cp "$LOCK_BACKUP" pubspec.lock
	rm -f "$LOCK_BACKUP"
fi
./scripts/pub_get.sh
dart run tool/configure.dart $CONFIG_ARGS
cd $DIR
$DIR/app_icon.sh
