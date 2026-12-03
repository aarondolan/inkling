-- Inkling: 8-bit drawing. A bitmap of fat pixels, drawn as as few filled boxes as possible
-- (the host draws ~1024 commands a screen: runs per row, then identical runs on following rows
-- merged into one box), and a 5x7 pixel font.

local P = {}

function P.new(w, h)
  local rows = {}
  for r = 1, h do rows[r] = {} end
  return { w = w, h = h, rows = rows }
end

function P.set(b, x, y, on)
  if x >= 0 and y >= 0 and x < b.w and y < b.h then b.rows[y + 1][x + 1] = (on ~= false) or nil end
end
function P.get(b, x, y)
  if x < 0 or y < 0 or x >= b.w or y >= b.h then return false end
  return b.rows[y + 1][x + 1] == true
end
function P.fill(b, x, y, w, h, on)
  for yy = y, y + h - 1 do for xx = x, x + w - 1 do P.set(b, xx, yy, on) end end
end
function P.frame(b, x, y, w, h, t)
  t = t or 1
  P.fill(b, x, y, w, t); P.fill(b, x, y + h - t, w, t)
  P.fill(b, x, y, t, h); P.fill(b, x + w - t, y, t, h)
end
-- a frame with stepped (pixel-rounded) corners: t thick, the corner cut `cut` pixels in
function P.rframe(b, x, y, w, h, t, cut)
  t, cut = t or 1, cut or 2
  P.fill(b, x + cut, y, w - 2 * cut, t); P.fill(b, x + cut, y + h - t, w - 2 * cut, t)
  P.fill(b, x, y + cut, t, h - 2 * cut); P.fill(b, x + w - t, y + cut, t, h - 2 * cut)
  for i = 1, cut - 1 do
    P.fill(b, x + cut - i, y + i, t, t);             P.fill(b, x + w - cut + i - t, y + i, t, t)
    P.fill(b, x + cut - i, y + h - i - t, t, t);     P.fill(b, x + w - cut + i - t, y + h - i - t, t, t)
  end
end
-- a pixel circle outline (midpoint), radius r
function P.circle(b, cx, cy, r)
  local x, y, d = r, 0, 1 - r
  while x >= y do
    for _, p in ipairs({ { x, y }, { y, x }, { -y, x }, { -x, y }, { -x, -y }, { -y, -x }, { y, -x }, { x, -y } }) do
      P.set(b, cx + p[1], cy + p[2])
    end
    y = y + 1
    if d < 0 then d = d + 2 * y + 1 else x = x - 1; d = d + 2 * (y - x) + 1 end
  end
end
function P.disc(b, cx, cy, r, on)
  for yy = -r, r do for xx = -r, r do
    if xx * xx + yy * yy <= r * r + r then P.set(b, cx + xx, cy + yy, on) end
  end end
end
function P.line(b, x1, y1, x2, y2, on)
  local dx, dy = math.abs(x2 - x1), -math.abs(y2 - y1)
  local sx, sy = x1 < x2 and 1 or -1, y1 < y2 and 1 or -1
  local err = dx + dy
  for _ = 1, 400 do
    P.set(b, x1, y1, on)
    if x1 == x2 and y1 == y2 then return end
    local e2 = 2 * err
    if e2 >= dy then err = err + dy; x1 = x1 + sx end
    if e2 <= dx then err = err + dx; y1 = y1 + sy end
  end
end

