-- voice-screen: 오른쪽 Option 한 번으로 통로 안의 Claude Code 에 받아쓰기를 켜고 끈다. 화면 말풍선과 화면 사진도 맡는다
-- 창을 앞으로 꺼내지도, 맥 키를 대신 누르지도 않는다. 신호는 모두 통로의 옆문(pipe.sock)으로만 보낸다
-- init.lua 에 require("voice_screen") 한 줄이면 켜진다. 통로는 터미널에서 voice-screen 을 실행하면 열린다
local HOME = os.getenv("HOME")
local DIR = HOME .. "/.voice-screen"
local PIPE = DIR .. "/pipe.sock"
local STOP_FILE = DIR .. "/stop" -- voice-screen --play 가 다음 소리로 넘어가지 않게 하는 표시
local RIGHT_OPTION = 61

local pressedAlone = false
local workingUntil = 0 -- 시작/전송을 확인하는 동안 누른 키는 무시 (오류가 나도 15초면 풀림)
local guessing = false -- 녹음 표시를 못 찾아서 "녹음 중일 것"이라고 치고 있는 상태
local M = {} -- 타이머와 창은 여기에 담아 둔다 (지역 변수면 저절로 치워질 수 있다)

-- 옆문에 state / space / enter 중 하나를 보낸다. 통로가 닫혀 있으면 nil, 열려 있는데 대답이 없으면 {}
local function pipeAsk(word)
  if not hs.fs.attributes(PIPE) then return nil end
  local p = io.popen("echo " .. word .. " | /usr/bin/nc -U -w 1 '" .. PIPE .. "' 2>/dev/null; echo $?")
  local reply, code = p:read("a"):match("^(.-)(%d+)\n$")
  p:close()
  if code ~= "0" then return nil end
  return reply ~= "" and hs.json.decode(reply) or {}
end

-- 키 하나를 보낸다. 통로는 입력칸이 안 보이면(질문·허락 창) 스스로 거절한다. 보냈으면 true
local function sendKey(word) return (pipeAsk(word) or {}).sent end

-- 돌려주는 값: "rec" 녹음 중 / "busy" 글로 바꾸는 중 / "idle" 대기 / nil 입력칸이 안 보임, 그리고 입력칸 글, 알림 줄
local function voiceState()
  local r = pipeAsk("state") or {}
  return r.state, r.typed or "", r.foot or ""
end

-- 녹음하는 동안 0.4초마다 REC 표시를 보고, 우리가 누르지 않았는데 꺼지면 알려 준다
local function watchRecording()
  local seen, gone, tries = false, 0, 0
  M.recTimer = hs.timer.doEvery(0.4, function()
    tries = tries + 1
    local state, _, foot = voiceState()
    if state == "rec" then seen = true; guessing = false; gone = 0
    elseif state and seen then gone = gone + 1 end -- 화면이 다시 그려지는 순간을 피하려고 두 번 이어서 확인
    if gone >= 2 then
      M.recTimer:stop()
      hs.alert.show(foot:find("dictation stopped", 1, true) and "녹음이 저절로 끝났어요 (아직 안 보냄)" or "녹음이 끝났어요", 4)
    elseif tries >= (seen and 1600 or 300) then -- 표시를 못 찾으면 2분, 찾았으면 녹음 한도 10분 남짓까지만
      M.recTimer:stop(); guessing = false
    end
  end)
end

local function startRecording(before)
  local tries = 0
  M.startTimer = hs.timer.doEvery(0.3, function()
    tries = tries + 1
    if voiceState() == "rec" then
      M.startTimer:stop(); workingUntil = 0
      hs.alert.show("🎙 말하세요 (끝나면 오른쪽 Option)")
      watchRecording()
    elseif tries >= 10 then
      M.startTimer:stop(); workingUntil = 0
      if before ~= "" then -- 글이 있으면 스페이스는 빈칸으로 들어갈 뿐이다
        hs.alert.show("녹음이 시작되지 않았어요 (입력칸에 글이 남아 있어요)", 4)
      else -- 까닭을 모르면 녹음 중이라고 치고, 다음 누름을 전송으로 본다
        guessing = true
        hs.alert.show("🎙 말하세요 (끝나면 오른쪽 Option)")
        watchRecording()
      end
    end
  end)
