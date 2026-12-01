-- Inkling: pure logic (no ctx, no drawing) — ANCS parsing, the notification store, classification,
-- the needs/others lists and the header state. Tested offline by test_logic.py (Lua 5.4 via lupa).
-- Times are "wall seconds" (local wall clock counted from 1970-01-01 as if UTC), like cal.lua.

local L = {}

local NEED_WINDOW = 2 * 3600        -- a need older than this moves to "Earlier"
local MEETING_SOON = 10 * 60        -- a meeting this close counts as a need
local MAX_ITEMS = 200

local CAT_CALL, CAT_MISSED, CAT_VOICEMAIL, CAT_SCHEDULE, CAT_NEWS = 1, 2, 3, 5, 7
local HIDE_APPS = {
  ['com.reddit.Reddit'] = true, ['com.burbn.instagram'] = true, ['com.zhiliaoapp.musically'] = true,
  ['com.facebook.Facebook'] = true, ['com.apple.news'] = true, ['com.kalshi.mobile'] = true,
}
local PEOPLE_APPS = { ['com.apple.MobileSMS'] = true, ['net.whatsapp.WhatsApp'] = true }
local SLACK = 'com.tinyspeck.chatlyio'
local CAL_APPS = { ['com.google.calendar'] = true, ['com.apple.mobilecal'] = true }
function L.is_calendar(it) return CAL_APPS[it.app or ''] or it.cat == 5 end

------------------------------------------------------------------ bytes
local function as_string(data)
  if type(data) == 'string' then return data end
  if type(data) == 'table' then
    local parts = {}
    for i = 1, #data do parts[i] = string.char(data[i] or 0) end
    return table.concat(parts)
  end
  return ''
end

function L.parse_ns(data)
  local s = as_string(data)
  if #s < 8 then return nil end
  return { event = s:byte(1), flags = s:byte(2), cat = s:byte(3), count = s:byte(4), uid = s:sub(5, 8) }
end

-- GetNotificationAttributes: AppIdentifier, Title (64), Message (128), Date
function L.attr_request(uid)
  return string.char(0) .. uid .. string.char(0, 1, 64, 0, 3, 128, 0, 5)
end

-- GetAppAttributes: the app's display name as the phone shows it ("co.anysphere.sand" -> "Muse")
function L.app_request(app)
  return string.char(1) .. app .. string.char(0, 0)
end

------------------------------------------------------------------ dates
local function days(y, m, d)                -- days from 1970-01-01 (civil, proleptic Gregorian)
  if m <= 2 then y = y - 1 end
  local era = y // 400
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = (153 * mp + 2) // 5 + d - 1
  local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
  return era * 146097 + doe - 719468
end

function L.parse_date(s)
  if type(s) ~= 'string' then return nil end
  local y, mo, d, h, mi, se = s:match('^(%d%d%d%d)(%d%d)(%d%d)T(%d%d)(%d%d)(%d%d)')
  if not y then return nil end
  y, mo, d, h, mi, se = tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi), tonumber(se)
  if mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 or se > 60 then return nil end
  return days(y, mo, d) * 86400 + h * 3600 + mi * 60 + se
end

local ATTR = { [0] = 'app', [1] = 'title', [2] = 'sub', [3] = 'msg', [5] = 'date' }

-- returns the parsed reply, or nil, "partial" when it runs past the end (reply split across packets)
function L.parse_ds(data)
  local s = as_string(data)
  if #s >= 1 and s:byte(1) == 1 then                   -- GetAppAttributes reply
    local z = s:find('\0', 2, true)
    if not z then return nil, 'partial' end
    local out = { kind = 'app', app = s:sub(2, z - 1) }
    local i = z + 1
    while i <= #s do
      if i + 2 > #s then return nil, 'partial' end
      local id, len = s:byte(i), s:byte(i + 1) + 256 * s:byte(i + 2)
      if i + 2 + len > #s then return nil, 'partial' end
      if id == 0 then out.name = L.clean(s:sub(i + 3, i + 2 + len)) end
      i = i + 3 + len
    end
    if not out.name then return nil, 'partial' end
    return out
  end
  if #s < 5 or s:byte(1) ~= 0 then return nil, 'bad' end
  local out = { uid = s:sub(2, 5) }
  local i = 6
  while i <= #s do
    if i + 2 > #s then return nil, 'partial' end
    local id, len = s:byte(i), s:byte(i + 1) + 256 * s:byte(i + 2)
    if i + 2 + len > #s then return nil, 'partial' end
    local v = s:sub(i + 3, i + 2 + len)
    local key = ATTR[id]
    if key == 'date' then out.date = L.parse_date(v)
    elseif key then out[key] = v end
    i = i + 3 + len
  end
  return out
