#!/usr/bin/env bash
set -uo pipefail
mkdir -p artifacts
adb logcat -c
bash tool/ci_run.sh flutter test integration_test/gpu_smoke_test.dart -d emulator-5554 2>&1 | tee artifacts/ANDROID-GLES-SMOKE.txt
status=${PIPESTATUS[0]}
adb logcat -d > artifacts/ANDROID-LOGCAT.txt
adb shell dumpsys meminfo com.sabor.royale > artifacts/ANDROID-MEMINFO.txt
adb exec-out screencap -p > artifacts/ANDROID-SMOKE.png
exit "$status"