end

local function sendRecording(heard)
  local tries, told = 0, false
  M.enterTimer = hs.timer.doEvery(0.5, function()
    tries = tries + 1
    local state, typed, foot = voiceState()
    if state ~= "rec" and not told then told = true; hs.alert.show("녹음 끝, 보내는 중") end
    if tries < 4 then return end -- 글 변환을 2초 기다린다
    if (state == "rec" or state == "busy") and tries < 20 then return end -- 덜 끝났으면 10초까지 더
    M.enterTimer:stop(); workingUntil = 0
    if state == "rec" then
      hs.alert.show("아직 녹음 중이에요. 다시 눌러 주세요", 4)
      watchRecording()
    elseif state ~= "idle" then
      hs.alert.show("보냈는지 확인하지 못했어요. 터미널을 봐 주세요", 4)
    elseif not heard and typed == "" and (foot:find("No speech detected", 1, true) or foot:find("No audio detected", 1, true)) then
      hs.alert.show("들린 말이 없어서 보내지 않았어요", 4)
    elseif typed ~= "" and not sendKey("enter") then -- 짧은 말은 자동 전송이 안 되고 입력칸에 남으므로, 글이 남아 있을 때만 엔터
      hs.alert.show("보냈는지 확인하지 못했어요. 터미널을 봐 주세요", 4)
    else
      hs.alert.show("보냄")
    end
  end)
end

-- 받아쓰기를 시작하기 전에 틀어 둔 소리를 멈춘다
local PAUSE_APPS = [[
set n to 0
if application id "com.apple.QuickTimePlayerX" is running then
  tell application id "com.apple.QuickTimePlayerX"
    repeat with d in documents
      if playing of d then
        pause d
        set n to n + 1
      end if
    end repeat
  end tell
end if
if application id "com.apple.Music" is running then
  tell application id "com.apple.Music"
    if player state is playing then
      pause
      set n to n + 1
    end if
  end tell
end if
return n]]

local function stopAfplay()
  local f = io.open(STOP_FILE, "w")
  if f then f:close() end
  local pids = hs.execute("/usr/bin/pgrep -x -U $(/usr/bin/id -u) afplay"):gsub("%s+", " ")
  if not pids:find("%d") then return end
  hs.execute("/bin/kill " .. pids)
  hs.alert.show("🔇 소리 멈춤")
end

-- 켜져 있는 앱만 멈춘다(꺼진 앱은 열지 않음). 뒤에서 돌려서 받아쓰기 시작을 붙잡지 않는다
local function pauseApps()
  M.pauseTask = hs.task.new("/usr/bin/osascript", function(code, out)
    if code == 0 and (tonumber(out) or 0) > 0 then hs.alert.show("🔇 소리 멈춤") end
  end, { "-e", PAUSE_APPS })
  M.pauseTask:start()
end

local function toggle()
  if os.time() < workingUntil then return end
  local state, typed = voiceState()
  if not state and not pipeAsk("state") then
    if M.recTimer then M.recTimer:stop() end
    guessing = false
    hs.alert.show("열려 있는 통로가 없어요\n터미널에서 voice-screen 을 실행해 주세요", 4)
    return
  end
  if state ~= "rec" and not guessing then stopAfplay(); pauseApps() end
  if not state then
    hs.alert.show("통로 대화에 입력칸이 안 보여서 보내지 않았어요\n질문이나 허락 창이 떠 있는지 봐 주세요", 4)
    return
  end
  if state == "busy" then hs.alert.show("앞의 말을 글로 바꾸는 중이에요"); return end
  if M.recTimer then M.recTimer:stop() end
  workingUntil = os.time() + 15
  if not sendKey("space") then
    workingUntil = 0
    hs.alert.show("통로에 키를 넣지 못했어요. 다시 눌러 주세요", 4)
    return
  end
  local sending = state == "rec" or guessing
  guessing = false
  if sending then sendRecording(typed ~= "") else startRecording(typed) end
