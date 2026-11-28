"""Retention safety tests use tiny synthetic binaries, never the game."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import build_overlay
from common import REPO


class RetentionTests(unittest.TestCase):
    def test_budget_blocks_fourth_large_package(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for i in range(3):
                with (root / f'{i}.pck').open('wb') as stream:
                    stream.truncate(101 * 1024 * 1024)
            with self.assertRaisesRegex(ValueError, 'Three full runtimes'):
                build_overlay.check_runtime_budget(root / 'next')
            (root / '0.pck').unlink()
            build_overlay.check_runtime_budget(root / 'next')

    def test_reuse_rejects_changed_inputs_before_pack_verification(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            game = root / 'original'
            game.write_bytes(b'game')
            (root / 'build.json').write_text(json.dumps({
                'original_sha256': hashlib.sha256(b'game').hexdigest(),
                'patch_sha256': 'changed', 'overrides': []}), encoding='utf-8')
            with patch.object(build_overlay, 'verify', side_effect=AssertionError('No pack access')):
                with self.assertRaisesRegex(ValueError, 'exactly the same'):
                    build_overlay.verify_reusable(root, {'script.gd': 'different'}, game, root / 'evidence')

    @unittest.skipUnless(os.name == 'nt', 'Windows PowerShell cleanup tool')
    def test_retire_preserves_evidence_and_refuses_unsafe_targets(self):
        local = REPO / '.local'
        local.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(dir=local) as tmp:
            root = Path(tmp)
            runtime = root / 'runtime'
            evidence = root / 'evidence'
            runtime.mkdir(); evidence.mkdir()
            for name in ('hypnostasis_coop.pck', 'HypnostasisCoop.exe', 'native.dll', 'precious.save', 'process.log'):
                (runtime / name).write_bytes(name.encode())
            digest = lambda name: hashlib.sha256((runtime / name).read_bytes()).hexdigest()
            (runtime / 'build.json').write_text(json.dumps({'engine_sha256': digest('HypnostasisCoop.exe')}), encoding='utf-8')
            (evidence / 'result.json').write_text('{"pass": false}', encoding='utf-8')
            def set_evidence(value):
                (evidence / 'packed_verification.json').write_text(json.dumps({'pck_sha256': value}), encoding='utf-8')
            def call(target=runtime, apply=True):
                return subprocess.run(['pwsh', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(REPO / 'tests/tools/retire_runtime.ps1'), '-Runtime', str(target), '-Evidence', str(evidence)] + (['-Apply'] if apply else []), capture_output=True)
            set_evidence('wrong')
            self.assertNotEqual(call().returncode, 0)
            set_evidence(digest('hypnostasis_coop.pck'))
            pin = runtime / '.keep-runtime'
            pin.touch()
            self.assertNotEqual(call().returncode, 0)
            pin.unlink()
            self.assertNotEqual(call(REPO).returncode, 0)
            # The executable can live outside this runtime (fixed firewall
            # path); its --main-pack must still prevent deleting a live pack.
            child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(30)',
                                      '--main-pack', (runtime / 'hypnostasis_coop.pck').as_posix()],
                                     creationflags=subprocess.CREATE_NO_WINDOW,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                blocked = call()
                self.assertNotEqual(blocked.returncode, 0)
                self.assertIn(b'still used', blocked.stderr)
                self.assertTrue((runtime / 'hypnostasis_coop.pck').exists())
            finally:
                child.terminate(); child.wait(timeout=5)
            preview = call(apply=False)
            self.assertEqual(preview.returncode, 0, preview.stderr)
            self.assertTrue((runtime / 'hypnostasis_coop.pck').exists())
            result = call()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((runtime / 'hypnostasis_coop.pck').exists())
            self.assertEqual((runtime / 'precious.save').read_bytes(), b'precious.save')
            self.assertTrue((runtime / 'process.log').exists())
            self.assertTrue((runtime / 'build.json').exists())
            self.assertTrue((evidence / 'packed_verification.json').exists())
            self.assertTrue(json.loads((runtime / 'retirement.json').read_text(encoding='utf-8-sig'))['applied'])


if __name__ == '__main__':
    unittest.main()
