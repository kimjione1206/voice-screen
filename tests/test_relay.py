"""통로 시험. 마이크, 인터넷, Claude 로그인 없이 돌아간다: python3 -m unittest discover tests"""
import json, os, pathlib, pty, shutil, signal, socket, stat, struct, subprocess, sys, tempfile, threading, time, unittest
import fcntl, termios

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'pipe'))
import relay

RULE = '─' * 60


def state(*lines, cursor=None):
    s = relay.Screen(12, 60)
    s.feed('\r\n'.join(lines))
    if cursor:
        s.feed('\x1b[%d;%dH' % cursor)
    return relay.read_state(s)


class ReadScreen(unittest.TestCase):
    """화면 글자만 보고 상태를 맞히는지"""

    def test_empty_box(self):
        self.assertEqual(state('', RULE, '❯ ', RULE, cursor=(3, 3)).get('state'), 'idle')

    def test_typed_text_but_not_faint_hint(self):
        self.assertEqual(state('', RULE, '❯ 안녕 하세요', RULE, cursor=(3, 5))['typed'], '안녕 하세요')
        self.assertEqual(state('', RULE, '❯ \x1b[2m추천 문장\x1b[22m', RULE, cursor=(3, 3))['typed'], '')

    def test_recording_and_transcribing(self):
        self.assertEqual(state(' ' * 30 + '⏺ REC · tap to send', RULE, '❯ ', RULE, cursor=(3, 3))['state'], 'rec')
        self.assertEqual(state(' ' * 30 + 'Transcribing…', RULE, '❯ ', RULE, cursor=(3, 3))['state'], 'busy')

    def test_the_word_rec_in_a_sentence_is_not_recording(self):
        self.assertEqual(state('press REC now', RULE, '❯ ', RULE, cursor=(3, 3))['state'], 'idle')

    def test_menu_is_not_an_input_box(self):
        self.assertNotIn('state', state('', RULE, '❯ 1. 예', '  2. 아니요', RULE, cursor=(3, 1)))

    def test_no_box_or_cursor_elsewhere(self):
        self.assertNotIn('state', state('아무것도 없음'))
        self.assertNotIn('state', state('', RULE, '❯ ', RULE, cursor=(8, 1)))

    def test_escape_codes_cut_in_half(self):
        s = relay.Screen(12, 60)
        for ch in '\r\n' + RULE + '\r\n\x1b[2m\x1b[22m❯ 글\r\n' + RULE + '\x1b[3;5H\x1b]0;제목\x07':
            s.feed(ch)
        self.assertEqual(relay.read_state(s), {'typed': '글', 'foot': '\n\n\n', 'state': 'idle'})


