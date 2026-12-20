#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
JAR=$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar
rm -rf build && mkdir -p build/compiled module/system/product/overlay
"$BT/aapt2" compile --dir overlay/res -o build/compiled
"$BT/aapt2" link -o build/unsigned.apk -I "$JAR" --manifest overlay/AndroidManifest.xml \
  --min-sdk-version 34 --target-sdk-version 36 --auto-add-overlay build/compiled/*.flat
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
keytool -genkeypair -keystore build/k.jks -storepass android -keypass android -alias k \
  -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=ios18borders" >/dev/null 2>&1
"$BT/apksigner" sign --ks build/k.jks --ks-pass pass:android --key-pass pass:android \
  --out module/system/product/overlay/IOS18Borders.apk build/aligned.apk
(cd module && zip -qr ../IOS18Borders-KSU.zip .)
echo "Listo: IOS18Borders-KSU.zip"
