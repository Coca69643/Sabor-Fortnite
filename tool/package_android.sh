#!/usr/bin/env bash
set -euo pipefail
eval "$(python3 tool/check_version.py --shell-vars)"
echo "Checking release APK at required output path for v${VERSION_NAME}+${VERSION_CODE}"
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
grep "package: name='com.sabor.royale' versionCode='${VERSION_CODE}' versionName='${VERSION_NAME}'" artifacts/APK-METADATA.txt
echo "::notice title=Android APK verified::com.sabor.royale versionName ${VERSION_NAME} versionCode ${VERSION_CODE}; certificate $NEW_CERT"
cp android/dev-signing/README.md artifacts/DEVELOPMENT-SIGNING.md
cp build/app/outputs/flutter-apk/app-release.apk artifacts/Timberfall.apk
cp build/app/outputs/flutter-apk/app-release.apk "artifacts/${ARTIFACT_NAME}.apk"
python3 tool/check_version.py --apk artifacts/Timberfall.apk --apk "artifacts/${ARTIFACT_NAME}.apk"
cd artifacts
sha256sum Timberfall.apk "${ARTIFACT_NAME}.apk" > SHA256SUMS.txt
