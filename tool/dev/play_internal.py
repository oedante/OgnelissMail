#!/usr/bin/env python3
"""Сборка во «Внутреннее тестирование» Google Play (01.01.2027, просьба владельца).

Запускает .github/workflows/play-internal.yml, по кнопке. Действия:

    python3 tool/dev/play_internal.py check-notes
        «Что нового» для теста (docs/release/STORE_NOTES_TEST.md): все 27
        языков, не длиннее 500 знаков;
    python3 tool/dev/play_internal.py next-code
        номер сборки: из pubspec.yaml, если он больше всех, что Google Play
        уже принимал; занят — следующий свободный;
    python3 tool/dev/play_internal.py upload app-release.aab --code 204
        загрузить с этими текстами и раздать списку внутреннего тестирования.

Ключ сервисного аккаунта — в переменной PLAY_SERVICE_ACCOUNT_JSON (секрет
GitHub); в журнал он не выводится. Журнал открытого репозитория видят все,
поэтому адреса почты из ответов Google вырезаются.

Только стандартная библиотека и openssl: чужому коду ключ не передаётся.
Публичных выпусков скрипт не касается: дорожка всегда internal, а если у
Google на рассмотрении есть другие изменения — ошибка, рассмотрение не
отменяется (ERROR_IF_IN_REVIEW; по умолчанию Google его отменяет).

Описание API: https://androidpublisher.googleapis.com/$discovery/rest?version=v3
Как настроить — docs/release/OWNER_STEPS_PLAY_INTERNAL.md.
"""

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from release_body import blocks  # noqa: E402 — тот же разбор, что у страницы выпуска

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PACKAGE = 'com.ogneliss.mail'
TRACK = 'internal'
API = 'https://androidpublisher.googleapis.com'
TOKEN = 'https://oauth2.googleapis.com/token'
SCOPE = 'https://www.googleapis.com/auth/androidpublisher'
# Больше Google Play не принимает (versionCode).
MAX_CODE = 2100000000
MAX_NOTES = 500
NOTES = os.path.join('docs', 'release', 'STORE_NOTES_TEST.md')
# Языки страницы приложения в Google Play — те же, что у приложения.
LANGUAGES = ('ru-RU en-US de-DE fr-FR ar hu-HU vi da-DK iw-IL id es-ES it-IT zh-CN ko-KR nl-NL no-NO pl-PL pt-BR '
             'ro sk th tr-TR fi-FI hi-IN cs-CZ sv-SE ja-JP').split()


class PlayError(Exception):
    """Понятная владельцу причина."""


def clean(text: str) -> str:
    return re.sub(r'[\w.+-]+@[\w.-]+', '<адрес>', text)


def explain(status: int, message: str) -> str:
    """Причина отказа Google: что сделать, затем слова Google."""
    m = message.lower()
    if 'has not been used' in m or 'is disabled' in m:
        hint = 'В проекте Google Cloud не включён «Google Play Android Developer API» (шаг 1).'
    elif status == 401 or 'invalid_grant' in m:
        hint = 'Google не принял ключ: он удалён или вставлен в секрет не целиком (шаги 2 и 4).'
    elif status == 403:
        hint = ('Нет права: пригласите сервисный аккаунт в Play Console с доступом к приложению '
                'и правом выпуска в тестовые дорожки (шаг 3). Новое право может заработать не сразу.')
    elif status == 404:
        hint = f'Google Play не знает приложения {PACKAGE} в этом аккаунте разработчика.'
    elif 'draft app' in m:
        hint = 'Приложение в Google Play ещё черновик: первый выпуск нужно сделать вручную.'
    elif 'already been used' in m:
        hint = 'Этот номер сборки уже занят. Запустите отправку ещё раз — номер будет следующим.'
    elif 'review' in m:
        hint = ('У Google на рассмотрении другие изменения приложения. Ничего не отменено: '
                'дождитесь решения и запустите ещё раз.')
    else:
        hint = 'Google Play ответил отказом.'
    return f'{hint} Ответ Google ({status}): {clean(message)[:600]}'


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


