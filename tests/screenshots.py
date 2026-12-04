"""Render the README screenshots (docs/images) by running the bundled index.lua against the smoke
test's fake reader and fake iPhone, drawing into real pictures. All people, messages and songs are
made up. Fonts are Helvetica, close to the reader's but not the same.

  python3 bundle.py && python3 tests/screenshots.py [OUT_DIR]   (needs lupa, pillow; macOS fonts)
"""
import calendar, os, re, sys
from lupa import lua54
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'docs', 'images')
HELV = '/System/Library/Fonts/Helvetica.ttc'
EPOCH = calendar.timegm((2026, 11, 27, 14, 15, 0))   # Friday 27 Nov, 14:15

# --- the smoke test's fake host and phone, with real fonts and a fixed time
src = open(os.path.join(HERE, 'test_smoke.py'), encoding='utf-8').read()
harness = re.search(r"HARNESS = r'''(.*?)'''", src, re.S).group(1)
harness = harness.replace("local function font() return { measure = function(_, s) return #s * 10 end } end",
                          "local function font(px) return { px = px, measure = function(_, s) return PYM(px, s) end } end")
harness = harness.replace("fake.fonts = { small = font(), medium = font(), large = font() }",
                          "fake.fonts = { small = font(20), medium = font(24), large = font(30) }")
harness = re.sub(r'local E0 = \d+', f'local E0 = {EPOCH}', harness)
harness = harness.replace("NAMES = {}, { ['co.anysphere.sand'] = 'Muse' }",      # what the iPhone calls each app
                          "NAMES = {}, { ['com.apple.MobileSMS'] = 'Messages', ['net.whatsapp.WhatsApp'] = 'WhatsApp', "
                          "['com.tinyspeck.chatlyio'] = 'Slack', ['com.google.Gmail'] = 'Gmail', "
                          "['com.apple.mobilecal'] = 'Calendar' }")
assert 'PYM' in harness and 'font(30)' in harness and "'Slack'" in harness, 'test_smoke.py harness changed: update screenshots.py'

FONTS = {}
def pil_font(px):
    if px not in FONTS:                                 # the large font is bold on the reader
        FONTS[px] = ImageFont.truetype(HELV, px, index=1 if px >= 30 else 0)
    return FONTS[px]

lua = lua54.LuaRuntime(encoding='utf-8', unpack_returned_tuples=True)   # g:size() -> w, h
lua.globals().PYM = lambda px, s: int(pil_font(int(px)).getlength(s))
H = lua.execute(harness, False)

class Canvas:
    def __init__(self, w, h): self.w, self.h = w, h; self.clear()
    def clear(self): self.img = Image.new('L', (self.w, self.h), 255); self.d = ImageDraw.Draw(self.img)
cv = Canvas(480, 800)

def opt(o, k, default=None):
    try: v = o[k] if o else None
    except Exception: v = None
    return default if v is None else v
def ink(o): return 255 if opt(o, 'color') == 0 else 0

def g_clear(_s): cv.clear()
def g_size(_s): return cv.w, cv.h
def g_rect(_s, x, y, w, h, o=None):
    box = [x, y, x + w - 1, y + h - 1]
    if opt(o, 'fill'): cv.d.rectangle(box, fill=ink(o))
    else: cv.d.rectangle(box, outline=ink(o), width=int(opt(o, 'line_width', 1)))
def g_line(_s, x1, y1, x2, y2, o=None): cv.d.line([x1, y1, x2, y2], fill=ink(o), width=int(opt(o, 'line_width', 1)))
def g_circle(_s, x, y, r, o=None):
    box = [x - r, y - r, x + r, y + r]
    if opt(o, 'fill'): cv.d.ellipse(box, fill=ink(o))
    else: cv.d.ellipse(box, outline=ink(o), width=int(opt(o, 'line_width', 1)))
def g_text(_s, x, y, s, o=None):
    f = opt(o, 'font')
    cv.d.text((x, y), s, font=pil_font(int(f.px) if f is not None else 24), fill=ink(o))
G = lua.table_from({'clear': g_clear, 'size': g_size, 'rect': g_rect, 'line': g_line, 'circle': g_circle,
                    'text': g_text})

def shot(name=None, w=480, h=800, border=True):
    cv.w, cv.h = w, h
    lua.globals().on_draw(H.fake, G)
    img = cv.img
    if border:                                          # a thin grey edge, like the reader's bezel
        framed = Image.new('L', (w + 2, h + 2), 160); framed.paste(img, (1, 1)); img = framed
    if name: img.save(os.path.join(OUT, name + '.png'))
    return img

H.files['phone.txt'] = '00:11:22:33:44:55\npublic'
H.set_ctx()
lua.execute(open(os.path.join(ROOT, 'index.lua'), encoding='utf-8').read())
lua.globals().on_load(H.fake)
H.connect(); H.run_timers(500); H.run_timers(3000)

