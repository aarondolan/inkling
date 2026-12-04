# Inkling user guide

Everything you need to install Inkling, pair your iPhone and get the most out of it.
New here? The [quick start](../README.md#quick-start) gets you running in about 10 minutes.

- [What you need](#what-you-need)
- [1. Install Inkling](#1-install-inkling)
- [2. Pair your iPhone (once)](#2-pair-your-iphone-once)
- [3. Using Inkling](#3-using-inkling)
- [Privacy](#privacy)
- [Known limitations](#known-limitations)
- [Troubleshooting](#troubleshooting)

## What you need

| | |
|---|---|
| **Reader** | Xteink X4 Pro (the only model Inkling has been tested on) |
| **Firmware** | Stock XTOS Licorice, build **26113003 or newer**. Check under Settings → About. |
| **Phone** | An **iPhone**. Inkling reads notifications through Apple's notification service for accessories; Android has no equivalent, so on Android only the clock works. |
| **One-time setup app** | **nRF Connect for Mobile** (free, by Nordic Semiconductor) from the App Store, used once for pairing |
| **To install** | A USB cable for the reader and a computer |

## 1. Install Inkling

1. Download `inkling.xtapp` from the [latest release](https://github.com/aarondolan/inkling/releases/latest).
2. Connect the reader to your computer and choose **USB mode** on the reader.
3. Copy `inkling.xtapp` to the **root** of the reader's SD card (not into a folder).
4. Eject the reader.
5. On the reader, open **All Files**, set the filter to **All** (other filters hide app packages),
   tap `inkling.xtapp`, then confirm **Install this package?**.

**If you haven't used community apps before**, turn on the app menu once:
**Settings → About**, then tap **Model** ten times. Installed apps then appear under
**≡ → Ink App**.

## 2. Pair your iPhone (once)

Inkling needs to pair with your iPhone once. After that it reconnects by itself.

1. On the reader, open **≡ → Ink App → Inkling**. The first time, it shows **Pair your iPhone**.
2. On the iPhone, open **nRF Connect** and go to the **Peripheral** tab.
3. Tap **Add Advertiser**, then **Add Service**. In the box at the bottom (it shows a number
   like `1829`), type **`ABCD`** and tap **Save**.
4. Back on the Peripheral tab, switch the advertiser **on**. **Keep nRF Connect open on screen.**
5. On the reader, tap **Pair**.
6. When the iPhone asks to pair, tap **Pair**.
7. Wait for **Paired.** Inkling then connects and shows the clock.

You can now turn the advertiser off and delete nRF Connect if you like.

**After pairing**, check one setting on the iPhone: **Settings → Bluetooth**, tap the **ⓘ** next to
the reader (it may be listed as **nimble**), and make sure **Share System Notifications** is
on, if your iPhone shows that option.

## 3. Using Inkling

### The home screen

| You see | It means |
|---|---|
| The clock and **Nothing needs you.** | Nobody is waiting on you. You can leave the phone alone. |
| **2 people need you** and their names | Messages from people, newest first. Tap one to see everything they sent. |
| **Checking your phone…** | Inkling just connected and is sorting what's on your phone (a few seconds). |
| **Couldn't read 1 notification** | Something arrived that Inkling couldn't read. Check your phone when you can. |
| Grey stripes and **Can't see your phone** | The connection dropped. Inkling retries every 30 seconds; tap **Try now** to retry at once. |
| Someone **is calling** | Tap **Answer** or **Decline**. Answering picks up on your iPhone. |

At the bottom: **Live from your iPhone** means the connection is up (while music plays on the
phone it says **Playing: [song]** instead; tap it for the player). Under it:

- **Music**: the cassette player (below).
- **Focus**: start a focus session.
- **Settings**: Display, Rules, Insights and pairing.
- **Refresh**: reconnect and reload. The **middle side button** also refreshes.

When someone needs you, tap **Clock** (top left) to keep the clock on screen anyway: it reads
**1 person needs you · Tap to see who**, and tapping that brings the people back. If someone new
needs you, the people come back by themselves.

The **Back** button goes back one screen; on the clock it leaves Inkling.

### A person's messages

<img src="images/person.png" width="240" alt="A person's messages" align="right">

Tap a person to see their messages with times, then:

- **Mark as seen**: clears them from the home screen. A new message brings them back.
- **Always show [name]**: they always count as needing you, even during focus.
- **[name] can wait**: they move to "can wait" from now on.
- **Hide everything from [app]**: that app never shows again (undo in Rules).
- **Dismiss on iPhone**: clears the notification on the phone too.

Long-pressing a person on the home screen marks them as seen.

### Can wait

<img src="images/can-wait.png" width="240" alt="Can wait, grouped by app" align="right">

Tap **N can wait, from N apps** on the home screen. Notifications that can wait are grouped by
app. Tap an app to see them.

### Music

Tap **Music** on the home screen for an 8-bit cassette player showing what's playing on your
iPhone (any app: Music, Spotify, podcasts). The keys on top are rewind, play, fast-forward and
pause; the one for what the phone is doing is pressed in. The wheel and **VOL-** / **VOL+** set
the volume. The counter and reels move while the tape plays. Side buttons: **OK** plays or
pauses, **left/right** skip, **up/down** change the volume.

It uses the same pairing as notifications. Track details arrive when something starts playing;
tap **Refresh** if the player stays empty while music plays. Long titles may arrive cut short.

**Skins.** The player comes in six looks: **Cassette**, **Boombox** (the speakers turn the
volume down and up, the tuning dial is the progress), **Turntable** (the arm moves in as the song
plays, the pitch slider is the volume), **Hi-Fi** (VU meters and a volume knob), and for the
holidays **Music box** (a snowflake turns while it plays; the winding key's bow turns the volume
up, its shaft down) and **Radio** (an arched radio with holly; the grille's left half turns the
volume down, its right half up). To switch,
tap the skin's name at the top of the player, long-press the player, or go to
Settings → Music player.

**On the clock.** While something is playing, the line above Music, Focus, Settings and Refresh
becomes small controls: previous, play/pause, next, then the title. Tap the title for the player.

### Settings

- **Display**: clock face and screen orientation.
- **Music player**: the player's skin.
- **Stay awake**: the reader turns itself off when nobody touches it, and Inkling (and the link to
  your phone) goes with it. **While charging** (the default) keeps it on when plugged in;
  **Always** keeps it on when running on battery too, which drains it faster; **Never** leaves it
  to the reader's own setting.
- **Lock screen**: use Inkling as the reader's lock screen (see below), or give it back.
- **Rules**: everything you set with Always show, Can wait and Hide. Tap a rule to remove it.
- **Insights**: which apps interrupt you most.
- **Pair iPhone**: pair again, or pair a different phone.

### What counts as "needs you"

- Calls, missed calls and voicemail.
- Messages and WhatsApp from **saved contacts** (texts from numbers and short codes can wait).
- Slack direct messages (channel messages, including mentions in channels, can wait).
- Anyone you set to **Always show**.

Messages older than two hours, or marked as seen, move to **Earlier** under "can wait".
Reddit, Instagram, TikTok, Facebook, Apple News, Kalshi and anything iOS files as news are
hidden. Use **Always show** or Rules to change any of this.

### Focus

Tap **Focus** at the bottom of the home screen and choose 25 minutes, 1 hour, 2 hours or until
18:00. While focusing, only calls, missed calls, voicemail and your **Always show** people get
through. The clock page shows **Focusing until 14:40** and how many people are waiting. Tap
**End focus** to see them.

### Insights

**Settings → Insights** lists how many notifications each app sent today, with the week's total.
Tap an app, then **Hide**, to stop seeing it. Inkling counts notifications that arrive while it is
connected.

### Clock faces and orientation

**Settings → Display** lets you choose:

- **Clock**: Analog, Roman, Station, Words, Digits, Stack, Bars, Dots, Pixel, Handheld, Quest,
  Neon, Glitch, HUD, and for the holidays Snow globe and Sweater. You can also **long-press the
  clock** to step through them.
- **Screen**: Portrait, Landscape, or either one flipped, for standing the reader on a desk.

### Lock screen

**Settings → Lock screen → Inkling**, then confirm on the reader. While the reader is locked it
shows your clock face, the date and your next event today, and what Inkling saw when you left it:
how many people needed you and how many things could wait, with the time. That part disappears
after 12 hours.

The lock screen **can't receive new notifications**: the reader turns Bluetooth off while it is
locked, for every app. It wakes once a minute to move the clock, which uses a little battery.
To stop, choose **The reader's own** on the same page, or pick another lock screen in the
reader's settings.

### Widgets

On the reader's home screen (the Dynamic Desk), add any of Inkling's widgets:

- **Clock**: an analog clock (1x1 and 2x2), or the time, the day and a small dial (2x1).
- **Up next**: today's next event from your calendar; when it ends, the next one shows.
- **Focus**: a ring counting down your focus time.
- **Interruptions**: notifications a day over the last week, today on the right.

The reader draws them on its own, without running Inkling. Up next and Interruptions catch up
when you open Inkling. Tap a widget to open Inkling on its page.

### Your calendar

Calendar alerts from your iPhone (Google Calendar or Apple Calendar) appear under the clock
automatically, usually about 10 minutes before an event.

To see your **whole day** instead, add your calendar's private iCal address:

1. In Google Calendar on the web: **Settings → your calendar → Integrate calendar → Secret
   address in iCal format**. Copy it.
2. Connect the reader in USB mode and create a text file named **`calendar.txt`** in
   **`XTApps/inkling/files/`** on the SD card, containing just that address.
3. Make sure the reader has Wi-Fi. Inkling fetches the calendar when it opens and every hour.

Treat that address like a password: anyone who has it can read your calendar.

## Privacy

Inkling has no account, no server and no analytics. Your notifications go straight from your
iPhone to the reader over Bluetooth and are kept **in memory only**. Message text is never
written to the SD card.

What Inkling does store, in `XTApps/inkling/files/` on the SD card:

| File | Contains |
|---|---|
| `phone.txt` | The Bluetooth address of your paired iPhone |
| `apps.txt` | App names your iPhone reported (for example "co.example.app → Example") |
| `rules.txt` | Your Always show / Can wait / Hide choices (app and sender name) |
| `insights.txt` | Notification counts per app per day, for the last 7 days |
| `style.txt`, `orientation.txt`, `focus.txt`, `deck.txt`, `awake.txt` | Display, player, focus and stay-awake settings |
| `lock.txt` | For the lock screen: when you left Inkling, your clock face, how many people needed you and how many could wait (counts only), focus, and the titles and times of today's remaining events |
| `calendar.txt` | Your calendar address, only if you add one |

Uninstalling Inkling deletes this folder.

## Known limitations

- **First-time pairing has been tested on one setup.** If pairing doesn't finish, keep nRF
  Connect's advertiser on and open, then tap **Pair** again. Please open an issue if it still fails.
- **The app only works while it's open.** Inkling can't watch for notifications while you read
  a book or while the reader sleeps; the lock screen shows only what Inkling saw when you left it.
- **Calendar alerts only.** Without `calendar.txt`, the reader shows events only when your
  iPhone alerts you about them (usually about 10 minutes before).
- **Insights count only while connected.** Notifications that arrive while Inkling is closed
  aren't counted.
- **Answer and Decline** use the standard iOS accessory call controls; whether they work can
  depend on the calling app.
- **Tested on one X4 Pro** with firmware 26113003 and a recent iPhone.

## Troubleshooting

| Problem | Try this |
|---|---|
| **Install failed** | Your firmware may be older than 26113003, or Xteink changed the app key in an update. Update the firmware, or check for a newer Inkling release. |
| **App error, closed** | Reinstall Inkling. If it keeps happening, please open an issue with your firmware build. |
| **Pairing says "Not found"** | Make sure the nRF Connect advertiser is on, has the service `ABCD`, and the app is open on screen. |
| **You forgot the reader on your iPhone** (or reset it) | Open Inkling and pair again: it reconnects and asks the iPhone to pair, even though the reader still remembers the old pairing. |
| **Can't see your phone** for a long time | Check Bluetooth is on on both. On the iPhone, the reader should be listed as connected (it may be called **nimble**). Tap **Pair again** on the reader if it was forgotten. |
| **No notifications arrive** | On the iPhone, make sure **Share System Notifications** is on for the reader (Settings → Bluetooth → ⓘ), and that the app's notifications show on your lock screen. |
| **An app shows a strange name** | Inkling asks your iPhone for the real name the first time it sees an app; it updates a moment later. |
| **Emoji are missing** | The reader's font has no emoji, so Inkling removes them. |
| **The screen doesn't rotate** | If you see "This reader didn't rotate.", your firmware doesn't offer rotation to apps. |
| **Stuck on "Checking your phone…"** | It gives up after 45 seconds at most. For a bug report, create an empty `debug.txt` in `XTApps/inkling/files/`; a status line then appears under "Checking". |
