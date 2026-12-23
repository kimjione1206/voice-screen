# voice-screen

맥에서 어떤 창을 보고 있든 오른쪽 Option 키를 한 번 눌러 Claude Code에 말로 시키고, 대답은 화면 위 말풍선으로 받는 도구입니다.

말을 받는 창을 앞으로 꺼내지 않습니다. Claude Code를 작은 통로 프로그램 안에서 열어 두고, 단축키는 그 통로의 옆문으로 신호만 보냅니다. 그래서 전체 화면 영상을 보고 있어도 영상은 그대로 있고 말만 들어갑니다.

![오른쪽 Option을 누르면 Hammerspoon이 통로의 옆문으로 신호를 보내고, 통로가 Claude Code의 음성 키를 누른다. Claude의 답은 플러그인과 Hammerspoon을 거쳐 화면 말풍선으로 돌아온다.](docs/architecture.svg)

[소개 영상 보기 (2분 50초)](docs/intro.mp4). 영상 속 화면은 설명용으로 그린 그림입니다.

저는 개발자가 아니고, Claude와 이야기하면서 만들었습니다. Anthropic과는 관계없는 개인 작업입니다.

*[English summary](#english) is at the bottom.*

## 설치하기 전에 꼭 읽어 주세요

**화면을 1초마다 찍습니다.** Claude가 지금 무슨 화면인지 알아야 하기 때문입니다. 최근 60장이 `~/Library/Caches/voice-screen`에 남고, 그때 떠 있던 메일이나 채팅이나 비밀번호도 그대로 찍힙니다. 통로를 닫아 두어도 Hammerspoon이 켜져 있으면 계속 찍습니다. 사진은 맥 안에만 있지만 Claude가 한 장을 읽는 순간 그 사진은 Anthropic 서버로 갑니다. 민감한 화면을 열기 전에 메뉴 막대의 `●60`을 눌러 주세요. 찍기가 멈추고 남은 사진도 지워집니다. 다만 Hammerspoon이나 맥을 다시 켜면 찍기도 다시 시작됩니다. Hammerspoon을 그냥 종료하면 마지막 60장은 남습니다. Claude가 이미 읽은 사진은 Claude Code의 대화 기록(`~/.claude/projects`)에도 남고, 이건 `●60`이나 `uninstall.sh`로 지워지지 않습니다.

**잘못 알아들은 말도 그대로 전송됩니다.** 보내기 전에 확인하는 단계가 없습니다. Claude Code를 권한 확인 없이 돌리는 방식(`bypassPermissions`)과 함께 쓰면 잘못 들은 말이 곧바로 실행되고, 화면 속 웹 페이지나 메일에 Claude를 속이는 글이 숨어 있어도 막아 줄 확인 창이 없습니다. Claude Code 2.1.357의 기본값인 자동 모드(auto)도 위험이 낮다고 본 일은 묻지 않고 실행합니다. 매번 확인받으려면 `voice-screen --permission-mode default`로 여세요. 이 방식을 권합니다. 이 도구는 권한 설정을 바꾸지 않습니다.

**받아쓰기 음성은 Anthropic 서버로 갑니다.** Claude Code의 `/voice` 기능을 그대로 쓰기 때문입니다.

**말풍선은 다른 창 위에 뜹니다.** 화면을 공유하거나 녹화하는 중이면 같이 보일 수 있습니다. 보던 내용을 가릴 때도 있습니다. 그림은 클릭이 통과하고 30초 뒤에 사라지지만, 결정을 묻는 말풍선은 ✕를 누를 때까지 남습니다.

**같은 계정으로 도는 다른 프로그램은 옆문을 쓸 수 있습니다.** 옆문은 인터넷 주소가 아니라 이 맥의 내 계정만 여는 파일이고, 받는 낱말도 셋뿐입니다. 그래도 내 계정에서 도는 나쁜 프로그램이 녹음을 켜는 것까지 막지는 못합니다.

회사 컴퓨터나 남의 정보가 보이는 컴퓨터에는 설치하지 않는 게 좋습니다. 하던 일을 멈추는 전역 단축키도 아직 없어서, 급할 때는 터미널 창에서 Esc를 눌러야 합니다.

## 필요한 것

* macOS와 [Hammerspoon](https://www.hammerspoon.org)
* claude.ai 계정으로 로그인한 Claude Code. API 키로 쓰면 [받아쓰기](https://code.claude.com/docs/en/voice-dictation)가 되지 않습니다
* `python3`. 없으면 `xcode-select --install`로 깔립니다

macOS 26.6과 Claude Code 2.1.357에서 만들었습니다. 다른 버전에서는 확인하지 못했습니다.

## 설치

```sh
git clone https://github.com/kimjione1206/voice-screen.git
cd voice-screen
sh install.sh
claude plugin install voice-screen --marketplace kimjione1206/voice-screen
```

`install.sh`는 무엇을 어디에 놓는지 먼저 보여 주고 물어봅니다. 원래 쓰던 Hammerspoon 설정에는 맨 끝에 `require("voice_screen")` 한 줄만 더합니다.

끝나면 Hammerspoon 메뉴에서 Reload Config를 누르고, 시스템 설정의 개인정보 보호 및 보안에서 권한을 켭니다. Hammerspoon에는 손쉬운 사용(단축키를 알아보는 데 씁니다)과 화면 기록이 필요하고, 터미널에는 마이크가 필요합니다. 처음 말할 때 Hammerspoon이 음악 앱이나 QuickTime을 제어해도 되는지 물을 수 있습니다. 틀어 둔 소리를 멈추는 데만 쓰니 거절해도 받아쓰기는 됩니다.

## 쓰는 법

터미널에서 `claude` 대신 이렇게 엽니다. 뒤에 붙이는 말은 모두 `claude`로 넘어가니 `voice-screen --resume`처럼 쓰면 됩니다.

```sh
voice-screen
```

처음 한 번은 그 안에서 `/voice tap`을 입력해 받아쓰기를 켭니다. 한국어로 말하려면 `/config`에서 언어를 한국어로 바꿔 주세요. 그다음 "말풍선 모드"라고 하거나 `/voice-screen:bubble-mode`를 입력하면 Claude가 터미널 대신 화면에 답합니다.

이제 다른 창을 보면서 쓰면 됩니다.

1. 오른쪽 Option을 한 번 누릅니다. 틀어 둔 소리가 멈추고 "말하세요"가 뜹니다.
2. 말합니다.
3. 한 번 더 누릅니다. 말이 글로 바뀌어 전송됩니다.

통로는 한 번에 하나만 열립니다. 그냥 `claude`로 연 대화에는 말이 들어가지 않습니다. 질문이나 허락을 묻는 창이 떠 있으면 키를 넣지 않고 그렇다고 알려 줍니다. 창이 뜨는 바로 그 순간에 키가 겹치는 일까지 완전히 막지는 못합니다.

Claude가 화면 사진을 읽을 때마다 묻는 게 번거로우면 `~/.claude/settings.json`에 이것만 허락해 두세요.

```json
{ "permissions": { "allow": ["Read(~/Library/Caches/voice-screen/**)"] } }
```

## 확인한 것과 못 한 것

제 맥 한 대에서 2026년 12월 23일에 확인한 내용입니다.

| | 결과 |
|---|---|
| 전체 화면 영상을 앞에 두고 실제로 말하기 | 정리하기 전의 시험판에서 한 문장이 들어가고 답이 왔습니다. 그 앞의 한 번은 말을 알아듣지 못했습니다 |
| 평소 대화를 통로로 옮겨 쓰기 | 오른쪽 Option으로 말한 지시가 들어옵니다. 옮긴 지 하루도 안 됐습니다 |
| 이 저장소의 코드 | 임시 홈 폴더에 설치해 진짜 Claude Code를 통로 안에서 열었습니다. 로그인 대신 가짜 서버를 썼습니다. 글이 있을 때만 엔터가 들어갔고, 폴더 신뢰 창과 허락 창에는 아무 키도 들어가지 않았습니다. 그리기 도구의 요청이 열쇠와 함께 나가는 것도 봤습니다 |
| 자동 시험 38가지 | 모두 통과했습니다. 가짜 음성 프로그램과 가짜 Hammerspoon을 씁니다 |

아직 못 한 것도 있습니다.

* 이 저장소의 코드로 실제 목소리를 넣어 본 적이 없습니다. 위의 실제 사용은 같은 구조의 제 개인 설정으로 한 것입니다.
* 다른 맥이나 새 계정에 처음부터 설치해 본 적이 없습니다.
* 녹음이 켜졌는지는 Claude Code 화면의 `REC` 표시를 읽어 알아냅니다. 실제 녹음에서 이 표시를 얼마나 잘 알아보는지는 재지 않았습니다. 표시를 못 찾으면 3초 뒤에 "말하세요"를 띄우므로, 녹음이 안 켜졌는데 뜰 수도 있습니다.
* 음악 앱과 QuickTime을 멈추는 부분은 시험하지 못했습니다. 브라우저에서 나는 소리는 멈추지 않습니다.
* 그림 위치는 레티나 화면 한 대에서만 맞춰 봤습니다. 한 번에 화면 하나, 지금 쓰는 창이 있는 화면만 찍습니다. 모니터가 여럿이면 찍히는 화면이 따라 바뀝니다.

Claude Code의 화면 모양이 바뀌면 상태를 못 읽을 수 있습니다. 그럴 때는 엉뚱한 곳에 키를 넣지 않고 거절하도록 만들었습니다.

왜 이런 구조가 됐는지, 다음에 무엇을 고칠지는 [docs/design.md](docs/design.md)에 적었습니다.

## 시험 돌리기

마이크도 로그인도 필요 없습니다.

```sh
python3 -m unittest discover tests
lua tests/module_test.lua
claude plugin validate .
```

## 지우기

```sh
sh uninstall.sh
claude plugin uninstall voice-screen
```

`uninstall.sh`는 설치한 파일과 찍어 둔 사진을 지우고 `init.lua`에서 더했던 한 줄을 뺍니다. 그다음 Hammerspoon에서 Reload Config를 눌러야 완전히 멈춥니다.

## English

voice-screen lets you talk to Claude Code on a Mac without leaving the window you are looking at. Tap right Option to start dictation, tap again to send, and read the answer in speech bubbles drawn on your screen.

Claude Code runs inside a small pseudo-terminal relay (`voice-screen` instead of `claude`). The hotkey never focuses a window or synthesizes Mac key presses. It writes one of three words (`state`, `space`, `enter`) to a private Unix socket, and the relay presses Claude Code's own `/voice` key only when it can see the input box. It refuses when a permission prompt or menu is on screen. A prompt that appears in the same instant as the key press is the one case it cannot fully rule out.

Please read this before installing.

* It saves a screenshot of the display with the focused window every second and keeps the last 60 on disk, even when the relay is closed. Click `●60` in the menu bar to stop and delete them. It starts again when Hammerspoon or the Mac restarts, and screenshots Claude has read also stay in Claude Code's own transcripts (`~/.claude/projects`). Any screenshot Claude reads is sent to Anthropic, and so is dictation audio.
* Misheard speech is sent as is. With permission checks bypassed, it also runs as is, and nothing stands between a malicious page on your screen and your computer. Auto mode, the default in Claude Code 2.1.357, also runs actions it rates as low risk without asking. To be asked each time, which I recommend, start with `voice-screen --permission-mode default`.
* Other programs running as your user can use the socket.
* It has been used on one Mac for less than a day. Real speech was tested with my personal setup, which has the same structure, and not yet with this cleaned-up repository. It has not been installed from scratch on another machine.

Install with `sh install.sh`, then `claude plugin install voice-screen --marketplace kimjione1206/voice-screen`. Run `voice-screen`, type `/voice tap` once, and tap right Option from anywhere. You need Hammerspoon, `python3`, and Claude Code signed in with a claude.ai account. On-screen messages are in Korean only.

This is an independent project, not affiliated with or endorsed by Anthropic. Claude is Anthropic's.

## 라이선스

[MIT](LICENSE). 소개 영상(`docs/intro.mp4`)은 MIT에 들어가지 않습니다. 영상 속 목소리와 음악은 ElevenLabs로 만든 것이라 따로 떼어 쓰거나 다시 나눠 줄 수 없습니다.

The intro video (`docs/intro.mp4`) is not covered by the MIT license. Its voice and music were generated with ElevenLabs and may not be extracted or redistributed separately.
