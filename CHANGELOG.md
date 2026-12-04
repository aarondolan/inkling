# Changelog

## 1.2.0

- **Lock screen** (Settings → Lock screen): your clock face while the reader is locked, with the
  date, your next event, and whether anyone needed you when you left Inkling (counts only, never
  names or messages). It can't receive new notifications: the reader turns Bluetooth off while
  locked. It wakes once a minute to move the clock.
- **Home screen widgets**: Clock (1x1, 2x1, 2x2), Up next (your calendar, moving on as each event
  ends), Focus (a countdown ring) and Interruptions (notifications a day this week). Tap one to
  open Inkling on that page.
- **Holiday clock faces**: Snow globe (snow that resettles every minute, the time cut into the
  base) and Sweater (a knitted jumper with reindeer).
- **Holiday player skins**: Music box (a turning snowflake, a pinned drum, the winding key is the
  volume) and Radio (an arched cabinet radio with holly; the grille pulses while it plays).
- Display settings fit all 16 faces in landscape.
- **Needs newer firmware:** the manifest asks for API 2.29 (widgets need it). Readers that
  installed 1.1.1 on older firmware need a firmware update first.

## 1.1.1

- **Stay awake** (Settings): the reader no longer powers itself off while charging, so Inkling stays
  connected on a desk. Choose Always or Never instead.
- An **app icon** in the Ink App list.
- The manifest asks for API 2.19 instead of 2.38, so readers on older firmware can install it.

## 1.1.0

- **Music**: an 8-bit cassette player for whatever is playing on the iPhone (Apple Media Service,
  same pairing): play, pause, skip and volume from the reader or its side buttons.
- **Player skins**: Cassette, Boombox, Turntable and Hi-Fi. Tap the name at the top, long-press
  the player, or use Settings → Music player.
- **Mini controls on the clock**: previous, play/pause and next with the title while music plays.
- **Settings** on the home screen (Display, Rules, Insights, Pair iPhone), out of the Can wait list.
- The **Back** button goes back one screen instead of leaving Inkling; on the clock it leaves.
- **Clock** link on the "needs you" screen: the clock with "Tap to see who"; someone new brings the people back.
- The home screen's bottom: status line, then Music, Focus, Settings, Refresh.
- Notifications are routed by the handle the reader reports (the X4 Pro sends numeric handles),
  so the media service and notifications can share the link.

## 1.0.1

- Fixed the "can wait" line overlapping the bottom bar on the "people need you" screen when a
  calendar alert is showing.
- Repository tidy-up: a shorter README with screenshots and a quick start; the full guide moved to
  `docs/GUIDE.md`, build notes to `docs/BUILDING.md`, tests to `tests/`.

## 1.0.0

First public release.

- iPhone notifications over Bluetooth, people first, grouped per person and per app.
- Hides attention-grabbing apps (Reddit, Instagram, TikTok, Facebook, Apple News, Kalshi, news).
- Answer and decline calls from the reader.
- Focus mode: 25 minutes, 1 hour, 2 hours or until 18:00.
- Interruptions: notifications per app per day, with one-tap hiding.
- Calendar alerts under the clock; optional full day from an iCal address.
- 14 clock faces, portrait and landscape (including flipped).
- Rules (Always show / Can wait / Hide), real app names from the iPhone, emoji-safe text.
