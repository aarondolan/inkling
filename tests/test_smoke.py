"""Smoke test: run the bundled index.lua against a fake host (ctx) and a fake iPhone (ANCS),
then check the home screen's text and the draw-command budget.

  python3 bundle.py && python3 tests/test_smoke.py   (needs: pip install lupa)
"""
import os, sys
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
lua = lua54.LuaRuntime(encoding='utf-8')

NUMERIC = '--numeric' in sys.argv                    # notify with numeric handles, as the X4 Pro does
HARNESS = r'''
local NUMERIC = ...
local HMAP = { ['9fbf120d-6301-42d9-8c58-25e699a21dbd'] = 76, ['22eac6e9-24d6-4bb5-be44-b36ace7c7bfb'] = 79,
               ['2f7cabce-808d-411f-9a0c-bb92ba96c102'] = 87, ['9b3c81d8-57b1-4a8a-b8df-0e56f7ca51c2'] = 83 }
local function hid(u) if NUMERIC then return HMAP[u] or u end; return u end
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
local awake = { calls = {}, charging = false }        -- the battery and keep_awake (API 2.18)
fake.device = { battery = function() return { percent = 80, charging = awake.charging } end,
                keep_awake = function(_, ms) awake.calls[#awake.calls + 1] = ms end }
function conn:discover(cb) cb(fake, conn, {}) end
local sub_ok, sub_fail = { v = true }, { v = nil }
function conn:subscribe(uuid, on, cb)
  if uuid == sub_fail.v then cb(fake, conn, 'not found'); return true end
  if sub_ok.v then
    if NUMERIC and uuid == '9b3c81d8-57b1-4a8a-b8df-0e56f7ca51c2' then cbs.on_notify(fake, conn, 83, string.char(0, 1, 2, 3, 4, 5, 6)) end
    cb(fake, conn, nil)
  end
  return true
end
local app_writes, NAMES = {}, { ['co.anysphere.sand'] = 'Muse' }
local media_writes = {}
local CPU = '69d1d8f3-45e1-49a8-9821-9bbdfdaad9d9'
function conn:write(uuid, data, opts)
  if uuid ~= CPU then                               -- Apple Media Service: registration, commands
    local b = {}
    for i = 1, #data do b[#b + 1] = tostring(data:byte(i)) end
    media_writes[#media_writes + 1] = uuid:sub(1, 4) .. ' ' .. table.concat(b, ' ')
    if NUMERIC and uuid:sub(1, 4) == '2f7c' and data:byte(1) == 0 then   -- like the iPhone: current values at once
      cbs.on_notify(fake, conn, 87, string.char(0, 0, 0) .. 'Music')
      cbs.on_notify(fake, conn, 87, string.char(0, 1, 0) .. '0,0.0,0.0')
      cbs.on_notify(fake, conn, 87, string.char(0, 2, 0) .. '0.5')
    end
    return true
  end
  writes[#writes + 1] = data
  if data:byte(1) == 1 then                          -- a real iPhone answers app-name requests at once
    local app = data:sub(2, data:find('\0', 2, true) - 1)
    app_writes[app] = (app_writes[app] or 0) + 1
    local name = NAMES[app] or app:match('([^%.]+)$')
    timers[#timers + 1] = { ms = 10, fn = function()
      cbs.on_notify(fake, conn, hid('22eac6e9-24d6-4bb5-be44-b36ace7c7bfb'),
                    string.char(1) .. app .. string.char(0, 0, #name, 0) .. name)
    end }
  end
  return true
end
function conn:close() end
local all_cbs = {}
fake.ble = { connect = function(_, opts, callbacks) cbs = callbacks; all_cbs[#all_cbs + 1] = callbacks
                                                    return { close = function() end } end }

local widgets, lockst = {}, { default = false, calls = {} }   -- desk widgets (2.25), lock screen
fake.widget = { publish = function(_, id, snap) widgets[id] = snap; return true end }
fake.lockscreen = {
  is_default = function() return lockst.default end,
  set_default = function() lockst.calls[#lockst.calls + 1] = 'set'; lockst.default = true end,
  clear_default = function() lockst.calls[#lockst.calls + 1] = 'clear'; lockst.default = false end,
}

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

local textpos = {}                                  -- the last frame's texts and where they were drawn
local SIZE = {}                                     -- set: frames are drawn at this size (landscape)
local function g()
  local rec = {}
  local G = {}
  if SIZE[1] then G.size = function() return SIZE[1], SIZE[2] end end
  textpos = {}
  for _, k in ipairs({ 'clear', 'rect', 'line', 'circle', 'image', 'round_rect', 'polygon', 'arc' }) do
    G[k] = function(self) rec[#rec + 1] = k end
  end
  function G:text(x, y, s) rec[#rec + 1] = 'text:' .. tostring(s); textpos[#textpos + 1] = { tostring(s), x, y } end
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
local function ns(event, cat, uid) cbs.on_notify(fake, conn, hid(NS), string.char(event, 0x10, cat, 1, uid, 0, 0, 0)) end
local function ds(uid, app, title, msg)
  local function a(id, v) return string.char(id, #v % 256, #v // 256) .. v end
  cbs.on_notify(fake, conn, hid(DS), string.char(0, uid, 0, 0, 0) .. a(0, app) .. a(1, title) .. a(3, msg))
end

return {
  files = files, fake = fake, run_timers = run_timers, screen_text = screen_text,
  awake_calls = function() local t = {} for i, v in ipairs(awake.calls) do t[i] = v end; return table.concat(t, ' ') end,
  set_charging = function(v) awake.charging = v end,
  ns = ns, ds = ds, writes = writes,
  connect = function() cbs.on_connect(fake, conn) end,
  app_writes = function(app) return app_writes[app] or 0 end,
  last_write = function()
    local w, out = writes[#writes], {}
    for i = 1, #w do out[#out + 1] = tostring(w:byte(i)) end
    return table.concat(out, ' ')
  end,
  app_reply = function(app, name)
    cbs.on_notify(fake, conn, hid(DS), string.char(1) .. app .. string.char(0, 0, #name, 0) .. name)
  end,
  tap = function(x, y)
    local G = g()
    on_draw(fake, G)
    on_input(fake, { type = 'pointer', phase = 'up', gesture = 'tap', x = x, y = y })
  end,
  -- tap a drawn text: an exact match first, else the first that starts with it; false if none
  tap_text = function(label)
    local G = g()
    on_draw(fake, G)
    local hit
    for _, t in ipairs(textpos) do if t[1] == label then hit = t; break end end
    if not hit then for _, t in ipairs(textpos) do if t[1]:sub(1, #label) == label then hit = t; break end end end
    if not hit then return false end
    on_input(fake, { type = 'pointer', phase = 'up', gesture = 'tap', x = hit[2] + 5, y = hit[3] + 5 })
    return true
  end,
  back_key = function()                       -- press and release; returns what the app answered on release
    on_input(fake, { type = 'key', phase = 'down', key = 'back' })
    return on_input(fake, { type = 'key', phase = 'up', key = 'back' })
  end,
  old_disconnect = function() all_cbs[1].on_disconnect(fake, conn, 'closed') end,
  set_sub_ok = function(v) sub_ok.v = v end,
  set_sub_fail = function(v) sub_fail.v = v end,
  media_writes = function() return table.concat(media_writes, ' | ') end,
  last_media = function() return media_writes[#media_writes] end,
  ams = function(e, a, v, flags)
    cbs.on_notify(fake, conn, hid('2f7cabce-808d-411f-9a0c-bb92ba96c102'), string.char(e, a, flags or 0) .. v)
  end,
  key = function(k) on_input(fake, { type = 'key', phase = 'up', key = k }) end,
  long = function(x, y)
    local G = g()
    on_draw(fake, G)
    on_input(fake, { type = 'pointer', phase = 'up', gesture = 'long', x = x, y = y })
  end,
  n_connects = function() return #all_cbs end,
  drop = function() cbs.on_disconnect(fake, conn, 'timeout') end,
  set_ctx = function() ctx = fake end,
  widget = function(id) return widgets[id] end,
  lock_calls = function() return table.concat(lockst.calls, ' ') end,
  set_size = function(w, h) SIZE[1], SIZE[2] = w, h end,
}
'''

