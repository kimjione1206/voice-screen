#!/bin/sh
# 맥 쪽 설치. 파일 셋을 복사하고, 이 맥에서만 쓸 열쇠를 만들고, Hammerspoon 의 init.lua 끝에 한 줄을 더한다
# sh install.sh        무엇을 하는지 보여 주고 물어본 뒤 설치
# sh install.sh --yes  묻지 않고 설치
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir="$HOME/.voice-screen"
hs="$HOME/.hammerspoon"
bin="$HOME/.local/bin"

if [ ! -d /Applications/Hammerspoon.app ] && [ ! -d "$HOME/Applications/Hammerspoon.app" ]; then
  echo "Hammerspoon 이 없어요. https://www.hammerspoon.org 에서 먼저 설치해 주세요. (Install Hammerspoon first.)"
  exit 1
fi
if ! python3 -c '' 2>/dev/null; then
  echo "python3 이 없어요. xcode-select --install 로 먼저 깔아 주세요. (python3 is missing.)"
  exit 1
fi
if [ -e "$bin/voice-screen" ] && ! grep -q '\.voice-screen' "$bin/voice-screen"; then
  echo "$bin/voice-screen 이라는 다른 파일이 이미 있어서 멈췄어요. (Another file is in the way.)"
  exit 1
fi
if [ -e "$hs/voice_screen.lua" ] && ! grep -q '^-- voice-screen:' "$hs/voice_screen.lua"; then
  echo "$hs/voice_screen.lua 라는 다른 파일이 이미 있어서 멈췄어요. (Another file is in the way.)"
  exit 1
fi

cat <<TXT
이렇게 설치합니다.
  $dir                통로 프로그램과 열쇠 (나만 열 수 있는 폴더)
  $bin/voice-screen   통로를 여는 명령
  $hs/voice_screen.lua       단축키, 말풍선, 화면 사진
  $hs/init.lua               맨 끝에 require("voice_screen") 한 줄

Hammerspoon 을 다시 불러오는 순간부터 지금 쓰는 창이 있는 화면을 1초마다 찍어 이 맥에 최근 60장을 둡니다.
메뉴 막대의 ●60 을 누르면 멈추고, 찍어 둔 사진도 지웁니다. Hammerspoon 을 다시 켜면 다시 찍습니다.
(It saves a screenshot of the display with the focused window every second and keeps the last 60. Click ●60 in the menu bar to stop and delete them. It starts again when Hammerspoon restarts.)
TXT
if [ "${1:-}" != "--yes" ]; then
  printf '설치할까요? (Install?) [y/N] '
  read -r answer || answer=
  case "$answer" in y|Y) ;; *) echo "아무것도 바꾸지 않았어요. (Nothing was changed.)"; exit 1 ;; esac
fi

mkdir -p "$dir" "$hs" "$bin"
chmod 700 "$dir"
cp "$here/pipe/relay.py" "$dir/relay.py"
cp "$here/pipe/voice-screen" "$bin/voice-screen"
chmod 755 "$bin/voice-screen"
cp "$here/hammerspoon/voice_screen.lua" "$hs/voice_screen.lua"
if [ ! -s "$dir/token" ]; then
  key=$(openssl rand -hex 24)
  (umask 077; printf %s "$key" > "$dir/token")
fi
if ! grep -qs '^require("voice_screen")' "$hs/init.lua"; then
  printf '\nrequire("voice_screen")\n' >> "$hs/init.lua"
fi

echo
echo "복사했어요. Hammerspoon 메뉴에서 Reload Config 를 눌러 주세요. (Done. Now choose Reload Config in Hammerspoon.)"
case ":$PATH:" in *":$bin:"*) ;; *) echo "$bin 이 PATH 에 없어요. 여기에 넣거나 전체 경로로 실행해 주세요. ($bin is not on your PATH.)" ;; esac
