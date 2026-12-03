-- Inkling: the BLE link to the iPhone (Apple ANCS). Calls proven on the device with a probe app:
--   secure ble:connect to the bonded identity (phone.txt) -> discover -> subscribe DataSource ->
--   (in its callback) subscribe NotificationSource; one GATT operation at a time.
-- Attribute requests go through a one-at-a-time queue (a write while one is in flight returns
-- nil, "busy"); people-ish categories jump the queue; failed/timed-out requests are retried.
-- Every host callback is wrapped (safe); callbacks from an older connection are ignored (gen).

local L = require('logic')
local MD = require('media')
local K = {}

local NS = '9fbf120d-6301-42d9-8c58-25e699a21dbd'
local CP = '69d1d8f3-45e1-49a8-9821-9bbdfdaad9d9'
local DS = '22eac6e9-24d6-4bb5-be44-b36ace7c7bfb'
local MARK = 'abcd'                                 -- one-time pairing: nRF Connect advertiser service
local RETRY_MS, WRITE_TIMEOUT_MS, BUSY_MS = 30000, 3000, 300
local SETUP_TIMEOUT_MS, SETTLE_MS = 15000, 3000
local MAX_TRIES, MAX_BUSY = 3, 20
local PRIORITY = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true }  -- call, missed, vm, social, schedule

local state = 'down'                -- 'down' | 'connecting' | 'up' | 'unpaired' | 'pairing'
local conn, attempt = nil, nil
local gen = 0                       -- connection generation: older callbacks are ignored
local queue, inflight, token = {}, nil, 0
local inflight_prio = false        -- the request in flight is for a people-ish notification
local ds_buf = ''
-- On the device notifications arrive with a numeric handle, not the characteristic's UUID. Each
-- handle is learned from when its first packet comes (see route()); `phase` says what's expected.
local hnd, phase = {}, nil
local last_seen = nil
local retry_armed = false
local settled, settle_gen = false, 0
local on_change = function() end
local pair_fail = nil                -- set while pairing: called if the pairing link drops
K.store = L.store_new()
K.app_names = {}                                   -- bundle id -> name the phone shows (apps.txt)
local asked = {}                                   -- app ids already queued this session
K.clock = function() return nil end                -- main sets: returns wall seconds
K.log = function(s) if __diag then __diag('link ' .. tostring(s)) end end  -- diagnostic builds only (no message text)
K.on_live = function() end                         -- main: called once per live notification, after its details
K.media = MD.new()                                 -- what's playing (Apple Media Service); see media.lua

local function changed() pcall(on_change) end
local function set(s) if s ~= state then state = s; changed() end end
local down

