-- Inkling: the Music screen, an 8-bit music player in one of six skins (like the clock faces):
-- a portable cassette player, a boombox, a turntable, a hi-fi receiver, and for the holidays a
-- music box and an arched cabinet radio. Each player is one
-- bitmap of fat pixels (pix.lua) drawn as merged boxes; the title goes on top in finer pixels.
-- Every skin uses the same 72 x 110 canvas and says where its keys, volume and title go, so the
-- screen around it (tap areas, title, length, notes) is shared.
--
-- Cassette: piano keys on the top edge are the transport (the key for the current state is
-- pressed in), the wheel on the right is the volume, the counter runs while the tape plays and
-- the reels trade tape as the song goes on.

local C = require('cal')
local P = require('pix')
local MD = require('media')
local D = {}

local CW, CH = 72, 110                              -- the player, in fat pixels
local KEYS = {                                      -- x in fat pixels; action; icon
  { x = 6,  act = 'prev',  icon = 'rew' },
  { x = 22, act = 'play',  icon = 'play' },
  { x = 38, act = 'next',  icon = 'ff' },
  { x = 54, act = 'pause', icon = 'pause' },
}
local KW = 13

local function icon(b, kind, x, y, on)              -- 7x4 icons, x/y = top-left
  local function tri(x0, dir)                       -- a 3-wide, 5-tall triangle pointing dir
    for i = 0, 2 do
      local c = dir > 0 and (x0 + i) or (x0 + 2 - i)
      P.fill(b, c, y - 1 + i, 1, 5 - 2 * i, on)
    end
  end
  if kind == 'play' then tri(x + 2, 1)
  elseif kind == 'pause' then P.fill(b, x + 2, y - 1, 1, 5, on); P.fill(b, x + 4, y - 1, 1, 5, on)
  elseif kind == 'ff' then tri(x + 1, 1); tri(x + 4, 1)
  elseif kind == 'rew' then tri(x, -1); tri(x + 3, -1)
  end
end

local function key(b, k, pressed)
  if pressed then                                   -- pushed down into the body: short and inked
    P.fill(b, k.x, 3, KW, 7)
    icon(b, k.icon, k.x + 3, 5, false)
  else
    P.frame(b, k.x, 0, KW, 9)
    P.fill(b, k.x + 1, 7, KW - 2, 1)                -- a lip: the key stands proud of the body
    icon(b, k.icon, k.x + 3, 3, true)
  end
end

local function reel(b, cx, cy, pack, angle)
  if pack > 3 then P.circle(b, cx, cy, pack) end   -- the wound tape
  P.circle(b, cx, cy, 3)                            -- the hub
  for i = 0, 2 do                                   -- three teeth, turned a little each redraw
    local a = angle + i * 2 * math.pi / 3
    P.set(b, cx + math.floor(math.cos(a) * 2 + 0.5), cy + math.floor(math.sin(a) * 2 + 0.5))
  end
end

