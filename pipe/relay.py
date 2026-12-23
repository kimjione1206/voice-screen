"""받아쓰기 전용 통로.

클로드를 이 프로그램이 만든 가상 터미널 안에서 켜고, 화면과 키보드는 그대로 이어 준다.
옆문(유닉스 소켓)으로는 정해진 낱말 셋만 받는다. 맥에서 어느 창이 앞에 있는지는 상관없다.

  state  지금 상태를 알려 준다 (키를 넣지 않음)
  space  입력칸이 보일 때만 스페이스를 넣는다 (받아쓰기 시작/끝)
  enter  입력칸에 글이 남아 있을 때만 엔터를 넣는다 (질문·허락 창에는 넣지 않음)

쓰는 법: python3 -I relay.py <소켓 경로> <명령> [인자...]
"""
import codecs, fcntl, json, os, pty, queue, re, select, signal, socket, struct, sys, termios, threading, time, tty
import unicodedata

SEQ = re.compile(
    r'\x1b\[([0-?]*)([ -/]*)([@-~])'                    # 1,2,3: 커서 옮기기, 지우기, 색
    r'|\x1b[\]PX^_][^\x07\x1b]*(?:\x07|\x1b\\)'         # 제목, 링크 같은 긴 명령 (버림)
    r'|\x1b[ -/]+[0-~]'
    r'|\x1b([0-OQ-WYZ\\`-~])')                          # 4: 한 글자 명령
PART = re.compile(r'\x1b(?:\[[0-?]*[ -/]*|[\]PX^_][^\x07\x1b]*\x1b?|[ -/]*)?\Z')  # 덜 온 명령
BLANK = (' ', False)


