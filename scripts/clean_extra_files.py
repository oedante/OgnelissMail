#!/usr/bin/env python3
"""Убрать из папки проекта лишние файлы — те, которых нет в архиве выпуска.

Просьба владельца 01.12.2026: «случайно часть файлов Dialer скопировал».
Образец — архив выпуска (tool/dev/make_archive.sh): что есть в нём, то
проекту нужно. Лишнее — остальное, кроме своего:

  * файлы Xcode, которые ведёте вы: project.pbxproj, права (*.entitlements),
    Signing.xcconfig, рабочие пространства, xcuserdata, Pods, Podfile.lock;
  * папки macos, windows, linux (их создаёт flutter create у вас);
  * всё, что проект не хранит в git (.gitignore): сборка (build, .dart_tool,
    .gradle), сгенерированный код базы, ключи (config/dart_defines.json,
    key.properties, *.jks, *.p8), настройки среды;
  * .DS_Store.

Без --delete — только список: что лишнее и какие файлы проекта отличаются
от архива (их могла перезаписать копия Dialer). С --delete лишнее не
удаляется, а переносится в ~/.ogneliss/removed-extra/<дата>/ с теми же
путями — вернуть можно оттуда; пустые папки после переноса убираются.
Отличающиеся файлы скрипт не трогает: их возвращает распаковка архива
(bash scripts/update_from_archive.sh <архив>).

    python3 scripts/clean_extra_files.py ~/Downloads/ogneliss-mail-2.7.8+179.zip
    python3 scripts/clean_extra_files.py ~/Downloads/ogneliss-mail-2.7.8+179.zip --delete

Скрипт лежит не в папке проекта (скачан отдельно) — папку укажите:
    python3 clean_extra_files.py АРХИВ --project ~/Projects/ogneliss-mail
"""

from __future__ import annotations  # Python 3.9 на Mac (Xcode Command Line Tools)

import argparse
import datetime
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

PREFIX = 'ogneliss-mail/'

# Папки, которые не просматриваются: свои или сборка (большие, их ведут
# инструменты).
SKIP_DIRS = {
    '.git', '.dart_tool', 'build', '.gradle', '.idea', '.vscode', 'Pods', '.symlinks', 'node_modules',
    '__pycache__', '.cxx', 'xcuserdata', 'DerivedData', 'ephemeral',
}
# Папки верхнего уровня, которые целиком ваши (flutter create).
OWN_TOP = {'macos', 'windows', 'linux'}
# Файлы Xcode, которые ведёте вы (в архиве их нет или они лежат в
# ios/xcode-base — см. tool/dev/make_archive.sh).
OWN_FILES = {
    'ios/Runner.xcodeproj/project.pbxproj',
    'ios/Runner.xcodeproj/project.pbxproj.bak',
    'ios/Runner.xcodeproj/.base_seen',
    'ios/Runner/Runner.entitlements',
    'ios/Flutter/Signing.xcconfig',
    'ios/Runner.xcworkspace/contents.xcworkspacedata',
    'ios/Podfile.lock',
}
OWN_PREFIXES = (
    'ios/Runner.xcodeproj/project.xcworkspace/',
    'ios/Runner.xcodeproj/xcshareddata/',
    'ios/Runner.xcworkspace/xcshareddata/',
)


def archive_files(zip_path: str) -> tuple[dict[str, zipfile.ZipInfo], str]:
    """Файлы архива (путь внутри проекта → запись) и имя пакета из pubspec."""
    z = zipfile.ZipFile(zip_path)
    files: dict[str, zipfile.ZipInfo] = {}
    for info in z.infolist():
        if info.is_dir() or not info.filename.startswith(PREFIX):
            continue
        rel = info.filename[len(PREFIX):]
        files[rel] = info
        # Файлы Xcode из ios/xcode-base и project.pbxproj.base — на своих местах.
        if rel.startswith('ios/xcode-base/'):
            files.setdefault('ios/' + rel[len('ios/xcode-base/'):], info)
        if rel == 'ios/Runner.xcodeproj/project.pbxproj.base':
            files.setdefault('ios/Runner.xcodeproj/project.pbxproj', info)
    if 'pubspec.yaml' not in files:
        sys.exit('В архиве нет ogneliss-mail/pubspec.yaml — это не архив проекта.')
    name = package_name(z.read(files['pubspec.yaml']).decode('utf-8', 'replace'))
    return files, name


def package_name(pubspec: str) -> str:
    m = re.search(r'^name:\s*(\S+)', pubspec, re.M)
    return m.group(1) if m else ''


def own(rel: str) -> bool:
    top = rel.split('/', 1)[0]
    base = os.path.basename(rel)
    return (
        top in OWN_TOP
        or rel in OWN_FILES
        or rel.startswith(OWN_PREFIXES)
        or base == '.DS_Store'
        or rel.endswith('.entitlements') and rel.startswith('ios/')
    )


def local_files(root: str) -> list[str]:
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        rel_dir = os.path.relpath(dirpath, root)
        rel_dir = '' if rel_dir == '.' else rel_dir.replace(os.sep, '/')
        keep = []
        for d in dirnames:
            rel = f'{rel_dir}/{d}' if rel_dir else d
            if d in SKIP_DIRS or (not rel_dir and d in OWN_TOP):
                continue
            if os.path.islink(os.path.join(dirpath, d)):
                continue
            keep.append(d)
        dirnames[:] = keep
        for f in filenames:
            out.append(f'{rel_dir}/{f}' if rel_dir else f)
    return out


