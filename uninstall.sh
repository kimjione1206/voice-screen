#!/bin/sh
# install.sh 가 만든 것과 찍어 둔 화면 사진을 지운다. init.lua 에서는 더했던 한 줄만 뺀다
set -eu
hs="$HOME/.hammerspoon"

if [ -f "$hs/init.lua" ]; then
  tmp=$(mktemp)
  grep -v '^require("voice_screen")$' "$hs/init.lua" > "$tmp" || [ $? -eq 1 ] # 1은 남는 줄이 없다는 뜻. 다른 오류면 init.lua 를 건드리지 않고 멈춘다
  cat "$tmp" > "$hs/init.lua"
  rm -f "$tmp"
fi
if grep -qs '^-- voice-screen:' "$hs/voice_screen.lua"; then rm -f "$hs/voice_screen.lua"; fi
if grep -qs '\.voice-screen' "$HOME/.local/bin/voice-screen"; then rm -f "$HOME/.local/bin/voice-screen"; fi
rm -rf "$HOME/.voice-screen" "$HOME/Library/Caches/voice-screen"

cat <<'TXT'
지웠어요. 남은 일이 셋 있습니다. (Removed. Three things are left.)
  Hammerspoon 메뉴에서 Reload Config 를 누르기. 그 전까지는 계속 돌고 있어요.
  claude plugin uninstall voice-screen
  시스템 설정에서 Hammerspoon 에 준 권한 끄기 (다른 데 쓰지 않는다면)
TXT