# the phone: a calendar alert, two things that can wait, music playing
H.ns(0, 5, 1); H.ds(1, 'com.apple.mobilecal', 'Team standup', 'Today at 14:30 - 14:45')
H.ns(0, 6, 2); H.ds(2, 'com.google.Gmail', 'Jordan', 'Weekly update')
H.ns(0, 4, 3); H.ds(3, 'com.apple.MobileSMS', '670-0', 'Your plan renews in 3 days')
H.run_timers(3000)
H.ams(0, 0, 'Music'); H.ams(0, 1, '1,1.0,80.0'); H.ams(0, 2, '0.6')
H.ams(2, 0, 'The Paper Lanterns'); H.ams(2, 2, 'Northern Lights'); H.ams(2, 3, '214.0')
H.run_timers(3000)
shot('home-clear')
shot('landscape', 800, 480)

# two people need you
H.ns(0, 4, 10); H.ds(10, 'com.tinyspeck.chatlyio', 'Alex', 'Got a minute to look at the slides?')
H.ns(0, 4, 11); H.ds(11, 'com.apple.MobileSMS', 'Sam', 'Leaving now')
H.ns(0, 4, 12); H.ds(12, 'net.whatsapp.WhatsApp', 'Sam', 'Picking up dinner on the way')
H.run_timers(3000)
shot('home-needs')

# can wait
H.tap_text('2 can wait')
shot('can-wait')
H.back_key()

# the music player in each skin, side by side
H.tap_text('Northern Lights')
skins = []
NAMES = ('Cassette', 'Boombox', 'Turntable', 'Hi-Fi', 'Music box', 'Radio')
for name in NAMES:
    skins.append(shot(border=True))
    H.tap_text(name)                                    # the skin's name at the top: the next skin
sheet = Image.new("L", (len(NAMES) * 362 + (len(NAMES) - 1) * 10, 602), 255)
for i, im in enumerate(skins):
    sheet.paste(im.resize((362, 602), Image.LANCZOS), (i * 372, 0))
sheet.save(os.path.join(OUT, 'music-skins.png'))
# --- the holidays: two clock faces, two players, and the lock screen (docs/images/holiday/)
HOL = os.path.join(OUT, 'holiday')
os.makedirs(HOL, exist_ok=True)
H.back_key()                                            # the music player -> the clock
for u in (10, 11, 12): H.ns(2, 4, u)                    # the people are answered: a clear clock
H.run_timers(3000)
def face(name):
    H.tap_text('Settings'); H.tap_text('Display'); H.tap_text(name)
    while H.back_key(): pass
face('Snow globe')
globe = shot(); globe.save(os.path.join(HOL, 'face-snow-globe.png'))
shot(None, 800, 480).save(os.path.join(HOL, 'face-snow-globe-landscape.png'))
face('Sweater')
sweater = shot(); sweater.save(os.path.join(HOL, 'face-sweater.png'))
shot(None, 800, 480).save(os.path.join(HOL, 'face-sweater-landscape.png'))
players = []
H.tap_text('Northern Lights')                           # Cassette -> ... -> Music box -> Radio
for name in ('Cassette', 'Boombox', 'Turntable', 'Hi-Fi'): H.tap_text(name)
for name, file in (('Music box', 'player-music-box'), ('Radio', 'player-radio')):
    im = shot(); im.save(os.path.join(HOL, file + '.png')); players.append(im)
    H.tap_text(name)
H.back_key()

# the lock screen runs on its own (lock.lua), from the snapshot Inkling leaves when it closes
lock_lua = lua54.LuaRuntime(encoding='utf-8', unpack_returned_tuples=True)
lock_lua.globals().PYM = lambda px, s: int(pil_font(int(px)).getlength(s))
LG = lock_lua.table_from({'clear': g_clear, 'size': g_size, 'rect': g_rect, 'line': g_line, 'circle': g_circle,
                          'text': g_text})
def lock_shot(style, file):
    d0 = EPOCH - EPOCH % 86400
    snap = (f'at\t{EPOCH - 600}\nstyle\t{style}\nneeds\t2\nwait\t3\n'
            f'ev\t{d0 + 15 * 3600}\t{d0 + 15 * 3600 + 1800}\tCarol singing\n')
    fake = lock_lua.execute("""local snap, t = ...
      local function font(px) return { px = px, measure = function(_, s) return PYM(px, s) end } end
      return { fonts = { small = font(20), medium = font(24), large = font(30) },
               storage = { read = function(_, n) if n == 'lock.txt' then return snap end end },
               clock = { now = function() return { valid = true, epoch_sec = t, hour = (t % 86400) // 3600,
                                                    minute = (t % 3600) // 60, second = 0 } end } }""", snap, EPOCH)
    lock_lua.execute(open(os.path.join(ROOT, 'lock.lua'), encoding='utf-8').read())
    lock_lua.globals().on_load(fake)
    cv.w, cv.h = 480, 800
    lock_lua.globals().on_draw(fake, LG)
    framed = Image.new('L', (482, 802), 160); framed.paste(cv.img, (1, 1))
    framed.save(os.path.join(HOL, file + '.png'))
    return framed
lock_globe = lock_shot('globe', 'lock-snow-globe')
lock_shot('sweater', 'lock-sweater')

# the README's strip: the lock screen, the sweater, both players
row = [lock_globe, sweater] + players
sheet = Image.new('L', (len(row) * 362 + (len(row) - 1) * 10, 602), 255)
for i, im in enumerate(row):
    sheet.paste(im.resize((362, 602), Image.LANCZOS), (i * 372, 0))
sheet.save(os.path.join(OUT, 'holiday.png'))

print('screenshots written to', os.path.abspath(OUT))
