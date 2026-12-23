-- Hammerspoon 모듈 시험. 가짜 Hammerspoon 과 가짜 통로로 돌리므로 진짜 화면, 키보드, 마이크를 쓰지 않는다
-- 저장소 폴더에서: lua tests/module_test.lua
local alerts, sent, timers, ran, now = {}, {}, {}, {}, 1000
local pipe -- 통로가 할 대답. nil 이면 닫힌 통로
local handlers, server, canvases, menuClick = {}, nil, {}, nil

os.time = function() return now end
os.getenv = function() return "/tmp/voice-screen-test-home" end
os.remove = function() end
local realOpen = io.open
io.open = function(path, mode)
  if path:find("/token$") then return { read = function() return "열쇠" end, close = function() end } end
  return nil
end
io.popen = function(cmd)
  local word = cmd:match("^echo (%a+)")
  local reply = "1\n"
  if pipe then
    local r = pipe(word)
    if word ~= "state" and r.sent then sent[#sent + 1] = word end
    reply = "R0\n"; ran.reply = r
  end
  return { read = function() return reply end, close = function() end }
end

local function timer(every, fn, repeats)
  local t = { every = every, fn = fn, on = true, repeats = repeats }
  function t:stop() self.on = false; return self end
  function t:start() self.on = true; return self end
  function t:running() return self.on end
  timers[#timers + 1] = t
  return t
end
local function canvas()
  local c = { shown = false, els = {} }
  canvases[#canvases + 1] = c
  function c:level() return self end
  function c:behavior() return self end
  function c:clickActivating() return self end
  function c:mouseCallback(fn) self.click = fn; return self end
  function c:show() self.shown = true; return self end
  function c:delete() self.shown = false end
  function c:appendElements(a, b) self.els = b and { a, b } or a; return self end
  function c:replaceElements(e) self.els = e; return self end
  function c:minimumTextSize() return { w = 100, h = 20 } end
  return c
end

hs = {
  fs = { attributes = function() return pipe and {} or nil end, mkdir = function() end, link = function() end },
  json = { decode = function(s) if s == "R" then return ran.reply end return s end },
  alert = { show = function(t) alerts[#alerts + 1] = t end },
  execute = function(cmd) ran[#ran + 1] = cmd; return cmd:find("pgrep") and (ran.afplay or "") or "" end,
  task = { new = function() return { start = function() end } end },
  timer = {
    doEvery = function(s, fn) return timer(s, fn, true) end,
    doAfter = function(s, fn) return timer(s, fn, false) end,
  },
  eventtap = {
    event = { types = { flagsChanged = 12, keyDown = 10 } },
    new = function(types, fn) handlers[types[1]] = fn; return { start = function(self) return self end } end,
  },
  screen = { mainScreen = function() return { snapshot = function() end, fullFrame = function() return { x = 0, y = 0, w = 1440, h = 900 } end } end },
  menubar = { new = function()
    return { setTitle = function(self, t) self.title = t; return self end, setClickCallback = function(self, fn) menuClick = fn end }
  end },
  canvas = { new = canvas, windowLevels = { overlay = 1 } },
  styledtext = { new = function(t) return t end },
  httpserver = { new = function()
    local s = {}
    function s:setInterface(i) self.interface = i; return self end
    function s:setPort() return self end
    function s:setCallback(fn) self.fn = fn; return self end
    function s:start() return self end
    server = s
    return s
  end },
}

dofile("hammerspoon/voice_screen.lua")

local function option(flags)
  local e = { getKeyCode = function() return 61 end }
  e.getFlags = function() return flags or { alt = true } end
  handlers[12](e)
  e.getFlags = function() return {} end
  handlers[12](e)
end
local function tick(every, n)
  for _ = 1, n do
    for _, t in ipairs(timers) do if t.on and t.every == every then t.fn() end end
  end
end
local function reset() alerts, sent, now = {}, {}, now + 100; for i = #ran, 1, -1 do ran[i] = nil end end
local function said(text)
  for _, a in ipairs(alerts) do if a:find(text, 1, true) then return true end end
  return false
end
local count = 0
local function check(name, ok)
  count = count + 1
  if not ok then error("실패: " .. name .. "\n  안내: " .. table.concat(alerts, " / ") .. "\n  보낸 키: " .. table.concat(sent, ","), 2) end
  print("ok  " .. name)
end
local function idle(extra)
  return function(word) local r = { state = "idle", typed = "", foot = "", sent = word == "space" }; for k, v in pairs(extra or {}) do r[k] = v end; return r end
end
local REC = function(word) return { state = "rec", typed = "", foot = "REC", sent = word == "space" } end

-- 1. 닫힌 통로
option()
check("통로가 닫혀 있으면 키를 보내지 않고 알려 준다", said("열려 있는 통로가 없어요") and #sent == 0)

-- 2. 시작
reset(); pipe = idle(); ran.afplay = "123\n456\n"
option()
check("시작할 때 스페이스 한 번", table.concat(sent, ",") == "space")
local killed = false
for _, c in ipairs(ran) do killed = killed or c == "/bin/kill 123 456 " end
check("시작하기 전에 틀어 둔 소리를 끈다", killed and said("소리 멈춤"))
option()
check("확인하는 동안 누른 것은 무시", #sent == 1)
check("녹음 표시를 보기 전에는 말하라고 하지 않는다", not said("말하세요"))
pipe = REC; tick(0.3, 1)
check("녹음 표시를 본 뒤에 말하라고 한다", said("말하세요"))

-- 3. 짧은 말 보내기
reset(); option()
check("끝낼 때는 소리를 건드리지 않는다", not said("소리 멈춤") and #sent == 1)
pipe = function(word) return { state = "idle", typed = "폴더 열어", foot = "", sent = true } end
tick(0.5, 4)
check("입력칸에 남은 짧은 말은 엔터를 한 번 넣는다", table.concat(sent, ",") == "space,enter" and said("보냄"))

-- 4. 저절로 보내진 긴 말
reset(); pipe = REC; option(); pipe = idle(); tick(0.5, 4)
check("저절로 보내진 긴 말에는 엔터를 넣지 않는다", table.concat(sent, ",") == "space" and said("보냄"))

-- 5. 들린 말이 없음
reset(); pipe = REC; option(); pipe = idle({ foot = "No speech detected" }); tick(0.5, 4)
check("들린 말이 없으면 그렇게 말한다", said("들린 말이 없어서") and #sent == 1)

-- 6. 허락 창
reset(); pipe = function() return { typed = "", foot = "" } end; option()
check("허락 창에는 아무 키도 넣지 않는다", #sent == 0 and said("허락 창"))

-- 7. 다른 키와 함께
reset(); pipe = idle(); option({ alt = true, cmd = true })
handlers[12]({ getKeyCode = function() return 61 end, getFlags = function() return { alt = true } end })
handlers[10]({})
handlers[12]({ getKeyCode = function() return 61 end, getFlags = function() return {} end })
check("다른 키와 함께 누른 Option 은 무시", #sent == 0)

-- 8. 말풍선
local head = { ["X-Ink-Token"] = "열쇠" }
local function post(text, h) local _, code = server.fn("POST", "/ink", h or head, { text = text, final = true, decoded = true }); return code end
setmetatable(head, nil)
hs.json.decode = function(s) return s end
local before = #canvases
check("맥 안쪽 주소만 연다", server.interface == "localhost")
check("열쇠가 틀리면 그리지 않는다", select(2, server.fn("POST", "/ink", { ["X-Ink-Token"] = "x" }, "say 1,1 글")) == 403 and #canvases == before)
check("열쇠가 맞으면 그린다", post("pen 1,1 50,50\nsay 100,100 안녕") == 200 and #canvases > before)
post("ask 200,200 지울까요?")
local askBox, askBtn = canvases[#canvases - 1], canvases[#canvases]
post("say 1,1 다른 말")
check("결정 말풍선은 다른 그림이 와도 남는다", askBox.shown and askBtn.shown)
askBtn.click()
check("닫기 단추를 누르면 사라진다", not askBox.shown and not askBtn.shown)
post("ask 200,200 지울까요?"); askBox = canvases[#canvases - 1]; post("done")
check("done 이 오면 사라진다", not askBox.shown)

-- 열쇠 파일이 비어 있으면 아무도 못 들어온다
local keep = io.open
io.open = function(path) if path:find("/token$") then return { read = function() return "" end, close = function() end } end end
dofile("hammerspoon/voice_screen.lua")
check("열쇠가 비어 있으면 빈 열쇠도 거절한다", select(2, server.fn("POST", "/ink", { ["X-Ink-Token"] = "" }, "say 1,1 글")) == 403)
io.open = keep

-- 9. 화면 사진
reset(); menuClick()
local wiped = false
for _, c in ipairs(ran) do wiped = wiped or c:find("^rm %-f .*/f%*%.jpg") ~= nil end
check("메뉴 막대를 누르면 찍기를 멈추고 사진을 지운다", said("화면 저장 끔") and wiped)

print(count .. "가지 모두 통과")
