"""Отправка во «Внутреннее тестирование»: против подставного Google Play."""

import base64
import http.server
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import play_internal as p  # noqa: E402

BUNDLE = b'PK' + b'x' * 300000
TEXTS = {'ru-RU': 'Проверка'}


class Fake(http.server.BaseHTTPRequestHandler):
    """Ровно те адреса, что в описании API; всё остальное — 404."""

    def log_message(self, *a):
        pass

    def _go(self):
        s = self.server
        n = int(self.headers.get('Content-Length') or 0)
        body = self.rfile.read(n)
        s.calls.append((self.command, self.path, body))
        base = f'/androidpublisher/v3/applications/{p.PACKAGE}/edits'
        for rule in s.fail:
            if rule[0] in f'{self.command} {self.path}' and rule[3] > 0:
                rule[3] -= 1
                return self._out(rule[1], {'error': {'message': rule[2]}})
        if self.path == '/token':
            return self._out(200, {'access_token': 'T0KEN'})
        if self.headers.get('Authorization') != 'Bearer T0KEN':
            return self._out(401, {'error': {'message': 'no auth'}})
        routes = {
            ('POST', base): {'id': 'E1'},
            ('GET', f'{base}/E1/bundles'): {'bundles': [{'versionCode': 190}, {'versionCode': s.top}]},
            ('GET', f'{base}/E1/apks'): {},
            ('GET', f'{base}/E1/tracks'): {'tracks': [{'track': 'production', 'releases': [{'versionCodes': ['202']}]},
                                                      {'track': 'internal'}]},
            ('POST', f'/upload{base}/E1/bundles?uploadType=media'): {'versionCode': s.code},
            ('PUT', f'{base}/E1/tracks/internal'): {},
            ('POST', f'{base}/E1:commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW'): {'id': 'E1'},
            ('DELETE', f'{base}/E1'): None,
        }
        if (self.command, self.path) not in routes:
            return self._out(404, {'error': {'message': 'not found'}})
        self._out(200, routes[(self.command, self.path)])

    def _out(self, status, data):
        raw = b'' if data is None else json.dumps(data).encode()
        self.send_response(status)
        self.send_header('Content-Length', str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    do_GET = do_POST = do_PUT = do_DELETE = _go


class PlayTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pem = subprocess.run(['openssl', 'genrsa', '2048'], capture_output=True, text=True, check=True).stdout

    def setUp(self):
        self.srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Fake)
        self.srv.calls, self.srv.fail, self.srv.top, self.srv.code = [], [], 205, 206
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{self.srv.server_port}'
        key = p.account(json.dumps({'type': 'service_account', 'private_key': self.pem, 'client_email': 'bot@x.example'}))
        self.play = p.Play(key, api=url, token=url + '/token', pause=0)
        self.dir = tempfile.TemporaryDirectory()
        self.aab = os.path.join(self.dir.name, 'a.aab')
        with open(self.aab, 'wb') as f:
            f.write(BUNDLE)
        with open(os.path.join(self.dir.name, 'pubspec.yaml'), 'w', encoding='utf-8') as f:
            f.write('name: x\nversion: 2.11.1+202\n')

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()
        self.dir.cleanup()

    def _did(self, method, part):
        return [c for c in self.srv.calls if c[0] == method and part in c[1]]

    def test_next_code(self):
        self.assertEqual(p.next_code(self.play, self.dir.name), 206, 'больше всех загруженных')
        self.assertTrue(self._did('DELETE', '/edits/E1'), 'правка убрана')
        self.srv.top = 5
        self.assertEqual(p.next_code(self.play, self.dir.name), 203, 'номер из pubspec уже выпущен')
        with open(os.path.join(self.dir.name, 'pubspec.yaml'), 'w', encoding='utf-8') as f:
            f.write('name: x\nversion: 2.11.2+204\n')
        self.assertEqual(p.next_code(self.play, self.dir.name), 204, 'номер из pubspec свободен')

    def test_signature_is_valid(self):
        self.play.login()
        from urllib.parse import parse_qs
        jwt = parse_qs(self.srv.calls[0][2].decode())['assertion'][0]
        head, claim, sig = jwt.split('.')
        pad = lambda s: base64.urlsafe_b64decode(s + '=' * (-len(s) % 4))  # noqa: E731
        self.assertEqual(json.loads(pad(claim))['scope'], p.SCOPE)
        files = {}
        for name, data in (('k', self.pem.encode()), ('s', pad(sig)), ('t', f'{head}.{claim}'.encode())):
            files[name] = os.path.join(self.dir.name, name)
            with open(files[name], 'wb') as f:
                f.write(data)
        r = subprocess.run(['openssl', 'dgst', '-sha256', '-prverify', files['k'], '-signature', files['s'], files['t']],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_upload(self):
        self.assertEqual(p.upload(self.play, self.aab, 206, p.notes()), 206)
        self.assertEqual(self._did('POST', '/upload/')[0][2], BUNDLE, 'файл ушёл целиком')
        track = json.loads(self._did('PUT', '/tracks/')[0][2])
        self.assertEqual(track['track'], 'internal')
        self.assertEqual(track['releases'][0]['versionCodes'], ['206'])
        sent = {n['language']: n['text'] for n in track['releases'][0]['releaseNotes']}
        self.assertEqual(sent, p.notes(), '«Что нового» — на всех языках')
        self.assertEqual(len(sent), 27)
        self.assertEqual(len(self._did('POST', ':commit')), 1)
        self.assertFalse(self._did('DELETE', ''))

    def test_wrong_code_is_not_released(self):
        with self.assertRaises(p.PlayError):
            p.upload(self.play, self.aab, 210, TEXTS)
        self.assertFalse(self._did('PUT', '/tracks/') or self._did('POST', ':commit'))
        self.assertTrue(self._did('DELETE', '/edits/E1'))

    def test_server_hiccup_retries_upload(self):
        self.srv.fail = [['/upload/', 503, 'backend', 2]]
        self.assertEqual(p.upload(self.play, self.aab, 206, TEXTS), 206)
        self.assertEqual(len(self._did('POST', '/upload/')), 3)

    def test_refusals_are_explained(self):
        for part, status, said, want in (
                ('POST /androidpublisher', 403, 'The caller bot@x.example does not have permission', 'шаг 3'),
                ('POST /androidpublisher', 403, 'Google Play Android Developer API has not been used in project 1', 'шаг 1'),
                (':commit', 400, 'Changes are currently in review', 'Ничего не отменено'),
                ('/token', 400, 'invalid_grant', 'шаги 2 и 4')):
            self.srv.fail = [[part, status, said, 9]]
            with self.assertRaises(p.PlayError) as e:
                p.upload(self.play, self.aab, 206, TEXTS)
            self.assertIn(want, str(e.exception))
            self.assertNotIn('@', str(e.exception), 'журнал открытый: адресов нет')

    def _notes(self, texts):
        path = os.path.join(self.dir.name, p.NOTES)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as f:
            f.write('## Google Play\n\n```\n' + '\n'.join(f'<{k}>\n{v}\n</{k}>' for k, v in texts.items()) + '\n```\n')
        return p.notes(self.dir.name)

    def test_notes_in_all_languages(self):
        with self.assertRaises(p.PlayError):
            p.notes(self.dir.name)  # файла нет
        full = {x: f'• {x}' for x in p.LANGUAGES}
        self.assertEqual(self._notes(full), full)
        for broken, want in (
                ({k: v for k, v in full.items() if k != 'ja-JP'}, 'ja-JP'),
                ({**full, 'th': ' '}, 'th'),
                ({**full, 'xx-XX': '•'}, 'xx-XX'),
                ({**full, 'de-DE': 'ж' * 501}, 'de-DE (501)')):
            with self.assertRaises(p.PlayError) as e:
                self._notes(broken)
            self.assertIn(want, str(e.exception))

    def test_bad_secret(self):
        for raw in ('', 'abc', '{}', '[]', '{"type":"authorized_user"}'):
            with self.assertRaises(p.PlayError) as e:
                p.account(raw)
            self.assertIn('шаг 4', str(e.exception))
        with self.assertRaises(p.PlayError):
            p.sign('x', 'не ключ')


if __name__ == '__main__':
    unittest.main()