H = lua.execute(HARNESS, NUMERIC)
H.files['phone.txt'] = '00:11:22:33:44:55\npublic'
H.set_ctx()
lua.execute(open(os.path.join(HERE, '..', 'index.lua'), encoding='utf-8').read())
on_load = lua.globals().on_load
on_load(H.fake)

fails, ran = [], [0]
def check(name, cond, info=''):
    ran[0] += 1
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

# the clock while people wait: Clock hides them, the status line brings them back,
# and someone new needing you brings them back by itself
check('needs screen has a Clock link', H.tap_text('Clock'))
t, _ = H.screen_text()
check('clock while Sam waits', 'Tap to see who' in t and '1 person needs you' in t and 'Sam' not in t, t)
H.tap_text('Tap to see who'); t, _ = H.screen_text()
check('tap the status -> people again', 'Sam' in t and 'Tap to see who' not in t, t)
H.tap_text('Clock')
H.ns(0, 4, 9); H.ds(9, 'net.whatsapp.WhatsApp', 'Alex', 'are you free?'); H.run_timers(3000)
t, _ = H.screen_text()
check('someone new -> back to people', 'Alex' in t and 'Tap to see who' not in t, t)
H.ns(2, 4, 9); H.run_timers(3000)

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
H.tap_text('1 can wait') or H.tap_text('2 can wait') or H.tap_text('3 can wait'); t, _ = H.screen_text()
check('others shows Muse', 'Muse' in t and 'Sand' not in t, t)
H.tap_text('Back')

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
H.tap_text('Focus'); H.tap(100, 240)
H.ns(0, 4, 71); H.ds(71, 'com.apple.MobileSMS', 'Sam', 'Hi'); H.run_timers(3000)
t, _ = H.screen_text()
check('focus holds Sam', 'Focusing until' in t and '1 person is waiting' in t and 'Sam' not in t, t)
H.tap_text('End focus')
t, _ = H.screen_text()
check('end focus shows her', '1 person needs you' in t, t)

