-- Inkling v1: "do I need my phone right now?" for the X4 Pro. Live iPhone notifications over BLE (ANCS)
-- + the next event from a secret iCal address. Design notes: DESIGN.md.

local C = require('cal')
local L = require('logic')
local K = require('link')
local U = require('ui')
local MD = require('media')
local D = require('deck')

local screen, page = 'home', 1
local app_group = nil
local detail_item, detail_note, detail_from = nil, nil, nil
local hits = {}
local rules, seen = {}, {}
local events, cal_note, home_note = nil, nil, nil
local pair_step = nil
local focus_until = nil                      -- wall seconds; focus.txt ("until from")
local focus_from = nil                       -- when this focus started (the Focus widget's ring)
local ins = L.insights_parse('')             -- per-app counts; insights.txt (no message text)
local insight_sel = nil
local redraw_armed = false
local peek = nil                             -- the clock while people wait: how many were waiting

-- rotation: the firmware names set_orientation with portrait / landscape / *_inverted; its exact
-- calling form is unverified, so try the method form, then the plain function form
local function apply_orientation(o)
  local tried = {
    function() return ctx.screen:set_orientation(o) end,
    function() return ctx.screen.set_orientation(o) end,
    function() return ctx.display:set_orientation(o) end,
  }
  for _, f in ipairs(tried) do
    local ok, r = pcall(f)
    if ok and r ~= false then return true end
  end
  return false
end

local function now()
  local e, off = C.clock()
  return e + off, off
end

local function redraw()
  pcall(function() ctx:invalidate() end)
end

local function soon()                        -- coalesce bursts (the connect replay) to ≤ 1/s
  if redraw_armed then return end
  redraw_armed = true
  pcall(function() ctx:after(1000, function() redraw_armed = false; redraw() end) end)
end

------------------------------------------------------------------ files
local function read(name)
  local ok, s = pcall(function() return ctx.storage:read(name) end)
  return (ok and type(s) == 'string') and s or nil
end
local function write(name, s) pcall(function() ctx.storage:write(name, s) end) end
local function save_rules() write('rules.txt', L.rules_text(rules)) end

------------------------------------------------------------------ staying awake
-- The reader powers off when nobody touches it, which ends Inkling and drops the phone. Keep it
-- awake with ctx.device:keep_awake (API 2.18): a 10-minute hold renewed every 5 minutes, while
-- charging (the default), always, or never. Cancelling counts as a touch on the host, so it is
-- sent only when the hold goes from on to off.
local AWAKE_MODES = { charging = true, always = true, never = true }
local awake_mode, awake_on = 'charging', false
local function charging()
  local ok, b = pcall(function() return ctx.device:battery() end)
  return ok and type(b) == 'table' and b.charging == true
end
local function stay_awake()
  local on = awake_mode == 'always' or (awake_mode == 'charging' and charging())
  if on then pcall(function() ctx.device:keep_awake(10 * 60 * 1000) end)
  elseif awake_on then pcall(function() ctx.device:keep_awake(0) end) end
  awake_on = on
end
local function awake_tick()
  stay_awake()
  pcall(function() ctx:after(5 * 60 * 1000, awake_tick) end)
end

------------------------------------------------------------------ lock screen and widgets
-- The lock screen (lock.lua) can't see the phone, so on_leave leaves it a snapshot: counts only.
local last_lists = nil                       -- the latest model's lists (set in on_draw)
local function lock_text()
  local t = now()
  local l = last_lists
  local out = { 'at\t' .. t, 'style\t' .. tostring(U.style),
                'needs\t' .. (l and #l.needs or 0), 'wait\t' .. (l and l.others or 0) }
  if focus_until and focus_until > t then out[#out + 1] = 'focus\t' .. focus_until end
  local n = 0
  for _, ev in ipairs(events or {}) do
    if not ev.ad and ev.e > t and n < 6 then
      out[#out + 1] = 'ev\t' .. ev.s .. '\t' .. ev.e .. '\t' .. ((ev.sum or ''):gsub('[\t\r\n]', ' '))
      n = n + 1
    end
  end
  return table.concat(out, '\n') .. '\n'
end

local function lockscreen_on()
  local ok, on = pcall(function() return ctx.lockscreen:is_default() end)
  return ok and on == true
end

-- desk widgets (API 2.25+): the host draws them from these snapshots, without running Inkling.
-- Snapshot times are UTC seconds; Inkling keeps wall seconds, so take the UTC offset off.
local function publish(id, snapshot)
  if not ctx.widget then return end
  pcall(function() ctx.widget:publish(id, snapshot) end)
end

local function publish_clock()
  publish('clock', { t = { clock = 'HH:mm' }, day = { clock = 'EEEE' } })
end

local function publish_next()
  local t, off = now()
  local up = {}
  for _, ev in ipairs(events or {}) do
    if not ev.ad and ev.e > t and #up < 30 then up[#up + 1] = ev end
  end
  local midnight = (t // 86400 + 1) * 86400 - off
  local snap = { open = { page = 'today' }, expires_at = midnight }
  if not events then
    snap.title = 'No calendar yet'
    snap.when = cal_note or 'Loading your calendar'
  elseif #up == 0 then
    snap.title = 'Nothing else today'
  else
    local function when(ev) return C.hm(ev.s) .. ' - ' .. C.hm(ev.e) end
    local function more(i) local n = #up - i; return n > 0 and (n .. ' more today') or '' end
    local title = { text = up[1].sum or 'Event', timeline = {} }
    local wh = { text = when(up[1]), timeline = {} }
    local mo = { text = more(1), timeline = {} }
    for i = 1, #up do                            -- when each event ends, the next one shows
      local at = up[i].e - off
      local nx = up[i + 1]
      title.timeline[i] = { at = at, text = nx and (nx.sum or 'Event') or 'Nothing else today' }
      wh.timeline[i] = { at = at, text = nx and when(nx) or '' }
      mo.timeline[i] = { at = at, text = nx and more(i + 1) or '' }
    end
    snap.title, snap.when, snap.more = title, wh, mo
  end
  publish('next', snap)
end

local function publish_focus()
  local t, off = now()
  if focus_until and focus_until > t then
    local from = (focus_from and focus_from < focus_until) and focus_from or t
    publish('focus', { ring = { from = from - off, to = focus_until - off },
                       left = { countdown = focus_until - off, done = 'Done' }, open = { page = 'focus' } })
  else
    publish('focus', { off = 'Off. Tap to focus.', open = { page = 'focus' } })
  end
end

local week_sent = nil
local function publish_week()
  local day = now() // 86400
  local series, today = {}, 0
  for d = day - 6, day do
    local n = 0
    for _, c in pairs(ins.days[d] or {}) do n = n + c end
    series[#series + 1] = n
    if d == day then today = n end
  end
  local key = table.concat(series, ',')
  if key == week_sent then return end
  week_sent = key
  publish('week', { today = today, week = series, open = { page = 'insights' } })
end

------------------------------------------------------------------ calendar
local function next_event(t)
  for _, ev in ipairs(events or {}) do
    if not ev.ad and ev.s >= t - 60 then return ev end
  end
  return nil
end

local fetch_calendar
fetch_calendar = function()
  pcall(function() ctx:after(3600 * 1000, fetch_calendar) end)       -- hourly
  local url = (read('calendar.txt') or ''):match('^%s*(%S+)')
  if not url then cal_note = 'Add calendar.txt to show your day'; soon(); return end
  url = C.fix_url(url)
  local ok = pcall(function()
    C.fetch(url, true, function(resp)
      local ok2 = pcall(function()
        local body, why = C.answer(resp, false)
        if not body then
          cal_note = 'Calendar not updated: ' .. tostring(why)
          soon()
          return
        end
        local t, off = now()
        local today = t // 86400
        local evs = C.parse_ics(body, off, today, false)
        body = nil
        events = C.between({ { on = true, events = evs } }, today * 86400, (today + 1) * 86400, off)
        cal_note = nil
        C.free()
        publish_next()
        soon()
      end)
      if not ok2 then cal_note = 'Calendar could not be read'; soon() end
    end)
  end)
  if not ok then cal_note = 'Calendar needs Wi-Fi'; soon() end
end

------------------------------------------------------------------ model
local function model()
  local t = now()
  local ne = next_event(t)
  local lists = L.lists(K.store, rules, t, seen, ne and { title = ne.sum, start = ne.s } or nil)
  local focusing = focus_until ~= nil and focus_until > t
  if focusing then lists = L.focus(lists, rules) end
  local hdr = L.header(K.state(), K.people_pending(), lists, K.last_seen(), K.settled(), focusing and focus_until or nil)
  if peek then                               -- back to the people when someone new needs you
    local n = #lists.needs
    if n == 0 or n > peek then peek = nil else peek = math.min(peek, n) end
  end
  return { hdr = hdr, lists = lists, next_ev = ne, now = t, note = home_note, live = K.state() == 'up', focusing = focusing,
           music = (K.state() == 'up' and K.media.available) and MD.summary(K.media) or nil,
           media = (K.state() == 'up' and K.media.available and MD.has_track(K.media)) and K.media or nil,
           peek = peek ~= nil and hdr.kind == 'needs',
           debug = (read('debug.txt') and hdr.kind == 'checking') and K.debug() or nil }   -- opt-in: create debug.txt
end

local function others_rows(lists)
  local rows = {}
  if #lists.needs > 4 then
    rows[#rows + 1] = { heading = 'Also needs you' }
    for i = 5, #lists.needs do rows[#rows + 1] = lists.needs[i] end
  end
  if #lists.other_items > 0 then
    rows[#rows + 1] = { heading = 'Can wait' }
    for _, it in ipairs(lists.other_items) do rows[#rows + 1] = it end
  end
  if #lists.earlier > 0 then
    rows[#rows + 1] = { heading = 'Earlier' }
    for _, it in ipairs(lists.earlier) do rows[#rows + 1] = it end
  end
  return rows
end

------------------------------------------------------------------ host callbacks
function on_load(c)
  ctx = c
  rules = L.rules_parse(read('rules.txt') or '')
  K.clock = function() return (now()) end
  U.names = K.app_names
  local fu, ff = (read('focus.txt') or ''):match('(%d+)%s*(%d*)')
  focus_until, focus_from = tonumber(fu), tonumber(ff)
  ins = L.insights_parse(read('insights.txt') or '')
  K.on_live = function(it)
    local day = now() // 86400
    L.insights_add(ins, day, it.app)
    write('insights.txt', L.insights_text(ins, day))
  end
  local st = (read('style.txt') or ''):match('%a+')
  if st and U.FACES.known[st] then U.style = st end
  local sk = (read('deck.txt') or ''):match('%a+')
  if sk and D.valid(sk) then D.skin = sk end
  local aw = (read('awake.txt') or ''):match('%a+')
  if aw and AWAKE_MODES[aw] then awake_mode = aw end
  awake_tick()
  local o = (read('orientation.txt') or ''):match('[%a_]+')
  if o and o ~= 'portrait' then
    if apply_orientation(o) then U.orientation = o else home_note = "This reader didn't rotate." end
  end
  local ok, err = pcall(K.start, function()
    if K.state() == 'unpaired' and screen == 'home' then screen = 'setup' end
    if K.state() == 'up' and screen == 'setup' then screen = 'home' end
    if K.state() == 'up' and home_note == 'Refreshing…' then home_note = nil end
    if K.state() ~= 'up' and screen == 'detail' then screen, detail_item = 'home', nil end  -- UIDs change on reconnect
    local ringing = false
    for _, x in pairs(K.store.by_uid) do if x.cat == 1 then ringing = true end end
    if screen == 'home' or screen == 'setup' or screen == 'music' or ringing or screen == 'call' then soon() end
  end)
  if not ok then home_note = 'Bluetooth error: ' .. tostring(err):sub(1, 40) end
  if K.state() == 'unpaired' then screen = 'setup' end
  local launch = ctx.launch and ctx.launch.open                 -- opened from a desk widget
  local PAGES = { today = 'today', focus = 'focus', insights = 'insights' }
  if type(launch) == 'table' and PAGES[launch.page] and screen ~= 'setup' then screen = PAGES[launch.page] end
  pcall(fetch_calendar)
  pcall(publish_clock); pcall(publish_next); pcall(publish_focus); pcall(publish_week)
  local ticks = 0
  local function minute()
    pcall(function() ctx:after(60000, function()
      if screen == 'home' then redraw() end
      ticks = ticks + 1
      if ticks % 10 == 0 then pcall(publish_week); pcall(publish_focus) end   -- new counts; a focus that ended
      minute()
    end) end)
  end
  minute()
end

function on_draw(c, g)
  local ok, err = pcall(function()
    local okz, w, h = pcall(function() return g:size() end)
    if okz and type(w) == 'number' then U.set_size(w, h)
    elseif type(c.screen) == 'table' and tonumber(c.screen.width) then U.set_size(c.screen.width, c.screen.height) end
    local m = model()
    last_lists = m.lists
    if m.lists.call and screen ~= 'setup' then                -- a ringing call goes over everything
      hits = U.call(g, m.lists.call)
      return
    end
    if screen == 'setup' then
      hits = U.setup(g, pair_step, K.paired())
    elseif screen == 'focus' then
      hits = U.focus_screen(g, m.focusing, focus_until, m.now)
    elseif screen == 'insights' then
      hits = U.insights(g, L.insights_top(ins, m.now // 86400), insight_sel)
    elseif screen == 'settings' then
      hits = U.settings(g)
    elseif screen == 'styles' then
      hits = U.style_screen(g)
    elseif screen == 'awake' then
      hits = U.awake_screen(g, awake_mode, charging())
    elseif screen == 'lockscreen' then
      hits = U.lock_screen(g, ctx.lockscreen ~= nil, lockscreen_on())
    elseif screen == 'deck_skins' then
      hits = U.deck_screen(g, D.SKINS, D.skin)
    elseif screen == 'rules' then
      hits = U.rules(g, rules)
    elseif screen == 'detail' and detail_item then
      hits = U.detail(g, detail_item, detail_note, now())
    elseif screen == 'others' then
      local h, p = U.others(g, m.lists.other_groups, m.lists.earlier, page, m.now)
      hits, page = h, p
    elseif screen == 'app' and app_group then
      local h, p = U.app(g, app_group, page, m.now)
      hits, page = h, p
    elseif screen == 'today' then
      hits = U.today(g, events, m.now)
    elseif screen == 'music' then
      local w, h = U.size()
      hits = D.screen(g, K.media, m.now, w, h)
    else
      screen = 'home'
      hits = U.home(g, m)
    end
  end)
  if not ok then
    pcall(function()
      g:clear()
      g:text(40, 380, 'Inkling hit a problem.', { font = c.fonts.large })
      g:text(40, 430, tostring(err):sub(1, 60), { font = c.fonts.small })
    end)
  end
end

-- while the deck is open and the tape runs, redraw every 5 s so the counter and reels move
local ticking = false
local function music_tick()
  if ticking then return end
  ticking = true
  pcall(function() ctx:after(5000, function()
    ticking = false
    if screen == 'music' then
      if K.media.playing then redraw() end
      music_tick()
    end
  end) end)
end

local function act(h)
  local a, it = h.act, h.item
  if a == 'home' then screen, page = 'home', 1
  elseif a == 'music' then screen = 'music'; K.media.note = nil; music_tick()
  elseif a == 'media' then
    K.media.note = nil
    K.media_cmd(it, function(okm)
      if not okm then K.media.note = "The iPhone didn't take that." end
      soon()
    end)
  elseif a == 'back' then screen = detail_from or 'home'
  elseif a == 'others' then screen, page = 'others', 1
  elseif a == 'today' then screen = 'today'
  elseif a == 'prev' then page = page - 1
  elseif a == 'next' then page = page + 1
  elseif a == 'detail' then detail_from = screen; screen, detail_item, detail_note = 'detail', it, nil
  elseif a == 'app' then screen, app_group, page = 'app', it, 1
  elseif a == 'refresh' then home_note = 'Refreshing…'; K.refresh()
  elseif a == 'seen' then
    for _, x in ipairs(it.items or { it }) do seen[L.seen_key(x)] = true end
    screen = detail_from == 'app' and 'app' or 'home'
  elseif a == 'always' then L.rules_set(rules, 'needs', it.app, it.title); save_rules(); screen = detail_from or 'home'
  elseif a == 'wait' then L.rules_set(rules, 'other', it.app, it.title); save_rules(); screen = detail_from or 'home'
  elseif a == 'hide' then
    L.rules_set(rules, 'hide', it.app, ''); save_rules(); screen = 'home'
    home_note = 'Hid ' .. U.app_name(it.app) .. '. Undo: Settings, then Rules.'
  elseif a == 'settings' then screen = 'settings'
  elseif a == 'peek' then peek = nil; peek = #model().lists.needs
  elseif a == 'unpeek' then peek = nil
  elseif a == 'rules' then screen = 'rules'
  elseif a == 'focus' then screen = 'focus'
  elseif a == 'focus_set' then
    focus_from = now(); focus_until = focus_from + it * 60
    write('focus.txt', focus_until .. ' ' .. focus_from); screen = 'home'; publish_focus()
  elseif a == 'focus_end' then focus_until, focus_from = nil, nil; write('focus.txt', ''); screen = 'home'; publish_focus()
  elseif a == 'insights' then screen, insight_sel = 'insights', nil
  elseif a == 'insight' then insight_sel = (insight_sel ~= it) and it or nil
  elseif a == 'hide_app' then
    L.rules_set(rules, 'hide', it, ''); save_rules(); insight_sel = nil
    home_note = 'Hid ' .. U.app_name(it) .. '. Undo: Settings, then Rules.'
  elseif a == 'answer' or a == 'decline' then
    K.act(it.uid, a == 'answer' and 0 or 1, function(okc)
      if not okc then home_note = a == 'answer' and "Couldn't answer from here" or "Couldn't decline from here" end
      soon()
    end)
  elseif a == 'styles' then screen = 'styles'
  elseif a == 'style' then U.style = it; write('style.txt', it)
  elseif a == 'deck_skins' then screen = 'deck_skins'
  elseif a == 'awake' then screen = 'awake'
  elseif a == 'lockscreen' then screen = 'lockscreen'
  elseif a == 'lock_set' and ctx.lockscreen then             -- the host asks the user to confirm
    write('lock.txt', lock_text())
    if it then pcall(function() ctx.lockscreen:set_default() end)
    else pcall(function() ctx.lockscreen:clear_default() end) end
  elseif a == 'awake_set' and AWAKE_MODES[it] then awake_mode = it; write('awake.txt', it); stay_awake()
  elseif a == 'deck_skin' then D.skin = (it and D.valid(it)) and it or D.next(D.skin); write('deck.txt', D.skin)
  elseif a == 'orient' then
    if apply_orientation(it) then U.orientation = it; write('orientation.txt', it); home_note = nil
    else home_note = "This reader didn't rotate."; screen = 'home' end
  elseif a == 'clock' then -- a plain tap on the clock does nothing; long-press cycles (on_input)
  elseif a == 'unrule' then
    for i = #rules, 1, -1 do if rules[i] == it then table.remove(rules, i) end end
    save_rules(); home_note = nil
  elseif a == 'dismiss' then
    detail_note = 'Dismissing…'
    local items, left, all_ok = it.items or { it }, 0, true
    left = #items
    for _, x in ipairs(items) do
      K.dismiss(x.uid, function(okd)
        all_ok = all_ok and okd
        left = left - 1
        if left == 0 then
          detail_note = all_ok and 'Dismissed on iPhone' or "Couldn't dismiss on iPhone"
          soon()
        end
      end)
    end
  elseif a == 'pair' then
    pair_step = 'Starting…'
    K.pair(function(s) pair_step = s; soon() end)
  elseif a == 'setup' then screen, pair_step = 'setup', nil      -- keeps phone.txt until a new pairing works
  elseif a == 'retry' then K.retry()
  end
  redraw()
end

-- where the Back button goes from each screen (the clock is the top; Back there leaves Inkling)
local PARENT = { app = 'others', styles = 'settings', rules = 'settings', insights = 'settings',
                 setup = 'settings', deck_skins = 'settings',
                 awake = 'settings', lockscreen = 'settings' }

-- the host closes the app on Back unless on_input answers true: every screen but the clock keeps it
function on_input(c, ev)
  local handled = true
  pcall(function()
    if ev.type == 'key' and ev.key == 'back' then
      if ev.phase == 'down' or ev['repeat'] then return end      -- act on the release only
      if screen == 'home' or (screen == 'setup' and not K.paired()) then handled = false; return end
      if screen == 'detail' then act({ act = 'back' }) else act({ act = PARENT[screen] or 'home' }) end
      return
    end
    if ev.type == 'pointer' and ev.phase == 'up' and ev.gesture == 'tap' then
      for _, h in ipairs(hits) do
        if ev.x >= h.x and ev.x < h.x + h.w and ev.y >= h.y and ev.y < h.y + h.h then act(h); return end
      end
    elseif ev.type == 'pointer' and ev.gesture == 'long' and ev.phase ~= 'down' then
      for _, h in ipairs(hits) do
        if h.act == 'clock' and ev.x >= h.x and ev.x < h.x + h.w and ev.y >= h.y and ev.y < h.y + h.h then
          U.style = U.FACES.next(U.style); write('style.txt', U.style); redraw(); return
        end                       -- long-press the music player: the next skin
        if h.act == 'deck_body' and ev.x >= h.x and ev.x < h.x + h.w and ev.y >= h.y and ev.y < h.y + h.h then
          act({ act = 'deck_skin' }); return
        end                       -- long-press a person: mark seen
        if h.act == 'detail' and ev.x >= h.x and ev.x < h.x + h.w and ev.y >= h.y and ev.y < h.y + h.h then
          seen[L.seen_key(h.item)] = true; redraw(); return
        end
      end
    elseif ev.type == 'key' and ev.phase ~= 'down' and not ev['repeat'] and screen == 'music' then
      local cmd = ({ ok = K.media.playing and 'pause' or 'play', left = 'prev', right = 'next',
                     up = 'vol_up', down = 'vol_down' })[ev.key]
      if cmd then act({ act = 'media', item = cmd }) end
    elseif ev.type == 'key' and ev.phase ~= 'down' and not ev['repeat'] then
      if ev.key == 'ok' then act({ act = 'refresh' })
      elseif ev.key == 'down' or ev.key == 'right' then if screen == 'others' or screen == 'app' then act({ act = 'next' }) end
      elseif ev.key == 'up' or ev.key == 'left' then if screen == 'others' or screen == 'app' then act({ act = 'prev' }) end
      end
    end
  end)
  return handled
end

function on_leave()
  save_rules()
  write('lock.txt', lock_text())           -- what the lock screen shows next (counts, no names)
end

-- the lock-screen dialog closed (or another system screen): show the answer
function on_resume()
  redraw()
end
