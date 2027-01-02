#!/usr/bin/env bash
# Снимки для README.md и README.ru.md → docs/screenshots/{en,ru}/*.webp.
# Нужны Flutter и Python с Pillow. Часовой пояс сдвигается так, чтобы на
# снимках было рабочее утро, 10:24, когда бы ни шёл запуск.
#   bash tool/shots/readme_shots.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
TZ=$(python3 - <<'PY'
from datetime import datetime, timedelta, timezone
now = datetime.now(timezone.utc).replace(tzinfo=None)
best = None
for d in (-1, 0, 1):
    at = (now + timedelta(days=d)).replace(hour=10, minute=24)
    shift = round((at - now).total_seconds() / 60)
    # Рабочий день, если до него меньше суток; иначе (день субботы) — ближайший.
    rank = (at.weekday() >= 5, abs(shift))
    if abs(shift) < 24 * 60 and (best is None or rank < best[0]):
        best = (rank, shift)
best = best[1]
m = abs(best)
print(f"XXX{'-' if best >= 0 else '+'}{m // 60:02d}:{m % 60:02d}")
PY
)
export TZ
flutter test --no-pub tool/shots/readme_shots_test.dart --update-goldens
python3 - <<'PY'
import os
from PIL import Image
for lang in ('ru', 'en'):
    os.makedirs(f'docs/screenshots/{lang}', exist_ok=True)
    for name in ('mail', 'message', 'calendar', 'my-day', 'menu', 'tasks', 'dark', 'desktop'):
        im = Image.open(f'tool/shots/out/readme_{lang}_{name}.png').convert('RGB')
        w = 1440 if name == 'desktop' else 540
        im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
        im.save(f'docs/screenshots/{lang}/{name}.webp', quality=92, method=6)
PY
du -sh docs/screenshots