# v0.8: live notifications are counted per app (no message text in the file)
check('insights counted', 'com.apple.MobileSMS' in str(H.files['insights.txt'])
      and 'Hi' not in str(H.files['insights.txt']), H.files['insights.txt'])

# navigation: Settings from home, Back steps out of each screen, Back on the clock leaves Inkling
check('home has Music and Settings', H.tap_text('Settings'))
t, _ = H.screen_text()
check('settings screen', 'Display' in t and 'Rules' in t and 'Insights' in t and 'Pair iPhone' in t, t)
H.tap_text('Display'); t, _ = H.screen_text()
check('display from settings', 'Clock' in t and 'Screen' in t, t)
check('back key consumed off the clock', H.back_key() == True)
t, _ = H.screen_text()
check('back from display -> settings', 'Pair iPhone' in t, t)
H.back_key(); t, _ = H.screen_text()
check('back from settings -> clock', 'Settings' in t and 'Refresh' in t and 'Pair iPhone' not in t, t)
check('back on the clock leaves Inkling', H.back_key() == False)
H.tap_text('Music'); t, _ = H.screen_text()
check('music opens with nothing playing', 'Nothing playing' in t, t)
H.back_key(); t, _ = H.screen_text()
check('back from music -> clock', 'Refresh' in t and 'Nothing playing' not in t, t)
H.tap_text('1 can wait') or H.tap_text('2 can wait') or H.tap_text('3 can wait'); t, _ = H.screen_text()
check('can wait no longer holds settings links', 'Insights' not in t and 'Display' not in t, t)
H.back_key()

