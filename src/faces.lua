-- Inkling: clock faces. Every face draws inside a box (centre cx, cy; size bw x bh) so the same
-- face works in portrait and landscape. 1-bit ink, filled/outlined rects, lines and circles
-- only (the proven primitives); each face stays well under the ~1024 draw commands per frame.
-- Styles: classic (analog, roman, station), modern (digits, stack, bars, dots),
-- 8-bit (pixel, handheld, quest), cyberpunk (neon, glitch, hud), holiday (globe, sweater).
-- "words" is laid out by ui.lua (F.time_words is its sentence; the lock screen uses it too).

local F = {}

local function hm(t)
  local day = t % 86400
  return day // 3600, (day % 3600) // 60
end

local HOURS = { 'twelve', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven' }
local MINS = { [5] = 'five past', [10] = 'ten past', [15] = 'quarter past', [20] = 'twenty past',
               [25] = 'twenty-five past', [30] = 'half past', [35] = 'twenty-five to', [40] = 'twenty to',
               [45] = 'quarter to', [50] = 'ten to', [55] = 'five to' }
function F.time_words(t)
  local day = t % 86400
  local h, mi = day // 3600, (day % 3600) // 60
  local r = ((mi + 2) // 5) * 5                  -- nearest five minutes
  if r == 60 then r = 0; h = h + 1 end
  local hh = (r > 30) and (h + 1) or h
  local name = HOURS[(hh % 12) + 1]
  if hh % 24 == 0 and r == 0 then return "It's midnight." end
  if hh % 24 == 12 and r == 0 then return "It's noon." end
  if r == 0 then return "It's " .. name .. " o'clock." end
  return "It's " .. MINS[r] .. ' ' .. name .. '.'
end

------------------------------------------------------------------ shared drawing
-- a line `w` px thick (the host's lines are 1 px): parallel offsets in half-pixel steps
local function thick(g, x1, y1, x2, y2, w)
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  if len == 0 then return end
  local nx, ny = -dy / len, dx / len
  for i = 0, 2 * (w - 1) do
    local o = i / 2 - (w - 1) / 2
    g:line(math.floor(x1 + nx * o + 0.5), math.floor(y1 + ny * o + 0.5),
           math.floor(x2 + nx * o + 0.5), math.floor(y2 + ny * o + 0.5))
  end
end

-- a hand as a run of filled squares (thick diagonal lines alias into hatching on 1-bit)
local function hand(g, cx, cy, a, tail, len, w)
  local s, c = math.sin(a), math.cos(a)
  local half = w // 2
  for d = -tail, math.floor(len), 2 do
    g:rect(math.floor(cx + s * d + 0.5) - half, math.floor(cy - c * d + 0.5) - half, w, w, { fill = true })
  end
end

local function angles(t)
  local h, mi = hm(t)
  return ((h % 12) + mi / 60) * math.pi / 6, mi * math.pi / 30
end

-- block numerals: seven segments whose strokes overlap at the corners (one solid shape)
local SEG = { [0] = 'abcdef', 'bc', 'abged', 'abgcd', 'fgbc', 'afgcd', 'afgedc', 'abc', 'abcdefg', 'abcdfg' }
local function seg_rects(x, y, w, h, t)
  local mid = y + (h - t) // 2
  return {
    a = { x, y, w, t },             g = { x, mid, w, t },             d = { x, y + h - t, w, t },
    f = { x, y, t, mid - y + t },   b = { x + w - t, y, t, mid - y + t },
    e = { x, mid, t, y + h - mid }, c = { x + w - t, mid, t, y + h - mid },
  }
end
function F.digit(g, x, y, w, h, n, t, opts)
  local seg = seg_rects(x, y, w, h, t)
  for ch in SEG[n]:gmatch('.') do
    local r = seg[ch]
    if opts and opts.outline then
      g:rect(r[1], r[2], r[3], r[4], { line_width = 2 })
      if opts.double then g:rect(r[1] + 5, r[2] + 5, math.max(1, r[3] - 10), math.max(1, r[4] - 10)) end
    else
      local dx = (opts and opts.jitter) and opts.jitter(ch) or 0
      g:rect(r[1] + dx, r[2], r[3], r[4], { fill = true })
    end
  end
end

-- HH:MM in block numerals centred on cx, cy; w = digit width; returns the row's width and height
local function block_time(g, cx, cy, t, w, opts)
  local h, mi = hm(t)
  local k = w / 80
  local hgt = math.floor((opts and opts.tall or 168) * k)
  local th = math.floor((opts and opts.stroke or 22) * k)
  local gap, colon = math.floor(16 * k), math.floor(34 * k)
  local total = 4 * w + 3 * gap + colon
  local x, y = cx - total // 2, cy - hgt // 2
  local ds = { h // 10, h % 10, mi // 10, mi % 10 }
  for i = 1, 4 do
    F.digit(g, x, y, w, hgt, ds[i], th, opts)
    x = x + w + gap
    if i == 2 then
      local dx = x + (colon - gap - th) // 2
      local q = math.floor(44 * k)
      if opts and opts.outline then
        g:rect(dx, y + q, th, th, { line_width = 2 }); g:rect(dx, y + hgt - q - th, th, th, { line_width = 2 })
      else
        g:rect(dx, y + q, th, th, { fill = true }); g:rect(dx, y + hgt - q - th, th, th, { fill = true })
      end
      x = x + colon
    end
  end
  return total, hgt
end

-- a 5x7 pixel font (digits and colon), drawn as separate squares so it reads as dots
local PIX = {
  ['0'] = { '01110', '10001', '10011', '10101', '11001', '10001', '01110' },
  ['1'] = { '00100', '01100', '00100', '00100', '00100', '00100', '01110' },
  ['2'] = { '01110', '10001', '00001', '00010', '00100', '01000', '11111' },
  ['3'] = { '11111', '00010', '00100', '00010', '00001', '10001', '01110' },
  ['4'] = { '00010', '00110', '01010', '10010', '11111', '00010', '00010' },
  ['5'] = { '11111', '10000', '11110', '00001', '00001', '10001', '01110' },
  ['6'] = { '00110', '01000', '10000', '11110', '10001', '10001', '01110' },
  ['7'] = { '11111', '00001', '00010', '00100', '01000', '01000', '01000' },
  ['8'] = { '01110', '10001', '10001', '01110', '10001', '10001', '01110' },
  ['9'] = { '01110', '10001', '10001', '01111', '00001', '00010', '01100' },
  [':'] = { '000', '000', '010', '000', '010', '000', '000' },
}
local function pix_width(s, px) local n = 0
  for ch in s:gmatch('.') do n = n + #(PIX[ch] or PIX['0'])[1] + 1 end
  return (n - 1) * px
end
local function pix_text(g, x, y, s, px, gap)
  for ch in s:gmatch('.') do
    local rows = PIX[ch] or PIX['0']
    for r = 1, 7 do
      local row = rows[r]
      for c = 1, #row do
        if row:sub(c, c) == '1' then g:rect(x + (c - 1) * px, y + (r - 1) * px, px - gap, px - gap, { fill = true }) end
      end
    end
    x = x + (#rows[1] + 1) * px
  end
end

local function text(g, x, y, s, f) g:text(x, y, s, { font = ctx.fonts[f or 'medium'] }) end
local function width(s, f)
  local ok, w = pcall(function() return ctx.fonts[f or 'medium']:measure(s) end)
  return (ok and type(w) == 'number') and w or #s * 12
end
local function centre(g, cx, y, s, f) text(g, cx - width(s, f) // 2, y, s, f) end

local function brackets(g, x, y, w, h, len, t)   -- HUD corner brackets
  for _, c in ipairs({ { x, y, 1, 1 }, { x + w, y, -1, 1 }, { x, y + h, 1, -1 }, { x + w, y + h, -1, -1 } }) do
    local bx, by, sx, sy = c[1], c[2], c[3], c[4]
    g:rect(sx > 0 and bx or bx - len, sy > 0 and by or by - t, len, t, { fill = true })
    g:rect(sx > 0 and bx or bx - t, sy > 0 and by or by - len, t, len, { fill = true })
  end
end

------------------------------------------------------------------ classic
-- Analog: three hairline rings, twelve ticks (quarters heavy), two square-built hands
function F.analog(g, cx, cy, bw, bh, t)
  local r = math.floor(math.min(bw, bh) / 2) - 12
  for i = 0, 2 do g:circle(cx, cy, r - i) end
  for k = 0, 11 do
    local a = k * math.pi / 6
    local s, c = math.sin(a), math.cos(a)
    local quarter = k % 3 == 0
    local r0 = r - (quarter and 30 or 18)
    thick(g, cx + s * r0, cy - c * r0, cx + s * (r - 8), cy - c * (r - 8), quarter and 5 or 2)
  end
  local ha, ma = angles(t)
  hand(g, cx, cy, ha, 14, r * 0.52, 9)
  hand(g, cx, cy, ma, 18, r * 0.80, 5)
  g:circle(cx, cy, 11, { fill = true })
  g:circle(cx, cy, 4, { fill = true, color = 0 })
end

-- Roman: double ring, numerals in the device font, sixty minute dots, slender hands
local ROMAN = { 'XII', 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI' }
function F.roman(g, cx, cy, bw, bh, t)
  local r = math.floor(math.min(bw, bh) / 2) - 12
  g:circle(cx, cy, r); g:circle(cx, cy, r - 1); g:circle(cx, cy, r - 7)
  for k = 0, 59 do
    local a = k * math.pi / 30
    local x, y = cx + math.sin(a) * (r - 14), cy - math.cos(a) * (r - 14)
    local s = (k % 5 == 0) and 4 or 2
    g:rect(math.floor(x) - s // 2, math.floor(y) - s // 2, s, s, { fill = true })
  end
  for k = 0, 11 do
    local a = k * math.pi / 6
    local x, y = cx + math.sin(a) * (r - 46), cy - math.cos(a) * (r - 46)
    centre(g, math.floor(x), math.floor(y) - 12, ROMAN[k + 1], 'medium')
  end
  local ha, ma = angles(t)
  hand(g, cx, cy, ha, 10, r * 0.48, 5)
  hand(g, cx, cy, ma, 14, r * 0.74, 3)
  g:circle(cx, cy, 7, { fill = true })
end

-- Station: a railway clock: bold minute bars all the way round, broad paddle hands
function F.station(g, cx, cy, bw, bh, t)
  local r = math.floor(math.min(bw, bh) / 2) - 12
  g:circle(cx, cy, r); g:circle(cx, cy, r - 1)
  for k = 0, 59 do
    local a = k * math.pi / 30
    local s, c = math.sin(a), math.cos(a)
    local big = k % 5 == 0
    thick(g, cx + s * (r - (big and 34 or 14)), cy - c * (r - (big and 34 or 14)),
          cx + s * (r - 6), cy - c * (r - 6), big and 7 or 2)
  end
  local ha, ma = angles(t)
  hand(g, cx, cy, ha, 30, r * 0.56, 13)
  hand(g, cx, cy, ma, 36, r * 0.86, 9)
  g:circle(cx, cy, 9, { fill = true, color = 0 })
end

------------------------------------------------------------------ modern
function F.digits(g, cx, cy, bw, bh, t)
  block_time(g, cx, cy, t, math.min(80, math.floor((bw - 70) / 4.3)))
end

-- Stack: hour over minute, thin block numerals, left of centre, one hairline
function F.stack(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local w = math.min(96, math.floor((bh - 40) / 4.2))
  local hgt = math.floor(w * 2)
  local x = cx - (2 * w + 18) // 2
  local y = cy - hgt - 10
  F.digit(g, x, y, w, hgt, h // 10, 10); F.digit(g, x + w + 18, y, w, hgt, h % 10, 10)
  g:line(x, cy, x + 2 * w + 18, cy)
  y = cy + 10
  F.digit(g, x, y, w, hgt, mi // 10, 10); F.digit(g, x + w + 18, y, w, hgt, mi % 10, 10)
end

-- Bars: the day and the hour as two filling bars, the time above them
function F.bars(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local x, w = cx - bw // 2 + 10, bw - 20
  local y = cy - 110
  g:text(x, y, string.format('%02d:%02d', h, mi), { font = ctx.fonts.large })
  local function bar(label, frac, by, marks)
    text(g, x, by, label, 'small')
    g:rect(x, by + 30, w, 34, { line_width = 2 })
    local fw = math.floor((w - 8) * frac)
    if fw > 0 then g:rect(x + 4, by + 34, fw, 26, { fill = true }) end
    for _, mk in ipairs(marks or {}) do
      local mx = x + math.floor(w * mk[1])
      g:line(mx, by + 66, mx, by + 74)
      text(g, mx - width(mk[2], 'small') // 2, by + 78, mk[2], 'small')
    end
  end
  bar('Today', (h * 60 + mi) / 1440, y + 56, { { 0.25, '6' }, { 0.5, '12' }, { 0.75, '18' } })
  bar('This hour', mi / 60, y + 172)
end

-- Dots: twelve dots; the hour's dot is solid, the minute is a small moon on an inner orbit
function F.dots(g, cx, cy, bw, bh, t)
  local r = math.floor(math.min(bw, bh) / 2) - 24
  local h, mi = hm(t)
  for k = 0, 11 do
    local a = k * math.pi / 6
    local x, y = math.floor(cx + math.sin(a) * r), math.floor(cy - math.cos(a) * r)
    if k == h % 12 then g:circle(x, y, 18, { fill = true }) else g:circle(x, y, 7); g:circle(x, y, 6) end
  end
  local a = mi * math.pi / 30
  g:circle(math.floor(cx + math.sin(a) * (r - 58)), math.floor(cy - math.cos(a) * (r - 58)), 9, { fill = true })
  g:circle(cx, cy, 3, { fill = true })
end

------------------------------------------------------------------ 8-bit
-- Pixel: dot-matrix numerals, a pixel ground line underneath
function F.pixel(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local s = string.format('%02d:%02d', h, mi)
  local px = math.max(6, math.min(16, bw // 28))
  local w = pix_width(s, px)
  local y = cy - (7 * px) // 2 - 20
  pix_text(g, cx - w // 2, y, s, px, 2)
  local gy = y + 7 * px + 30
  for i = 0, (bw - 20) // (px * 2) - 1 do
    g:rect(cx - bw // 2 + 10 + i * px * 2, gy, px, px // 2, { fill = true })
  end
end

-- Handheld: a retro handheld's screen: framed dot-matrix time, battery pips, a d-pad and buttons
function F.handheld(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local fw, fh = math.min(bw - 20, 400), math.min(bh - 130, 210)
  local fx, fy = cx - fw // 2, cy - bh // 2 + 20
  g:rect(fx, fy, fw, fh, { line_width = 4 })
  g:rect(fx + 14, fy + 14, fw - 28, fh - 28, { line_width = 1 })
  g:circle(fx - 0 + 24, fy + fh + 26, 5, { fill = true })                 -- power light
  local pct = 100
  pcall(function() local b = ctx.device:battery(); pct = tonumber(b.percent) or pct end)
  for i = 1, 4 do                                                          -- battery pips
    local on = pct > (i - 1) * 25
    g:rect(fx + fw - 24 - (4 - i) * 16, fy + fh + 18, 12, 16, on and { fill = true } or { line_width = 2 })
  end
  local s = string.format('%02d:%02d', h, mi)
  local px = math.max(6, math.min(12, (fw - 60) // 28))
  pix_text(g, cx - pix_width(s, px) // 2, fy + (fh - 7 * px) // 2, s, px, 2)
  local py = fy + fh + 74                                                  -- d-pad and buttons
  if py + 60 <= cy + bh // 2 then
    local dx = fx + 50
    g:rect(dx - 10, py, 20, 60, { fill = true }); g:rect(dx - 30, py + 20, 60, 20, { fill = true })
    g:circle(fx + fw - 90, py + 38, 16, { fill = true }); g:circle(fx + fw - 44, py + 22, 16, { fill = true })
  end
end

-- Quest: an 8-bit adventure: a pixel sun or moon, and the time in a double-bordered text box
local SUN = { '00011000', '01011010', '00111100', '11111111', '11111111', '00111100', '01011010', '00011000' }
local MOON = { '00111000', '01110000', '11100000', '11100000', '11100000', '11110001', '01111110', '00111100' }
function F.quest(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local art = (h >= 6 and h < 18) and SUN or MOON
  local px = 12
  local ax, ay = cx - 4 * px, cy - bh // 2 + 20
  for r = 1, 8 do for c = 1, 8 do
    if art[r]:sub(c, c) == '1' then g:rect(ax + (c - 1) * px, ay + (r - 1) * px, px - 1, px - 1, { fill = true }) end
  end end
  local bx, by, bwid, bht = cx - bw // 2 + 10, ay + 8 * px + 30, bw - 20, 150
  g:rect(bx, by, bwid, bht, { line_width = 4 })
  g:rect(bx + 8, by + 8, bwid - 16, bht - 16, { line_width = 2 })
  local part = h < 5 and 'Night' or h < 12 and 'Morning' or h < 17 and 'Afternoon' or h < 21 and 'Evening' or 'Night'
  text(g, bx + 30, by + 34, part .. ', ' .. string.format('%02d:%02d', h, mi) .. '.', 'large')
  text(g, bx + 30, by + 84, 'Rest here a while.', 'medium')
  local tx, ty = bx + bwid - 40, by + bht - 34                            -- the "more" arrow
  g:rect(tx, ty, 14, 4, { fill = true }); g:rect(tx + 3, ty + 4, 8, 4, { fill = true }); g:rect(tx + 5, ty + 8, 4, 4, { fill = true })
end

------------------------------------------------------------------ cyberpunk
-- Neon: outlined "tube" numerals over a striped sun and a perspective grid
function F.neon(g, cx, cy, bw, bh, t)
  local top, bottom = cy - bh // 2, cy + bh // 2
  local horizon = cy + bh // 6
  local sr = math.floor(bw / 4)
  g:circle(cx, horizon, sr, { fill = true })
  g:rect(cx - sr - 2, horizon, 2 * sr + 4, sr + 2, { fill = true, color = 0 })  -- cut the lower half
  for i = 1, 5 do                                                         -- sunset stripes
    local y = horizon - i * (sr // 6)
    g:rect(cx - sr, y, 2 * sr, 3 + i // 2, { fill = true, color = 0 })
  end
  g:line(cx - bw // 2, horizon, cx + bw // 2, horizon)
  local spread = bw // 2
  for i = -6, 6 do g:line(cx + i * 8, horizon, cx + i * spread // 6, bottom) end   -- stays in the box
  local y, step = horizon + 6, 6
  while y < bottom do g:line(cx - bw // 2, y, cx + bw // 2, y); step = step + 5; y = y + step end
  local w = math.min(60, math.floor((bw - 60) / 4.3))
  local ht = math.floor(130 * w / 80)
  block_time(g, cx, math.max(top + ht // 2 + 6, horizon - sr - ht // 2 - 24), t, w, { outline = true, double = true, tall = 130 })
end

-- Glitch: block numerals with sliced, shifted segments and scanlines; a tiny status readout
function F.glitch(g, cx, cy, bw, bh, t)
  local _, mi = hm(t)
  local seed = mi * 7 + 3
  local w = math.min(76, math.floor((bw - 60) / 4.3))
  local _, hgt = block_time(g, cx, cy - 30, t, w, {
    jitter = function(ch)
      seed = (seed * 37 + 11) % 97
      return (ch == 'g' or ch == 'a') and ((seed % 3) - 1) * 8 or 0
    end,
  })
  local y0 = cy - 30 - hgt // 2
  for y = y0 + 4, y0 + hgt, 7 do g:rect(cx - bw // 2, y, bw, 2, { fill = true, color = 0 }) end
  g:rect(cx - bw // 2, y0 + hgt // 3, bw, 6, { fill = true, color = 0 })
  local x = cx - bw // 2 + 10
  text(g, x, cy + hgt // 2 + 10, string.format('sys.time %02d:%02d:00', hm(t)), 'small')
  text(g, x, cy + hgt // 2 + 38, 'link stable  //  signal clean', 'small')
end

-- HUD: a ring of sixty ticks that fills as the hour passes, the time at the centre, brackets
function F.hud(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local r = math.floor(math.min(bw, bh) / 2) - 26
  for k = 0, 59 do
    local a = k * math.pi / 30
    local s, c = math.sin(a), math.cos(a)
    if k < mi then thick(g, cx + s * (r - 22), cy - c * (r - 22), cx + s * r, cy - c * r, 4)
    else g:line(math.floor(cx + s * (r - 6)), math.floor(cy - c * (r - 6)), math.floor(cx + s * r), math.floor(cy - c * r)) end
  end
  g:circle(cx, cy, r - 36)
  local s = string.format('%02d:%02d', h, mi)
  local px = 7
  pix_text(g, cx - pix_width(s, px) // 2, cy - (7 * px) // 2 - 10, s, px, 1)
  centre(g, cx, cy + 34, math.floor((h * 60 + mi) / 14.4) .. '% of the day', 'small')
  brackets(g, cx - bw // 2 + 6, cy - bh // 2 + 6, bw - 12, bh - 12, 34, 4)
end

------------------------------------------------------------------ holiday (8-bit, one bitmap each)
local P = require('pix')

-- the bitmap b drawn centred in the face's box at the largest whole scale that fits
local function fat(g, b, cx, cy, bw, bh)
  local px = math.max(2, math.min(bw // b.w, bh // b.h))
  return P.draw(g, b, cx - (b.w * px) // 2, cy - (b.h * px) // 2, px)
end

-- a small deterministic shuffle, so the snow moves once a minute and the same minute looks the same
local function rnd(seed)
  local s = seed % 2147483647
  if s <= 0 then s = s + 2147483646 end
  return function(n)
    s = (s * 16807) % 2147483647
    return s % n
  end
end

-- Snow globe: a glass globe holding a tree and a snowman, snow that resettles every minute, and
-- the time cut out of the wooden base
function F.globe(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local b = P.new(64, 68)
  local gx, gy, r = 32, 29, 27
  P.circle(b, gx, gy, r); P.circle(b, gx, gy, r - 1)
  for x = gx - 23, gx + 23 do                        -- the snowy ground: a gentle hill
    local y = 44 + math.floor(2 * math.cos((x - gx) / 9) + 0.5)
    P.set(b, x, y)
  end
  for i = 0, 22 do                                   -- the tree: a stepped triangle, three tiers
    local y = 15 + i
    local half = (i % 8) // 2 + i // 3
    P.fill(b, 23 - half, y, 2 * half + 1, 1)
  end
  P.fill(b, 22, 38, 3, 4)                            -- its trunk
  for _, o in ipairs({ { 23, 21 }, { 21, 26 }, { 26, 27 }, { 19, 32 }, { 24, 33 }, { 28, 35 }, { 17, 36 } }) do
    P.set(b, o[1], o[2], false)                      -- ornaments: holes in the ink
  end
  P.set(b, 23, 11); P.fill(b, 22, 12, 3, 1); P.set(b, 23, 13); P.set(b, 21, 11); P.set(b, 25, 11)   -- the star
  P.circle(b, 41, 38, 5)                             -- the snowman: body, head, eyes, hat, a scarf
  P.circle(b, 41, 29, 4)
  P.set(b, 40, 28); P.set(b, 42, 28); P.set(b, 41, 30)
  P.fill(b, 38, 24, 7, 1); P.fill(b, 39, 20, 5, 4)
  P.fill(b, 37, 33, 9, 1); P.fill(b, 44, 34, 1, 3)
  P.set(b, 41, 36); P.set(b, 41, 39)
  local roll = rnd(h * 60 + mi + 7)
  local n = 0
  for _ = 1, 80 do                                   -- snowflakes inside the glass, off the tree
    if n >= 16 then break end
    local x, y = gx - 22 + roll(45), gy - 22 + roll(36)
    local dx, dy = x - gx, y - gy
    if dx * dx + dy * dy < (r - 4) * (r - 4) and not P.get(b, x, y) and not P.get(b, x - 1, y)
       and not P.get(b, x + 1, y) and not P.get(b, x, y - 1) and not P.get(b, x, y + 1) then
      if roll(3) == 0 then P.set(b, x, y - 1); P.set(b, x - 1, y); P.set(b, x + 1, y); P.set(b, x, y + 1)
      else P.set(b, x, y) end
      n = n + 1
    end
  end
  for i = 0, 11 do                                   -- the base: a trapezoid, the time cut out of it
    local inset = 8 - (i * 2) // 3
    P.fill(b, inset, 56 + i, 64 - 2 * inset, 1)
  end
  P.fill(b, 14, 54, 36, 2)
  local keys = P.glyphs(string.format('%02d:%02d', h, mi))
  local tx = 32 - P.width(keys) // 2
  for _, k in ipairs(keys) do
    local nb = P.new(6, 7)
    P.text(nb, 0, 0, { k })
    for y = 0, 6 do for x = 0, 5 do if P.get(nb, x, y) then P.set(b, tx + x, 58 + y, false) end end end
    tx = tx + P.width({ k }) + 1
  end
  return fat(g, b, cx, cy, bw, bh)
end

-- Sweater: a knitted holiday jumper: zigzag rib, a row of snowflakes, the time in cross-stitch,
-- two reindeer and a tree
local FLAKE = { '0010100', '1001001', '0101010', '0011100', '0101010', '1001001', '0010100' }
local DEER = {                                       -- facing right, 14 x 12
  '00000000101000', '00000000011010', '00000000001100', '00000000001110', '00000000001111',
  '00000000011000', '11111111110000', '01111111110000', '01111111110000', '01100000011000',
  '01010000010100', '01010000010100' }
local function stamp(b, rows, x0, y0, flip)
  for r, row in ipairs(rows) do
    for c = 1, #row do
      if row:sub(c, c) == '1' then P.set(b, flip and (x0 + #row - c) or (x0 + c - 1), y0 + r - 1) end
    end
  end
end
local function zigzag(b, y, w)
  for x = 0, w - 1 do
    local k = x % 6
    local d = k < 3 and k or 6 - k
    P.set(b, x, y + d); P.set(b, x, y + d + 1)
  end
end
function F.sweater(g, cx, cy, bw, bh, t)
  local h, mi = hm(t)
  local W = 84
  local b = P.new(W, 70)
  zigzag(b, 0, W)
  for i = 0, 5 do stamp(b, FLAKE, 3 + i * 14, 7) end
  P.fill(b, 0, 17, W, 26)                            -- a solid knit band, the time knitted in white:
  local keys = P.glyphs(string.format('%02d:%02d', h, mi))  -- each stitch 3 wide, rows apart
  local cols = P.width(keys)
  local x0 = (W - cols * 3) // 2
  local nb = P.new(cols, 7)
  P.text(nb, 0, 0, keys)
  for y = 0, 6 do for x = 0, cols - 1 do
    if P.get(nb, x, y) then P.fill(b, x0 + x * 3, 20 + y * 3, 3, 2, false) end
  end end
  stamp(b, DEER, 10, 46, false)
  stamp(b, DEER, W - 24, 46, true)
  for i = 0, 8 do P.fill(b, 42 - i // 2 - (i % 2), 47 + i, 2 * (i // 2 + i % 2) + 1, 1) end   -- a tree
  P.fill(b, 41, 56, 3, 2)
  zigzag(b, 62, W)
  return fat(g, b, cx, cy, bw, bh)
end

------------------------------------------------------------------ registry
F.list = {
  { id = 'analog',   name = 'Analog',   kind = 'Classic' },
  { id = 'roman',    name = 'Roman',    kind = 'Classic' },
  { id = 'station',  name = 'Station',  kind = 'Classic' },
  { id = 'words',    name = 'Words',    kind = 'Modern' },
  { id = 'digits',   name = 'Digits',   kind = 'Modern' },
  { id = 'stack',    name = 'Stack',    kind = 'Modern' },
  { id = 'bars',     name = 'Bars',     kind = 'Modern' },
  { id = 'dots',     name = 'Dots',     kind = 'Modern' },
  { id = 'pixel',    name = 'Pixel',    kind = '8-bit' },
  { id = 'handheld', name = 'Handheld', kind = '8-bit' },
  { id = 'quest',    name = 'Quest',    kind = '8-bit' },
  { id = 'neon',     name = 'Neon',     kind = 'Cyberpunk' },
  { id = 'glitch',   name = 'Glitch',   kind = 'Cyberpunk' },
  { id = 'hud',      name = 'HUD',      kind = 'Cyberpunk' },
  { id = 'globe',    name = 'Snow globe', kind = 'Holiday' },
  { id = 'sweater',  name = 'Sweater',  kind = 'Holiday' },
}
F.known = {}
for _, f in ipairs(F.list) do F.known[f.id] = true end

function F.next(id)
  for i, f in ipairs(F.list) do if f.id == id then return F.list[i % #F.list + 1].id end end
  return 'analog'
end

function F.draw(id, g, cx, cy, bw, bh, t)
  local fn = F[id] or F.analog
  fn(g, cx, cy, bw, bh, t)
end

return F