-- boxes for the lit pixels: { {x, y, w, h}, ... } in pixel units
function P.boxes(b)
  local out, open = {}, {}                -- open[x0 .. ':' .. x1] = box still growing downwards
  for r = 1, b.h + 1 do
    local row, seen = b.rows[r], {}
    if row then
      local c = 1
      while c <= b.w do
        if row[c] then
          local c0 = c
          while c <= b.w and row[c] do c = c + 1 end
          local key = c0 .. ':' .. c
          local bx = open[key]
          if bx and bx[2] + bx[4] == r - 1 then bx[4] = bx[4] + 1
          else bx = { c0 - 1, r - 1, c - c0, 1 }; out[#out + 1] = bx; open[key] = bx end
          seen[key] = true
        else
          c = c + 1
        end
      end
    end
    for k in pairs(open) do if not seen[k] then open[k] = nil end end
  end
  return out
end

function P.draw(g, b, x0, y0, px)
  local bx = P.boxes(b)
  for _, r in ipairs(bx) do g:rect(x0 + r[1] * px, y0 + r[2] * px, r[3] * px, r[4] * px, { fill = true }) end
  return #bx
end

------------------------------------------------------------------ 5x7 font
local G = {
  A = '01110 10001 10001 11111 10001 10001 10001', B = '11110 10001 10001 11110 10001 10001 11110',
  C = '01110 10001 10000 10000 10000 10001 01110', D = '11110 10001 10001 10001 10001 10001 11110',
  E = '11111 10000 10000 11110 10000 10000 11111', F = '11111 10000 10000 11110 10000 10000 10000',
  G = '01110 10001 10000 10111 10001 10001 01111', H = '10001 10001 10001 11111 10001 10001 10001',
  I = '01110 00100 00100 00100 00100 00100 01110', J = '00111 00010 00010 00010 00010 10010 01100',
  K = '10001 10010 10100 11000 10100 10010 10001', L = '10000 10000 10000 10000 10000 10000 11111',
  M = '10001 11011 10101 10101 10001 10001 10001', N = '10001 11001 10101 10011 10001 10001 10001',
  O = '01110 10001 10001 10001 10001 10001 01110', P = '11110 10001 10001 11110 10000 10000 10000',
  Q = '01110 10001 10001 10001 10101 10010 01101', R = '11110 10001 10001 11110 10100 10010 10001',
  S = '01111 10000 10000 01110 00001 00001 11110', T = '11111 00100 00100 00100 00100 00100 00100',
  U = '10001 10001 10001 10001 10001 10001 01110', V = '10001 10001 10001 10001 10001 01010 00100',
  W = '10001 10001 10001 10101 10101 10101 01010', X = '10001 10001 01010 00100 01010 10001 10001',
  Y = '10001 10001 01010 00100 00100 00100 00100', Z = '11111 00001 00010 00100 01000 10000 11111',
  ['0'] = '01110 10001 10011 10101 11001 10001 01110', ['1'] = '00100 01100 00100 00100 00100 00100 01110',
  ['2'] = '01110 10001 00001 00010 00100 01000 11111', ['3'] = '11111 00010 00100 00010 00001 10001 01110',
  ['4'] = '00010 00110 01010 10010 11111 00010 00010', ['5'] = '11111 10000 11110 00001 00001 10001 01110',
  ['6'] = '00110 01000 10000 11110 10001 10001 01110', ['7'] = '11111 00001 00010 00100 01000 01000 01000',
  ['8'] = '01110 10001 10001 01110 10001 10001 01110', ['9'] = '01110 10001 10001 01111 00001 00010 01100',
  [' '] = '000 000 000 000 000 000 000',               ['.'] = '0 0 0 0 0 0 1',
  [','] = '00 00 00 00 00 01 10',                      ["'"] = '1 1 0 0 0 0 0',
  [':'] = '0 0 1 0 1 0 0',                             ['-'] = '000 000 000 111 000 000 000',
  ['!'] = '1 1 1 1 1 0 1',                             ['?'] = '01110 10001 00001 00010 00100 00000 00100',
  ['&'] = '01100 10010 10100 01000 10101 10010 01101', ['('] = '01 10 10 10 10 10 01',
  [')'] = '10 01 01 01 01 01 10',                      ['/'] = '00001 00010 00010 00100 01000 01000 10000',
  ['+'] = '00000 00100 00100 11111 00100 00100 00000', ['#'] = '01010 11111 01010 01010 01010 11111 01010',
}
local GLYPH = {}
for ch, s in pairs(G) do
  local rows = {}
  for r in s:gmatch('%S+') do rows[#rows + 1] = r end
  GLYPH[ch] = rows
end
-- accented Latin letters -> plain (the common ones in song titles)
local FOLD = { ['á'] = 'A', ['à'] = 'A', ['â'] = 'A', ['ä'] = 'A', ['ã'] = 'A', ['å'] = 'A', ['é'] = 'E',
  ['è'] = 'E', ['ê'] = 'E', ['ë'] = 'E', ['í'] = 'I', ['ì'] = 'I', ['î'] = 'I', ['ï'] = 'I', ['ó'] = 'O',
  ['ò'] = 'O', ['ô'] = 'O', ['ö'] = 'O', ['õ'] = 'O', ['ø'] = 'O', ['ú'] = 'U', ['ù'] = 'U', ['û'] = 'U',
  ['ü'] = 'U', ['ñ'] = 'N', ['ç'] = 'C', ['ß'] = 'S', ['’'] = "'", ['‘'] = "'", ['“'] = "'", ['”'] = "'",
  ['"'] = "'", ['–'] = '-', ['—'] = '-', ['…'] = '.', ['_'] = '-', [';'] = ',', ['*'] = '+' }

-- s -> list of glyph keys, or nil if it has letters the font can't show (then use the device font)
function P.glyphs(s)
  local out = {}
  for _, cp in utf8.codes(s or '') do
    local ch = utf8.char(cp)
    local k = FOLD[ch] or ch:upper()
    if k == '…' then k = '.' end
    if not GLYPH[k] then
      if cp < 32 then k = ' ' else return nil end
    end
    out[#out + 1] = k
  end
  return out
end

function P.width(keys)
  local n = 0
  for _, k in ipairs(keys) do n = n + #GLYPH[k][1] + 1 end
  return math.max(0, n - 1)
end

-- fit keys into maxw pixel columns, ending with '..' if cut
function P.fit(keys, maxw)
  if P.width(keys) <= maxw then return keys end
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k end
  while #out > 0 and P.width(out) + 4 > maxw do out[#out] = nil end
  while out[#out] == ' ' do out[#out] = nil end
  out[#out + 1] = '.'; out[#out + 1] = '.'
  return out
end

-- split keys into lines of at most maxw columns at spaces (at most `max` lines, the last cut)
function P.wrap(keys, maxw, max)
  local words, cur = {}, {}
  for _, k in ipairs(keys) do
    if k == ' ' then if #cur > 0 then words[#words + 1] = cur; cur = {} end
    else cur[#cur + 1] = k end
  end
  if #cur > 0 then words[#words + 1] = cur end
  local lines, line = {}, {}
  for i, wd in ipairs(words) do
    local cand = {}
    for _, k in ipairs(line) do cand[#cand + 1] = k end
    if #cand > 0 then cand[#cand + 1] = ' ' end
    for _, k in ipairs(wd) do cand[#cand + 1] = k end
    if P.width(cand) <= maxw or #line == 0 then line = cand
    else
      lines[#lines + 1] = line
      if #lines == max then                           -- out of lines: the rest goes on the last one
        local rest = lines[#lines]
        for j = i, #words do rest[#rest + 1] = ' '; for _, k in ipairs(words[j]) do rest[#rest + 1] = k end end
        lines[#lines] = P.fit(rest, maxw)
        return lines
      end
      line = {}
      for _, k in ipairs(wd) do line[#line + 1] = k end
    end
  end
  if #line > 0 then lines[#lines + 1] = P.fit(line, maxw) end
  return lines
end

-- draw glyph keys into bitmap b at x, y (pixel units); returns the x after the text
function P.text(b, x, y, keys)
  for _, k in ipairs(keys) do
    local rows = GLYPH[k]
    for r = 1, 7 do
      local row = rows[r]
      for c = 1, #row do if row:sub(c, c) == '1' then P.set(b, x + c - 1, y + r - 1) end end
    end
    x = x + #rows[1] + 1
  end
  return x
end

return P
