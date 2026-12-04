-- Inkling: drawing. Each screen function draws into g and returns its tap areas
-- ({x, y, w, h, act = string, item = ...}).
-- Visual language ("a desk clock that speaks up"):
--   * Nothing needs you -> a large drawn analog clock; the page is otherwise empty.
--   * Someone needs you -> the clock steps aside: small time, a solid ink bar, people as rows.
--   * Ink appears only when something needs you. Stripes mean only "unsure / stale".
--   * No boxes, badges or icons around content; sentence case; left-aligned text.

local C = require('cal')
local DK = require('deck')
local U = {}

local W, H, M = 480, 800, 40               -- screen (set per frame), side margin
function U.set_size(w, h) if w and h and w > 0 and h > 0 then W, H = w, h end end
function U.landscape() return W > H end
function U.size() return W, H end
local function F(n) return ctx.fonts[n] end
local APP = {
  ['com.apple.MobileSMS'] = 'Messages', ['net.whatsapp.WhatsApp'] = 'WhatsApp',
  ['com.tinyspeck.chatlyio'] = 'Slack', ['com.google.Gmail'] = 'Gmail',
  ['com.apple.mobilecal'] = 'Calendar', calendar = 'Calendar', ['com.apple.mobilephone'] = 'Phone',
  ['com.apple.mobilemail'] = 'Mail', ['com.apple.facetime'] = 'FaceTime',
  ['com.google.calendar'] = 'Google Calendar', ['com.microsoft.Office.Outlook'] = 'Outlook',
}

U.names = {}                                 -- set by main: names the phone reported (apps.txt)
function U.app_name(id)
  if not id or id == '' then return 'Phone' end
  if U.names[id] then return U.names[id] end
  local tail = APP[id] or (id:match('([^%.]+)$') or id)
  return (tail:gsub('^%l', string.upper))                      -- "sand" -> "Sand"
end

local function text(g, x, y, s, font) g:text(x, y, s, { font = F(font or 'medium') }) end
local function right(g, y, s, font)
  local f = F(font or 'medium')
  g:text(W - M - C.width(f, s), y, s, { font = f })