-- the whole player as a bitmap; st = media state, now = seconds
function D.player(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  local playing = has and st.playing
  for _, k in ipairs(KEYS) do
    key(b, k, (k.act == 'play' and playing) or (k.act == 'pause' and has and not playing))
  end
  P.rframe(b, 0, 8, CW, 90, 2, 3)                   -- the body

  P.frame(b, 5, 16, 52, 48); P.frame(b, 7, 18, 48, 44)  -- the tape window, double edged
  if has then                                       -- a tape in the window
    P.rframe(b, 9, 20, 44, 40, 1, 2)
    P.frame(b, 11, 22, 40, 16)                      -- its label (the title goes on top, finer)
    local p = MD.progress(st, now)
    local spin = math.floor(MD.elapsed(st, now) / 2) * 0.7
    reel(b, 21, 48, 3 + math.floor(5 * (1 - p) + 0.5), spin)
    reel(b, 41, 48, 3 + math.floor(5 * p + 0.5), spin + 1)
    P.line(b, 17, 59, 20, 56); P.line(b, 20, 56, 42, 56); P.line(b, 42, 56, 45, 59)  -- head opening
    P.set(b, 25, 58); P.set(b, 37, 58)
    P.set(b, 11, 40); P.set(b, 50, 40); P.set(b, 11, 57); P.set(b, 50, 57)          -- screws
  end

  -- volume: level ticks and a notched wheel that seems to turn with the level
  local vol = st.volume or 0
  local lit = math.floor(vol * 9 + 0.5)
  for i = 0, 8 do
    local y = 58 - i * 4
    if i < lit then P.fill(b, 59, y, 2, 2) else P.set(b, 60, y + 1) end
  end
  P.rframe(b, 62, 17, 7, 44, 1, 1)
  local shift = math.floor(vol * 9) % 3
  for y = 19 + shift, 58, 3 do P.fill(b, 63, y, 5, 1) end

  -- the counter: elapsed in a box (the length goes beside it, finer: see D.screen)
  P.frame(b, 5, 67, 37, 13)
  local e = has and MD.elapsed(st, now) or 0
  local c = MD.mmss(e)
  if #c < 5 then c = '0' .. c end
  P.text(b, 8, 70, P.glyphs(c))

  P.frame(b, 5, 83, 62, 4)                          -- progress
  local pw = has and math.floor(60 * MD.progress(st, now) + 0.5) or 0
  if pw > 0 then P.fill(b, 6, 84, pw, 2) end

  local brand = P.glyphs('INKLING')
  P.text(b, 66 - P.width(brand), 89, brand)
  P.fill(b, 5, 90, 14, 1); P.fill(b, 5, 92, 14, 1); P.fill(b, 5, 94, 14, 1)    -- stripes

  -- volume keys under the player
  P.rframe(b, 0, 100, 34, 10, 1, 2); P.text(b, 6, 101, P.glyphs('VOL-'))
  P.rframe(b, 38, 100, 34, 10, 1, 2); P.text(b, 44, 101, P.glyphs('VOL+'))
  return b
end

------------------------------------------------------------------ shared parts
local function volkeys(b)                           -- VOL- / VOL+ under every player
  P.rframe(b, 0, 100, 34, 10, 1, 2); P.text(b, 6, 101, P.glyphs('VOL-'))
  P.rframe(b, 38, 100, 34, 10, 1, 2); P.text(b, 44, 101, P.glyphs('VOL+'))
end

local function counter(b, st, now, x, y)            -- elapsed time in a 37 x 13 box
  P.frame(b, x, y, 37, 13)
  local c = MD.mmss(MD.has_track(st) and MD.elapsed(st, now) or 0)
  if #c < 5 then c = '0' .. c end
  P.text(b, x + 3, y + 3, P.glyphs(c))
end

-- a key set into the body: raised (outline, a lip along the bottom) or pushed in (solid)
local function button(b, x, y, w, h, kind, pressed)
  local ix, iy = x + (w - 7) // 2, y + (h - 1) // 2 - 1
  if pressed then
    P.fill(b, x, y + 1, w, h - 1)
    icon(b, kind, ix, iy + 1, false)
  else
    P.rframe(b, x, y, w, h, 1, 1)
    P.fill(b, x + 1, y + h - 2, w - 2, 1)
    icon(b, kind, ix, iy, true)
  end
end

local TRANSPORT = { { act = 'prev', icon = 'rew' }, { act = 'play', icon = 'play' },
                    { act = 'next', icon = 'ff' }, { act = 'pause', icon = 'pause' } }

-- a row of transport keys at xs (x of each), y, w x h; returns their tap areas
local function transport(b, st, xs, y, w, h)
  local has = MD.has_track(st)
  local taps = {}
  for i, k in ipairs(TRANSPORT) do
    local down = (k.act == 'play' and has and st.playing) or (k.act == 'pause' and has and not st.playing)
    button(b, xs[i], y, w, h, k.icon, down)
    taps[#taps + 1] = { xs[i], y - 1, w, h + 2, k.act }
  end
  return taps
end

local function vol_of(st) return st.volume or 0.5 end

------------------------------------------------------------------ the skins
-- each returns bitmap, spec: spec.taps = { {x, y, w, h, item}, ... } and spec.label = {x, y, w, h,
-- lines} (where the title goes), spec.length = {x, cy, prefix?} (the song's length, beside the
-- counter, after 'OF ' or the given prefix);
-- all in fat pixels from the player's top-left
local SK = {}

SK.cassette = function(st, now)
  local taps = {}
  for _, k in ipairs(KEYS) do taps[#taps + 1] = { k.x, -7, KW, 17, k.act } end
  taps[#taps + 1] = { 58, 16, 14, 22, 'vol_up' }
  taps[#taps + 1] = { 58, 38, 14, 23, 'vol_down' }
  return D.player(st, now), { taps = taps, label = { 12, 23, 38, 14, 2 }, length = { 45, 73 } }
end

-- Boombox: a handle, two speaker cones that pump while it plays, a cassette door in the
-- middle, a display strip for the title, chunky keys and a tuning dial that is the progress
SK.boombox = function(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  local p = has and MD.progress(st, now) or 0
  local beat = (has and st.playing) and (math.floor(MD.elapsed(st, now) / 5) % 2) or 0
  P.rframe(b, 18, 0, 36, 10, 2, 3)                  -- the handle
  P.rframe(b, 0, 8, CW, 90, 2, 3)                   -- the body
  P.frame(b, 4, 12, 64, 12)                         -- the display strip (title on top)
  for _, cx in ipairs({ 15, 57 }) do                -- speakers
    P.circle(b, cx, 41, 10); P.circle(b, cx, 41, 9)
    P.circle(b, cx, 41, 6 - beat)
    P.disc(b, cx, 41, 2)
  end
  P.rframe(b, 27, 28, 18, 24, 1, 2)                 -- the cassette door
  P.frame(b, 29, 33, 14, 9)
  if has then
    for i, cx in ipairs({ 32, 40 }) do
      local r = 1 + math.floor(2 * (i == 1 and (1 - p) or p) + 0.5)
      P.circle(b, cx, 37, r)
    end
  end
  P.fill(b, 29, 45, 14, 1); P.fill(b, 29, 47, 14, 1)
  local lit = math.floor((st.volume or 0) * 9 + 0.5)   -- volume: a row of ticks under the door
  for i = 0, 8 do
    if i < lit then P.fill(b, 28 + i * 2, 54, 1, 2) else P.set(b, 28 + i * 2, 55) end
  end
  local taps = transport(b, st, { 6, 22, 38, 54 }, 58, 13, 10)
  counter(b, st, now, 5, 71)
  P.frame(b, 5, 86, 62, 9)                          -- the tuning dial: its needle is the progress
  for x = 8, 64, 4 do P.set(b, x, 87) end
  for x = 8, 64, 16 do P.set(b, x, 88) end
  if has then P.fill(b, 7 + math.floor(p * 57 + 0.5), 88, 1, 6) end
  volkeys(b)
  taps[#taps + 1] = { 5, 31, 21, 21, 'vol_down' }    -- the speakers turn it down / up
  taps[#taps + 1] = { 47, 31, 21, 21, 'vol_up' }
  return b, { taps = taps, label = { 5, 13, 62, 10, 1 }, length = { 45, 77 } }
end

-- where the stylus sits for progress p: the point at radius 20 -> 8 from the record's centre
-- that is one arm's length from the pivot (two circles meeting; the lower point)
local REC, PIV, ARM = { 28, 32 }, { 60, 12 }, 32
function D.stylus(p)
  local r = 20 - 12 * math.max(0, math.min(1, p))
  local dx, dy = PIV[1] - REC[1], PIV[2] - REC[2]
  local d = math.sqrt(dx * dx + dy * dy)
  local a = (r * r - ARM * ARM + d * d) / (2 * d)
  local h = math.sqrt(math.max(0, r * r - a * a))
  local mx, my = REC[1] + a * dx / d, REC[2] + a * dy / d
  local x1, y1 = mx + h * dy / d, my - h * dx / d
  local x2, y2 = mx - h * dy / d, my + h * dx / d
  if y2 > y1 then x1, y1 = x2, y2 end
  return math.floor(x1 + 0.5), math.floor(y1 + 0.5)
end

-- Turntable, from above: the record turns a little each redraw, the tonearm moves in as the
-- song plays, the pitch slider is the volume
SK.turntable = function(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  P.rframe(b, 0, 4, CW, 95, 2, 3)                   -- the plinth
  local cx, cy = REC[1], REC[2]
  P.circle(b, cx, cy, 23)                           -- the platter's rim
  if has then                                       -- a record: black, with grooves and a label
    P.disc(b, cx, cy, 21)
    P.circle(b, cx, cy, 17, false); P.circle(b, cx, cy, 13, false)
    local a = MD.elapsed(st, now) / 5 * 0.9         -- the shine on the vinyl turns with it
    P.line(b, cx + math.floor(math.cos(a) * 10 + 0.5), cy + math.floor(math.sin(a) * 10 + 0.5),
           cx + math.floor(math.cos(a) * 20 + 0.5), cy + math.floor(math.sin(a) * 20 + 0.5), false)
    P.disc(b, cx, cy, 8, false)
    P.circle(b, cx, cy, 8)
  end
  P.disc(b, cx, cy, 1)                              -- the spindle
  P.circle(b, PIV[1], PIV[2], 5); P.disc(b, PIV[1], PIV[2], 2)   -- the arm's pivot
  P.frame(b, 55, 40, 6, 3)                          -- its rest
  local ex, ey = 58, 39
  if has then ex, ey = D.stylus(MD.progress(st, now)) end
  P.line(b, PIV[1], PIV[2], ex, ey); P.line(b, PIV[1] + 1, PIV[2], ex + 1, ey)
  P.fill(b, ex - 1, ey - 1, 3, 4)                   -- the headshell
  P.frame(b, 65, 22, 3, 34)                         -- pitch slider = volume
  for y = 24, 54, 6 do P.set(b, 69, y) end
  local ky = 52 - math.floor(vol_of(st) * 29 + 0.5)
  P.fill(b, 63, ky, 7, 3)
  P.frame(b, 4, 58, 64, 12)                         -- the title strip
  local taps = transport(b, st, { 6, 22, 38, 54 }, 72, 13, 10)
  counter(b, st, now, 5, 84)
  volkeys(b)
  taps[#taps + 1] = { 61, 20, 10, 18, 'vol_up' }
  taps[#taps + 1] = { 61, 38, 10, 20, 'vol_down' }
  return b, { taps = taps, label = { 5, 59, 62, 10, 1 }, length = { 45, 90 } }
end

-- Hi-Fi: a stereo receiver with a display panel, two VU meters that move while it plays, a
-- row of keys and a volume knob
local function vu(b, x, y, level, ch)
  P.frame(b, x, y, 31, 22)
  local px, py = x + 15, y + 20
  for i = 0, 6 do                                   -- the scale, along an arc; the top end heavier
    local a = math.rad(150 - 20 * i)
    local tx, ty = px + math.cos(a) * 15, py - math.sin(a) * 15
    P.set(b, math.floor(tx + 0.5), math.floor(ty + 0.5))
    if i >= 5 then P.set(b, math.floor(px + math.cos(a) * 14 + 0.5), math.floor(py - math.sin(a) * 14 + 0.5)) end
  end
  local a = math.rad(150 - 120 * math.max(0, math.min(1, level)))
  P.line(b, px, py, px + math.floor(math.cos(a) * 13 + 0.5), py - math.floor(math.sin(a) * 13 + 0.5))
  P.fill(b, px - 1, py, 3, 1)
  P.text(b, x + 24, y + 13, P.glyphs(ch))      -- bottom right: the needle rests left
end

SK.hifi = function(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  P.rframe(b, 0, 6, CW, 92, 2, 2)                   -- the case
  P.frame(b, 4, 10, 64, 18); P.frame(b, 5, 11, 62, 16)   -- the display panel (title on top)
  counter(b, st, now, 4, 30)
  local v, e = vol_of(st), MD.elapsed(st, now)
  local on = has and st.playing
  vu(b, 4, 46, on and v * (0.55 + 0.45 * math.abs(math.sin(e * 1.3))) or 0, 'L')
  vu(b, 37, 46, on and v * (0.55 + 0.45 * math.abs(math.sin(e * 1.7 + 1))) or 0, 'R')
  local taps = transport(b, st, { 4, 17, 30, 43 }, 72, 11, 11)
  P.circle(b, 61, 78, 6); P.circle(b, 61, 78, 5)    -- the volume knob, its mark turned by the level
  local a = math.rad(225 - 270 * (st.volume or 0))
  P.line(b, 61, 78, 61 + math.floor(math.cos(a) * 4 + 0.5), 78 - math.floor(math.sin(a) * 4 + 0.5))
  P.frame(b, 4, 88, 64, 4)                          -- progress
  local pw = has and math.floor(62 * MD.progress(st, now) + 0.5) or 0
  if pw > 0 then P.fill(b, 5, 89, pw, 2) end
  volkeys(b)
  taps[#taps + 1] = { 54, 70, 7, 16, 'vol_down' }    -- left of the knob turns it down, right up
  taps[#taps + 1] = { 61, 70, 8, 16, 'vol_up' }
  return b, { taps = taps, label = { 6, 12, 60, 14, 2 }, length = { 44, 36 } }
end

------------------------------------------------------------------ holiday skins
-- Music box: the lid stands open with the title inside it, a snowflake turns on its spindle while
-- the song plays, the pinned drum rolls under the comb, and the winding key is the volume
local function flake(b, cx, cy, a)
  for k = 0, 5 do
    local ang = a + k * math.pi / 3
    local c, s = math.cos(ang), math.sin(ang)
    local ex, ey = cx + math.floor(c * 7 + 0.5), cy + math.floor(s * 7 + 0.5)
    P.line(b, cx, cy, ex, ey)
    local mx, my = cx + c * 4, cy + s * 4                 -- a little V on each arm
    for _, d in ipairs({ 1, -1 }) do
      local bang = ang + d * 0.8
      P.set(b, math.floor(mx + math.cos(bang) * 2 + 0.5), math.floor(my + math.sin(bang) * 2 + 0.5))
    end
  end
end

SK.musicbox = function(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  local on = has and st.playing
  local e = has and MD.elapsed(st, now) or 0
  P.rframe(b, 0, 0, CW, 27, 2, 3)                   -- the lid, open; the title goes inside it
  P.frame(b, 4, 4, 64, 19)
  P.fill(b, 6, 26, 4, 3); P.fill(b, 62, 26, 4, 3)   -- hinges
  P.rframe(b, 0, 28, CW, 70, 2, 3)                  -- the box
  P.frame(b, 4, 32, 48, 22)                         -- the recess: a snowflake on a spindle
  flake(b, 28, 42, on and (e * 0.6) or 0)
  P.fill(b, 27, 50, 3, 3)
  P.circle(b, 62, 37, 4); P.set(b, 62, 37)          -- the winding key: the volume
  P.fill(b, 61, 41, 3, 10)
  P.fill(b, 58, 48, 3, 1); P.fill(b, 58, 50, 3, 1)
  local lit = math.floor((st.volume or 0) * 9 + 0.5)
  for i = 0, 8 do
    if i < lit then P.fill(b, 6 + i * 5, 56, 3, 2) else P.set(b, 7 + i * 5, 57) end
  end
  P.frame(b, 4, 59, 64, 11)                         -- the comb over the pinned drum
  for x = 7, 64, 3 do P.fill(b, x, 60, 1, 3) end
  P.fill(b, 6, 63, 60, 1)
  local shift = math.floor(e) % 6
  for i = 0, 11 do                                  -- pins roll by as the song plays
    local x = 7 + ((i * 5 + shift) % 58)
    P.set(b, x, 65 + (i * 7) % 3)
  end
  local taps = transport(b, st, { 6, 22, 38, 54 }, 72, 13, 10)
  counter(b, st, now, 5, 83)
  P.frame(b, 45, 90, 22, 4)                         -- progress, beside the counter
  local pw = has and math.floor(20 * MD.progress(st, now) + 0.5) or 0
  if pw > 0 then P.fill(b, 46, 91, pw, 2) end
  volkeys(b)
  taps[#taps + 1] = { 56, 31, 13, 11, 'vol_up' }     -- the key's bow turns it up, its shaft down
  taps[#taps + 1] = { 56, 42, 13, 12, 'vol_down' }
  return b, { taps = taps, label = { 5, 5, 62, 17, 2 }, length = { 45, 86 } }
end

-- Radio: an arched cabinet radio with holly on top: the grille's slats light up with the music,
-- the title sits in the dial window and the needle under it is the progress
local function arch_top(cx, cy, r, x)                -- the y of an arch's top edge at column x
  local d = x - cx
  return cy - math.floor(math.sqrt(math.max(0, r * r - d * d)) + 0.5)
end

local function arch(b, cx, cy, r, x0, x1)           -- an arch's top edge, joined up where it is steep
  local px, py
  for x = x0, x1 do
    local y = arch_top(cx, cy, r, x)
    if px then P.line(b, px, py, x, y) end
    px, py = x, y
  end
end

SK.radio = function(st, now)
  local b = P.new(CW, CH)
  local has = MD.has_track(st)
  local on = has and st.playing
  local e = has and MD.elapsed(st, now) or 0
  for _, l in ipairs({ { 29, -1 }, { 43, 1 } }) do  -- holly: two pointed leaves and three berries
    local x0, d = l[1], l[2]
    P.fill(b, x0 - 4, 3, 9, 1); P.fill(b, x0 - 2, 2, 5, 1); P.fill(b, x0 - 2, 4, 5, 1)
    P.set(b, x0 - 5 * d, 2); P.set(b, x0 + 5 * d, 4); P.set(b, x0, 1); P.set(b, x0, 5)
  end
  P.disc(b, 34, 2, 1); P.disc(b, 38, 2, 1); P.disc(b, 36, 0, 1)
  arch(b, 36, 37, 30, 6, 66); arch(b, 36, 38, 30, 7, 65)    -- the cabinet: an arch on straight sides
  P.fill(b, 6, 37, 2, 60); P.fill(b, 64, 37, 2, 60); P.fill(b, 6, 95, 60, 2)
  arch(b, 36, 34, 20, 16, 56)                        -- the grille
  P.fill(b, 16, 34, 1, 12); P.fill(b, 56, 34, 1, 12); P.fill(b, 16, 46, 41, 1)
  local roll = (math.floor(e) // 3) % 2
  for x = 19, 54, 3 do                               -- slats; while it plays every other one fills
    local top = arch_top(36, 34, 20, x) + 2
    if on and (x // 3) % 2 == roll then P.fill(b, x, top, 2, 45 - top) else P.fill(b, x, top, 1, 45 - top) end
  end
  local lit = math.floor((st.volume or 0) * 9 + 0.5)    -- volume ticks under the grille
  for i = 0, 8 do
    if i < lit then P.fill(b, 27 + i * 2, 48, 1, 2) else P.set(b, 27 + i * 2, 49) end
  end
  counter(b, st, now, 9, 51)
  P.frame(b, 9, 66, 54, 12)                          -- the dial window: the title goes here
  P.frame(b, 9, 80, 54, 3)                           -- the needle under it: the progress
  if has then P.fill(b, 10 + math.floor(MD.progress(st, now) * 51 + 0.5), 79, 1, 5) end
  local taps = transport(b, st, { 9, 23, 37, 51 }, 85, 12, 9)
  volkeys(b)
  taps[#taps + 1] = { 16, 14, 20, 32, 'vol_down' }   -- the grille's left half turns it down, right up
  taps[#taps + 1] = { 36, 14, 21, 32, 'vol_up' }
  return b, { taps = taps, label = { 10, 67, 52, 10, 1 }, length = { 47, 57, '/' } }
end

D.SKINS = { { id = 'cassette', name = 'Cassette' }, { id = 'boombox', name = 'Boombox' },
            { id = 'turntable', name = 'Turntable' }, { id = 'hifi', name = 'Hi-Fi' },
            { id = 'musicbox', name = 'Music box' }, { id = 'radio', name = 'Radio' } }
D.skin = 'cassette'
function D.valid(id) return SK[id] ~= nil end
function D.next(id)
  for i, s in ipairs(D.SKINS) do
    if s.id == id then return D.SKINS[i % #D.SKINS + 1].id end
  end
  return D.SKINS[1].id
end
function D.name(id)
  for _, s in ipairs(D.SKINS) do if s.id == id then return s.name end end
  return D.SKINS[1].name
end
function D.build(id, st, now) return (SK[id] or SK.cassette)(st, now) end

------------------------------------------------------------------ the screen
-- the title in the pixel font (one or two lines), the artist under it
local function label(g, st, x, y, w, h, fpx, nlines)
  local cols = w // fpx
  local keys = P.glyphs(st.title or '')
  local used = 0
  if keys and #keys > 0 then
    local lines = P.wrap(keys, cols - 2, nlines)
    local b = P.new(cols, 9 * nlines - 1)
    for i, l in ipairs(lines) do P.text(b, 1, (i - 1) * 9, l) end
    P.draw(g, b, x, y + 2 * fpx, fpx)
    used = (#lines * 9) * fpx + 2 * fpx
  elseif st.title then                              -- letters the pixel font doesn't have
    g:text(x + 6, y + 4, C.fit(ctx.fonts.medium, st.title, w - 12), { font = ctx.fonts.medium })
    used = 32
  end
  if st.artist then
    g:text(x + 6, y + math.min(used + 2, h - 22), C.fit(ctx.fonts.small, st.artist, w - 12), { font = ctx.fonts.small })
  end
end

local function measure(f, s)
  local ok, wd = pcall(function() return f:measure(s) end)
  return (ok and type(wd) == 'number') and wd or #s * 10
end

-- draw the Music screen in skin `id` (default D.skin); returns tap areas, boxes. W, H = screen size
function D.screen(g, st, now, W, H, id)
  id = SK[id or D.skin] and (id or D.skin) or 'cassette'
  g:clear()
  local hits = {}
  local px = math.max(3, math.min(W // (CW + 8), (H - 110) // CH))
  local fpx = math.max(2, px // 2)
  local x0, y0 = (W - CW * px) // 2, 76
  local small = ctx.fonts.small
  g:text(40, 22, 'Back', { font = small })
  hits[#hits + 1] = { x = 0, y = 0, w = 150, h = 64, act = 'home' }
  local nm = D.name(id)                             -- the skin's name, top centre: tap for the next
  local nw = measure(small, nm)
  g:text((W - nw) // 2, 22, nm, { font = small })
  hits[#hits + 1] = { x = (W - nw) // 2 - 30, y = 0, w = nw + 60, h = 64, act = 'deck_skin' }
  if st.player then
    local s = C.fit(small, st.player, (W - nw) // 2 - 70)
    g:text(W - 40 - measure(small, s), 22, s, { font = small })
  end

  local b, spec = D.build(id, st, now)
  local n = P.draw(g, b, x0, y0, px)
  if MD.has_track(st) then
    local l = spec.label
    label(g, st, x0 + l[1] * px, y0 + l[2] * px, l[3] * px, l[4] * px, fpx, l[5])
    if st.duration and st.duration > 0 and spec.length then   -- the length, beside the counter
      local lb = P.new(24 * px // fpx, 7)
      P.text(lb, 0, 0, P.glyphs((spec.length[3] or 'OF ') .. MD.mmss(st.duration)))   -- [3]: a shorter prefix
      P.draw(g, lb, x0 + spec.length[1] * px, y0 + spec.length[2] * px - 3 * fpx, fpx)
    end
  end

  for _, t in ipairs(spec.taps) do                  -- generous tap areas around each control
    hits[#hits + 1] = { x = x0 + t[1] * px - 4, y = y0 + t[2] * px - 4, w = t[3] * px + 8, h = t[4] * px + 8,
                        act = 'media', item = t[5] }
  end
  hits[#hits + 1] = { x = x0, y = y0 + 99 * px, w = 34 * px, h = 12 * px, act = 'media', item = 'vol_down' }
  hits[#hits + 1] = { x = x0 + 38 * px, y = y0 + 99 * px, w = 34 * px, h = 12 * px, act = 'media', item = 'vol_up' }
  -- the rest of the player: nothing on a tap; a long press changes the skin (main.lua)
  hits[#hits + 1] = { x = x0, y = y0, w = CW * px, h = 98 * px, act = 'deck_body' }

  local note
  if st.available == false then note = 'Music needs the iPhone: ' .. tostring(st.why or 'not available')
  elseif st.available == nil then note = 'Connecting to your iPhone…'
  elseif not MD.has_track(st) then note = 'Nothing playing. Start music on your iPhone.'
  else note = st.note end
  if note then g:text(40, H - 44, note, { font = small }) end
  return hits, n
end

------------------------------------------------------------------ mini controls (the clock)
-- prev, play/pause, next as pixel icons, then the title; tap the title for the player.
-- y = top of the row (the text's top); returns nothing, adds to hits
function D.mini(g, hits, st, x, y, w)
  local b = P.new(34, 7)
  icon(b, 'rew', 1, 2, true)
  icon(b, st.playing and 'pause' or 'play', 14, 2, true)
  icon(b, 'ff', 27, 2, true)
  P.draw(g, b, x, y + 1, 3)
  local items = { 'prev', st.playing and 'pause' or 'play', 'next' }
  for i, it in ipairs(items) do                     -- 40 px apart, so a finger finds each one
    hits[#hits + 1] = { x = x + (i - 1) * 40 - 8, y = y - 14, w = 40, h = 36, act = 'media', item = it }
  end
  local tx = x + 120
  if w - 120 > 40 then
    local f = ctx.fonts.small
    local s = C.fit(f, st.title or st.artist or '', w - 120)
    g:text(tx, y, s, { font = f })
    hits[#hits + 1] = { x = tx - 10, y = y - 14, w = math.max(60, measure(f, s) + 26), h = 36, act = 'music' }
  end
end

return D
