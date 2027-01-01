"""Проверка страниц 16 КБ — на маленьких сборках, собранных здесь же."""

import contextlib
import io
import os
import struct
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import page_size_check as p  # noqa: E402


def elf(align, bits=64):
    if bits == 32:
        return b'\x7fELF\x01' + bytes(100)
    head = bytearray(64)
    head[:5] = b'\x7fELF\x02'
    struct.pack_into('<Q', head, 32, 64)
    struct.pack_into('<HH', head, 54, 56, 2)
    note = struct.pack('<IIQQQQQQ', 4, 0, 0, 0, 0, 0, 0, 4)
    load = struct.pack('<IIQQQQQQ', 1, 5, 0, 0, 0, 0, 0, align)
    return bytes(head) + note + load


class PageSizeTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def run_on(self, name, libs, compress=zipfile.ZIP_DEFLATED, at_page=True):
        path = os.path.join(self.dir.name, name)
        with zipfile.ZipFile(path, 'w') as z:
            for lib, data in libs.items():
                i = zipfile.ZipInfo(lib)
                i.compress_type = compress
                if compress == zipfile.ZIP_STORED:
                    here = z.fp.tell() + 30 + len(lib)
                    i.extra = bytes((-here) % p.PAGE + (0 if at_page else 4))
                z.writestr(i, data)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = p.main([path])
        return code, out.getvalue()

    def test_bundle(self):
        good = {'base/lib/arm64-v8a/a.so': elf(16384), 'base/lib/x86_64/a.so': elf(65536)}
        self.assertEqual(self.run_on('ok.aab', good)[0], 0)
        code, text = self.run_on('bad.aab', {**good, 'base/lib/arm64-v8a/old.so': elf(4096)})
        self.assertEqual(code, 1)
        self.assertIn('old.so', text)
        self.assertNotIn('a.so', text)

    def test_32_bit_is_not_checked(self):
        libs = {'base/lib/armeabi-v7a/a.so': elf(0, 32), 'base/lib/arm64-v8a/a.so': elf(16384)}
        self.assertEqual(self.run_on('mixed.aab', libs)[0], 0)

    def test_place_in_apk(self):
        libs = {'lib/arm64-v8a/a.so': elf(16384)}
        self.assertEqual(self.run_on('ok.apk', libs, zipfile.ZIP_STORED)[0], 0)
        code, text = self.run_on('shifted.apk', libs, zipfile.ZIP_STORED, at_page=False)
        self.assertEqual(code, 1)
        self.assertIn('не по границе', text)

    def test_nothing_to_check_is_an_error(self):
        self.assertEqual(self.run_on('empty.aab', {'base/a.txt': b'x'})[0], 2)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(p.main([os.path.join(self.dir.name, 'нет.aab')]), 2)
            self.assertEqual(p.main([]), 2)


if __name__ == '__main__':
    unittest.main()