# music: Apple Media Service registered at connect, then the deck
mw = H.media_writes()
check('media registered (player, track)', '2f7c 0 0 1 2' in mw and '2f7c 2 0 1 2 3' in mw, mw)
t, _ = H.screen_text()
check('no music -> footer unchanged', 'Playing' not in t, t)
H.ams(0, 0, 'Spotify'); H.ams(0, 1, '1,1.0,30.5'); H.ams(0, 2, '0.5')
H.ams(2, 0, 'The Beatles'); H.ams(2, 2, 'Here Comes the Sun'); H.ams(2, 3, '185.5')
t, _ = H.screen_text()
check('footer shows the title with mini controls', 'Here Comes the Sun' in t and 'Live from your iPhone' not in t, t)
H.tap(40 + 45, 800 - 82 + 10)                        # the mini play/pause (playing -> pause)
check('mini control pauses (1)', H.last_media() == '9b3c 1', H.last_media())
H.tap(40 + 80, 800 - 82 + 10)
check('mini control next (3)', H.last_media() == '9b3c 3', H.last_media())
H.ams(0, 1, '1,1.0,30.5')
t, _ = H.screen_text()
check('still on the clock after mini controls', 'Refresh' in t and 'Spotify' not in t, t)
H.tap_text('Here Comes')
t, n = H.screen_text()
check('deck opens', 'Back' in t and 'Spotify' in t and 'The Beatles' in t, t)
check('deck draw budget', n < 900, n)
H.tap(380, 80)                                       # the pause key
check('pause key sends pause (1)', H.last_media() == '9b3c 1', H.last_media())
H.key('right')
check('right button = next track (3)', H.last_media() == '9b3c 3', H.last_media())
H.key('ok')                                          # paused now (optimistic), so OK = play
check('ok = play while paused (0)', H.last_media() == '9b3c 0', H.last_media())
H.key('up')
check('up = volume up (5)', H.last_media() == '9b3c 5', H.last_media())
H.ams(2, 2, 'A title long enough to be cut', 1)
t, _ = H.screen_text()
check('truncated title marked', 'Here Comes' not in t, t)
# skins: tap the name at the top, or long-press the player; each within the draw budget
H.tap_text('Cassette'); t, n = H.screen_text()
check('tap skin name -> boombox (saved)', 'Boombox' in t and H.files['deck.txt'] == 'boombox', (t, H.files['deck.txt']))
check('boombox draw budget', n < 900, n)
H.long(240, 400); t, n = H.screen_text()
check('long-press player -> turntable', 'Turntable' in t and H.files['deck.txt'] == 'turntable', t)
check('turntable draw budget', n < 900, n)
H.tap_text('Turntable'); t, n = H.screen_text()
check('-> hi-fi', 'Hi-Fi' in t and 'The Beatles' in t, t)
check('hi-fi draw budget', n < 900, n)
H.tap_text('Hi-Fi'); t, n = H.screen_text()
check('-> music box', 'Music box' in t and 'The Beatles' in t, t)
check('music box draw budget', n < 900, n)
H.tap_text('Music box'); t, n = H.screen_text()
check('-> radio', 'Radio' in t and 'The Beatles' in t, t)
check('radio draw budget', n < 900, n)
H.tap_text('Radio'); t, _ = H.screen_text()
check('-> back to cassette', 'Cassette' in t, t)
H.key('back')
t, _ = H.screen_text()
check('back -> home', 'A title' in t, t)
H.tap_text('Settings'); H.tap_text('Music player'); t, _ = H.screen_text()
check('settings -> music player chooser', 'Boombox' in t and 'Turntable' in t and 'Hi-Fi' in t, t)
H.tap_text('Turntable')
check('chooser saves the skin', H.files['deck.txt'] == 'turntable', H.files['deck.txt'])
H.back_key(); t, _ = H.screen_text()
check('back from chooser -> settings', 'Pair iPhone' in t, t)
H.back_key()
H.tap_text('A title'); t, _ = H.screen_text()
check('player opens in the chosen skin', 'Turntable' in t, t)
H.back_key()