class ThroughThePipe(unittest.TestCase):
    """가짜 Claude 를 진짜 통로 안에 띄우고 옆문으로만 다룬다"""

    def open(self, **env):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix='vs'))
        self.addCleanup(shutil.rmtree, self.dir, True)
        self.sock, self.log = str(self.dir / 'pipe.sock'), self.dir / 'log'
        self.cmd = [sys.executable, '-I', str(ROOT / 'pipe/relay.py'), self.sock, sys.executable, str(ROOT / 'tests/fake_claude.py')]
        self.pid, fd = pty.fork()
        if self.pid == 0:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('4H', 24, 90, 0, 0))
            os.execve(sys.executable, self.cmd, {**os.environ, 'FAKE_LOG': str(self.log), **env})
        self.fd = fd
        threading.Thread(target=self.drain, args=(fd,), daemon=True).start()
        self.addCleanup(self.close)
        self.until(lambda: os.path.exists(self.sock) and self.log.exists())
        time.sleep(0.3)

    def drain(self, fd):
        try:
            while os.read(fd, 65536):
                pass
        except OSError:
            pass

    def close(self):
        if self.pid:
            try:
                os.kill(self.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            os.waitpid(self.pid, 0)
            self.pid = 0

    def until(self, ok):
        end = time.time() + 5
        while time.time() < end:
            if ok():
                return
            time.sleep(0.05)
        self.fail('5초 안에 되지 않음')

    def ask(self, word):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(2)
            s.connect(self.sock)
            s.sendall(word.encode())
            return json.loads(s.makefile().readline())

    def wait_state(self, want):
        self.until(lambda: self.ask('state').get('state') == want)

    def lines(self):
        return self.log.read_text().splitlines()

    def test_long_sentence_is_sent_by_itself(self):
        self.open(FAKE_SAY='이 설정 어디서 바꿔')
        self.assertTrue(self.ask('space')['sent'])
        self.wait_state('rec')
        self.assertTrue(self.ask('space')['sent'])
        self.until(lambda: '보냄: 이 설정 어디서 바꿔' in self.lines())
        self.assertFalse(self.ask('enter')['sent'])  # 입력칸이 비었으니 엔터는 거절
        self.assertEqual(self.lines().count("키: '\\r'"), 0)

    def test_short_sentence_needs_one_enter(self):
        self.open(FAKE_SAY='폴더 열어')
        self.ask('space')
        self.wait_state('rec')
        self.assertFalse(self.ask('enter')['sent'])  # 녹음 중에는 엔터를 넣지 않는다
        self.ask('space')
        self.until(lambda: self.ask('state')['typed'] == '폴더 열어')
        self.assertTrue(self.ask('enter')['sent'])
        self.until(lambda: '보냄: 폴더 열어' in self.lines())

    def test_nothing_heard(self):
        self.open(FAKE_SAY='')
        self.ask('space')
        self.wait_state('rec')
        self.ask('space')
        self.until(lambda: 'No speech detected' in self.ask('state')['foot'])
        self.assertFalse(self.ask('enter')['sent'])

    def test_permission_menu_gets_no_key(self):
        self.open(FAKE_MENU='1')
        for word in ('space', 'enter'):
            self.assertFalse(self.ask(word)['sent'])
        time.sleep(0.2)
        self.assertEqual(self.lines(), [])

    def test_no_key_while_the_new_screen_is_still_unread(self):
        """허락 창이 막 그려졌는데 통로가 아직 못 읽은 순간. 옛 화면만 보고 엔터를 넣으면 안 된다"""
        screen = relay.Screen(12, 60)
        screen.feed('\r\n'.join(['', RULE, '❯ 폴더 열어', RULE]) + '\x1b[3;12H')
        ours, claude = socket.socketpair()
        path = tempfile.mkdtemp(prefix='vs') + '/s'
        self.addCleanup(shutil.rmtree, os.path.dirname(path), True)
        srv = socket.socket(socket.AF_UNIX)
        srv.bind(path)
        srv.listen(1)
        for s in (ours, claude, srv):
            self.addCleanup(s.close)
        self.sock = path
        claude.sendall('허락 창'.encode())
        threading.Thread(target=relay.door, args=(srv, ours.fileno(), screen, threading.Lock()), daemon=True).start()
        self.assertFalse(self.ask('enter')['sent'])
        ours.recv(100)  # 새 화면을 다 읽은 뒤에는 넣는다
        self.assertTrue(self.ask('enter')['sent'])
        self.assertEqual(claude.recv(100), b'\r')

    def test_unknown_word_gets_no_key(self):
        self.open()
        for word in ('rm -rf', 'y', '\r', 'space\nenter'):
            self.assertFalse(self.ask(word)['sent'])
        time.sleep(0.2)
        self.assertEqual(self.lines(), [])

    def test_socket_is_private_single_and_removed(self):
        self.open()
        self.assertEqual(stat.S_IMODE(os.stat(self.sock).st_mode) & 0o077, 0)
        second = subprocess.run(self.cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL)
        self.assertNotEqual(second.returncode, 0)
        self.assertIn('이미 열려', second.stderr)
        self.close()
        self.assertFalse(os.path.exists(self.sock))


if __name__ == '__main__':
    unittest.main()
