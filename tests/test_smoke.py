"""Smoke test: run the bundled index.lua against a fake host (ctx) and a fake iPhone (ANCS),
then check the home screen's text and the draw-command budget.

  python3 bundle.py && python3 tests/test_smoke.py   (needs: pip install lupa)
"""
import os, sys
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
lua = lua54.LuaRuntime(encoding='utf-8')

HARNESS = r'''
local files, timers, draws, writes = {}, {}, {}, {}
local cbs, conn = nil, {}
local E0 = 1795813500            -- 2026-11-30 21:05 UTC-ish
local clock = { t = E0 }

local function font() return { measure = function(_, s) return #s * 10 end } end
local fake = {}
fake.fonts = { small = font(), medium = font(), large = font() }
fake.storage = {
  read = function(_, n) return files[n] end,
  write = function(_, n, s) files[n] = s end,
  remove = function(_, n) files[n] = nil end,
}
fake.clock = { now = function() return { epoch_sec = clock.t, hour = (clock.t % 86400) // 3600,
                                          minute = (clock.t % 3600) // 60, second = clock.t % 60 } end }
function fake:after(ms, fn)
  if #timers >= 16 then error('too many timers') end   -- a host with a small timer pool
  timers[#timers + 1] = { ms = ms, fn = fn }
end
function fake:invalidate() end
fake.gc = { collect = function() end }
fake.net = { request = function(_, req, fn) return {} end }
function conn:discover(cb) cb(fake, conn, {}) end
local sub_ok = { v = true }
function conn:subscribe(uuid, on, cb) if sub_ok.v then cb(fake, conn, nil) end; return true end
local app_writes, NAMES = {}, { ['co.anysphere.sand'] = 'Muse' }
function conn:write(uuid, data, opts)
  writes[#writes + 1] = data
  if data:byte(1) == 1 then                          -- a real iPhone answers app-name requests at once
    local app = data:sub(2, data:find('\0', 2, true) - 1)
    app_writes[app] = (app_writes[app] or 0) + 1
    local name = NAMES[app] or app:match('([^%.]+)$')
    timers[#timers + 1] = { ms = 10, fn = function()
      cbs.on_notify(fake, conn, '22eac6e9-24d6-4bb5-be44-b36ace7c7bfb',
                    string.char(1) .. app .. string.char(0, 0, #name, 0) .. name)
    end }
  end
  return true
end
function conn:close() end
local all_cbs = {}
fake.ble = { connect = function(_, opts, callbacks) cbs = callbacks; all_cbs[#all_cbs + 1] = callbacks
                                                    return { close = function() end } end }

local function run_timers(max_ms)
  for _ = 1, 50 do
    local batch = timers; timers = {}
    local any = false
    if max_ms >= 1000 then clock.t = clock.t + 1 end
    for _, t in ipairs(batch) do
      if t.ms <= max_ms then any = true; t.fn() else timers[#timers + 1] = t end
    end
    if not any then return end
  end
end

local function g()
  local rec = {}
  local G = {}
  for _, k in ipairs({ 'clear', 'rect', 'line', 'circle', 'image', 'round_rect', 'polygon', 'arc' }) do
    G[k] = function(self) rec[#rec + 1] = k end
  end
  function G:text(x, y, s) rec[#rec + 1] = 'text:' .. tostring(s) end
  return G, rec
end

local function screen_text()
  local G, rec = g()
  on_draw(fake, G)
  local t = {}
  for _, r in ipairs(rec) do if r:sub(1, 5) == 'text:' then t[#t + 1] = r:sub(6) end end
  return table.concat(t, ' | '), #rec
end

local NS = '9fbf120d-6301-42d9-8c58-25e699a21dbd'
local DS = '22eac6e9-24d6-4bb5-be44-b36ace7c7bfb'
local function ns(event, cat, uid) cbs.on_notify(fake, conn, NS, string.char(event, 0x10, cat, 1, uid, 0, 0, 0)) end
local function ds(uid, app, title, msg)
  local function a(id, v) return string.char(id, #v % 256, #v // 256) .. v end
  cbs.on_notify(fake, conn, DS, string.char(0, uid, 0, 0, 0) .. a(0, app) .. a(1, title) .. a(3, msg))
end

return {
  files = files, fake = fake, run_timers = run_timers, screen_text = screen_text,
  ns = ns, ds = ds, writes = writes,
  connect = function() cbs.on_connect(fake, conn) end,
  app_writes = function(app) return app_writes[app] or 0 end,
  last_write = function()
    local w, out = writes[#writes], {}
    for i = 1, #w do out[#out + 1] = tostring(w:byte(i)) end
    return table.concat(out, ' ')
  end,
  app_reply = function(app, name)
    cbs.on_notify(fake, conn, DS, string.char(1) .. app .. string.char(0, 0, #name, 0) .. name)
  end,
  tap = function(x, y)
    local G = g()
    on_draw(fake, G)
    on_input(fake, { type = 'pointer', phase = 'up', gesture = 'tap', x = x, y = y })
  end,
  old_disconnect = function() all_cbs[1].on_disconnect(fake, conn, 'closed') end,
  set_sub_ok = function(v) sub_ok.v = v end,
  n_connects = function() return #all_cbs end,
  drop = function() cbs.on_disconnect(fake, conn, 'timeout') end,
  set_ctx = function() ctx = fake end,
}
'''

