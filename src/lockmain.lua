-- Inkling's lock screen (bundled with cal, pix and faces into lock.lua by bundle.py). The reader
-- runs it once a minute while it is locked: one frame, no timers, no Bluetooth (section 15). So it
-- cannot see the iPhone. It shows the clock face, the date, the next event, and what Inkling saw
-- when you left it: the main app writes that to lock.txt in on_leave (counts only, no names or text).
--
-- lock.txt, one field a line, tab-separated (times are wall seconds, see cal.lua):
--   at <t>  style <id>  needs <n>  wait <n>  focus <until>  ev <start> <end> <title> (today, upcoming)

local C = require('cal')
local FACES = require('faces')

local W, H, M = 480, 800, 40
local snap = nil

local function font(n) return ctx.fonts[n] end
local function width(s, f)
  local ok, w = pcall(function() return font(f):measure(s) end)
  return (ok and type(w) == 'number') and w or #s * 12
end
local function centre(g, y, s, f)
  s = C.fit(font(f), s, W - 2 * M)
  g:text((W - width(s, f)) // 2, y, s, { font = font(f) })
end

-- the snapshot from lock.txt; nil when there is none
local function parse(text)
  if not text or text == '' then return nil end
  local s = { evs = {} }
  for line in text:gsub('\r', ''):gmatch('[^\n]+') do
    local k, rest = line:match('^(%a+)\t(.*)$')
    if k == 'ev' then
      local a, b, title = rest:match('^(%d+)\t(%d+)\t(.*)$')
      if a then s.evs[#s.evs + 1] = { s = tonumber(a), e = tonumber(b), sum = title } end
    elseif k == 'style' then s.style = rest
    elseif k then s[k] = tonumber(rest)
    end
  end
  return s
end

local function plural(n, one, many) return n == 1 and ('1 ' .. one) or (n .. ' ' .. many) end

function on_load(c)
  ctx = c
  local ok, text = pcall(function() return ctx.storage:read('lock.txt') end)
  snap = parse(ok and type(text) == 'string' and text or nil)
end

function on_draw(c, g)
  local ok, err = pcall(function()
    local okz, w, h = pcall(function() return g:size() end)
    if okz and type(w) == 'number' and type(h) == 'number' then W, H = w, h end
    g:clear()
    local okc, nowt = pcall(function() return ctx.clock:now() end)
    if not okc or type(nowt) ~= 'table' or nowt.valid == false then
      centre(g, H // 2 - 40, 'Inkling', 'large')
      centre(g, H // 2 + 10, "The reader's clock isn't set yet.", 'small')
      return
    end
    local e, off = C.clock()
    local t = e + off
    local style = snap and snap.style or 'analog'
    if not FACES.known[style] then style = 'analog' end

    local y
    if style == 'words' then                         -- the time as a sentence, like the app
      y = 250
      g:text(M, y - 46, C.hm(t) .. ', ' .. C.date(t // 86400, true), { font = font('small') })
      for _, l in ipairs(C.wrap(font('large'), FACES.time_words(t), W - 2 * M)) do
        g:text(M, y, l, { font = font('large') }); y = y + 42
      end
      y = y + 40
    else
      FACES.draw(style, g, W // 2, 250, W - 2 * M, 360, t)
      centre(g, 444, C.date(t // 86400, true):gsub(' %d%d%d%d$', ''), 'small')
      y = 486
    end

    -- what Inkling saw when you left it: only while it means something (the last 12 hours)
    if snap and snap.at and t - snap.at < 12 * 3600 and t >= snap.at then
      local n = snap.needs or 0
      centre(g, y, n == 0 and 'Nothing needed you.' or (plural(n, 'person', 'people') .. ' needed you.'), 'large')
      centre(g, y + 46, 'As of ' .. C.hm(snap.at) .. ', when you left Inkling', 'small')
      y = y + 84
      local wait = snap.wait or 0
      if wait > 0 then centre(g, y - 8, wait .. ' more could wait', 'small'); y = y + 30 end
      if snap.focus and snap.focus > t then
        centre(g, y, 'Focusing until ' .. C.hm(snap.focus), 'small'); y = y + 34
      end
    else
      centre(g, y, 'Open Inkling to see who needs you.', 'medium')
      y = y + 64
    end

    for _, ev in ipairs(snap and snap.evs or {}) do  -- the next event today
      if ev.e > t and ev.s // 86400 == t // 86400 then
        local now_on = ev.s <= t
        centre(g, math.max(y + 10, 640), (ev.sum ~= '' and ev.sum or 'Event') .. (now_on and (' until ' .. C.hm(ev.e)) or (' at ' .. C.hm(ev.s))), 'medium')
        break
      end
    end

    centre(g, H - 60, "Locked: Inkling can't hear your iPhone.", 'small')
  end)
  if not ok then
    pcall(function() g:clear(); g:text(M, H // 2, 'Inkling: ' .. tostring(err):sub(1, 50), { font = c.fonts.small }) end)
  end
end
