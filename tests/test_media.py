"""Tests for src/media.lua (Apple Media Service parsing and state) and src/pix.lua (8-bit
bitmaps, merged boxes, the 5x7 font). Offline under lupa (Lua 5.4).
  python3 tests/test_media.py"""
import os, random, sys
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
lua = lua54.LuaRuntime(encoding='utf-8')
M = lua.execute(open(os.path.join(SRC, 'media.lua'), encoding='utf-8').read())
P = lua.execute(open(os.path.join(SRC, 'pix.lua'), encoding='utf-8').read())

fails, ran = [], [0]
def check(name, cond, info=''):
    ran[0] += 1
    print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '  -> ' + str(info)))
    if not cond: fails.append(name)
def lst(t): return [t[i] for i in range(1, len(t) + 1)] if t else []
def eu(e, a, v, f=0): return M.parse_eu(bytes([e, a, f]).decode('latin-1') + v)

# --- media
check('registration bytes', M.REG_PLAYER == '\x00\x00\x01\x02' and M.REG_TRACK == '\x02\x00\x01\x02\x03')
u = eu(2, 2, 'Song')
check('parse entity update', u.entity == 2 and u.attr == 2 and u.value == 'Song' and not u.truncated)
check('short / bad packets ignored', M.parse_eu('\x02\x02') is None and M.parse_eu('\x07\x00\x00x') is None)
st = M.new()
M.apply(st, eu(0, 1, '1,1.0,30.5'), 100)
check('playing state', st.playing and st.rate == 1 and st.elapsed == 30.5 and st.at == 100)
M.apply(st, eu(2, 3, '200.0'), 100)
check('elapsed moves with time', M.elapsed(st, 110) == 40.5, M.elapsed(st, 110))
check('elapsed stops at the end', M.elapsed(st, 10_000) == 200, M.elapsed(st, 10_000))
M.apply(st, eu(0, 1, '0,0.0,50'), 120)
check('paused: elapsed holds', not st.playing and M.elapsed(st, 500) == 50)
check('progress', abs(M.progress(st, 0) - 0.25) < 1e-9)
M.apply(st, eu(0, 1, '1,2.0,10'), 0)
check('rate 2 (fast-forward)', M.elapsed(st, 5) == 20)
M.apply(st, eu(0, 1, '1,,'), 0)
check('blank rate/elapsed tolerated', st.playing and st.rate == 1 and st.elapsed == 0)
check('no track yet', not M.has_track(st) and M.summary(st) is None)
M.apply(st, eu(2, 2, 'Here Comes the Sun'), 0); M.apply(st, eu(2, 0, 'The Beatles'), 0)
check('summary', M.summary(st) == 'Playing: Here Comes the Sun', M.summary(st))
M.apply(st, eu(2, 2, ''), 0)
check('empty title -> artist', M.summary(st) == 'Playing: The Beatles', M.summary(st))
M.apply(st, eu(2, 2, 'Café del Mar long ti', 1), 0)
check('truncated value gets an ellipsis', st.title.endswith('…'), st.title)
cut = M.new(); M.apply(cut, M.parse_eu(b'\x02\x02\x01Caf\xc3'), 0)   # cut inside a 2-byte letter
check('truncated mid-letter: no broken letter', cut.title == 'Caf…', cut.title)
M.apply(st, eu(0, 2, '0.75'), 0)
check('volume', st.volume == 0.75)
check('mm:ss', M.mmss(0) == '0:00' and M.mmss(65.9) == '1:05' and M.mmss(3600) == '60:00')
check('commands allowed before the phone says', M.can(st, 'next') and not M.can(st, 'eject'))
st.supported = M.parse_rc('\x02\x03\x04')
check('supported list respected', M.can(st, 'toggle') and M.can(st, 'next') and not M.can(st, 'play'))

# --- pix: merged boxes cover exactly the lit pixels, without overlap
random.seed(3)
ok = True
for _ in range(60):
    w, h = random.randint(1, 40), random.randint(1, 40)
    b = P.new(w, h)
    for y in range(h):
        for x in range(w):
            if random.random() < 0.45: P.set(b, x, y)
    for _ in range(3):                                   # some solid areas (frames, fills)
        P.fill(b, random.randint(0, w - 1), random.randint(0, h - 1), random.randint(1, 10), random.randint(1, 10))
    cover = {}
    for bx in lst(P.boxes(b)):
        x0, y0, bw, bh = lst(bx)
        for yy in range(y0, y0 + bh):
            for xx in range(x0, x0 + bw):
                cover[(xx, yy)] = cover.get((xx, yy), 0) + 1
    lit = {(x, y) for y in range(h) for x in range(w) if P.get(b, x, y)}
    if set(cover) != lit or any(v != 1 for v in cover.values()): ok = False; break
check('boxes == lit pixels, no overlap (60 random bitmaps)', ok)
b = P.new(20, 20); P.frame(b, 0, 0, 20, 20)
check('a frame is 4 boxes', len(lst(P.boxes(b))) == 4, len(lst(P.boxes(b))))
check('set outside is ignored', P.set(b, -1, 99) is None and not P.get(b, 50, 50))

