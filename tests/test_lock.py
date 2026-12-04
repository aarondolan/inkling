"""Lock screen test: run the bundled lock.lua the way the reader does while locked (on_load, one
on_draw, no timers, no Bluetooth, no network) against lock.txt snapshots the app leaves behind.

  python3 bundle.py && python3 tests/test_lock.py   (needs: pip install lupa)
"""
import calendar, os, re, sys
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = open(os.path.join(HERE, '..', 'lock.lua'), encoding='utf-8').read()
NOW = calendar.timegm((2026, 12, 4, 14, 15, 0))            # Friday 4 Dec, 14:15 (UTC, offset 0)
DAY0 = NOW - NOW % 86400

fails, ran = [], [0]
def check(name, cond, info=''):
    ran[0] += 1
    print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '  -> ' + str(info)))
    if not cond: fails.append(name)

def session(lock_txt, t=NOW, valid=True):
    """One lock-screen session; returns (texts drawn, number of draw commands)."""
    lua = lua54.LuaRuntime(encoding='utf-8', unpack_returned_tuples=True)
    fake = lua.execute('''
      local files, t, valid = ...
      local function font() return { measure = function(_, s) return #s * 10 end } end
      return {
        fonts = { small = font(), medium = font(), large = font() },
        storage = { read = function(_, n) return files[n] end },
        clock = { now = function()
          if not valid then return { valid = false } end
          return { valid = true, epoch_sec = t, hour = (t % 86400) // 3600, minute = (t % 3600) // 60, second = t % 60 }
        end },
        lock = { reason = 'timer', elapsed_sec = 60, interval_sec = 60 },
      }''', lua.table_from({'lock.txt': lock_txt} if lock_txt is not None else {}), t, valid)
    lua.execute(SRC)
    lua.globals().on_load(fake)
    rec = lua.execute('''
      local fake = ...
      local rec, texts = 0, {}
      local g = setmetatable({}, { __index = function(_, k)
        if k == 'size' then return function() return 480, 800 end end
        if k == 'text' then return function(_, x, y, s) rec = rec + 1; texts[#texts + 1] = s end end
        return function() rec = rec + 1 end
      end })
      on_draw(fake, g)
      return table.concat(texts, ' | '), rec''', fake)
    return rec

def snap(**kw):
    lines = []
    for k, v in kw.items():
        if k == 'evs':
            for s, e, title in v: lines.append(f'ev\t{s}\t{e}\t{title}')
        else: lines.append(f'{k}\t{v}')
    return '\n'.join(lines) + '\n'

check('no network or Bluetooth in the lock script', not re.search(r'ctx\.(net|ble)\b', SRC))

t, n = session(None)
check('no snapshot yet: asks to open Inkling', 'Open Inkling to see who needs you.' in t, t)
check('says it cannot hear the phone', "Locked: Inkling can't hear your iPhone." in t, t)
check('date shown', 'Friday 4 December' in t, t)
check('draw budget (analog)', n < 900, n)

evs = [(DAY0 + 9 * 3600, DAY0 + 10 * 3600, 'Done already'), (DAY0 + 15 * 3600, DAY0 + 15 * 3600 + 1800, 'Team standup')]
t, _ = session(snap(at=NOW - 600, style='globe', needs=2, wait=3, evs=evs))
check('people who needed you, counts only', '2 people needed you.' in t, t)
check('when you left, and what could wait', 'As of 14:05, when you left Inkling' in t and '3 more could wait' in t, t)
check('next event, past ones skipped', 'Team standup at 15:00' in t and 'Done already' not in t, t)

t, _ = session(snap(at=NOW - 60, style='sweater', needs=0, wait=0, focus=NOW + 3600))
check('nothing needed you + focus', 'Nothing needed you.' in t and 'Focusing until 15:15' in t, t)

t, _ = session(snap(at=NOW - 13 * 3600, style='analog', needs=1, wait=0))
check('a snapshot older than 12 hours is not shown', '1 person needed you.' not in t and 'Open Inkling' in t, t)

t, _ = session(snap(at=NOW - 60, style='words', needs=1, wait=0,
                    evs=[(DAY0 + 14 * 3600, DAY0 + 15 * 3600, 'Design review')]))
check('words face', "It's quarter past two." in t and '1 person needed you.' in t, t)
check('an event under way says until', 'Design review until 15:00' in t, t)

t, _ = session(snap(at=NOW, style='nope'))
check('unknown face falls back', 'Nothing needed you.' in t, t)

t, _ = session(None, valid=False)
check('clock not set', "The reader's clock isn't set yet." in t, t)

for style in ('analog', 'roman', 'station', 'digits', 'stack', 'bars', 'dots', 'pixel', 'handheld', 'quest',
              'neon', 'glitch', 'hud', 'globe', 'sweater'):
    _, n = session(snap(at=NOW, style=style))
    check(f'lock face {style}: draw budget', n < 1000, n)

print(f'\n{ran[0] - len(fails)}/{ran[0]} lock-screen checks passed')
sys.exit(1 if fails else 0)
