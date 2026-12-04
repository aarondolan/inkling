# Building Inkling from source

Inkling is plain Lua. `build.sh` bundles `src/` into `index.lua` (the app) and `lock.lua` (the
lock screen, which the reader loads on its own), runs the tests, lints both for the reader's Lua
5.5, and packs `inkling.xtapp` with the widget layouts (`w_*.json`).

```
inkling/
├── src/            the app (Lua)
├── tests/          offline tests (Python + lupa, Lua 5.4)
├── docs/           user guide, this page, screenshots
├── bundle.py       src/ -> index.lua
├── build.sh        bundle, test, lint, pack
└── manifest.json   app id, version, permissions
```

You need:

- Python 3.10+ with `cryptography` and `lupa`: `pip install cryptography lupa`
- A copy of [touch-licorice-apps](https://github.com/omer-faruq-xteink/touch-licorice-apps)
  for its packer (`xtpack.py`) and Lua 5.5 linter.

```bash
git clone https://github.com/omer-faruq-xteink/touch-licorice-apps
export INKLING_TOOLS=$PWD/touch-licorice-apps
export INKLING_PYTHON=python3
bash build.sh
```

The tests run offline under Lua 5.4: `python3 tests/test_logic.py` (filtering, grouping, focus,
insights), `python3 tests/test_media.py` (media parsing, pixel drawing, the player skins) and
`python3 bundle.py && python3 tests/test_smoke.py` (the whole app against a fake reader and a fake iPhone).

The README screenshots (including `docs/images/holiday/` and the lock screen, drawn by the real
`lock.lua`) come from the same fake reader and phone, with made-up people and songs:
`python3 bundle.py && python3 tests/screenshots.py` (needs `pillow`; uses macOS's Helvetica).

| File | What it does |
|---|---|
| `src/logic.lua` | Notification parsing, filtering, grouping, focus, insights (no drawing) |
| `src/link.lua` | The Bluetooth link to the iPhone: pairing, reconnecting, the request queue |
| `src/ui.lua` | Every screen, in portrait and landscape |
| `src/faces.lua` | The clock faces (Snow globe and Sweater are drawn with `pix.lua`) |
| `src/media.lua` | What's playing on the iPhone (Apple Media Service): parsing and state |
| `src/pix.lua` | 8-bit drawing: fat-pixel bitmaps drawn as merged boxes, a 5x7 pixel font |
| `src/deck.lua` | The Music screen: the player's six skins (cassette, boombox, turntable, hi-fi, music box, radio) and the clock's mini controls |
| `src/main.lua` | Wires it together: state, input, calendar fetching |
| `src/cal.lua` | Dates, text layout and the iCal reader (from touch-licorice-apps' Calendar app) |
| `src/lockmain.lua` | The lock screen: one frame a minute from `lock.txt` (bundled with cal, pix and faces into `lock.lua`) |
| `w_*.json` | Home screen widget layouts (API 2.25+; the snapshots are published from `src/main.lua`) |
| `tests/test_lock.py` | The bundled `lock.lua` against `lock.txt` snapshots: text, fallbacks, draw budget per face |
| `tests/test_logic.py` | 45 tests of `logic.lua`: parsing, filtering, grouping, focus, insights |
| `tests/test_media.py` | Media parsing, elapsed time, commands; pixel boxes and font |
| `tests/test_smoke.py` | 26 checks running the whole bundled app against a fake reader and iPhone |
| `bundle.py` | Joins `src/*.lua` into `index.lua` and `lock.lua` (the reader can't load separate modules) |
| `build.sh` | Bundle, test, lint, pack, and copy to a mounted reader |
| `manifest.json` | App id, name, version, firmware API level and permissions |

## Making a release

1. Bump `version` in `manifest.json` and add an entry to `CHANGELOG.md`.
2. Run `bash build.sh` (tests, lint and packing must all pass).
3. Commit, push, then publish the package:

```bash
gh release create v1.0.1 inkling.xtapp --title "Inkling 1.0.1" --notes "What changed"
```
