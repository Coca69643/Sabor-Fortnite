#!/usr/bin/env bash
set -uo pipefail
mkdir -p artifacts
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell input keyevent KEYCODE_MENU
adb logcat -c
python3 tool/capture_smoke_screens.py &
CAPTURE_PID=$!
trap 'kill "$CAPTURE_PID" 2>/dev/null || true' EXIT
bash tool/ci_run.sh flutter test integration_test/gpu_smoke_test.dart -d emulator-5554 2>&1 | tee artifacts/ANDROID-GLES-SMOKE.txt
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ] && grep -Eq "loading .*gpu_smoke_test.dart.*failed" artifacts/ANDROID-GLES-SMOKE.txt && grep -Eq 'VmServiceDisappearedException|Connection closed before full header was received' artifacts/ANDROID-GLES-SMOKE.txt && ! grep -q 'GPU-READINESS' artifacts/ANDROID-GLES-SMOKE.txt; then
  cp artifacts/ANDROID-GLES-SMOKE.txt artifacts/ANDROID-VM-STARTUP-ATTEMPT1.txt
  echo '::notice title=Emulator startup retry::VM connection closed before test load. Retrying once; first attempt log retained. No assertion or GLES failure is retried.'
  adb shell am force-stop com.sabor.royale
  bash tool/ci_run.sh flutter test integration_test/gpu_smoke_test.dart -d emulator-5554 2>&1 | tee artifacts/ANDROID-GLES-SMOKE.txt
  status=${PIPESTATUS[0]}
fi
if [ "$status" -eq 0 ]; then
  bash tool/ci_run.sh flutter test integration_test/gpu_benchmark_test.dart -d emulator-5554 --dart-define=GPU_BENCHMARK=true 2>&1 | tee artifacts/ANDROID-5000-TRIANGLES.txt
  status=${PIPESTATUS[0]}
fi
adb logcat -d > artifacts/ANDROID-LOGCAT.txt
python3 - <<'PYCODE'
from pathlib import Path
lines=Path('artifacts/ANDROID-LOGCAT.txt').read_text(errors='replace').splitlines()
selected='\n'.join(x for x in lines if 'TIMBERFALL-GPU' in x or 'FATAL EXCEPTION' in x)[-5000:]
selected=selected.replace('%','%25').replace('\n','%0A').replace('\r','%0D')
print('::notice title=Native GLES log::'+selected)
PYCODE
# Tiny review thumbnails are also surfaced through Checks when artifact CDN is
# unreachable from editing sandbox. Originals remain in the evidence artifact.
python3 - <<'PYIMAGE'
try:
 from PIL import Image
 import base64,io
 from pathlib import Path
 for file in sorted(Path('artifacts').glob('SCREEN-*.png')):
  image=Image.open(file).convert('RGB');image.thumbnail((480,270))
  out=io.BytesIO();image.save(out,format='JPEG',quality=65)
  encoded=base64.b64encode(out.getvalue()).decode()
  chunks=[encoded[i:i+3000] for i in range(0,len(encoded),3000)]
  for index,chunk in enumerate(chunks):
   print(f'::notice title={file.stem}-part-{index+1:02d}-of-{len(chunks):02d}::{chunk}')
except ImportError:
 print('Pillow unavailable; original screenshots remain in artifact.')
PYIMAGE
adb shell dumpsys meminfo com.sabor.royale > artifacts/ANDROID-MEMINFO.txt
adb exec-out screencap -p > artifacts/ANDROID-SMOKE.png
exit "$status"
