"""받아쓰기가 되는 Claude Code 흉내. 마이크도 인터넷도 쓰지 않는다.

빈 입력칸에서 스페이스를 받으면 녹음 표시를 띄우고, 다시 받으면 FAKE_SAY 글을 '들은 말'로 넣는다.
실제처럼 세 낱말부터는 저절로 보내고, 짧은 말은 입력칸에 남긴다. 보낸 말과 받은 키는 FAKE_LOG 파일에 한 줄씩 적는다.
FAKE_MENU=1 이면 입력칸 대신 허락을 묻는 창을 띄운다.
"""
import os, select, sys, time, tty

say, log = os.environ.get('FAKE_SAY', ''), open(os.environ['FAKE_LOG'], 'a', buffering=1)
cols, rows = os.get_terminal_size()
typed, note, done_at = '', '', 0


def draw():
    out = '\x1b[2J\x1b[H대화 내용\r\n' + '\x1b[%d;1H' % (rows - 6)
    if os.environ.get('FAKE_MENU'):
        out += '─' * cols + '\r\n파일을 지울까요?\r\n❯ 1. 예\r\n  2. 아니요\r\n' + '─' * cols + '\x1b[3A\x1b[1G'
    else:
        out += '\x1b[%dG%s\r\n' % (cols - 40, note) + '─' * cols + '\r\n❯ ' + typed
        out += '\x1b7' + ('' if typed else '\x1b[2m이런 걸 물어보세요\x1b[22m') + '\r\n' + '─' * cols + '\r\n  ? for shortcuts\x1b8'
    os.write(1, out.encode())


def send():
    global typed
    log.write('보냄: ' + typed + '\n')
    typed = ''


tty.setraw(0)
draw()
while True:
    if select.select([0], [], [], 0.05)[0]:
        for key in os.read(0, 100).decode():
            log.write('키: %r\n' % key)
            if key == '\x03':
                sys.exit()
            if key == ' ' and note.endswith('tap to send'):
                note, done_at = 'Transcribing…', time.time() + 0.3
            elif key == ' ' and not typed:
                note = '     ⏺ REC · tap to send'
            elif key == '\r' and typed:
                send()
        draw()
    if done_at and time.time() > done_at:
        done_at, typed, note = 0, say, '' if say else 'No speech detected'
        if len(say.split()) >= 3:
            send()
        draw()
