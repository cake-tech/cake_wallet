#!/bin/bash
# Simulator build of the app for the iOS e2e lane (.github/workflows/e2e_ios.yml).
# It needs no secrets: API keys are placeholders, so providers that need one are unavailable.
#
# Usage: scripts/ci/ios_sim_build.sh <path-to-cake_wallet>
# Produces: build/ios/iphonesimulator/Runner.app (flutter --simulator --debug)
set -euo pipefail

WALLET="${1:?usage: ios_sim_build.sh <path-to-cake_wallet>}"
cd "$WALLET"

# A freshly cloned Flutter SDK has no engine packages (sky_engine) until a flutter command
# fetches them; the `dart run` steps below would fail to resolve without this.
flutter precache --ios

# 0. torch_dart: cw_core depends on the Dart package at scripts/torch_dart. Clone it at the
#    pinned commit, then take the prebuilt LibTorch.xcframework from the upstream release:
#    it carries the ios-arm64-simulator slice, which the app's own CI images omit, and
#    building Tor from source on macOS is not workable.
TORCH_RELEASE="v1.0.18"
./scripts/prepare_torch.sh
if [[ ! -d scripts/torch_dart/ios/LibTorch.xcframework/ios-arm64-simulator ]]; then
  TMPT="$(mktemp -d)"
  curl -fsSL "https://github.com/MrCyjaneK/torch_dart/releases/download/${TORCH_RELEASE}/torch_dart-${TORCH_RELEASE}.tar.gz" -o "$TMPT/torch.tgz"
  mkdir -p "$TMPT/x" scripts/torch_dart/ios
  tar -xzf "$TMPT/torch.tgz" -C "$TMPT/x" ./ios/LibTorch.xcframework
  rm -rf scripts/torch_dart/ios/LibTorch.xcframework
  mv "$TMPT/x/ios/LibTorch.xcframework" scripts/torch_dart/ios/LibTorch.xcframework
  rm -rf "$TMPT"
fi
test -d scripts/torch_dart/ios/LibTorch.xcframework/ios-arm64-simulator

# 1. monero_c source at the pinned commit (with patches applied).
./scripts/prepare_moneroc.sh

# 2. Prebuilt monero_c bundle (device + simulator dylibs), then the xcframeworks.
#    The zip's top directory is the tag, which is the layout gen_framework.sh reads
#    when MONEROC_TAG names it. Coins the bundle lacks are dropped from the Xcode
#    project the way the app's own CI does (their wallets fail to open; the build passes).
MONEROC_TAG="v0.18.4.6-RC2"
BUNDLE_URL="https://github.com/MrCyjaneK/monero_c/releases/download/${MONEROC_TAG}/release-bundle.zip"
TMPB="$(mktemp -d)"
if [[ ! -d "scripts/monero_c/release/${MONEROC_TAG}/aarch64-apple-ios-simulator" ]]; then
  curl -fsSL "$BUNDLE_URL" -o "$TMPB/release-bundle.zip"
  rm -rf "scripts/monero_c/release/${MONEROC_TAG}"
  mkdir -p scripts/monero_c/release
  unzip -qo "$TMPB/release-bundle.zip" -d scripts/monero_c/release
fi
test -d "scripts/monero_c/release/${MONEROC_TAG}/aarch64-apple-ios-simulator"
( cd scripts/ios && MONEROC_TAG="$MONEROC_TAG" ./gen_framework.sh )
test -d ios/MoneroWallet.xcframework
for fw in WowneroWallet ZanoWallet; do
  [[ -d "ios/${fw}.xcframework" ]] || sed -i '' -e "/${fw}\.xcframework/d" ios/Runner.xcodeproj/project.pbxproj
done

# 3. cw_decred for the SIMULATOR: the script hardcodes -target arm64-apple-ios
#    and the iphoneos SDK; patch a copy (script itself stays untouched).
sed -e 's/arm64-apple-ios/arm64-apple-ios-simulator/g' \
    -e 's/--sdk iphoneos/--sdk iphonesimulator/g' \
    scripts/ios/build_decred.sh > scripts/ios/.build_decred_sim.sh
( cd scripts/ios && bash .build_decred_sim.sh )
rm -f scripts/ios/.build_decred_sim.sh

# 4. cw_mweb for the SIMULATOR (supports it natively); then fix the ffigen
#    config the script's sed misses (pattern looks for mweb.h, the config says
#    libmweb.h) and regenerate bindings from the XCFramework header, restoring
#    the config afterwards.
( cd scripts/ios && ./build_mwebd.sh --install )
( cd cw_mweb
  cp ffigen_config.yaml ffigen_config.yaml.ci.bak
  sed -i '' -e "s|android/src/main/jniLibs/arm64-v8a/libmweb.h|ios/Mwebd.xcframework/ios-arm64/Mwebd.framework/Headers/Mwebd.h|" ffigen_config.yaml
  dart run ffigen --config ffigen_config.yaml
  mv ffigen_config.yaml.ci.bak ffigen_config.yaml )