H.drop()
t, _ = H.screen_text()
check('drop -> offline, never clear', "Can't see your phone" in t and 'Nothing needs you' not in t, t)

# I5: after the retry reconnects, a late callback from the first connection must be ignored
H.run_timers(30000); H.connect(); H.run_timers(3500)
H.old_disconnect()
t, _ = H.screen_text()
check('stale disconnect ignored (I5)', "Can't see your phone" not in t and H.n_connects() == 2, (t, H.n_connects()))

# media service refused: notifications still come up, the deck explains
H.drop()
H.set_sub_fail('2f7cabce-808d-411f-9a0c-bb92ba96c102')
H.run_timers(30000); H.connect(); H.run_timers(3500)
t, _ = H.screen_text()
check('no media service -> notifications still up', "Can't see your phone" not in t and 'A title' not in t, t)
H.set_sub_fail(None)

# I4: subscribe never answers -> watchdog drops and retries instead of hanging
H.drop()
H.set_sub_ok(False)
H.run_timers(30000)                                  # retry timer dials again
before = H.n_connects()
H.connect(); H.run_timers(15000)
t, _ = H.screen_text()
check('setup watchdog -> offline (I4)', "Can't see your phone" in t, t)
check('no message text on disk', all('Hi, call' not in str(v) for v in H.files.values()), dict(H.files))

# staying awake: on battery by default nothing is held; Settings -> Stay awake changes it
check('on battery: reader not held awake', H.awake_calls() == '', H.awake_calls())
H.connect(); H.run_timers(3500)
while H.back_key(): pass                             # back to the clock
H.tap_text('Settings'); H.tap_text('Stay awake'); t, _ = H.screen_text()
check('stay awake screen', 'While charging' in t and 'Always' in t and 'Never' in t and 'Not charging now.' in t, t)
H.tap_text('Always')
check('always -> held 10 min', H.awake_calls() == '600000' and H.files['awake.txt'] == 'always', (H.awake_calls(), H.files['awake.txt']))
H.tap_text('Never')
check('never -> one cancel', H.awake_calls() == '600000 0', H.awake_calls())
H.tap_text('Never')
check('never again -> no more cancels (a cancel counts as a touch)', H.awake_calls() == '600000 0', H.awake_calls())
H.set_charging(True); H.tap_text('While charging')
check('while charging + plugged in -> held', H.awake_calls() == '600000 0 600000', H.awake_calls())
H.set_charging(False); H.run_timers(300000)
check('unplugged -> released at the next check', H.awake_calls().endswith('600000 0'), H.awake_calls())

# desk widgets: published at load; Focus follows a focus starting
w = H.widget('clock')
check('clock widget published', w is not None and w['t']['clock'] == 'HH:mm', w)
w = H.widget('next')
check('up-next widget without a calendar', w is not None and w['title'] == 'No calendar yet', w and w['title'])
w = H.widget('week')
check('interruptions widget: 7 days', w is not None and len(list(w['week'].values())) == 7, w)
while H.back_key(): pass
H.tap_text('Focus'); H.tap_text('25 minutes')
w = H.widget('focus')
check('focus widget: a 25-minute ring', w['ring'] is not None and w['ring']['to'] - w['ring']['from'] == 1500, w)
H.tap_text('End focus')
check('focus widget: off', H.widget('focus')['off'] is not None)