end

-- 오른쪽 Option 을 다른 키 없이 눌렀다 뗐을 때만 동작. 누른 키를 지켜볼 뿐 막거나 바꾸지 않는다
M.flagsTap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, function(e)
  if e:getKeyCode() == RIGHT_OPTION then
    local f = e:getFlags()
    if f.alt then
      pressedAlone = not (f.cmd or f.ctrl or f.shift)
    elseif pressedAlone then
      pressedAlone = false
      toggle()
    end
  else
    pressedAlone = false
  end
  return false
end):start()

M.keyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function()
  pressedAlone = false
  return false
end):start()

-- 화면 사진 칸: 1초마다 한 장, 60장을 돌려 씀 (맥에만 저장). 메뉴 막대 ● 를 누르면 끄고 켬
local FRAME_DIR = HOME .. "/Library/Caches/voice-screen"
hs.fs.mkdir(FRAME_DIR)
hs.execute("chmod 700 '" .. FRAME_DIR .. "'")
local slot = 0

local function snap()
  local img = hs.screen.mainScreen():snapshot()
  if not img then return end
  local s = img:size()
  local small = img:setSize({ w = 720, h = math.floor(720 * s.h / s.w) })
  local path = string.format("%s/f%02d.jpg", FRAME_DIR, slot)
  small:saveToFile(path, false, "jpg")
  os.remove(FRAME_DIR .. "/latest.jpg"); hs.fs.link(path, FRAME_DIR .. "/latest.jpg")
  slot = (slot + 1) % 60
end

M.frameTimer = hs.timer.doEvery(1, snap)
M.frameMenu = hs.menubar.new():setTitle("●60")
M.frameMenu:setClickCallback(function()
  if M.frameTimer:running() then
    M.frameTimer:stop(); M.frameMenu:setTitle("○60")
    hs.execute("rm -f '" .. FRAME_DIR .. "'/f*.jpg '" .. FRAME_DIR .. "/latest.jpg'"); hs.alert.show("화면 저장 끔 (사진 삭제)")
  else
    M.frameTimer:start(); M.frameMenu:setTitle("●60"); hs.alert.show("화면 저장 켬")
  end
end)

-- 말풍선과 펜: 이 맥 안(localhost)에서 열쇠를 가진 요청만 받는다. 글은 글자로만 그리고 실행하지 않는다
local INK_PORT = 47821
local inkToken
do local f = io.open(DIR .. "/token"); if f then inkToken = f:read("a"); f:close() end end
local ink, inkTimer, inkFade
local inkColor = { red = 1, green = 0.38, blue = 0.22 }

local function inkClear()
  if ink then ink:delete(0.4); ink = nil end
end

-- 결정 말풍선(ask): 시간으로 사라지지 않고, ✕ 를 누르거나 done 이 올 때까지 남는다
local asks = {}
local function askClose(a)
  a.box:delete(); a.btn:delete(); asks[a] = nil
end

local function askShow(els, x, y, w, h)
  local a = { box = hs.canvas.new({ x = x, y = y, w = w, h = h }), btn = hs.canvas.new({ x = x + w - 14, y = y - 12, w = 22, h = 22 }) }
  a.box:appendElements(els)
  a.btn:appendElements(
    { type = "circle", action = "fill", center = { x = 11, y = 11 }, radius = 11, fillColor = { red = 1, green = 0.35, blue = 0.2 }, trackMouseDown = true },
    { type = "text", text = "✕", textSize = 13, textAlignment = "center", textColor = { white = 1 }, frame = { x = 0, y = 2, w = 22, h = 20 } })
  a.btn:clickActivating(false):mouseCallback(function() askClose(a) end) -- 클릭은 이 단추만 받는다
  for _, c in ipairs({ a.box, a.btn }) do
    c:level(hs.canvas.windowLevels.overlay + 1)
    c:behavior({ "canJoinAllSpaces", "fullScreenAuxiliary" })
    c:show()
  end
  asks[a] = true
end

