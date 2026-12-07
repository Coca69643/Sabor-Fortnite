#!/usr/bin/env bash
# Preserve the command exit code and expose failure context as a check annotation.
# Useful in clients that can read the Checks API but not Actions' log CDN.
set -uo pipefail
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [ "$status" -eq 0 ]; then
  python3 - "$log" <<'PYOK'
from pathlib import Path
import sys
text=Path(sys.argv[1]).read_text(errors='replace')[-1600:]
text=text.replace('%','%25').replace('\r','%0D').replace('\n','%0A')
print('::notice title=Verified command output::'+text)
PYOK
fi
if [ "$status" -ne 0 ]; then
  python3 - "$log" <<'PY'
from pathlib import Path
import sys
import re
text = Path(sys.argv[1]).read_text(errors='replace')
lines = text.splitlines()
# Xcode can append a large generic failure footer; keep compiler diagnostics too.
interesting = [line for i, line in enumerate(lines)
               if any(word in line.lower() for word in ('error', 'warning', 'info •', 'exception', 'failed'))]
# Each annotation can be truncated by the Checks client. Emit failing test
# groups separately so later cases retain their assertion/stack details.
for group in re.findall(r'::group::[^\n]*\(failed\).*?::endgroup::', text, re.S):
    group = group.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')
    print(f'::error title=Test assertion details::{group[:6000]}')
context = '\n'.join(interesting)[:2500] + '\n--- output tail ---\n' + text[-1200:]
context = context.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')
print(f'::error title=Command failure details::{context}')
PY
fi
exit "$status"