end

------------------------------------------------------------------ text
-- the device font has no emoji: drop 4-byte UTF-8 (emoji, flags), variation selectors, ZWJ and
-- the misc-symbol/dingbat blocks (♥ ✓ ★), then tidy spaces. Accented letters stay.
function L.clean(s)
  if type(s) ~= 'string' or s == '' then return s end
  s = s:gsub('[\240-\244][\128-\191][\128-\191][\128-\191]', '')
  s = s:gsub('\239\184[\142\143]', '')                 -- U+FE0E / U+FE0F
  s = s:gsub('\226\128\141', '')                        -- U+200D zero-width joiner
  s = s:gsub('\226[\152-\158][\128-\191]', '')         -- U+2600..27BF symbols, dingbats
  s = s:gsub('\226[\172-\175][\128-\191]', '')         -- U+2B00..2BFF arrows, stars
  s = s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  return s
end

------------------------------------------------------------------ store
function L.store_new() return { by_uid = {}, seq = 0, n = 0 } end

-- arrived: the reader's wall time when a LIVE notification came in (nil for replayed ones);
-- the 2-hour window uses it before the phone's Date, so a phone/reader clock mismatch can't age it
function L.store_add(st, ns, arrived)
  if not ns or not ns.uid then return end
  local it = st.by_uid[ns.uid]
  if not it then
    st.seq = st.seq + 1
    st.n = st.n + 1
    it = { uid = ns.uid, seq = st.seq }
    st.by_uid[ns.uid] = it
  end
  it.cat, it.flags = ns.cat, ns.flags
  it.pre = ((ns.flags or 0) & 0x04) ~= 0
  if not it.pre and arrived and arrived > 0 and not it.arrived then it.arrived = arrived end
  if st.n > MAX_ITEMS then                   -- drop the oldest item
    local oldest
    for _, x in pairs(st.by_uid) do if not oldest or x.seq < oldest.seq then oldest = x end end
    if oldest then st.by_uid[oldest.uid] = nil; st.n = st.n - 1 end
  end
  return it
end

function L.store_fill(st, ds)
  local it = ds and st.by_uid[ds.uid]
  if not it then return nil end
  it.app, it.title, it.msg, it.date = ds.app or '', L.clean(ds.title or ''), L.clean(ds.msg or ''), ds.date
  it.filled = true
  return it
end

function L.store_remove(st, uid)
  if st.by_uid[uid] then st.by_uid[uid] = nil; st.n = st.n - 1 end
end

-- the phone's Date is part of the key, so a later identical "ok" is a new need (it survives reconnects)
function L.seen_key(it)
  return (it.app or '') .. '\0' .. (it.title or '') .. '\0' .. (it.msg or '') .. '\0' .. tostring(it.date or '')
end

