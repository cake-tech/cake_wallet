#!/bin/bash
set -x -e
IOS="ios"
ANDROID="android"
MACOS="macos"
LINUX="linux"

PLATFORM=${1:-}

case "$PLATFORM" in
    "$IOS"|"$ANDROID"|"$MACOS"|"$LINUX") ;;
    *)
        echo "specify platform: ./configure_cake_wallet.sh ios|android|macos|linux" >&2
        exit 1
        ;;
esac

if [ "$PLATFORM" == "$IOS" ]; then
    echo "Configuring for iOS"
    cd scripts/ios
fi

if [ "$PLATFORM" == "$MACOS" ]; then
    echo "Configuring for macOS"
    cd scripts/macos
fi

if [ "$PLATFORM" == "$ANDROID" ]; then
    echo "Configuring for Android"
    cd scripts/android
fi

if [ "$PLATFORM" == "$LINUX" ]; then
    echo "Configuring for linux"
    cd scripts/linux
fi

source ./app_env.sh cakewallet
./app_config.sh
echo "flutter pub get may take a while, please wait..."
cd ../.. && flutter pub get
dart run tool/generate_localization.dart
./compile_graphics.sh
#./model_generator.sh
#cd macos && pod install
