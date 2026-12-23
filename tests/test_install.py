"""설치와 지우기 시험. 임시 홈 폴더에서만 하고, 진짜 설정은 건드리지 않는다"""
import os, pathlib, shutil, stat, subprocess, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class Install(unittest.TestCase):
    def setUp(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix='vshome'))
        self.addCleanup(shutil.rmtree, self.home, True)
        (self.home / 'Applications/Hammerspoon.app').mkdir(parents=True)
        (self.home / '.hammerspoon').mkdir()
        self.init = self.home / '.hammerspoon/init.lua'
        self.init.write_text('-- 원래 있던 설정\nprint("그대로")\n')

    def sh(self, *cmd, answer=''):
        return subprocess.run(cmd, env={**os.environ, 'HOME': str(self.home)}, input=answer, text=True, capture_output=True)

    def test_no_means_nothing_changes(self):
        before = sorted(self.home.rglob('*'))
        self.assertNotEqual(self.sh('sh', str(ROOT / 'install.sh'), answer='n\n').returncode, 0)
        self.assertEqual(sorted(self.home.rglob('*')), before)

    def test_install_twice_then_uninstall(self):
        token = self.home / '.voice-screen/token'
        for _ in range(2):
            r = self.sh('sh', str(ROOT / 'install.sh'), '--yes')
            self.assertEqual(r.returncode, 0, r.stderr)
            key = token.read_text()
            self.assertNotIn(key, r.stdout + r.stderr)
        self.assertEqual(token.read_text(), key)
        self.assertEqual(len(key), 48)
        self.assertEqual(stat.S_IMODE(token.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(token.parent.stat().st_mode), 0o700)
        self.assertEqual(self.init.read_text().count('require("voice_screen")'), 1)
        run = str(self.home / '.local/bin/voice-screen')
        self.assertIn('열려 있는 통로가 없어요', self.sh(run, '--state').stderr)
        frames = self.home / 'Library/Caches/voice-screen'
        frames.mkdir(parents=True)
        (frames / 'f00.jpg').write_text('사진')

        self.assertEqual(self.sh('sh', str(ROOT / 'uninstall.sh')).returncode, 0)
        self.assertEqual(self.init.read_text().strip(), '-- 원래 있던 설정\nprint("그대로")')
        left = [p.name for p in self.home.rglob('*') if 'voice' in p.name]
        self.assertEqual(left, [])

    def test_does_not_overwrite_someone_elses_command(self):
        other = self.home / '.local/bin/voice-screen'
        other.parent.mkdir(parents=True)
        other.write_text('#!/bin/sh\necho 다른 도구\n')
        self.assertNotEqual(self.sh('sh', str(ROOT / 'install.sh'), '--yes').returncode, 0)
        self.assertIn('다른 도구', other.read_text())

    def test_does_not_touch_someone_elses_module(self):
        other = self.home / '.hammerspoon/voice_screen.lua'
        other.write_text('-- 내가 만든 다른 모듈\n')
        self.assertNotEqual(self.sh('sh', str(ROOT / 'install.sh'), '--yes').returncode, 0)
        self.sh('sh', str(ROOT / 'uninstall.sh'))
        self.assertIn('다른 모듈', other.read_text())


if __name__ == '__main__':
    unittest.main()