------------------------------------------------------------------ rules
-- one rule a line: class<TAB>app<TAB>title (empty title = the whole app)
function L.rules_parse(text)
  local rules = {}
  for line in (text or ''):gsub('\r', ''):gmatch('[^\n]+') do
    local c, app, title = line:match('^(%a+)\t([^\t]*)\t?(.*)$')
    if c == 'needs' or c == 'other' or c == 'hide' then
      rules[#rules + 1] = { class = c, app = app, title = title or '' }
    end
  end
  return rules
end

function L.rules_text(rules)
  local out = {}
  for _, r in ipairs(rules) do out[#out + 1] = r.class .. '\t' .. r.app .. '\t' .. (r.title or '') .. '\n' end
  return table.concat(out)
end

function L.rules_set(rules, class, app, title)         -- replace a rule for the same app/title
  title = title or ''
  for i = #rules, 1, -1 do
    if rules[i].app == app and rules[i].title == title then table.remove(rules, i) end
  end
  rules[#rules + 1] = { class = class, app = app, title = title }
end

------------------------------------------------------------------ classify
function L.classify(it, rules)
  local app, title, cat = it.app or '', it.title or '', it.cat or 0
  for _, r in ipairs(rules or {}) do                     -- 1a. sender rules
    if r.title ~= '' and r.app == app and r.title == title then return r.class end
  end
  for _, r in ipairs(rules or {}) do                     -- 1b. app rules
    if r.title == '' and r.app == app then return r.class end
  end
  if HIDE_APPS[app] or cat == CAT_NEWS then return 'hide' end                   -- 2
  if cat == CAT_CALL or cat == CAT_MISSED or cat == CAT_VOICEMAIL then return 'needs' end  -- 3
  if PEOPLE_APPS[app] then                                                       -- 4
    -- a number or short code ("+1 (332) 220-1736", "670-0") is not a saved contact
    if not title:find('[%a\128-\255]') then return 'other' end
    return 'needs'
  end
  if app == SLACK then                                                           -- 5
    if title:sub(1, 1) == '#' or title:find(' in #', 1, true) then return 'other' end
    return 'needs'
  end
  if cat == CAT_SCHEDULE then return 'needs' end                                -- 6
  return 'other'                                                                 -- 7
end

------------------------------------------------------------------ lists + header
-- newest first by when it happened (live arrival, else the phone's Date), then by arrival order
local function newest_first(a, b)
  local ta, tb = a.arrived or a.date or 0, b.arrived or b.date or 0
  if ta ~= tb then return ta > tb end
  return (a.seq or 0) > (b.seq or 0)
end

-- needs / earlier / other_items are newest first; others = #other_items; hidden ones appear nowhere
local PERSONISH = { [4] = true, [5] = true }                      -- Social, Schedule
local CALLISH = { [CAT_CALL] = true, [CAT_MISSED] = true, [CAT_VOICEMAIL] = true }

-- when it happened, for the 2-hour window: a live arrival first, then the phone's Date;
-- unknown (nil) when neither is usable (no date, clock unknown, or Date >10 min in the future)
local function when(it, now)
  if it.arrived then return it.arrived end
  if it.date and now and now > 0 and it.date <= now + 600 then return it.date end
  return nil
end

function L.lists(st, rules, now, seen, next_event)
  local needs, earlier, other_items, unresolved = {}, {}, {}, 0
  local calendar = nil                 -- the newest fresh calendar alert: shown under the clock
  local call = nil                     -- a call ringing right now: shown over everything
  for _, it in pairs(st.by_uid) do
    if not it.filled then
      -- sender/text not (yet) read: never let it vanish into "Nothing needs you."
      if it.cat == CAT_CALL then
        if not call or (it.seq or 0) > (call.seq or 0) then
          call = { uid = it.uid, seq = it.seq, cat = it.cat, app = 'com.apple.mobilephone', title = '', msg = '', unread = true }
        end
      elseif CALLISH[it.cat] then
        needs[#needs + 1] = { uid = it.uid, seq = it.seq, cat = it.cat, app = 'com.apple.mobilephone',
                              title = 'Call', msg = '', unread = true }
      elseif PERSONISH[it.cat] then
        unresolved = unresolved + 1
      end
    elseif it.cat == CAT_CALL then
      if not call or newest_first(it, call) then call = it end
    elseif L.is_calendar(it) and L.classify(it, rules) ~= 'hide' then
      local t = when(it, now)
      local fresh = (t == nil) or (now - t <= NEED_WINDOW)
      if fresh and not (seen and seen[L.seen_key(it)]) and (not calendar or newest_first(it, calendar)) then
        calendar = it
      end
    else
      local c = L.classify(it, rules)
      if c == 'needs' then
        local t = when(it, now)
        local fresh = (t == nil) or (now - t <= NEED_WINDOW)
        if fresh and not (seen and seen[L.seen_key(it)]) then needs[#needs + 1] = it
        else earlier[#earlier + 1] = it end
      elseif c == 'other' then
        other_items[#other_items + 1] = it
      end
    end
  end
  table.sort(needs, newest_first)
  table.sort(earlier, newest_first)
  table.sort(other_items, newest_first)
  -- one row per person: the same sender name across messaging apps is one person (Sam on
  -- Messages and WhatsApp); other apps group by app + sender. The newest message speaks for the rest.
  local groups, by = {}, {}
  for _, it in ipairs(needs) do
    local k = (PEOPLE_APPS[it.app] and 'person' or (it.app or '')) .. '\0' .. (it.title or '')
    local g = (not it.unread) and by[k]
    if g then
      g.count = g.count + 1
      g.items[#g.items + 1] = it
      local known = false
      for _, a2 in ipairs(g.apps) do if a2 == it.app then known = true end end
      if not known then g.apps[#g.apps + 1] = it.app end
    else
      g = {}
      for f, v in pairs(it) do g[f] = v end
      g.count, g.items, g.apps = 1, { it }, { it.app }
      groups[#groups + 1] = g
      if not it.unread then by[k] = g end
    end
  end
  needs = groups
  -- one row per app for what can wait
  local other_groups, oby = {}, {}
  for _, it in ipairs(other_items) do
    local g = oby[it.app or '']
    if g then g.count = g.count + 1; g.items[#g.items + 1] = it
    else
      g = { app = it.app, title = it.title, msg = it.msg, date = it.date, arrived = it.arrived,
            seq = it.seq, count = 1, items = { it } }
      oby[it.app or ''] = g
      other_groups[#other_groups + 1] = g
    end
  end
  if next_event and next_event.start and next_event.start - now <= MEETING_SOON and next_event.start >= now - 300 then
    local mins = math.max(0, (next_event.start - now) // 60)
    table.insert(needs, 1, { synthetic = true, app = 'calendar', title = next_event.title or 'Meeting',
                             msg = mins == 0 and 'starting now' or ('in ' .. mins .. ' min'), seq = math.huge })
  end
  return { needs = needs, earlier = earlier, other_items = other_items, others = #other_items,
           other_groups = other_groups, unresolved = unresolved, calendar = calendar, call = call, now = now }
end

------------------------------------------------------------------ focus
-- during focus only missed calls, voicemail and people you marked "Always show" break through;
-- everyone else is held (counted, not shown). A ringing call is never held (lists.call).
local function always_show(g, rules)
  for _, r in ipairs(rules or {}) do
    if r.class == 'needs' and r.app == g.app and (r.title == '' or r.title == g.title) then return true end
  end
  return false
end

function L.focus(lists, rules)
  local out = {}
  for k, v in pairs(lists) do out[k] = v end
  local through, held = {}, 0
  for _, g in ipairs(lists.needs) do
    if g.cat == CAT_MISSED or g.cat == CAT_VOICEMAIL or g.synthetic or always_show(g, rules) then
      through[#through + 1] = g
    else
      held = held + 1
    end
  end
  out.needs, out.held = through, held
  return out
end

local function hhmm(t) local d = t % 86400; return string.format('%02d:%02d', d // 3600, (d % 3600) // 60) end

-- settled: the link has been quiet ~3 s since connect / the last notification (no replay in flight)
-- focus_until: wall seconds focus ends (nil = no focus)
function L.header(link_state, queue_len, lists, last_seen, settled, focus_until)
  if link_state == 'connecting' or link_state == 'pairing' then
    return { kind = 'connecting', text = 'Connecting to your phone…' }
  end
  if link_state ~= 'up' then return { kind = 'offline', text = "Can't see your phone", last_seen = last_seen } end
  if (queue_len or 0) > 0 or not settled then return { kind = 'checking', text = 'Checking your phone…' } end
  local n = #lists.needs
  if n > 0 then return { kind = 'needs', text = n == 1 and '1 person needs you' or (n .. ' people need you') } end
  if focus_until and focus_until > (lists.now or 0) then
    return { kind = 'focus', text = 'Focusing until ' .. hhmm(focus_until), held = lists.held or 0 }
  end
  local u = lists.unresolved or 0
  if u > 0 then
    return { kind = 'unsure', text = u == 1 and "Couldn't read 1 notification" or ("Couldn't read " .. u .. ' notifications') }
  end
  return { kind = 'clear', text = 'Nothing needs you.' }
end

------------------------------------------------------------------ insights
-- per-app counts of live notifications per day (no message text); kept for 7 days
function L.insights_parse(text)
  local ins = { days = {} }
  for line in (text or ''):gsub('\r', ''):gmatch('[^\n]+') do
    local d, app, n = line:match('^(%d+)\t([^\t]+)\t(%d+)$')
    if d then
      d = tonumber(d)
      ins.days[d] = ins.days[d] or {}
      ins.days[d][app] = tonumber(n)
    end
  end
  return ins
end

function L.insights_add(ins, day, app)
  if not app or app == '' then return end
  ins.days[day] = ins.days[day] or {}
  ins.days[day][app] = (ins.days[day][app] or 0) + 1
end

function L.insights_text(ins, day)
  local out = {}
  for d, apps in pairs(ins.days) do
    if d > day - 7 then for app, n in pairs(apps) do out[#out + 1] = d .. '\t' .. app .. '\t' .. n end end
  end
  table.sort(out)
  return table.concat(out, '\n') .. (#out > 0 and '\n' or '')
end

-- apps ranked by today's count, then the week's: { {app, today, week} ... }
function L.insights_top(ins, day)
  local by = {}
  for d, apps in pairs(ins.days) do
    if d > day - 7 and d <= day then
      for app, n in pairs(apps) do
        local e = by[app] or { app = app, today = 0, week = 0 }
        e.week = e.week + n
        if d == day then e.today = e.today + n end
        by[app] = e
      end
    end
  end
  local list = {}
  for _, e in pairs(by) do list[#list + 1] = e end
  table.sort(list, function(a, b)
    if a.today ~= b.today then return a.today > b.today end
    if a.week ~= b.week then return a.week > b.week end
    return a.app < b.app
  end)
  return list
end

return L