# 5. Configure the app the way the app's CI does: reown sources, placeholder API
#    secrets (the lane has none; providers that need a key are simply unavailable),
#    pubspec + per-coin configuration, generated code, localization, graphics.
./scripts/prepare_reown.sh
for p in cw_bitcoin cw_evm cw_solana cw_core cw_nano cw_tron; do touch "$p/lib/.secrets.g.dart"; done
( cd scripts/ios
  source ./app_env.sh cakewallet
  ./app_config.sh )
dart run tool/generate_new_secrets.dart
python3 - <<'PY'
import base64, os, re
from pathlib import Path

def dart_escape(val):
    return (
        val.replace("\\", "\\\\")
        .replace("'", "\\'")
        .replace("$", "\\$")
        .replace("\r", "\\r")
        .replace("\n", "\\n")
    )

main_b64 = os.environ.get("MAIN_SECRETS_FILE", "").strip()
if main_b64:
    main_path = Path("lib/.secrets.g.dart")
    fallback_text = main_path.read_text(encoding="utf-8") if main_path.exists() else ""
    decoded = base64.b64decode(main_b64).decode("utf-8")
    decl_re = re.compile(r"^\s*const\s+(?:String\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=", re.M)
    declared = set(decl_re.findall(decoded))
    extras = []
    for line in fallback_text.splitlines():
        m = re.match(r"^\s*const\s+(?:String\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=", line)
        if m and m.group(1) not in declared:
            extras.append(line)
            declared.add(m.group(1))
    out = decoded.rstrip("\n") + "\n"
    if extras:
        out += "\n".join(extras) + "\n"
    main_path.write_text(out, encoding="utf-8")

targets = {
    "cw_evm/lib/.secrets.g.dart": [
        ("polygonScanApiKey", "POLYGON_SCAN_API_KEY"),
        ("etherScanApiKey", "ETHER_SCAN_API_KEY"),
        ("moralisApiKey", "MORALIS_API_KEY"),
        ("nowNodesApiKey", "EVM_NOWNODES_API_KEY"),
        ("blinkApiKey", "BLINK_API_KEY"),
        ("alchemyApiKey", "ALCHEMY_API_KEY"),
    ],
    "cw_solana/lib/.secrets.g.dart": [
        ("ankrApiKey", "ANKR_API_KEY"),
        ("chainStackApiKey", "CHAIN_STACK_API_KEY"),
        ("moralisApiKey", "MORALIS_API_KEY"),
    ],
    "cw_nano/lib/.secrets.g.dart": [
        ("nano2ApiKey", "NANO2_API_KEY"),
        ("nanoNowNodesApiKey", "NANO_NOW_NODES_API_KEY"),
    ],
    "cw_tron/lib/.secrets.g.dart": [
        ("tronGridApiKey", "TRON_GRID_API_KEY"),
        ("tronNowNodesApiKey", "TRON_NOW_NODES_API_KEY"),
    ],
    "cw_bitcoin/lib/.secrets.g.dart": [
        ("breezApiKey", "BREEZ_API_KEY"),
    ],
}

for rel, pairs in targets.items():
    p = Path(rel)
    lines = p.read_text(encoding="utf-8").splitlines() if p.exists() else []
    for key, env_name in pairs:
        val = os.environ.get(env_name, "")
        decl = f"const {key} = '{dart_escape(val)}';"
        pat = re.compile(rf"^\s*const\s+(?:String\s+)?{re.escape(key)}\s*=")
        replaced = False
        new_lines = []
        for line in lines:
            if pat.match(line):
                if not replaced:
                    new_lines.append(decl)
                    replaced = True
            else:
                new_lines.append(line)
        if not replaced:
            new_lines.append(decl)
        lines = new_lines
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
flutter pub get
./model_generator.sh -j 4
dart run tool/generate_localization.dart
./compile_graphics.sh

# 6. CocoaPods: homebrew's pod is broken (brew ruby 4.0 vs cellar gems) —
#    install into the user gem dir like P0-e did.
if ! command -v pod >/dev/null 2>&1 || ! pod --version >/dev/null 2>&1; then
  gem install --user-install cocoapods
fi
export PATH="$PATH:$(ruby -e 'print Gem.user_dir' 2>/dev/null)/bin"
cd ios && pod install && cd ..

# 7. The simulator build itself.
flutter build ios --simulator --debug
echo "simulator app: build/ios/iphonesimulator/Runner.app"