def sign(text: str, private_key: str) -> bytes:
    """RS256 средствами openssl; ключ — во временном файле только для нас."""
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, 'k.pem')
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, 'w') as f:
            f.write(private_key)
        r = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', path], input=text.encode(), capture_output=True)
    if r.returncode != 0:
        raise PlayError('Ключ в секрете PLAY_SERVICE_ACCOUNT_JSON повреждён: вставьте файл JSON целиком (шаг 4).')
    return r.stdout


def account(raw: str) -> dict:
    if not raw.strip():
        raise PlayError('Нет секрета PLAY_SERVICE_ACCOUNT_JSON (docs/release/OWNER_STEPS_PLAY_INTERNAL.md, шаг 4).')
    try:
        a = json.loads(raw)
    except ValueError:
        a = None
    if not isinstance(a, dict) or a.get('type') != 'service_account' or not a.get('private_key') or not a.get('client_email'):
        raise PlayError('В секрете PLAY_SERVICE_ACCOUNT_JSON не ключ сервисного аккаунта: '
                        'вставьте скачанный файл JSON целиком (шаг 4).')
    return a


def pubspec_code(root: str = ROOT) -> int:
    with open(os.path.join(root, 'pubspec.yaml'), encoding='utf-8') as f:
        m = re.search(r'^version:\s*\S+\+(\d+)\s*$', f.read(), re.M)
    if not m:
        raise PlayError('В pubspec.yaml нет номера сборки (version: 1.2.3+45).')
    return int(m.group(1))


def notes(root: str = ROOT) -> dict[str, str]:
    """Тексты «Что нового» по языкам — все или ни одного."""
    try:
        with open(os.path.join(root, NOTES), encoding='utf-8') as f:
            got = blocks(f.read())
    except OSError:
        raise PlayError(f'Нет файла {NOTES} с текстами «Что нового».') from None
    missing = [x for x in LANGUAGES if not got.get(x, '').strip()]
    if missing:
        raise PlayError(f'{NOTES}: нет текста на языках {", ".join(missing)}.')
    extra = [x for x in got if x not in LANGUAGES]
    if extra:
        raise PlayError(f'{NOTES}: таких языков в Google Play у приложения нет — {", ".join(extra)}.')
    long = [f'{x} ({len(t)})' for x, t in got.items() if len(t) > MAX_NOTES]
    if long:
        raise PlayError(f'{NOTES}: длиннее {MAX_NOTES} знаков — {", ".join(long)}.')
    return got