H = lua.execute(HARNESS)
H.files['phone.txt'] = '00:11:22:33:44:55\npublic'
H.set_ctx()
lua.execute(open(os.path.join(HERE, '..', 'index.lua'), encoding='utf-8').read())
on_load = lua.globals().on_load
on_load(H.fake)

fails = []
def check(name, cond, info=''):
    print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '  -> ' + str(info)))
    if not cond: fails.append(name)

t, n = H.screen_text()
check('connecting before link up (not offline, not clear)', 'Connecting to your phone' in t, t)

H.connect(); H.run_timers(500)
t, n = H.screen_text()
check('no clear flash right after connect (I1)', 'Nothing needs you' not in t and 'Checking your phone' in t, t)
H.run_timers(3000)
t, n = H.screen_text()
check('clear once settled', 'Nothing needs you.' in t, t)

# a 40-item replay (pre-existing Gmail etc.) must still settle with a small timer pool
for u in range(100, 140): H.ns(0, 6, u)
for u in range(100, 140): H.ds(u, 'com.google.Gmail', 'News ' + str(u), 'x')
for _ in range(4): H.run_timers(3000)
t, _ = H.screen_text()
check('40-item replay settles (timer pool)', 'Checking your phone' not in t, t)
for u in range(100, 140): H.ns(2, 6, u)
for _ in range(4): H.run_timers(3000)

# 1A: a replay of only non-people notifications (no replies yet) must not hold "Checking"
for u in range(200, 230): H.ns(0, 6, u)
H.run_timers(1000); H.run_timers(1000); H.run_timers(1000); H.run_timers(1000)
t, _ = H.screen_text()
check('only people block Checking (1A)', 'Checking your phone' not in t, t)
for u in range(200, 230): H.ns(2, 6, u)
for _ in range(20): H.run_timers(3000)

# replay: a Reddit push, a Gmail, and Sam on WhatsApp
H.run_timers(500)
w0 = len(H.writes)
H.ns(0, 0, 1); H.ns(0, 6, 2); H.ns(0, 4, 3)
t, _ = H.screen_text()
check('checking while queue drains', 'Checking your phone' in t, t)
check('one write in flight', len(H.writes) - w0 == 1, len(H.writes) - w0)
H.ds(3, 'net.whatsapp.WhatsApp', 'Sam', 'Hi, call me when free')
H.ds(1, 'com.reddit.Reddit', 'Breaking News', 'Tsunami warning')
H.ds(2, 'com.google.Gmail', 'Jordan', 'replied to a comment')
H.run_timers(3000)
t, n = H.screen_text()
check('needs you shows Sam', '1 person needs you' in t and 'Sam' in t, t)
check('reddit hidden', 'Reddit' not in t and 'Tsunami' not in t, t)
check('gmail counted as can wait', '1 can wait, from 1 app' in t, t)
check('draw budget', n < 300, n)