def gitignored(root: str, paths: list[str]) -> set[str]:
    """Пути, которые проект не хранит в git (.gitignore папки проекта)."""
    if not paths or shutil.which('git') is None:
        return set()
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['git', 'init', '-q', tmp], check=True, stdout=subprocess.DEVNULL)
        r = subprocess.run(
            ['git', f'--git-dir={tmp}/.git', f'--work-tree={root}', 'check-ignore', '--no-index', '--stdin', '-z'],
            input='\0'.join(paths).encode('utf-8'),
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            cwd=root,
        )
    return {p for p in r.stdout.decode('utf-8', 'replace').split('\0') if p}


def differs(root: str, rel: str, info: zipfile.ZipInfo, z: zipfile.ZipFile) -> bool:
    path = os.path.join(root, rel)
    try:
        if os.path.getsize(path) != info.file_size:
            return True
        with open(path, 'rb') as f:
            return f.read() != z.read(info)
    except OSError:
        return False


def project_root(arg: str | None) -> str:
    if arg:
        return os.path.abspath(os.path.expanduser(arg))
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if os.path.isfile(os.path.join(here, 'pubspec.yaml')):
        return here
    if os.path.isfile('pubspec.yaml'):
        return os.getcwd()
    sys.exit('Не найдена папка проекта: укажите её — --project ~/путь/к/ogneliss-mail')


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='Лишние файлы в папке проекта — по архиву выпуска.')
    ap.add_argument('archive', help='архив выпуска, например ~/Downloads/ogneliss-mail-2.7.8+179.zip')
    ap.add_argument('--project', help='папка проекта (по умолчанию — та, где лежит скрипт)')
    ap.add_argument('--delete', action='store_true', help='перенести лишнее в ~/.ogneliss/removed-extra/<дата>/')
    ap.add_argument('--backup-dir', help=argparse.SUPPRESS)
    args = ap.parse_args(argv)

    zip_path = os.path.abspath(os.path.expanduser(args.archive))
    if not os.path.isfile(zip_path):
        sys.exit(f'Нет файла архива: {zip_path}')
    root = project_root(args.project)
    files, name = archive_files(zip_path)
    try:
        with open(os.path.join(root, 'pubspec.yaml'), encoding='utf-8') as f:
            local_name = package_name(f.read())
    except OSError:
        sys.exit(f'В папке {root} нет pubspec.yaml — это не папка проекта.')
    if local_name != name:
        sys.exit(f'Папка {root} — проект «{local_name}», а архив — «{name}». Ничего не трогаю.')

    local = local_files(root)
    # Сам скрипт (в архивах до 2.7.9 его нет) — не лишний.
    me = os.path.relpath(os.path.abspath(__file__), root).replace(os.sep, '/')
    candidates = [p for p in local if p not in files and not own(p) and p != me]
    ignored = gitignored(root, candidates)
    extra = sorted(p for p in candidates if p not in ignored)

    z = zipfile.ZipFile(zip_path)
    changed = sorted(
        p for p in local
        if p in files and not own(p) and p not in ignored and differs(root, p, files[p], z)
        and not p.startswith('ios/xcode-base/')
    )

    print(f'Папка проекта: {root}')
    print(f'Архив: {os.path.basename(zip_path)} — файлов {len(files)}')
    if not extra:
        print('Лишних файлов нет.')
    else:
        print(f'\nЛишние файлы (нет в архиве): {len(extra)}')
        for p in extra:
            print(f'  {p}')
    if changed:
        print(f'\nОтличаются от архива: {len(changed)} — возможно, перезаписаны копией.')
        for p in changed[:50]:
            print(f'  {p}')
        if len(changed) > 50:
            print(f'  … и ещё {len(changed) - 50}')
        print('Вернуть их как в архиве: bash scripts/update_from_archive.sh ' + args.archive)

    if not extra:
        return 0
    if not args.delete:
        print('\nЭто только список. Перенести лишнее (можно вернуть):')
        print(f'  python3 {os.path.relpath(os.path.abspath(__file__))} {args.archive} --delete'
              + (f' --project {args.project}' if args.project else ''))
        return 0

    stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    dest = os.path.abspath(os.path.expanduser(args.backup_dir or f'~/.ogneliss/removed-extra/{stamp}'))
    dirs = set()
    for p in extra:
        src = os.path.join(root, p)
        dst = os.path.join(dest, p)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.move(src, dst)
        d = os.path.dirname(p)
        while d:
            dirs.add(d)
            d = os.path.dirname(d)
    # Пустые папки после переноса — тоже лишние (самые глубокие — первыми).
    removed_dirs = 0
    for d in sorted(dirs, key=lambda x: x.count('/'), reverse=True):
        path = os.path.join(root, d)
        try:
            if os.path.isdir(path) and not os.listdir(path):
                os.rmdir(path)
                removed_dirs += 1
        except OSError:
            pass
    print(f'\nПеренесено файлов: {len(extra)}, пустых папок убрано: {removed_dirs}')
    print(f'Лежат здесь (вернуть — скопировать обратно): {dest}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