class Play:
    def __init__(self, key: dict, api: str = API, token: str = TOKEN, pause: float = 5):
        self._key, self._api, self._token_url, self._pause = key, api, token, pause
        self._token = ''

    def _send(self, req: urllib.request.Request, timeout: int = 60) -> dict:
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                body = r.read()
        except urllib.error.HTTPError as e:
            raw = e.read().decode('utf-8', 'replace')
            try:
                err = json.loads(raw)
                detail = err.get('error')
                text = detail.get('message', '') if isinstance(detail, dict) else f"{detail} {err.get('error_description', '')}"
            except (ValueError, AttributeError):
                text = raw[:300]
            raise PlayError(explain(e.code, text)) from None
        except OSError as e:
            raise PlayError(f'Нет связи с Google Play: {clean(str(e))}') from None
        return json.loads(body) if body.strip() else {}

    def login(self) -> None:
        now = int(time.time())
        head = b64(json.dumps({'alg': 'RS256', 'typ': 'JWT'}).encode())
        claim = b64(json.dumps({
            'iss': self._key['client_email'], 'scope': SCOPE, 'aud': TOKEN, 'iat': now, 'exp': now + 3600}).encode())
        jwt = f'{head}.{claim}.' + b64(sign(f'{head}.{claim}', self._key['private_key']))
        r = self._send(urllib.request.Request(self._token_url, data=urllib.parse.urlencode({
            'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion': jwt}).encode()))
        self._token = r.get('access_token', '')
        if not self._token:
            raise PlayError('Google не выдал доступ по ключу.')

    def call(self, method: str, path: str, body=None, query: str = '') -> dict:
        req = urllib.request.Request(
            f'{self._api}/androidpublisher/v3/applications/{PACKAGE}/{path}{query}', method=method,
            data=json.dumps(body).encode() if body is not None else (b'' if method == 'POST' else None),
            headers={'Authorization': f'Bearer {self._token}', 'Content-Type': 'application/json'})
        return self._send(req)

    def edit(self) -> str:
        return self.call('POST', 'edits', {})['id']

    def drop(self, edit: str) -> None:
        # Незавершённая правка на приложение не влияет — убираем за собой.
        try:
            self.call('DELETE', f'edits/{edit}')
        except PlayError:
            pass

    def used(self, edit: str) -> int:
        """Самый большой номер сборки, известный Google Play."""
        codes = [0]
        for kind in ('bundles', 'apks'):
            codes += [int(b.get('versionCode', 0)) for b in self.call('GET', f'edits/{edit}/{kind}').get(kind, [])]
        for t in self.call('GET', f'edits/{edit}/tracks').get('tracks', []):
            for r in t.get('releases', []):
                codes += [int(c) for c in r.get('versionCodes', [])]
        return max(codes)

    def put_bundle(self, edit: str, path: str) -> int:
        size = os.path.getsize(path)
        for attempt in range(3):
            with open(path, 'rb') as f:
                req = urllib.request.Request(
                    f'{self._api}/upload/androidpublisher/v3/applications/{PACKAGE}/edits/{edit}/bundles?uploadType=media',
                    method='POST', data=f,
                    headers={'Authorization': f'Bearer {self._token}', 'Content-Type': 'application/octet-stream',
                             'Content-Length': str(size)})
                try:
                    return int(self._send(req, timeout=900)['versionCode'])
                except PlayError as e:
                    again = re.search(r'Нет связи|\(5\d\d\)', str(e))
                    if not again or attempt == 2:
                        raise
                    print(f'Загрузка прервалась, ещё раз ({attempt + 2} из 3)', flush=True)
            time.sleep(self._pause)
        raise AssertionError('недостижимо')


def next_code(play: Play, root: str = ROOT) -> int:
    play.login()
    edit = play.edit()
    try:
        code = max(play.used(edit) + 1, pubspec_code(root))
    finally:
        play.drop(edit)
    if code > MAX_CODE:
        raise PlayError(f'Номер сборки {code} больше, чем принимает Google Play.')
    return code


def upload(play: Play, path: str, expect: int, texts: dict[str, str]) -> int:
    play.login()
    edit = play.edit()
    try:
        code = play.put_bundle(edit, path)
        if code != expect:
            raise PlayError(f'В файле сборка {code}, а ожидалась {expect}: отправка остановлена.')
        play.call('PUT', f'edits/{edit}/tracks/{TRACK}', {'track': TRACK, 'releases': [{
            'versionCodes': [str(code)], 'status': 'completed',
            'releaseNotes': [{'language': x, 'text': t} for x, t in texts.items()]}]})
        play.call('POST', f'edits/{edit}:commit', query='?changesInReviewBehavior=ERROR_IF_IN_REVIEW')
    except BaseException:
        play.drop(edit)
        raise
    return code


def main() -> int:
    p = argparse.ArgumentParser(description='Внутреннее тестирование Google Play')
    sub = p.add_subparsers(dest='cmd', required=True)
    sub.add_parser('next-code')
    sub.add_parser('check-notes')
    u = sub.add_parser('upload')
    u.add_argument('bundle')
    u.add_argument('--code', type=int, required=True)
    a = p.parse_args()
    try:
        if a.cmd == 'check-notes':
            got = notes()
            print(f'«Что нового»: языков {len(got)}, самый длинный текст — {max(map(len, got.values()))} из {MAX_NOTES}.')
            return 0
        play = Play(account(os.environ.get('PLAY_SERVICE_ACCOUNT_JSON', '')))
        if a.cmd == 'next-code':
            print(next_code(play))
        else:
            texts = notes()
            code = upload(play, a.bundle, a.code, texts)
            print(f'Сборка {code} — во внутреннем тестировании, «Что нового» — на {len(texts)} языках.')
    except PlayError as e:
        text = str(e).replace('%', '%25').replace('\r', ' ').replace('\n', ' ')
        print(f'::error title=Google Play::{text}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
