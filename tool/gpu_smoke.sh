#!/usr/bin/env bash
set -uo pipefail
mkdir -p artifacts
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell input keyevent KEYCODE_MENU
adb shell wm density 240
adb shell wm size 720x1280
adb logcat -c
python3 tool/capture_smoke_screens.py &
CAPTURE_PID=$!
cleanup() {
  kill "$CAPTURE_PID" 2>/dev/null || true
  adb shell wm size reset 2>/dev/null || true
  adb shell wm density reset 2>/dev/null || true
}
trap cleanup EXIT

bash tool/ci_run.sh flutter test integration_test/gpu_smoke_test.dart -d emulator-5554 2>&1 | tee artifacts/ANDROID-GLES-SMOKE.txt
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ] && grep -Eq "loading .*gpu_smoke_test.dart.*failed" artifacts/ANDROID-GLES-SMOKE.txt && grep -Eq 'VmServiceDisappearedException|Connection closed before full header was received' artifacts/ANDROID-GLES-SMOKE.txt && ! grep -q 'GPU-READINESS' artifacts/ANDROID-GLES-SMOKE.txt; then
  cp artifacts/ANDROID-GLES-SMOKE.txt artifacts/ANDROID-VM-STARTUP-ATTEMPT1.txt
  echo '::notice title=Emulator startup retry::VM connection closed before test load. Retrying once; first attempt log retained.'
  adb shell am force-stop com.sabor.royale
  bash tool/ci_run.sh flutter test integration_test/gpu_smoke_test.dart -d emulator-5554 2>&1 | tee artifacts/ANDROID-GLES-SMOKE.txt
  status=${PIPESTATUS[0]}
fi
if [ "$status" -ne 0 ]; then
  python3 - <<'PYERR'
from pathlib import Path
txt = Path('artifacts/ANDROID-GLES-SMOKE.txt').read_text(errors='replace')[-3500:]
txt = txt.replace('%','%25').replace('\n','%0A').replace('\r','%0D')
print('::error title=GPU smoke failure output::' + txt)
PYERR
fi
if [ "$status" -eq 0 ]; then
  adb shell wm density 240
  adb shell wm size 720x1280
  adb shell am force-stop com.sabor.royale
  sleep 2
  bash tool/ci_run.sh flutter test integration_test/gpu_benchmark_test.dart -d emulator-5554 --dart-define=GPU_BENCHMARK=true 2>&1 | tee artifacts/ANDROID-5000-TRIANGLES.txt
  status=${PIPESTATUS[0]}
  if [ "$status" -ne 0 ] && grep -Eq "loading .*gpu_benchmark_test.dart.*failed" artifacts/ANDROID-5000-TRIANGLES.txt && grep -Eq 'VmServiceDisappearedException|Connection closed|Connecting to the VM Service timed out' artifacts/ANDROID-5000-TRIANGLES.txt; then
    echo '::notice title=Benchmark VM startup retry::VM Service connection timed out on cold restart; retrying once.'
    adb shell am force-stop com.sabor.royale
    sleep 3
    bash tool/ci_run.sh flutter test integration_test/gpu_benchmark_test.dart -d emulator-5554 --dart-define=GPU_BENCHMARK=true 2>&1 | tee artifacts/ANDROID-5000-TRIANGLES.txt
    status=${PIPESTATUS[0]}
  fi
fi
adb logcat -d > artifacts/ANDROID-LOGCAT.txt
python3 - <<'PYCODE'
from pathlib import Path
lines = Path('artifacts/ANDROID-LOGCAT.txt').read_text(errors='replace').splitlines()
gpu_lines = '\n'.join(x for x in lines if 'TIMBERFALL-GPU' in x or 'FATAL EXCEPTION' in x)[-3500:]
perf_lines = '\n'.join(x for x in lines if 'TIMBERFALL-PERF' in x)[-3500:]
Path('artifacts/TIMBERFALL-PERF.txt').write_text(perf_lines + '\n')
def esc(s: str) -> str:
    return s.replace('%', '%25').replace('\n', '%0A').replace('\r', '%0D')
if gpu_lines:
    print('::notice title=Native GLES log::' + esc(gpu_lines))
if perf_lines:
    print('::notice title=TIMBERFALL-PERF frame telemetry (emulator SwiftShader)::' + esc(perf_lines))
smoke_lines = [x for x in Path('artifacts/ANDROID-GLES-SMOKE.txt').read_text(errors='replace').splitlines() if 'GPU-READINESS' in x or 'NATIVE-GLES-SMOKE' in x]
if smoke_lines:
    print('::notice title=Smoke stats summary::' + esc('\n'.join(smoke_lines[-4:])[:3500]))
PYCODE
adb shell dumpsys meminfo com.sabor.royale > artifacts/ANDROID-MEMINFO.txt
adb exec-out screencap -p > artifacts/ANDROID-SMOKE.png
exit "$status"
