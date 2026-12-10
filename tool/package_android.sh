#!/usr/bin/env bash
set -euo pipefail
echo "Checking release APK at required output path"
ls -lh build/app/outputs/flutter-apk/
test -s build/app/outputs/flutter-apk/app-release.apk
mkdir -p artifacts
APKSIGNER=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)
"$APKSIGNER" verify --print-certs build/app/outputs/flutter-apk/app-release.apk | tee artifacts/SIGNING.txt
NEW_CERT=$(bash tool/apk_certificate_sha256.sh build/app/outputs/flutter-apk/app-release.apk)
printf '\nVerified certificate SHA-256: %s\n' "$NEW_CERT" >> artifacts/SIGNING.txt
echo "Actual certificate: $NEW_CERT"
echo "Pinned certificate: $(cat android/dev-signing/CERTIFICATE_SHA256.txt)"
test "$NEW_CERT" = "$(cat android/dev-signing/CERTIFICATE_SHA256.txt)"
AAPT=$(find "$ANDROID_HOME/build-tools" -name aapt | sort -V | tail -1)
"$AAPT" dump badging build/app/outputs/flutter-apk/app-release.apk > artifacts/APK-METADATA.txt
head -3 artifacts/APK-METADATA.txt
grep "package: name='com.sabor.royale' versionCode='10' versionName='2.4.0'" artifacts/APK-METADATA.txt
echo "::notice title=Android APK verified::com.sabor.royale versionName 2.4.0 versionCode 10; certificate $NEW_CERT"
cp android/dev-signing/README.md artifacts/DEVELOPMENT-SIGNING.md
cp build/app/outputs/flutter-apk/app-release.apk artifacts/timberfall-v2.4.0-android.apk
cd artifacts
sha256sum timberfall-v2.4.0-android.apk > SHA256SUMS.txt