# --- pix font
check('glyphs fold case and accents', lst(P.glyphs('Café!')) == ['C', 'A', 'F', 'E', '!'])
check('unknown letters -> nil (device font)', P.glyphs('夜に') is None)
check('width', P.width(P.glyphs('AB')) == 11)
fit = lst(P.fit(P.glyphs('HELLO WORLD'), 30))
check('fit ends with ..', fit[-2:] == ['.', '.'] and P.width(P.fit(P.glyphs('HELLO WORLD'), 30)) <= 30, fit)
lines = [''.join(lst(l)) for l in lst(P.wrap(P.glyphs('Here Comes the Sun Remastered 2009'), 60, 2))]
check('wrap: two lines, last cut', len(lines) == 2 and lines[0] == 'HERE COMES' and lines[1].endswith('..'), lines)
check('every glyph is 7 rows', all(len(lst(P.glyphs(c))) == 1 for c in 'AZ09.,:-!?&()/+#\''))

# --- deck skins (deck.lua needs cal, media, pix: load them the way the bundle does)
req = lua.eval("""function(src)
  local mods = {}
  local function req(n)
    if mods[n] == nil then
      local f = assert(io.open(src .. '/' .. n .. '.lua')); local code = f:read('a'); f:close()
      local env = setmetatable({ require = req }, { __index = _G })
      mods[n] = assert(load(code, n, 't', env))()
    end
    return mods[n]
  end
  return req
end""")(SRC)
D = req('deck')
def mk(**kw):
    t = M.new()
    for k, v in kw.items(): t[k] = v
    return t
states = [mk(available=True, title='Song', artist='A', duration=200.0, playing=True, rate=1, elapsed=50.0, at=0, volume=0.7),
          mk(available=True, title='Song', duration=200.0, playing=False, elapsed=199.0, volume=0.0),
          mk(available=True)]
ids = [s.id for s in lst(D.SKINS)]
check('six skins', ids == ['cassette', 'boombox', 'turntable', 'hifi', 'musicbox', 'radio'], ids)
for sid in ids:
    ok, worst, why = True, 0, ''
    for st in states:
        b, spec = D.build(sid, st, 10.0)
        worst = max(worst, len(lst(P.boxes(b))))
        items = sorted(t[5] for t in lst(spec.taps))
        for need in ('prev', 'play', 'next', 'pause', 'vol_up', 'vol_down'):
            if need not in items: ok, why = False, 'missing ' + need
        for t in lst(spec.taps):
            x, y, w, h = t[1], t[2], t[3], t[4]
            if x < 0 or x + w > 72 or y < -8 or y + h > 110: ok, why = False, ('tap off the player', lst(t))
        l = spec.label
        if l[1] < 0 or l[1] + l[3] > 72 or l[2] + l[4] > 110 or l[5] not in (1, 2): ok, why = False, ('label', lst(l))
    check(f'{sid}: controls and title area on the player', ok, why)
    check(f'{sid}: under 600 boxes', worst < 600, worst)
nxt, seen = 'cassette', []
for _ in range(6): nxt = D.next(nxt); seen.append(nxt)
check('next cycles all skins', seen == ['boombox', 'turntable', 'hifi', 'musicbox', 'radio', 'cassette'], seen)
check('unknown skin -> cassette', D.next('nope') == 'cassette' and not D.valid('nope'))
import math
pts = [D.stylus(p / 10) for p in range(11)]
arm = [math.dist(pt, (60, 12)) for pt in pts]
rad = [math.dist(pt, (28, 32)) for pt in pts]
check('stylus: arm length holds', all(abs(a - 32) <= 1.5 for a in arm), arm)
check('stylus: moves in across the record', rad[0] > 19 and rad[-1] < 9 and all(rad[i] >= rad[i + 1] - 1 for i in range(10)), rad)

# --- clock faces: every face, portrait and landscape, through the day, within the draw budget
lua.execute('''ctx = { fonts = {}, device = { battery = function() return { percent = 60 } end } }
for _, n in ipairs({ 'small', 'medium', 'large' }) do ctx.fonts[n] = { measure = function(_, s) return #s * 12 end } end''')
FA = req('faces')
count = lua.eval('''function(F, id, cx, cy, bw, bh, t)
  local n, out = 0, false
  local g = setmetatable({}, { __index = function(_, k) return function(_, x, y, w, h)
    n = n + 1
    if k == 'rect' and (x < cx - bw // 2 - 2 or y < cy - bh // 2 - 2 or x + w > cx + bw // 2 + 2 or y + h > cy + bh // 2 + 2) then out = true end
  end end })
  F.draw(id, g, cx, cy, bw, bh, t)
  return n, out
end''')
faces = [f.id for f in lst(FA.list)]
check('holiday faces listed', 'globe' in faces and 'sweater' in faces, faces)
for fid in faces:
    worst, outside = 0, False
    for t in (0, 3600 * 9 + 41 * 60, 3600 * 13 + 7 * 60, 3600 * 23 + 59 * 60):
        for box in ((240, 250, 400, 360), (200, 240, 370, 430)):    # portrait, landscape
            n, out = count(FA, fid, *box, t)
            worst = max(worst, n); outside = outside or (out and fid in ('globe', 'sweater'))
    check(f'face {fid}: under 900 draw commands', worst < 900, worst)
    if fid in ('globe', 'sweater'): check(f'face {fid}: stays in its box', not outside)
check('time words', FA.time_words(3600 * 14 + 15 * 60) == "It's quarter past two.", FA.time_words(3600 * 14 + 15 * 60))

print(f'\n{ran[0] - len(fails)}/{ran[0]} media and pixel tests passed')
sys.exit(1 if fails else 0)
