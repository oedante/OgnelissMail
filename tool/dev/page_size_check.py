#!/usr/bin/env python3
"""Страницы памяти 16 КБ: годится ли сборка Android для Google Play.

    python3 tool/dev/page_size_check.py app-release.aab [app-arm64-v8a-release.apk …]

Google Play не принимает выпуск, если хоть одна 64-разрядная библиотека
собрана под страницы 4 КБ (02.01.2027, сборка 204). Проверяется каждая .so:
выравнивание сегментов LOAD — не меньше 16 КБ, а в APK несжатая библиотека
ещё и лежит по границе 16 КБ. У 32-разрядных таких страниц не бывает.

Код выхода: 0 — годится, 1 — нет (с именами библиотек), 2 — проверить не
удалось (файла нет, это не сборка или в ней нет 64-разрядных библиотек).
"""

import struct
import sys
import zipfile

PAGE = 16384
PT_LOAD = 1


def load_alignment(elf):
    """Наименьшее выравнивание сегментов LOAD; None — не 64-разрядный ELF."""
    if elf[:4] != b'\x7fELF' or elf[4] != 2:
        return None
    phoff, = struct.unpack_from('<Q', elf, 32)
    size, count = struct.unpack_from('<HH', elf, 54)
    aligns = []
    for i in range(count):
        at = phoff + i * size
        if struct.unpack_from('<I', elf, at)[0] == PT_LOAD:
            aligns.append(struct.unpack_from('<Q', elf, at + 48)[0])
    return min(aligns) if aligns else None


def check(path):
    """(проверено библиотек, [что не так])."""
    seen, bad = 0, []
    with zipfile.ZipFile(path) as z, open(path, 'rb') as raw:
        for i in z.infolist():
            if not i.filename.endswith('.so'):
                continue
            align = load_alignment(z.read(i))
            if align is None:
                continue
            seen += 1
            if align < PAGE:
                bad.append(f'{i.filename}: выравнивание {align} вместо {PAGE}')
            # В .aab место библиотеки в APK выбирает Google Play.
            if path.endswith('.apk') and i.compress_type == zipfile.ZIP_STORED:
                raw.seek(i.header_offset + 26)
                name, extra = struct.unpack('<HH', raw.read(4))
                if (i.header_offset + 30 + name + extra) % PAGE:
                    bad.append(f'{i.filename}: в APK лежит не по границе {PAGE}')
    return seen, bad


def main(paths):
    if not paths:
        print(__doc__)
        return 2
    code, total = 0, 0
    for path in paths:
        try:
            seen, bad = check(path)
        except (OSError, zipfile.BadZipFile, struct.error) as e:
            print(f'::error::Страницы 16 КБ: {path} не читается: {e}')
            return 2
        total += seen
        for b in bad:
            print(f'::error title=Страницы памяти 16 КБ::{path}: {b}')
            code = 1
        if not bad:
            print(f'{path}: 64-разрядных библиотек {seen}, все под страницы 16 КБ')
    if total == 0:
        print('::error::Страницы 16 КБ: 64-разрядных библиотек нет — проверять нечего')
        return 2
    return code


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