end
local function centre(g, y, s, font)
  local f = F(font or 'medium')
  g:text((W - C.width(f, s)) // 2, y, s, { font = f })
end
local function fit(s, font, maxw) return C.fit(F(font), s, maxw) end
local function oneline(s) return ((s or ''):gsub('%s+', ' ')) end

-- quiet buttons: a thin frame, label centred
local function button(g, hits, x, y, w, h, label, act, item)
  g:rect(x, y, w, h, { line_width = 2 })        -- round_rect's arguments are unverified
  local f = F('medium')
  g:text(x + (w - C.width(f, label)) // 2, y + (h - 24) // 2, label, { font = f })
  hits[#hits + 1] = { x = x, y = y, w = w, h = h, act = act, item = item }
end

local function stripes(g, y0, y1)
  for y = y0, y1, 4 do g:line(0, y, W, y) end
end

local FACES = require('faces')

------------------------------------------------------------------ clock faces
U.style = 'analog'                          -- set by main from style.txt (any id in faces.list)
U.FACES = FACES

local DAYS = { 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday' }
local function date_line(t)
  local day = t // 86400
  return DAYS[C.wday(day) + 1] .. ' ' .. C.date(day):match('%d+ %a+$')
end

U.time_words = FACES.time_words

------------------------------------------------------------------ time words
local function when_of(it) return it.arrived or it.date end

local function ago(it, now)
  local t = when_of(it)
  if not t or not now or now <= 0 then return nil end
  local d = now - t
  if d < 60 then return 'just now' end
  if d < 3600 then return (d // 60) .. ' min ago' end
  if d < 86400 then return 'at ' .. C.hm(t) end
  return nil
end

local function who(it)
  if it.synthetic then return it.title or 'Meeting' end
  if it.title and it.title ~= '' then return it.title end
  return U.app_name(it.app)
end

-- "3 messages on Messages, last at 21:25" / "on WhatsApp, 2 min ago"
local function context(it, now)
  if it.synthetic then return 'Calendar, ' .. (it.msg or '') end
  local a = ago(it, now)
  local n = it.count or 1
  local where = U.app_name(it.app)
  if it.apps and #it.apps > 1 then where = U.app_name(it.apps[1]) .. ' and ' .. U.app_name(it.apps[2]) end
  return 'on ' .. where .. (a and (', ' .. (n > 1 and 'last ' or '') .. a) or '')
end

-- plain text link with a generous tap area
local function link(g, hits, x, y, label, act, item, font)
  text(g, x, y, label, font or 'medium')
  local w = C.width(F(font or 'medium'), label)
  hits[#hits + 1] = { x = x - 16, y = y - 14, w = w + 32, h = 52, act = act, item = item }
end

local function back(g, hits, act) link(g, hits, M, 30, 'Back', act or 'home') end

------------------------------------------------------------------ home
-- m = { hdr = {kind, text, last_seen}, lists, next_ev, now, note, live, debug }
-- x0 / cw: the column it sits in (portrait: the whole width)
local function footer(g, hits, m, y, x0, cw)
  x0, cw = x0 or M, cw or (W - 2 * M)
  local cal = m.lists.calendar                 -- the latest calendar alert from the phone
  if cal then
    text(g, x0, y, fit(cal.title ~= '' and cal.title or 'Calendar', 'medium', cw), 'medium')
    local when = oneline(cal.msg)
    if when ~= '' then text(g, x0, y + 30, fit(when, 'small', cw), 'small') end
    hits[#hits + 1] = { x = x0 - 16, y = y - 10, w = cw + 32, h = 64, act = 'detail', item = cal }
    y = y + 68
  elseif m.next_ev then
    text(g, x0, y, fit((m.next_ev.sum or 'Event') .. ' at ' .. C.hm(m.next_ev.s), 'medium', cw), 'medium')
    hits[#hits + 1] = { x = x0 - 16, y = y - 10, w = cw + 32, h = 44, act = 'today' }
    y = y + 42
  end
  local n, apps = m.lists.others, #m.lists.other_groups
  if n > 0 then
    local s = n .. ' can wait, from ' .. apps .. (apps == 1 and ' app' or ' apps')
    text(g, x0, y, fit(s, 'small', cw), 'small')
    hits[#hits + 1] = { x = x0 - 16, y = y - 12, w = cw + 32, h = 44, act = 'others' }
  end
  -- the bottom two rows: freshness (or what's playing), then the ways out of the home screen.
  -- A narrow column (landscape, someone needs you) gets the links across the whole width.
  local lx, lw = x0, cw
  if lw < 300 then lx, lw = M, W - 2 * M end
  if not m.note and m.media then                -- music on the phone: small controls, the title opens the player
    DK.mini(g, hits, m.media, x0, H - 82, cw)
  elseif not m.note and m.music then
    local s = fit(m.music, 'small', cw)
    text(g, x0, H - 82, s, 'small')
    hits[#hits + 1] = { x = x0 - 16, y = H - 96, w = C.width(F('small'), s) + 32, h = 40, act = 'music' }
  else
    text(g, x0, H - 82, fit(m.note or (m.live and 'Live from your iPhone' or ''), 'small', cw), 'small')
  end
  local items = { { 'Music', 'music' }, m.focusing and { 'End focus', 'focus_end' } or { 'Focus', 'focus' },
                  { 'Settings', 'settings' }, { 'Refresh', 'refresh' } }
  local total = 0
  for _, it in ipairs(items) do total = total + C.width(F('small'), it[1]) end
  local gap = math.max(16, (lw - total) // (#items - 1))
  local x = lx
  for i, it in ipairs(items) do
    if i == #items then x = lx + lw - C.width(F('small'), it[1]) end   -- Refresh sits at the edge
    link(g, hits, x, H - 44, it[1], it[2], nil, 'small')
    x = x + C.width(F('small'), it[1]) + gap
  end
end

-- people rows in a column; returns the y after the last row
local function people(g, hits, m, x0, cw, y, max)
  local shown = 0
  for i = 1, math.min(max, #m.lists.needs) do
    local it = m.lists.needs[i]
    g:rect(x0, y + 4, 8, 92, { fill = true })
    local cnt = (it.count or 1) > 1 and (it.count .. ' messages') or nil
    local cwid = cnt and (C.width(F('small'), cnt) + 16) or 0
    text(g, x0 + 26, y, fit(who(it), 'large', cw - 26 - cwid), 'large')
    if cnt then text(g, x0 + cw - C.width(F('small'), cnt), y + 8, cnt, 'small') end
    text(g, x0 + 26, y + 38, fit(context(it, m.now), 'small', cw - 26), 'small')
    local msg = oneline(it.msg)
    if msg ~= '' then text(g, x0 + 26, y + 66, fit(msg, 'small', cw - 26), 'small') end
    hits[#hits + 1] = { x = x0 - 16, y = y - 8, w = cw + 32, h = 112, act = 'detail', item = it }
    y = y + 118
    shown = i
  end
  local more = #m.lists.needs - shown
  if more > 0 then link(g, hits, x0 + 26, y, more .. ' more ' .. (more == 1 and 'person' or 'people'), 'others') end
  return y
end

function U.home(g, m)
  local hits = {}
  g:clear()
  local k = m.hdr.kind
  local land = W > H
  local split = 330                            -- landscape: left column ends here

  if k == 'needs' and not m.peek then
    if land then
      text(g, M, 30, C.hm(m.now), 'medium')
      link(g, hits, split - M - C.width(F('medium'), 'Clock'), 30, 'Clock', 'peek')   -- the clock, people kept
      g:rect(M, 72, split - 2 * M, 10, { fill = true })          -- the ink bar: look
      local y = 102
      for _, l in ipairs(C.wrap(F('large'), m.hdr.text, split - 2 * M)) do text(g, M, y, l, 'large'); y = y + 40 end
      footer(g, hits, m, math.max(y + 30, 250), M, split - 2 * M)
      people(g, hits, m, split + 10, W - split - 10 - M, 34, 3)
    else
      right(g, 22, C.hm(m.now), 'medium')
      link(g, hits, M, 22, 'Clock', 'peek')                    -- the clock, people kept
      g:rect(M, 66, W - 2 * M, 10, { fill = true })              -- the ink bar: look
      text(g, M, 96, m.hdr.text, 'large')
      people(g, hits, m, M, W - 2 * M, 164, 4)
      footer(g, hits, m, H - 182)
    end
    return hits
  end

  if k == 'offline' then
    local bh = land and 240 or 300
    stripes(g, 0, bh)
    g:rect(M - 12, 118, (land and split or W) - 2 * M + 24, 116, { fill = true, color = 0 })
    text(g, M, 132, m.hdr.text, 'large')
    text(g, M, 178, m.hdr.last_seen and ('Last seen at ' .. C.hm(m.hdr.last_seen)) or 'Not seen since Inkling opened', 'medium')
    local ox, oy = land and (split + 40) or M, land and 270 or 340
    text(g, M, oy, 'Inkling keeps trying every 30 seconds.', 'small')
    link(g, hits, M, oy + 52, 'Try now', 'retry')
    link(g, hits, M + 180, oy + 52, 'Pair again', 'setup')
    footer(g, hits, m, H - 200)
    return hits
  end

  -- clear / checking / connecting / unsure: the clock is the page
  local sub = ({ checking = 'Sorting what came in', connecting = 'This takes a few seconds',
                 unsure = 'Check your phone when you can.' })[k]
  if k == 'needs' then sub = 'Tap to see who' end         -- the clock while people wait (Clock link)
  -- while people wait on the clock page, the status lines take you back to them
  local function back_to_people(x, y0, w, y1)
    if k == 'needs' then hits[#hits + 1] = { x = x - 16, y = y0 - 12, w = w + 32, h = y1 - y0 + 24, act = 'unpeek' } end
  end
  if k == 'focus' then
    local n = m.hdr.held or 0
    sub = n == 0 and 'Nothing is waiting' or (n == 1 and '1 person is waiting' or (n .. ' people are waiting'))
  end
  local style = U.style

  if land then
    -- the face on the left, words on the right
    local rx, rw = split + 70, W - split - 70 - M
    local y
    if style == 'words' then
      rx, rw = M, W - 2 * M
      y = 150
      text(g, M, y - 46, C.hm(m.now) .. ', ' .. date_line(m.now), 'small')
      local y0 = y
      for _, l in ipairs(C.wrap(F('large'), U.time_words(m.now) .. '  ' .. m.hdr.text, W - 2 * M)) do
        text(g, M, y, l, 'large'); y = y + 42
      end
      if sub then text(g, M, y + 8, sub, 'small') end
      back_to_people(M, y0, W - 2 * M, y + 34)
      footer(g, hits, m, H - 186)
    else
      FACES.draw(style, g, 200, H // 2, 370, H - 50, m.now)
      rx = 420; rw = W - rx - M
      y = 110
      text(g, rx, y, date_line(m.now), 'small')
      y = y + 40
      local y0 = y
      for _, l in ipairs(C.wrap(F('large'), m.hdr.text, rw)) do text(g, rx, y, l, 'large'); y = y + 40 end
      if k == 'unsure' then stripes(g, y + 4, y + 16); y = y + 26 end
      if sub then text(g, rx, y + 6, fit(sub, 'small', rw), 'small'); y = y + 32 end
      back_to_people(rx, y0, rw, y)
      footer(g, hits, m, math.max(y + 40, 260), rx, rw)
    end
    hits[#hits + 1] = { x = 0, y = 40, w = split + 40, h = H - 120, act = 'clock' }
    return hits
  end

  local y
  if style == 'words' then
    -- the time as a sentence, then the status as the next sentence: the page reads like a note
    y = 250
    text(g, M, y - 46, C.hm(m.now) .. ', ' .. date_line(m.now), 'small')
    for _, l in ipairs(C.wrap(F('large'), U.time_words(m.now), W - 2 * M)) do text(g, M, y, l, 'large'); y = y + 42 end
    g:rect(M, y + 18, 48, 4, { fill = true })            -- a short rule between time and status
    y = y + 52
    local y0 = y
    for _, l in ipairs(C.wrap(F('large'), m.hdr.text, W - 2 * M)) do text(g, M, y, l, 'large'); y = y + 42 end
    if k == 'unsure' then stripes(g, y + 8, y + 20); y = y + 30 end
    if sub then text(g, M, y + 8, sub, 'small'); y = y + 34 end
    back_to_people(M, y0, W - 2 * M, y)
  else
    FACES.draw(style, g, W // 2, 250, W - 2 * M, 360, m.now)
    centre(g, 444, date_line(m.now), 'small')
    y = 486
    centre(g, y, m.hdr.text, 'large')
    if k == 'unsure' then stripes(g, y + 44, y + 56) end
    if sub then centre(g, y + (k == 'unsure' and 70 or 48), sub, 'small') end
    back_to_people(M, y, W - 2 * M, y + 72)
    if k == 'checking' and m.debug then centre(g, y + 78, fit(m.debug, 'small', W - 2 * M), 'small') end
  end
  hits[#hits + 1] = { x = 0, y = 80, w = W, h = 360, act = 'clock' }      -- long-press: next style
  footer(g, hits, m, H - 196)
  return hits
end

------------------------------------------------------------------ lists
local function per_page() return math.max(3, (H - 230) // 80) end

local function pager(g, hits, page, pages)
  if pages <= 1 then return end
  text(g, M, H - 44, 'Page ' .. page .. ' of ' .. pages, 'small')
  if page < pages then link(g, hits, W - M - C.width(F('medium'), 'Next'), H - 50, 'Next', 'next') end
  if page > 1 then link(g, hits, W - M - 190, H - 50, 'Previous', 'prev') end
end

-- what can wait, one row per app
function U.others(g, groups, earlier, page, now)
  local hits = {}
  g:clear()
  back(g, hits, 'home')
  text(g, M, 84, 'Can wait', 'large')
  local rows = {}
  for _, gr in ipairs(groups) do rows[#rows + 1] = gr end
  if #earlier > 0 then
    rows[#rows + 1] = { app = 'earlier', title = 'Earlier messages', count = #earlier, items = earlier, earlier = true }
  end
  local pages = math.max(1, (#rows + per_page() - 1) // per_page())
  page = math.max(1, math.min(page, pages))
  local y = 150
  for i = (page - 1) * per_page() + 1, math.min(#rows, page * per_page()) do
    local r = rows[i]
    local name = r.earlier and 'Earlier messages' or U.app_name(r.app)
    text(g, M, y, fit(name, 'medium', W - 2 * M - 60), 'medium')
    right(g, y, tostring(r.count), 'medium')
    local t, msg = r.title or '', r.msg or ''
    local latest = r.earlier and 'Seen, or older than two hours'
                   or oneline((t ~= '' and msg ~= '') and (t .. ': ' .. msg) or (t ~= '' and t or msg))
    text(g, M, y + 30, fit(latest, 'small', W - 2 * M), 'small')
    g:line(M, y + 66, W - M, y + 66)
    hits[#hits + 1] = { x = 0, y = y - 8, w = W, h = 76, act = 'app', item = r }
    y = y + 80
  end
  if #rows == 0 then text(g, M, 160, 'Nothing is waiting.', 'medium') end
  pager(g, hits, page, pages)
  return hits, page, pages
end

-- one app's notifications
function U.app(g, group, page, now)
  local hits = {}
  g:clear()
  back(g, hits, 'others')
  text(g, M, 84, group.earlier and 'Earlier messages' or U.app_name(group.app), 'large')
  local items = group.items or {}
  local pages = math.max(1, (#items + per_page() - 1) // per_page())
  page = math.max(1, math.min(page, pages))
  local y = 150
  for i = (page - 1) * per_page() + 1, math.min(#items, page * per_page()) do
    local it = items[i]
    local a = ago(it, now)
    text(g, M, y, fit(who(it), 'medium', W - 2 * M - 120), 'medium')
    if a then right(g, y + 4, a, 'small') end
    text(g, M, y + 30, fit(oneline(it.msg), 'small', W - 2 * M), 'small')
    g:line(M, y + 66, W - M, y + 66)
    hits[#hits + 1] = { x = 0, y = y - 8, w = W, h = 76, act = 'detail', item = it }
    y = y + 80
  end
  pager(g, hits, page, pages)
  return hits, page, pages
end

------------------------------------------------------------------ detail
-- a person (group) or one notification: every message, then quiet actions
function U.detail(g, it, note, now)
  local hits = {}
  g:clear()
  back(g, hits, 'back')
  local land = W > H
  local cw = land and (W // 2 - M - 20) or (W - 2 * M)        -- messages column width
  local limit = land and (H - 70) or 420
  local y = 96
  text(g, M, y, fit(who(it), 'large', cw), 'large')
  local where = U.app_name(it.app)
  if it.apps and #it.apps > 1 then where = U.app_name(it.apps[1]) .. ' and ' .. U.app_name(it.apps[2]) end
  text(g, M, y + 40, 'on ' .. where, 'small')
  y = y + 86
  local items = it.items or { it }
  local shown = 0
  for _, m in ipairs(items) do
    if y > limit - 20 then break end
    local a = ago(m, now)
    if a then text(g, M, y, a, 'small'); y = y + 26 end
    for j, l in ipairs(C.wrap(F('medium'), m.msg or '', cw)) do
      if j > 3 or y > limit then break end
      text(g, M, y, l, 'medium'); y = y + 30
    end
    y = y + 14
    shown = shown + 1
  end
  if shown < #items then text(g, M, y, (#items - shown) .. ' more', 'small') end
  if it.synthetic then return hits end

  -- actions: below the messages in portrait, in the right column in landscape
  local name = who(it)
  local ax = land and (W // 2 + 20) or M
  local aw = land and (W - ax - M) or (W - 2 * M)
  local y0 = land and 60 or 470
  g:rect(ax, y0, aw, 60, { line_width = 3 })                    -- the one boxed action
  local f = F('medium')
  text(g, ax + (aw - C.width(f, 'Mark as seen')) // 2, y0 + 18, 'Mark as seen', 'medium')
  hits[#hits + 1] = { x = ax, y = y0, w = aw, h = 60, act = 'seen', item = it }
  local rows = {
    { 'Always show ' .. name, 'always' },
    { name .. ' can wait', 'wait' },
    { 'Hide everything from ' .. U.app_name(it.app), 'hide' },
    { 'Dismiss on iPhone', 'dismiss' },
  }
  local ry = y0 + 82
  for _, r in ipairs(rows) do
    text(g, ax, ry, fit(r[1], 'medium', aw), 'medium')
    g:line(ax, ry + 40, ax + aw, ry + 40)
    hits[#hits + 1] = { x = ax - 16, y = ry - 12, w = aw + 32, h = 52, act = r[2], item = it }
    ry = ry + 54
  end
  if note then text(g, ax, H - 30, fit(note, 'small', aw), 'small') end
  return hits
end

------------------------------------------------------------------ incoming call
function U.call(g, call)
  local hits = {}
  g:clear()
  local land = W > H
  local name = (call.title and call.title ~= '') and call.title or 'Someone'
  g:rect(M, 60, W - 2 * M, 10, { fill = true })
  local y = land and 110 or 220
  for _, l in ipairs(C.wrap(F('large'), name, (land and W // 2 or W) - 2 * M)) do text(g, M, y, l, 'large'); y = y + 42 end
  text(g, M, y + 4, 'is calling on ' .. U.app_name(call.app), 'medium')
  local bw = land and (W // 2 - M - 20) or (W - 2 * M)
  local bx = land and (W // 2 + 20) or M
  local by = land and 110 or 480
  g:rect(bx, by, bw, 90, { line_width = 4 })                  -- the heavier frame: the main choice
  local f = F('large')
  text(g, bx + (bw - C.width(f, 'Answer')) // 2, by + 28, 'Answer', 'large')
  hits[#hits + 1] = { x = bx, y = by, w = bw, h = 90, act = 'answer', item = call }
  by = by + 120
  g:rect(bx, by, bw, 90, { line_width = 2 })
  text(g, bx + (bw - C.width(f, 'Decline')) // 2, by + 28, 'Decline', 'large')
  hits[#hits + 1] = { x = bx, y = by, w = bw, h = 90, act = 'decline', item = call }
  text(g, M, H - 44, 'Answering picks up on your iPhone.', 'small')
  return hits
end

------------------------------------------------------------------ focus
function U.focus_screen(g, focusing, until_t, now)
  local hits = {}
  g:clear()
  back(g, hits, 'home')
  text(g, M, 84, 'Focus', 'large')
  local y = 130
  for _, l in ipairs(C.wrap(F('small'), 'Only calls, missed calls and people you set to Always show will get through. Everyone else waits.', W - 2 * M)) do
    text(g, M, y, l, 'small'); y = y + 26
  end
  y = y + 24
  if focusing then
    text(g, M, y, 'Focusing until ' .. C.hm(until_t), 'medium')
    y = y + 50
    link(g, hits, M, y, 'End focus now', 'focus_end')
    y = y + 70
  end
  local day = now - now % 86400
  local ends = { { '25 minutes', 25 }, { '1 hour', 60 }, { '2 hours', 120 } }
  local eod = day + 18 * 3600
  if eod - now > 30 * 60 then ends[#ends + 1] = { 'Until 18:00', (eod - now) // 60 } end
  for _, e in ipairs(ends) do
    text(g, M, y, e[1], 'medium')
    g:line(M, y + 40, W - M, y + 40)
    hits[#hits + 1] = { x = 0, y = y - 12, w = W, h = 52, act = 'focus_set', item = e[2] }
    y = y + 56
  end
  return hits
end

------------------------------------------------------------------ insights
function U.insights(g, top, selected)
  local hits = {}
  g:clear()
  back(g, hits, 'settings')
  text(g, M, 84, 'Interruptions', 'large')
  text(g, M, 128, 'Notifications per app today. Tap one to hide it.', 'small')
  local maxn = 1
  for _, e in ipairs(top) do if e.today > maxn then maxn = e.today end end
  local y = 180
  local rows = math.max(3, (H - 240) // 74)
  for i = 1, math.min(rows, #top) do
    local e = top[i]
    text(g, M, y, fit(U.app_name(e.app), 'medium', W - 2 * M - 120), 'medium')
    right(g, y, tostring(e.today), 'medium')
    local bw = math.floor((W - 2 * M) * e.today / maxn)
    if bw > 0 then g:rect(M, y + 34, bw, 8, { fill = true }) end
    text(g, M, y + 46, 'This week ' .. e.week, 'small')
    hits[#hits + 1] = { x = 0, y = y - 8, w = W, h = 70, act = 'insight', item = e.app }
    if selected == e.app then
      link(g, hits, W - M - 200, y + 44, 'Hide ' .. fit(U.app_name(e.app), 'small', 120), 'hide_app', e.app, 'small')
    end
    y = y + 74
  end
  if #top == 0 then text(g, M, 200, 'Nothing counted yet. New notifications are counted as they arrive.', 'small') end
  return hits
end

------------------------------------------------------------------ settings
local SETTINGS = {
  { 'Display', 'Clock face and screen orientation', 'styles' },
  { 'Music player', 'Cassette, boombox, turntable, hi-fi, music box or radio', 'deck_skins' },
  { 'Stay awake', 'Keep the reader on so Inkling stays connected', 'awake' },
  { 'Lock screen', 'Your clock face while the reader is locked', 'lockscreen' },
  { 'Rules', 'Who always shows, who can wait, hidden apps', 'rules' },
  { 'Insights', 'Which apps interrupt you most', 'insights' },
  { 'Pair iPhone', 'Pair again, or pair a new phone', 'setup' },
}
function U.settings(g)
  local hits = {}
  g:clear()
  back(g, hits, 'home')
  text(g, M, 84, 'Settings', 'large')
  local y = 150
  local step = math.min(84, (H - 160) // #SETTINGS)  -- landscape: shorter rows, no descriptions
  for _, e in ipairs(SETTINGS) do
    text(g, M, y, e[1], 'medium')
    if step >= 84 then text(g, M, y + 32, fit(e[2], 'small', W - 2 * M), 'small') end
    g:line(M, y + step - 14, W - M, y + step - 14)
    hits[#hits + 1] = { x = 0, y = y - 10, w = W, h = step - 4, act = e[3] }
    y = y + step
  end
  return hits
end

------------------------------------------------------------------ setup
function U.setup(g, step, paired)
  local hits = {}
  g:clear()
  if paired then back(g, hits, 'settings') end
  text(g, M, 84, 'Pair your iPhone', 'large')
  text(g, M, 126, 'You only do this once.', 'small')
  local steps = {
    'On the iPhone, open nRF Connect and go to Peripheral.',
    'Add an advertiser with the service ABCD and turn it on.',
    'Keep nRF Connect open on screen, then tap Pair below.',
    'Tap Pair on the iPhone when asked.',
  }
  local y = 180
  for i, st in ipairs(steps) do                 -- a real sequence, so numbered
    local f = F('medium')
    local num = i .. '. '
    local indent = C.width(f, num)
    for j, l in ipairs(C.wrap(f, st, W - 2 * M - indent)) do
      if j == 1 then text(g, M, y, num, 'medium') end
      text(g, M + indent, y, l, 'medium'); y = y + 34
    end
    y = y + 10
  end
  y = math.max(y, 460)
  button(g, hits, M, y + 10, W - 2 * M, 60, 'Pair', 'pair')
  y = y + 100
  if step then
    for _, l in ipairs(C.wrap(F('medium'), step, W - 2 * M)) do text(g, M, y, l, 'medium'); y = y + 30 end
  end
  return hits
end

------------------------------------------------------------------ clock style
U.ORIENTS = {
  { id = 'portrait', name = 'Portrait' }, { id = 'landscape', name = 'Landscape' },
  { id = 'portrait_inverted', name = 'Portrait, flipped' }, { id = 'landscape_inverted', name = 'Landscape, flipped' },
}
U.orientation = 'portrait'                  -- set by main from orientation.txt

local function choice(g, hits, x, y, label, on, act, id, w)   -- w: the column's width (default 200)
  if on then g:rect(x, y + 1, 8, 26, { fill = true }) end
  text(g, x + 22, y, label, 'medium')
  hits[#hits + 1] = { x = x - 16, y = y - 10, w = w or 200, h = 40, act = act, item = id }
end

function U.style_screen(g)
  local hits = {}
  g:clear()
  back(g, hits, 'settings')
  local land = W > H
  text(g, M, 84, 'Display', 'large')
  -- clock faces in two columns (three in landscape); screen orientation below or beside them
  local ncol = land and 3 or 2
  local colw = land and 150 or (W - 2 * M) // 2
  local y0 = 150
  text(g, M, y0, 'Clock', 'small')
  local rows = (#FACES.list + ncol - 1) // ncol
  for i, f in ipairs(FACES.list) do
    local col, row = (i - 1) // rows, (i - 1) % rows
    choice(g, hits, M + col * colw, y0 + 36 + row * (land and 38 or 44), f.name, f.id == U.style, 'style', f.id, colw)
  end
  local x2 = land and (M + ncol * colw + 20) or M
  local y2 = land and y0 or (y0 + 36 + rows * 44 + 24)
  text(g, x2, y2, 'Screen', 'small')
  local y = y2 + 36
  for _, o in ipairs(U.ORIENTS) do
    choice(g, hits, x2, y, o.name, o.id == U.orientation, 'orient', o.id)
    y = y + (land and 44 or 44)
  end
  if not land then text(g, M, H - 40, 'Long-press the clock to switch faces.', 'small') end
  return hits
end

------------------------------------------------------------------ rules
local CLASS = { needs = 'Always show', other = 'Can wait', hide = 'Hidden' }
function U.deck_screen(g, skins, current)
  local hits = {}
  g:clear()
  back(g, hits, 'settings')
  text(g, M, 84, 'Music player', 'large')
  local y = 150
  for _, s in ipairs(skins) do
    choice(g, hits, M, y, s.name, s.id == current, 'deck_skin', s.id)
    y = y + 48
  end
  text(g, M, y + 20, fit('Or long-press the player, or tap its name at the top.', 'small', W - 2 * M), 'small')
  return hits
end

function U.lock_screen(g, supported, on)
  local hits = {}
  g:clear()
  back(g, hits, 'settings')
  text(g, M, 84, 'Lock screen', 'large')
  local y = 150
  local notes
  if supported then
    choice(g, hits, M, y, 'Inkling', on, 'lock_set', true)
    choice(g, hits, M, y + 48, "The reader's own", not on, 'lock_set', false)
    y = y + 120
    notes = { 'Shows your clock face, the date, your next event, and whether anyone needed you when you left Inkling.',
              "It can't show new notifications: the reader turns Bluetooth off while it's locked. Open Inkling to catch up.",
              'It wakes once a minute to move the clock, which uses a little battery.' }
  else
    notes = { "This reader can't use an app as its lock screen. A firmware update may add it." }
  end
  for _, n in ipairs(notes) do
    for _, l in ipairs(C.wrap(F('small'), n, W - 2 * M)) do text(g, M, y, l, 'small'); y = y + 26 end
    y = y + 10
  end
  return hits
end

local AWAKE = { { 'charging', 'While charging' }, { 'always', 'Always' }, { 'never', 'Never' } }
function U.awake_screen(g, mode, plugged)
  local hits = {}
  g:clear()
  back(g, hits, 'settings')
  text(g, M, 84, 'Stay awake', 'large')
  local y = 150
  for _, a in ipairs(AWAKE) do
    choice(g, hits, M, y, a[2], a[1] == mode, 'awake_set', a[1])
    y = y + 48
  end
  y = y + 20
  local notes = { 'The reader turns itself off when nobody touches it, and Inkling goes with it.',
                  'Always keeps it on when running on battery too, which drains it faster.',
                  plugged and 'Charging now.' or 'Not charging now.' }
  for _, n in ipairs(notes) do
    for _, l in ipairs(C.wrap(F('small'), n, W - 2 * M)) do text(g, M, y, l, 'small'); y = y + 26 end
    y = y + 10
  end
  return hits
end

function U.rules(g, rules)
  local hits = {}
  g:clear()
  text(g, M, 84, 'Rules', 'large')
  back(g, hits, 'settings')
  text(g, M, 128, 'Tap a rule to remove it.', 'small')
  local y = 176
  for _, r in ipairs(rules) do
    if y > 720 then break end
    local whom = r.title ~= '' and (r.title .. ' on ' .. U.app_name(r.app)) or ('All of ' .. U.app_name(r.app))
    text(g, M, y, fit(whom, 'medium', W - 2 * M), 'medium')
    text(g, M, y + 30, CLASS[r.class] or r.class, 'small')
    hits[#hits + 1] = { x = 0, y = y - 6, w = W, h = 64, act = 'unrule', item = r }
    y = y + 70
  end
  if #rules == 0 then
    for i, l in ipairs(C.wrap(F('small'), 'No rules yet. Open a notification and use Always show, Can wait or Hide app.', W - 2 * M)) do
      text(g, M, 150 + (i - 1) * 26, l, 'small')
    end
  end
  return hits
end

------------------------------------------------------------------ today
function U.today(g, events, now)
  local hits = {}
  g:clear()
  back(g, hits, 'home')
  text(g, M, 84, 'Today', 'large')
  local y = 150
  for _, ev in ipairs(events or {}) do
    if y > H - 80 then break end
    local when = ev.ad and 'All day' or C.hm(ev.s)
    local done = (not ev.ad) and ev.e <= now
    text(g, M, y, when, 'medium')
    text(g, M + 110, y, fit(ev.sum or 'Event', 'medium', W - 2 * M - 110), 'medium')
    if done then g:line(M + 110, y + 13, W - M, y + 13) end        -- struck through when over
    y = y + 44
  end
  if not events or #events == 0 then
    text(g, M, 160, 'No events today.', 'medium')
    for i, l in ipairs(C.wrap(F('small'), 'To show your calendar, put your secret iCal address in calendar.txt in the Inkling folder on the SD card.', W - 2 * M)) do
      text(g, M, 210 + (i - 1) * 26, l, 'small')
    end
  end
  return hits
end

return U