H.ns(2, 4, 3)                                        # Sam's notification cleared on the phone
H.run_timers(3000)
t, _ = H.screen_text()
check('removed on phone -> clear', 'Nothing needs you.' in t, t)

# C1: a Social notification whose details never arrive must not read as clear
H.ns(0, 4, 5)
for _ in range(6): H.run_timers(3000)
t, _ = H.screen_text()
check('unanswered social -> not clear (C1)', "Couldn't read 1 notification" in t, t)

# v0.4: the app's real name is asked for once, saved, and shown ("sand" -> "Muse")
H.ns(0, 0, 60); H.ds(60, 'co.anysphere.sand', '', 'What should I follow?')
H.run_timers(1000)
H.ns(0, 0, 61); H.ds(61, 'co.anysphere.sand', '', 'second one')
H.run_timers(3000)
check('app name requested once', H.app_writes('co.anysphere.sand') == 1, H.app_writes('co.anysphere.sand'))
check('app name saved', 'co.anysphere.sand\tMuse' in str(H.files['apps.txt']), H.files['apps.txt'])
H.tap(100, 650); t, _ = H.screen_text()
check('others shows Muse', 'Muse' in t and 'Sand' not in t, t)
H.tap(60, 40)

# v0.8: an incoming call takes over the screen; Answer sends the positive action for its UID
H.ns(0, 1, 70); H.ds(70, 'com.apple.mobilephone', 'Mum', '')
t, _ = H.screen_text()
check('call screen', 'Mum' in t and 'Answer' in t and 'Decline' in t, t)
H.tap(200, 520); H.run_timers(500)
check('answer sends action 0', H.last_write() == '2 70 0 0 0 0', H.last_write())
H.ns(2, 1, 70); H.run_timers(3000)
t, _ = H.screen_text()
check('call over -> call screen gone', 'Answer' not in t, t)

# v0.8: focus holds people back and says how many are waiting
H.tap(300, 760); H.tap(100, 240)
H.ns(0, 4, 71); H.ds(71, 'com.apple.MobileSMS', 'Sam', 'Hi'); H.run_timers(3000)
t, _ = H.screen_text()
check('focus holds Sam', 'Focusing until' in t and '1 person is waiting' in t and 'Sam' not in t, t)
H.tap(300, 760)
t, _ = H.screen_text()
check('end focus shows her', '1 person needs you' in t, t)

# v0.8: live notifications are counted per app (no message text in the file)
check('insights counted', 'com.apple.MobileSMS' in str(H.files['insights.txt'])
      and 'Hi' not in str(H.files['insights.txt']), H.files['insights.txt'])

H.drop()
t, _ = H.screen_text()
check('drop -> offline, never clear', "Can't see your phone" in t and 'Nothing needs you' not in t, t)

# I5: after the retry reconnects, a late callback from the first connection must be ignored
H.run_timers(30000); H.connect(); H.run_timers(3500)
H.old_disconnect()
t, _ = H.screen_text()
check('stale disconnect ignored (I5)', "Can't see your phone" not in t and H.n_connects() == 2, (t, H.n_connects()))

# I4: subscribe never answers -> watchdog drops and retries instead of hanging
H.drop()
H.set_sub_ok(False)
H.run_timers(30000)                                  # retry timer dials again
before = H.n_connects()
H.connect(); H.run_timers(15000)
t, _ = H.screen_text()
check('setup watchdog -> offline (I4)', "Can't see your phone" in t, t)
check('no message text on disk', all('Hi, call' not in str(v) for v in H.files.values()), dict(H.files))

total = 26
print(f'{total - len(fails)}/{total} smoke checks passed')
sys.exit(1 if fails else 0)