# the lock screen: Settings -> Lock screen asks the host; leaving writes the snapshot (counts only)
H.tap_text('Settings'); H.tap_text('Lock screen'); t, _ = H.screen_text()
check('lock screen setting', 'Inkling' in t and "The reader's own" in t and 'Bluetooth' in t, t)
H.tap_text('Inkling')
check('choosing Inkling asks the host', H.lock_calls() == 'set', H.lock_calls())
check('a snapshot is ready before the first lock', 'needs\t' in str(H.files['lock.txt']), H.files['lock.txt'])
H.tap_text("The reader's own")
check('giving it back', H.lock_calls() == 'set clear', H.lock_calls())
H.back_key()
H.files['lock.txt'] = None
lua.globals().on_leave(H.fake)
lt = str(H.files['lock.txt'])
check('on_leave writes lock.txt', lt.startswith('at\t') and 'style\t' in lt and 'wait\t' in lt, lt)
check('lock.txt holds no names or messages', 'Sam' not in lt and 'Hi' not in lt and 'Beatles' not in lt, lt)

# Up next: the day's events as a timeline; when one ends, the next one shows
ICS = '\r\n'.join(['BEGIN:VCALENDAR',
    'BEGIN:VEVENT', 'UID:a', 'DTSTART:20261127T230000Z', 'DTEND:20261127T233000Z', 'SUMMARY:Carols', 'END:VEVENT',
    'BEGIN:VEVENT', 'UID:b', 'DTSTART:20261127T234000Z', 'DTEND:20261127T235000Z', 'SUMMARY:Wrap presents', 'END:VEVENT',
    'END:VCALENDAR', ''])
H.files['calendar.txt'] = 'https://example.com/cal.ics'
H.fake.net = lua.table_from({'request': lua.eval('''function(ics) return function(_, req, fn)
  fn(ctx, { ok = true, status = 200, body = ics }); return {} end end''')(ICS)})
lua.globals().on_load(H.fake)
w = H.widget('next')
tl = [w['title']['timeline'][i] for i in (1, 2)] if w and w['title'] and not isinstance(w['title'], str) else []
check('up next: the first event, then the next at its end', w is not None and not isinstance(w['title'], str)
      and w['title']['text'] == 'Carols' and tl[0]['text'] == 'Wrap presents' and tl[1]['text'] == 'Nothing else today'
      and tl[0]['at'] == 1795820400 + 1800 and w['when']['text'] == '23:00 - 23:30', w and w['title'])
check('up next: 1 more today, then none', w['more']['text'] == '1 more today', w['more']['text'])
H.fake.net = lua.table_from({'request': lua.eval('function() return {} end')})
H.files['calendar.txt'] = None

# landscape Display page: three columns of faces; each name selects its own face
H.set_size(800, 480)
while H.back_key(): pass
H.tap_text('Settings'); H.tap_text('Display')
wrong = []
for fid, name in (('analog', 'Analog'), ('handheld', 'Handheld'), ('neon', 'Neon'), ('glitch', 'Glitch'),
                  ('globe', 'Snow globe'), ('sweater', 'Sweater'), ('dots', 'Dots')):
    H.tap_text(name)
    if H.files['style.txt'] != fid: wrong.append((name, H.files['style.txt']))
check('landscape Display: every face taps to itself', not wrong, wrong)
H.set_size(480, 800)
while H.back_key(): pass

# opened from a desk widget: straight to its page
H.fake.launch = lua.table_from({'source': 'widget', 'widget': 'focus', 'open': lua.table_from({'page': 'focus'})})
lua.globals().on_load(H.fake)
t, _ = H.screen_text()
check('widget tap opens its page', 'Focus' in t and '25 minutes' in t, t)

total = ran[0]
print(f'{total - len(fails)}/{total} smoke checks passed' + (' (numeric handles)' if NUMERIC else ''))
sys.exit(1 if fails else 0)