class Screen:
    """클로드가 그린 화면을 글자판으로 옮겨 둔다. 칸 하나는 (글자, 흐린 글자인지)."""

    def __init__(self, rows, cols):
        self.rest, self.dim, self.inv, self.saved = '', False, False, (0, 0)
        self.resize(rows, cols)

    def resize(self, rows, cols):
        self.rows, self.cols = rows, cols
        self.clear()

    def clear(self):
        self.grid = [[BLANK] * self.cols for _ in range(self.rows)]
        self.y = self.x = self.top = 0
        self.bottom = self.rows - 1

    def feed(self, text):
        text, self.rest = self.rest + text, ''
        pos = 0
        while pos < len(text):
            if text[pos] != '\x1b':
                self.put(text[pos])
                pos += 1
                continue
            m = SEQ.match(text, pos)
            if m:
                if m[3]:
                    self.csi(m[1], m[3])
                elif m[4]:
                    self.esc(m[4])
                pos = m.end()
            elif PART.match(text, pos) and len(text) - pos < 1 << 20:
                self.rest = text[pos:]
                return
            else:
                pos += 1

    def put(self, ch):
        if ch == '\n':
            self.down()
        elif ch == '\r':
            self.x = 0
        elif ch == '\b':
            self.x = max(0, min(self.x, self.cols - 1) - 1)
        elif ch == '\t':
            self.x = min(self.cols - 1, self.x // 8 * 8 + 8)
        elif ch >= ' ' and ch != '\x7f':
            if unicodedata.combining(ch) or unicodedata.category(ch) in ('Cf', 'Me'):
                return
            wide = unicodedata.east_asian_width(ch) in 'WF'
            if self.x + wide >= self.cols:
                self.x = 0
                self.down()
            row = self.grid[self.y]
            row[self.x] = (ch, self.dim or self.inv)
            if wide and self.x + 1 < self.cols:
                row[self.x + 1] = ('', False)
            self.x += 1 + wide

    def down(self):
        if self.y == self.bottom:
            self.scroll(self.top, 1)
        else:
            self.y = min(self.rows - 1, self.y + 1)

    def scroll(self, top, n):
        """top 줄부터 스크롤 구역 끝까지를 n줄 올린다 (음수면 내린다)."""
        part = self.grid[top:self.bottom + 1]
        k = min(abs(n), len(part))
        new = [[BLANK] * self.cols for _ in range(k)]
        self.grid[top:self.bottom + 1] = part[k:] + new if n > 0 else new + part[:len(part) - k]

    def esc(self, c):
        if c == '7':
            self.saved = self.y, self.x
        elif c == '8':
            self.y, self.x = self.saved
        elif c == 'D':
            self.down()
        elif c == 'E':
            self.x = 0
            self.down()
        elif c == 'M':
            if self.y == self.top:
                self.scroll(self.top, -1)
            else:
                self.y = max(0, self.y - 1)
        elif c == 'c':
            self.clear()

    def csi(self, args, c):
        if args[:1] in ('<', '=', '>', '?'):
            if args in ('?1049', '?47', '?1047') and c in 'hl':
                self.clear()
            return
        n = [int(a) if a.isdigit() else 0 for a in args.split(';')]
        one = n[0] or 1
        row, x = self.grid[self.y], min(self.x, self.cols - 1)
        if c == 'm':
            self.style(args)
        elif c in 'Hf':
            self.y = min(self.rows, one) - 1
            self.x = min(self.cols, (n[1] if len(n) > 1 else 1) or 1) - 1
        elif c in 'AF':
            self.y = max(0, self.y - one)
        elif c in 'BEe':
            self.y = min(self.rows - 1, self.y + one)
        elif c in 'Ca':
            self.x = min(self.cols - 1, x + one)
        elif c == 'D':
            self.x = max(0, x - one)
        elif c in 'G`':
            self.x = min(self.cols, one) - 1
        elif c == 'd':
            self.y = min(self.rows, one) - 1
        elif c in 'JK':
            if n[0] == 0:
                row[x:] = [BLANK] * (self.cols - x)
            elif n[0] == 1:
                row[:x + 1] = [BLANK] * (x + 1)
            else:
                row[:] = [BLANK] * self.cols
            if c == 'J':
                for i in range(self.rows):
                    if n[0] >= 2 or (n[0] == 0 and i > self.y) or (n[0] == 1 and i < self.y):
                        self.grid[i] = [BLANK] * self.cols
        elif c == 'X':
            k = min(one, self.cols - x)
            row[x:x + k] = [BLANK] * k
        elif c == 'P':
            row[:] = (row[:x] + row[x + one:] + [BLANK] * self.cols)[:self.cols]
        elif c == '@':
            row[:] = (row[:x] + [BLANK] * min(one, self.cols) + row[x:])[:self.cols]
        elif c in 'LM':
            if self.top <= self.y <= self.bottom:
                self.scroll(self.y, one if c == 'M' else -one)
        elif c in 'ST':
            self.scroll(self.top, one if c == 'S' else -one)
        elif c == 'r':
            bottom = (n[1] if len(n) > 1 else 0) or self.rows
            self.top, self.bottom = min(one, self.rows) - 1, min(bottom, self.rows) - 1
            self.y = self.x = 0
        elif c == 's':
            self.saved = self.y, self.x
        elif c == 'u':
            self.y, self.x = self.saved
        if c in 'EF':
            self.x = 0

    def style(self, args):
        codes = args.split(';')
        i = 0
        while i < len(codes):
            c = codes[i]
            if c in ('', '0'):
                self.dim = self.inv = False
            elif c == '2':
                self.dim = True
            elif c == '7':
                self.inv = True
            elif c == '22':
                self.dim = False
            elif c == '27':
                self.inv = False
            elif c in ('38', '48', '58') and i + 1 < len(codes):
                i += 2 if codes[i + 1] == '5' else 4
            i += 1

    def lines(self, real_only=False):
        return [''.join(' ' if real_only and faint else ch for ch, faint in row).rstrip() for row in self.grid]


def read_state(screen):
    """화면을 보고 상태를 정한다: rec 녹음 중 / busy 글로 바꾸는 중 / idle 대기 / None 입력칸이 안 보임."""
    lines = screen.lines()
    rules = [i for i, l in enumerate(lines) if l.startswith('────')]
    if len(rules) < 2:
        return {'typed': '', 'foot': ''}
    top, bottom = rules[-2:]  # 마지막 가로줄 두 개 사이가 입력칸
    # 녹음 표시와 알림은 윗 가로줄 바로 위 오른쪽이나 아랫줄에 뜬다
    foot = '\n'.join(lines[max(0, top - 2):top] + lines[bottom + 1:bottom + 4])
    first = lines[top + 1] if bottom > top + 1 else ''
    # 커서 칸과 흐린 안내 글(추천 문장)은 사용자가 쓴 글이 아니므로 뺀다
    typed = ' '.join(screen.lines(real_only=True)[top + 1:bottom])
    typed = ' '.join(re.sub(r'^\s*[❯!]', '', typed).split())
    out = {'typed': typed, 'foot': foot}
    if re.search(r' {5}REC(?!\w)', re.sub('[⏺●]', ' ', foot)):
        out['state'] = 'rec'
    elif 'Transcribing…' in foot:
        out['state'] = 'busy'
    elif first[:1] in ('❯', '!') and not re.match(r'❯\s*\d+\.', first) and top < screen.y < bottom:
        out['state'] = 'idle'  # 커서가 입력칸 안에 있을 때만. 질문·허락 창이 뜨면 커서가 거기로 가고 "❯ 1. 예" 모양이 된다
    return out


def door(srv, fd, screen, lock):
    """옆문. 확인과 키 넣기를 한 번에 해서 그사이 화면이 바뀔 틈을 줄인다."""
    while True:
        c, _ = srv.accept()
        try:
            c.settimeout(1)
            word = c.recv(64).decode('ascii', 'replace').strip()
            for left in reversed(range(20)):
                with lock:
                    # 아직 못 읽은 새 화면이 있으면(허락 창이 막 떴을 수 있다) 옛 화면만 보고 키를 넣지 않는다
                    fresh = not select.select([fd], [], [], 0)[0]
                    if fresh or word == 'state' or not left:
                        r = read_state(screen)
                        state = r.get('state')
                        r['sent'] = fresh and (word == 'space' and state in ('idle', 'rec')
                                               or word == 'enter' and state == 'idle' and r['typed'] != '')
                        if r['sent']:
                            os.write(fd, b' ' if word == 'space' else b'\r')
                        break
                time.sleep(0.01)
            c.sendall(json.dumps(r, ensure_ascii=False).encode() + b'\n')
        except Exception:  # 한 번 실패해도 옆문은 계속 연다
            pass
        finally:
            c.close()


def main():
    path, argv = sys.argv[1], sys.argv[2:]
    probe = socket.socket(socket.AF_UNIX)
    try:
        probe.connect(path)
        sys.exit('통로가 이미 열려 있어요. 열려 있는 통로 창을 써 주세요. (The voice-screen pipe is already open.)')
    except OSError:
        pass
    finally:
        probe.close()

    def window():
        return fcntl.ioctl(0, termios.TIOCGWINSZ, b'\0' * 8)

    size = window()
    pid, fd = pty.fork()
    if pid == 0:
        fcntl.ioctl(0, termios.TIOCSWINSZ, size)
        os.execvp(argv[0], argv)
    screen, lock = Screen(*struct.unpack('4H', size)[:2]), threading.Lock()
    resized = [False]
    signal.signal(signal.SIGWINCH, lambda *_: resized.__setitem__(0, True))
    for s in (signal.SIGHUP, signal.SIGTERM):  # 창을 닫아도 옆문을 치우고 끝낸다
        signal.signal(s, lambda *_: sys.exit(0))

    if os.path.exists(path):
        os.unlink(path)
    os.umask(0o077)
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(path)
    srv.listen(4)
    old = termios.tcgetattr(0)
    out = queue.Queue(256)  # 터미널이 느리게 그려도 옆문과 화면 읽기는 막히지 않게 따로 내보낸다

    def show():
        while True:
            d = out.get()
            if d is None:
                return
            while d:
                d = d[os.write(1, d):]

    shower = threading.Thread(target=show, daemon=True)
    try:
        tty.setraw(0)
        shower.start()
        threading.Thread(target=door, args=(srv, fd, screen, lock), daemon=True).start()
        decode = codecs.getincrementaldecoder('utf-8')('ignore').decode  # 덜 온 한글 조각은 모아 둔다
        while True:
            r, _, _ = select.select([0, fd], [], [], 1)
            if resized[0]:
                resized[0] = False
                size = window()
                with lock:
                    screen.resize(*struct.unpack('4H', size)[:2])
                    fcntl.ioctl(fd, termios.TIOCSWINSZ, size)
            if fd in r:
                with lock:  # 읽기와 옮겨 적기를 한 번에 해서 옆문이 옛 화면을 보지 않게 한다
                    try:
                        d = os.read(fd, 65536)
                    except OSError:
                        break
                    if not d:
                        break
                    try:
                        screen.feed(decode(d))
                    except Exception:  # 화면을 잘못 읽어도 대화는 끊기지 않게 한다. 빈 화면이면 키를 거절한다
                        screen.rest = ''
                        screen.clear()
                out.put(d)
            if 0 in r:
                d = os.read(0, 65536)
                if not d:
                    break
                if d != b'\x1a':  # Ctrl+Z 로 멈추면 되살릴 셸이 없어서 굳는다
                    os.write(fd, d)
    finally:
        if os.path.exists(path):
            os.unlink(path)
        if shower.is_alive():
            try:
                out.put(None, timeout=1)
                shower.join(2)
            except queue.Full:
                pass
        termios.tcsetattr(0, termios.TCSADRAIN, old)


if __name__ == '__main__':
    main()
