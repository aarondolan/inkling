# Inkling

**Do I need my phone right now?** Inkling puts your iPhone's notifications on your Xteink X4 Pro,
people first, so you can glance at the reader instead of unlocking your phone (and ending up
somewhere you didn't mean to go).

<p>
  <img src="docs/images/home-clear.png" width="240" alt="Inkling's clock screen: Nothing needs you.">
  <img src="docs/images/home-needs.png" width="240" alt="Inkling showing two people who need you">
  <img src="docs/images/person.png" width="240" alt="One person's messages with quiet actions">
</p>

When nothing needs you, Inkling is a quiet clock. When someone does, their name and message
appear. Everything else waits in a list you open when you choose, and attention-grabbing apps
(Reddit, Instagram, TikTok and the like) never show up at all.

- **People first:** your contacts on Messages and WhatsApp, Slack direct messages, calls.
- **One row per person,** even across apps; everything else grouped by app under "can wait".
- **Answer or decline calls** from the reader.
- **Focus mode:** only calls and the people you choose get through.
- **Interruptions:** see which apps notify you most, and hide them in one tap.
- **Music:** an 8-bit player for whatever your iPhone is playing, in four skins (cassette,
  boombox, turntable, hi-fi), plus play/pause and skip right on the clock.
- **14 clock faces,** classic to 8-bit to cyberpunk, in portrait or landscape.
- **Private and offline:** no account, no cloud. Your phone talks to the reader over Bluetooth,
  and message text is never saved.

> Inkling is an unofficial, community-made app, not made or endorsed by Xteink or Apple. It uses
> parts of the reader's app system that Xteink hasn't documented, so a firmware update could stop
> it working. Install it at your own risk.

## Quick start

You need an **Xteink X4 Pro** on stock firmware **26113003 or newer**, an **iPhone**, and the free
**nRF Connect** app (used once, for pairing).

1. **Install.** Download [`inkling.xtapp`](https://github.com/aarondolan/inkling/releases/latest),
   copy it to the root of the reader's SD card in USB mode, then on the reader open **All Files**
   (filter **All**), tap it and choose **Install**.
2. **Open it.** If you've never used community apps, first go to **Settings → About** and tap
   **Model** ten times. Then open **≡ → Ink App → Inkling**.
3. **Pair.** In nRF Connect on the iPhone, go to **Peripheral → Add Advertiser → Add Service**,
   enter **`ABCD`**, save, and switch it on. Keep the app open, tap **Pair** on the reader, and
   accept on the iPhone.

That's it: the clock appears with **Live from your iPhone** at the bottom. The
[user guide](docs/GUIDE.md) has every step in detail, what each screen means, and troubleshooting.

## Music

Tap **Music** for an 8-bit player showing what's playing on your iPhone: any app, over the same
Bluetooth pairing. Play, pause, skip and change the volume from the screen or the side buttons.
Tap the skin's name at the top, or long-press the player, to switch between Cassette, Boombox,
Turntable and Hi-Fi. While music plays, the clock shows small controls and the song's title.

<img src="docs/images/music-skins.png" alt="The music player's four skins: cassette, boombox, turntable and hi-fi" width="100%">

## Clock faces

Long-press the clock to switch faces, or choose one under **Settings → Display**.

<img src="docs/images/faces.png" alt="All 14 clock faces" width="100%">

<img src="docs/images/landscape.png" width="400" alt="Inkling in landscape">

## Documentation

| | |
|---|---|
| [User guide](docs/GUIDE.md) | Install, pairing, every screen, focus, insights, calendar, privacy, troubleshooting |
| [Building from source](docs/BUILDING.md) | Build and test the app yourself, and how the code is organised |
| [Changelog](CHANGELOG.md) | What changed in each release |

Screens in this README are rendered on a computer from the app's own drawing code; on the reader
the font and spacing differ slightly.

## Credits

- [touch-licorice-apps](https://github.com/omer-faruq-xteink/touch-licorice-apps) by Omer Faruk
  Inel: the community's documentation of the reader's app system, the `.xtapp` packer, and the
  Calendar app whose iCal reader (`src/cal.lua`) Inkling uses.
- [x4pro-emu](https://github.com/kycube/x4pro-emu): the X4 Pro emulator and firmware research.
- Apple's Notification Center Service (ANCS) specification.

## License

Inkling is free software under the **GNU Affero General Public License v3** (see `LICENSE`).
You may use, change and share it; if you share a changed version, share its source under the
same license. `src/cal.lua` comes from touch-licorice-apps' Calendar app under the same license
(`LICENSE-calendar`).