-- wrap a host callback: an error logs and drops the link instead of silently stopping the queue
local function safe(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then K.log('callback error ' .. tostring(err)); pcall(down, 'error') end
  end
end
local function after(ms, fn)
  local ok = pcall(function() ctx:after(ms, safe(fn)) end)
  if not ok then K.timer_errors = (K.timer_errors or 0) + 1 end
end

local function load_phone()
  local s = nil
  pcall(function() s = ctx.storage:read('phone.txt') end)
  local a, t = (s or ''):match('^([^\n]+)\n?(%S*)')
  if a then return { address = a, address_type = (t ~= '' and t) or 'public' } end
  return nil
end

local function load_app_names()
  local s = nil
  pcall(function() s = ctx.storage:read('apps.txt') end)
  for line in (s or ''):gmatch('[^\n]+') do
    local id, name = line:match('^([^\t]+)\t(.+)$')
    if id then K.app_names[id] = name end
  end
end

local function save_app_names()
  local out = {}
  for id, name in pairs(K.app_names) do out[#out + 1] = id .. '\t' .. name end
  table.sort(out)
  pcall(function() ctx.storage:write('apps.txt', table.concat(out, '\n') .. '\n') end)
end

local function save_phone(p)
  pcall(function() ctx.storage:write('phone.txt', p.address .. '\n' .. tostring(p.address_type or 'public')) end)
end

------------------------------------------------------------------ settling (no "clear" flash)
-- ONE checker timer (a timer per notification overflowed the host's timers on the ~40-item
-- replay and "Checking your phone…" never ended). Settled = 3 s without a notification, or
-- 45 s after the link came up at the latest.
local quiet_since, up_since, checker_armed = 0, 0, false
local function now_s() return K.clock() or 0 end
local check_settle
check_settle = function()
  checker_armed = false
  if state ~= 'up' or settled then return end
  local t = now_s()
  if t - quiet_since >= SETTLE_MS // 1000 or t - up_since >= 45 then
    settled = true; changed(); return
  end
  checker_armed = true
  after(1000, check_settle)
end
local function unsettle()
  settled = false
  quiet_since = now_s()
  if not checker_armed then checker_armed = true; after(1000, check_settle) end
end
K.timer_errors = 0

------------------------------------------------------------------ the write queue
local pump

local function fail_job(job)
  job.tries = (job.tries or 0) + 1
  job.busy = 0
  if job.action then
    if job.on_result then pcall(job.on_result, false) end
  elseif job.tries < MAX_TRIES then
    queue[#queue + 1] = job                          -- retry later, behind the rest
  else
    K.log('attr gave up')                            -- item stays unfilled: logic counts it as unsure
  end
end

local function finish_inflight()
  inflight, ds_buf = nil, ''
  pump()
end

pump = function()
  if inflight or not conn or state ~= 'up' then return end
  local job = table.remove(queue, 1)
  while job and not job.action and not job.app_req and not K.store.by_uid[job.uid] do job = table.remove(queue, 1) end
  if not job then changed(); return end
  local req
  if job.action then req = string.char(2) .. job.uid .. string.char(job.action_id or 1)
  elseif job.app_req then req = L.app_request(job.app_req)
  else req = L.attr_request(job.uid) end
  local ok, r1, r2 = pcall(function() return conn:write(CP, req, { on_done = function() end }) end)
  if ok and r1 == nil and r2 == 'busy' then
    job.busy = (job.busy or 0) + 1
    if job.busy > MAX_BUSY then fail_job(job) else table.insert(queue, 1, job) end
    after(BUSY_MS, pump)
    return
  end
  if not ok or (r1 == nil and r2 ~= nil) then
    K.log('write failed ' .. tostring(ok and r2 or r1))
    fail_job(job)
    after(BUSY_MS, pump)
    return
  end
  if job.action then                               -- actions get no DataSource reply
    if job.on_result then pcall(job.on_result, true) end
    after(200, pump)
    return
  end
  token = token + 1
  local mine = token
  inflight = job.uid or job.app_req
  inflight_prio = job.prio or false
  after(WRITE_TIMEOUT_MS, function()
    if inflight and token == mine then
      K.log('attr timeout')
      inflight, ds_buf = nil, ''
      fail_job(job)
      pump()
    end
  end)
end

local function enqueue(job, front)
  if front then
    local i = 1                                    -- after other priority jobs, before the rest
    while queue[i] and queue[i].prio do i = i + 1 end
    table.insert(queue, i, job)
  else
    queue[#queue + 1] = job
  end
end

------------------------------------------------------------------ notifications
local function on_ns(data)
  local n = L.parse_ns(data)
  if not n then return end
  last_seen = K.clock()
  unsettle()
  if n.event == 2 then
    L.store_remove(K.store, n.uid)
    changed()
    return
  end
  L.store_add(K.store, n, K.clock())
  local prio = PRIORITY[n.cat] or false
  enqueue({ uid = n.uid, prio = prio }, prio)
  pump()
  changed()
end

local function to_string(data)
  if type(data) == 'string' then return data end
  local parts = {}
  if type(data) == 'table' then for i = 1, #data do parts[i] = string.char(data[i] or 0) end end
  return table.concat(parts)
end

local function on_ds(data)
  ds_buf = ds_buf .. to_string(data)
  local d, err = L.parse_ds(ds_buf)
  if not d and err == 'partial' and #ds_buf < 2048 then return end   -- wait for the rest
  if d and d.kind == 'app' then
    if d.name and d.name ~= '' then K.app_names[d.app] = d.name; save_app_names() end
  elseif d then
    local it = L.store_fill(K.store, d)
    if it and it.arrived and not it.counted then      -- a live notification: count it for insights
      it.counted = true
      pcall(K.on_live, it)
    end
    local app = d.app
    if app and app ~= '' and not K.app_names[app] and not asked[app] then
      asked[app] = true
      enqueue({ app_req = app, prio = false })      -- behind everything else: names are cosmetic
    end
  end
  last_seen = K.clock()
  finish_inflight()
  changed()
end

------------------------------------------------------------------ media (AMS)
-- a write that waits out "busy" (the link does one GATT operation at a time)
local function gatt_write(uuid, data, mine, done, tries)
  tries = tries or 0
  if mine ~= gen or not conn then if done then done(false, 'no link') end; return end
  local ok, r1, r2 = pcall(function() return conn:write(uuid, data, { on_done = function() end }) end)
  if ok and r1 == nil and r2 == 'busy' then
    if tries >= MAX_BUSY then if done then done(false, 'busy') end; return end
    after(BUSY_MS, function() gatt_write(uuid, data, mine, done, tries + 1) end)
    return
  end
  if not ok or (r1 == nil and r2 ~= nil) then if done then done(false, tostring(ok and r2 or r1)) end; return end
  if done then done(true) end
end

local function on_eu(data)
  if MD.apply(K.media, MD.parse_eu(data), K.clock()) then changed() end
end

-- Register for what's playing. Runs before the notification feed starts, so nothing else is on
-- the link; whatever happens here, `next` runs once and the notification link comes up.
local function setup_media(cn, mine, next)
  local finished = false
  local function finish(why)
    if finished or mine ~= gen then return end
    finished = true
    if why then K.media.available, K.media.why = false, why; K.log('media ' .. why)
    else K.media.available = true; K.log('media ready') end
    next()
  end
  after(4000, function() finish('no answer') end)    -- the iPhone never answered: carry on without
  local ok = pcall(function()
    K.log('media subscribe EU')
    phase = 'media'
    cn:subscribe(MD.EU, true, safe(function(_c, _cn, e)
      K.log('media EU answered e=' .. tostring(e))
      if mine ~= gen or finished then return end
      if e then finish('not offered (' .. tostring(e) .. ')'); return end
      after(200, function()
        gatt_write(MD.EU, MD.REG_PLAYER, mine, function(ok1, why1)
          K.log('media reg player ok=' .. tostring(ok1) .. ' ' .. tostring(why1))
          if not ok1 then finish(why1); return end
          after(200, function()
            gatt_write(MD.EU, MD.REG_TRACK, mine, function(ok2, why2)
              K.log('media reg track ok=' .. tostring(ok2) .. ' ' .. tostring(why2))
              if not ok2 then finish(why2); return end
              after(200, function()
                if mine ~= gen or finished then return end
                phase = 'media_rc'
                local okr = pcall(function()                  -- which commands the app takes (optional)
                  cn:subscribe(MD.RC, true, safe(function(_c, _cn, e) K.log('media RC answered e=' .. tostring(e)); finish(nil) end))
                end)
                if not okr then finish(nil) end
                after(1500, function() finish(nil) end)
              end)
            end)
          end)
        end)
      end)
    end))
  end)
  if not ok then finish('not offered') end
end

-- send a command (play, pause, next, prev, vol_up, vol_down); on_result(ok) optional
function K.media_cmd(name, on_result)
  local st = K.media
  local function fail() if on_result then pcall(on_result, false) end end
  if state ~= 'up' or not st.available then fail(); return end
  if (name == 'play' or name == 'pause') and not MD.can(st, name) and MD.can(st, 'toggle') then
    if (name == 'play') == st.playing then if on_result then pcall(on_result, true) end; return end
    name = 'toggle'
  end
  if not MD.can(st, name) then fail(); return end
  gatt_write(MD.RC, string.char(MD.CMD[name]), gen, function(ok)
    if ok and MD.has_track(st) then                  -- show the key go down now; the phone confirms
      local t = K.clock() or 0
      if name == 'play' or (name == 'toggle' and not st.playing) then
        st.elapsed, st.at, st.playing = MD.elapsed(st, t), t, true
      elseif name == 'pause' or name == 'toggle' then
        st.elapsed, st.at, st.playing = MD.elapsed(st, t), t, false
      end
      changed()
    end
    if on_result then pcall(on_result, ok) end
  end)
end

------------------------------------------------------------------ routing
local function on_rc(data) K.media.supported = MD.parse_rc(data); changed() end

local function learn(kind, key)
  hnd[kind] = key
  K.log('handle ' .. kind .. ' = ' .. key)
end

-- send one notification to the right reader. hs = the characteristic's UUID (some hosts, and the
-- tests) or a numeric handle (the X4 Pro), learned on first sight:
--   during media setup nothing else is subscribed: the first handle is Entity Update, the next
--   new one Remote Command; after the NS subscribe the first 8-byte packet is a notification;
--   the first packet while an attribute request is in flight is the DataSource reply.
local function route(hs, data)
  if hs == MD.EU then on_eu(data); return end
  if hs == MD.RC then on_rc(data); return end
  if hs == NS then on_ns(data); return end
  if hs == DS then on_ds(data); return end
  if hs == hnd.eu then on_eu(data); return end
  if hs == hnd.rc then on_rc(data); return end
  if hs == hnd.ns then on_ns(data); return end
  if hs == hnd.ds then on_ds(data); return end
  local s = to_string(data)
  if phase == 'media' and not hnd.eu then learn('eu', hs); on_eu(data); return end
  if phase == 'media_rc' and not hnd.rc then
    if not hnd.eu and MD.parse_eu(s) and #s > 3 then learn('eu', hs); on_eu(data)
    else learn('rc', hs); on_rc(data) end
    return
  end
  if phase == 'ns' and not hnd.ns and #s == 8 and not inflight then learn('ns', hs); on_ns(data); return end
  if inflight and not hnd.ds and (s:byte(1) == 0 or s:byte(1) == 1) then learn('ds', hs); on_ds(data); return end
  if not hnd.eu and not inflight and ds_buf == '' and MD.parse_eu(s) and #s ~= 8 then
    learn('eu', hs); on_eu(data); return                     -- media that only started after setup
  end
  -- not learned yet: the old guesses (an ANCS-only link has just these two)
  if ds_buf ~= '' then on_ds(data)
  elseif #s == 8 then on_ns(data)
  else on_ds(data) end
end

------------------------------------------------------------------ connection
local connect

local function arm_retry()
  if retry_armed then return end
  retry_armed = true
  after(RETRY_MS, function()
    retry_armed = false
    if state == 'down' then connect() end
  end)
end

down = function(why)
  local c = conn
  conn, attempt, inflight, ds_buf = nil, nil, nil, ''
  queue = {}
  settled = false
  if c then pcall(function() c:close() end) end
  K.log('link down ' .. tostring(why))
  if state == 'pairing' and pair_fail then local f = pair_fail; pair_fail = nil; pcall(f, why) end
  if state ~= 'unpaired' and state ~= 'pairing' then set('down'); arm_retry() end
  changed()
end

local function subscribe_all(cn, mine, on_up)
  cn:discover(safe(function()
    if mine ~= gen then return end
    after(200, function()
      if mine ~= gen then return end
      cn:subscribe(DS, true, safe(function(_c, _cn, e)
        K.log('DS answered e=' .. tostring(e))
        if mine ~= gen then return end
        if e then down('subscribe DS ' .. tostring(e)); return end
        after(200, function()
          if mine ~= gen then return end
          setup_media(cn, mine, function()
          phase = 'ns'
          cn:subscribe(NS, true, safe(function(_c2, _cn2, e2)
            K.log('NS answered e=' .. tostring(e2))
            if mine ~= gen then return end
            if e2 then down('subscribe NS ' .. tostring(e2)); return end
            K.log('link up')
            set('up')
            up_since = now_s()
            unsettle()
            if on_up then pcall(on_up) end
            pump()
          end))
          end)
        end)
      end))
    end)
  end))
end

local function dial(phone, on_up)
  gen = gen + 1
  local mine = gen
  if attempt then pcall(function() attempt:close() end) end
  if conn then pcall(function() conn:close() end) end
  attempt, conn = nil, nil
  K.store = L.store_new()                          -- iOS replays everything on connect
  K.media = MD.new()
  hnd, phase = {}, nil
  queue, inflight, ds_buf, settled = {}, nil, '', false
  local ok, c, err = pcall(function()
    return ctx.ble:connect({ address = phone.address, address_type = phone.address_type,
                             timeout_ms = 20000, secure = true }, {
      on_connect = safe(function(_c, cn)
        if mine ~= gen then if cn then pcall(function() cn:close() end) end; return end
        attempt = nil
        if not cn then down('connect failed'); return end
        conn = cn
        last_seen = K.clock()
        after(SETUP_TIMEOUT_MS, function()          -- discover/subscribe never answered
          if mine == gen and state ~= 'up' then down('setup timeout') end
        end)
        subscribe_all(cn, mine, on_up)
      end),
      on_notify = safe(function(_c, _cn, h, data)
        if mine ~= gen then return end
        local hs = tostring(h):lower()
        if __diag then                             -- diagnostic builds: which channel, how long (no content)
          K.nseen = (K.nseen or 0) + 1
          if K.nseen <= 60 then K.log('notify ' .. type(h) .. ' ' .. hs:sub(1, 8) .. ' len=' .. #to_string(data)) end
        end
        route(hs, data)
      end),
      on_disconnect = safe(function(_c, _cn, e)
        if mine ~= gen then return end
        down(e)
      end),
    })
  end)
  if ok and c then attempt = c else down(ok and err or c) end
end

connect = function()
  if not ctx.ble then K.log('no ble'); set('down'); return end
  local phone = load_phone()
  if not phone then set('unpaired'); return end
  set('connecting')
  dial(phone)
end

------------------------------------------------------------------ public
function K.start(fn)
  on_change = fn or on_change
  load_app_names()
  connect()
end

-- Refresh: drop the link and connect again (iOS then replays what's on the phone)
function K.refresh()
  local phone = load_phone()
  if not phone or not ctx.ble then return end
  set('connecting')
  dial(phone)
end

-- "Try again": only from down (a tap during connecting must not start a second connection)
function K.retry() if state == 'down' or state == 'unpaired' then connect() end end

function K.state() return state end
function K.settled() return settled end
function K.debug()                                 -- for the Checking screen: no message text
  local n = 0
  for _ in pairs(K.store.by_uid) do n = n + 1 end
  return 'queue ' .. K.queue_len() .. ' · items ' .. n .. ' · quiet ' .. (now_s() - quiet_since) ..
         's · timer errors ' .. (K.timer_errors or 0)
end
function K.queue_len() return #queue + (inflight and 1 or 0) end
-- what "Checking your phone…" waits for: only people-ish requests (calls, messages, calendar);
-- Gmail/Ramp/Amazon fill in quietly behind the answer
function K.people_pending()
  local n = (inflight and inflight_prio) and 1 or 0
  for _, j in ipairs(queue) do if j.prio and not j.action then n = n + 1 end end
  return n
end
function K.last_seen() return last_seen end
function K.paired() return load_phone() ~= nil end

-- ANCS PerformNotificationAction: action_id 0 = positive (answer a call), 1 = negative
-- (decline a call / dismiss). on_result(ok) optional.
function K.act(uid, action_id, on_result)
  if state ~= 'up' then if on_result then pcall(on_result, false) end; return end
  enqueue({ uid = uid, action = true, action_id = action_id, prio = true, on_result = on_result }, true)
  pump()
end
function K.dismiss(uid, on_result) K.act(uid, 1, on_result) end

-- one-time pairing: find the nRF Connect advertiser carrying service ABCD, connect securely.
-- The pre-bond address is a rotating one, so after bonding scan again: the bonded phone then
-- shows its public identity, which is what gets saved. An old phone.txt is kept until then.
local function marker_scan(on_hit, on_miss)
  local hit = nil
  ctx.ble:scan({ duration_ms = 12000 }, {
    on_device = safe(function(_c, sc, d)
      if hit then return end
      for _, u in pairs(d.services or {}) do
        local s = tostring(u):lower()
        if s == MARK or s:find('^0000' .. MARK .. '%-') then hit = d end
      end
      if hit then pcall(function() sc:stop() end) end
    end),
    on_done = safe(function() if hit then on_hit(hit) else on_miss() end end),
  })
end

function K.pair(on_step)
  on_step = on_step or function() end
  if not ctx.ble then on_step('Bluetooth is not available.'); return end
  local had = load_phone() ~= nil
  local function give_up(msg)
    pair_fail = nil
    set(had and 'down' or 'unpaired'); on_step(msg); if had then arm_retry() end
  end
  pair_fail = function() give_up("Pairing didn't finish. Tap Pair to try again.") end
  gen = gen + 1                                    -- stop the normal link while pairing
  if conn then pcall(function() conn:close() end) end
  conn, attempt = nil, nil
  set('pairing')
  on_step('Looking for your iPhone…')
  local ok = pcall(marker_scan, function(hit)
    if hit.address_type == 'public' then
      pair_fail = nil; save_phone(hit); on_step('Found your paired iPhone.'); set('connecting'); dial(hit); return
    end
    on_step('Found it. Tap Pair on your iPhone.')
    set('pairing')
    dial({ address = hit.address, address_type = hit.address_type }, function()
      on_step('Paired. Finishing…')
      gen = gen + 1                                -- drop this rotating-address link, find the identity
      if conn then pcall(function() conn:close() end) end
      conn = nil
      set('pairing')
      after(1500, function()
        local ok2 = pcall(marker_scan, function(h2)
          if h2.address_type == 'public' then
            pair_fail = nil; save_phone(h2); on_step('Paired.'); set('connecting'); dial(h2)
          else
            give_up('Paired, but the iPhone did not show its fixed address. Tap Pair again.')
          end
        end, function() give_up('Paired. Keep nRF Connect open and tap Pair again to finish.') end)
        if not ok2 then give_up('Could not scan.') end
      end)
    end)
  end, function() give_up('Not found. Is the nRF Connect advertiser on, with the app open?') end)
  if not ok then give_up('Could not scan.') end
end

return K