local function inkDraw(text, final)
  local full = hs.screen.mainScreen():fullFrame()
  local k = full.w / 1440 -- latest.jpg 좌표 -> 화면 좌표
  local els, count = {}, 0
  local lines = {}
  for l in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  for n, line in ipairs(lines) do
    if n > 40 then break end
    local partial = not final and n == #lines
    local cmd, rest = line:match("^%s*(%a+)%s+(.*)$")
    if cmd == "pen" then
      if partial then rest = rest:match("^(.*%s)") or "" end -- 덜 온 마지막 좌표는 뺀다
      local pts = {}
      for x, y in rest:gmatch("(%d+),(%d+)") do
        if count >= 600 then break end
        count = count + 1
        pts[#pts + 1] = { x = math.min(tonumber(x), 1440) * k, y = math.min(tonumber(y), 1000) * k }
      end
      if #pts > 1 then
        local glow = { red = inkColor.red, green = inkColor.green, blue = inkColor.blue, alpha = 0.28 }
        for _, s in ipairs({ { glow, 12 }, { inkColor, 4 } }) do
          els[#els + 1] = { type = "segments", action = "stroke", closed = false, coordinates = pts,
            strokeColor = s[1], strokeWidth = s[2], strokeCapStyle = "round", strokeJoinStyle = "round" }
        end
      end
    elseif final and line:match("^%s*done%s*$") then
      for a in pairs(asks) do askClose(a) end
    elseif cmd == "say" or (cmd == "ask" and final) then
      local x, y, words = rest:match("^(%d+),(%d+)%s+(.*)$")
      if words and #words > 0 then
        words = words:gsub("\\n", "\n")
        local styled = hs.styledtext.new(words, { font = { size = 16 }, color = { white = 1 } })
        local probe = hs.canvas.new({ x = 0, y = 0, w = 10, h = 10 })
        local size = probe:minimumTextSize(styled); probe:delete()
        local W = math.min(size.w + 30, 380)
        local rows = math.ceil(size.w / (W - 24)) + select(2, words:gsub("\n", ""))
        local H = math.max(size.h, rows * 23) + 18
        local px = math.max(8, math.min(tonumber(x) * k, full.w - W - 8))
        local py = math.max(30, math.min(tonumber(y) * k, full.h - H - 8))
        local ox, oy = px, py
        if cmd == "ask" then ox, oy = 0, 0 end -- 결정 말풍선은 자기 창 안 좌표
        local box = { type = "rectangle", action = "fill", frame = { x = ox, y = oy, w = W, h = H },
          roundedRectRadii = { xRadius = 12, yRadius = 12 }, fillColor = { red = 0.12, green = 0.12, blue = 0.15, alpha = 0.95 } }
        local label = { type = "text", text = styled, frame = { x = ox + 14, y = oy + 9, w = W - 24, h = H - 10 } }
        if cmd == "ask" then askShow({ box, label }, full.x + px, full.y + py, W, H)
        else els[#els + 1] = box; els[#els + 1] = label end
      end
    end
  end
  if #els == 0 then
    if final then inkClear() end
    return
  end
  if not ink then
    ink = hs.canvas.new(full)
    ink:level(hs.canvas.windowLevels.overlay)
    ink:behavior({ "canJoinAllSpaces", "fullScreenAuxiliary" })
    ink:show()
  end
  ink:replaceElements(els)
  if inkTimer then inkTimer:stop() end
  inkTimer = hs.timer.doAfter(30, inkClear)
end

M.inkServer = hs.httpserver.new(false, false)
M.inkServer:setInterface("localhost"):setPort(INK_PORT):setCallback(function(method, path, headers, body)
  if method ~= "POST" or not inkToken or inkToken == "" or headers["X-Ink-Token"] ~= inkToken or #body > 8000 then return "no", 403, {} end
  local ok, msg = pcall(hs.json.decode, body)
  if ok and type(msg) == "table" and type(msg.text) == "string" then
    pcall(inkDraw, msg.text, msg.final == true)
  end
  return "ok", 200, {}
end):start()

return M
