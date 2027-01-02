# NotchNoti

[한국어](README.md) | **English** | [日本語](README.ja.md)

A macOS app that turns the MacBook notch into a notification board. It spreads KakaoTalk and Discord notifications, Spotify music, and system indicators like volume and brightness out to both sides of the notch.

## Download

[Get the latest version](https://github.com/mollangcow/NotchNoti/releases/latest) and download `NotchNoti-v<version>.zip` at the bottom of the release page.

1. Unzip it and move `NotchNoti.app` to the Applications folder.
2. The first time you open it, macOS warns that the developer can't be verified. Click **Open Anyway** at the bottom of System Settings → Privacy & Security.
3. From the NotchNoti icon in the menu bar, choose Settings… → General and turn on the permissions you need.

## Features

**Notifications**
- Shows KakaoTalk and Discord notifications in the notch and hides the original macOS banners
- Choose how each app’s notifications are delivered: Banner (doesn’t use NotchNoti), On (notch preview and Notification Center), Quiet (Notification Center only), or Off (blocked). The default also applies to new apps (system notifications like Calendar and Reminders always keep their usual banner)
- Show or hide the sender and message with a default for all apps, and override it for any app. Choose where hiding applies (preview only, or preview and Notification Center)
- Shows KakaoTalk profile photos
- Choose how notifications appear on each display: Inline (one line), Peek (drops down to show up to two lines), or Off
- Choose how long previews stay: 1 to 5 seconds in 0.5-second steps
- Hover over a preview and click × to close it right away (it stays in Notification Center). Previews stay while you hover

**Now Playing**
- Music: playback info and album art from Spotify, Apple Music, and the YouTube Music app. When the song changes, the title and artist appear briefly
- Close the music display with × on the Notification Center music card (it comes back when you quit that app or another app plays)
- Web: turn browser playback (YouTube and others) on or off separately. The title doesn't expand when the video changes. Hide the title and album art in the preview
- Waveform that moves with the actual sound (wave or bars)

**System OSD**
- Shows volume, brightness, input source, and Focus changes in the notch
- Turn each one on or off

**Emoji**
- Press the fn (🌐) key to open an emoji panel in the notch
- Categories, recents, and search by name in the app language or English

**Displays**
- For each display, choose how notifications appear and whether to show Now Playing (music, web, and calls). Cards in Notification Center stay visible even where Now Playing is off
- Always shown on the built-in display. Turn each external display on or off
- Choose whether to show it on newly connected displays
- The island moves left to avoid menu bar icons, and shortens its text when space is tight

**Notification Center**
- During a Discord call, the call waveform shows how loud you (orange, left) and others (green, right) are in a single waveform
- Hover over or click the notch to expand the date, music player, Discord call, and stacked notifications
- Also opens and closes with a shortcut (fn+B by default, change it in Settings → Notification Center). Esc or a click outside closes it too
- The top right is the Control Center. Turn its clipboard, scroll capture, calculator, timer, and stopwatch buttons on or off in Settings → Notification Center
- Click the clipboard button or press the shortcut (fn+V by default, change it in Settings → Notification Center) to browse copied history automatically sorted into text, images, links, and files by date. Preserves rich formatting and Markdown, and lets you drag images and files into other windows. Use ↑/↓ to move, ←/→ to switch categories, Return or ⌘C to copy, and Esc to close. Newly copied items show a blue dot before the time until you close the panel. Concealed copies from password managers are never recorded
- Pick a time from the timer button to see a countdown in the notch or island, with a sound and a card when it ends. Add a minute, pause, or cancel from the timer card (separate from timers in the macOS Clock app)
- Click the stopwatch button to start right away, with elapsed time shown in the same place as the timer. Pause, reset, or end it from the card in the notification center. Only one of the timer and the stopwatch runs at a time
- Click the scroll capture button or press the shortcut (fn+X by default; change it in Settings → Notification Center), choose an area, a window, or the full screen, then scroll down or up. Only the part that scrolls is joined into one long image, without sidebars or toolbars. If you scroll too far, scroll back, or drag the top or bottom line after you click Done. Then choose Delete, Copy, or Save. Copy puts the image in the clipboard only; Save also writes a file to the save location in Settings → Notification Center → Clipboard (the macOS screenshot location by default). Horizontal scrolling isn’t supported
- Turn on the calculator button to calculate with numbers on your screen: the screen freezes and each number gets an outline. Click a number, an operator (+ − × ÷), and another number to get the answer, then copy it. Type numbers that aren’t on screen. ⌫ undoes, Esc closes

**Language**
- Korean, English, Japanese
- Follows system settings. Unsupported languages show English
- To use a different language only for this app, go to System Settings → General → Language & Region → Applications

Change settings from the menu bar icon → Settings…. Close the settings window with ⌘W or ⌘C. To report a bug or suggest a feature, choose Send Feedback… from the same menu.

## Requirements

- A MacBook with a notch (on external displays without a notch, it appears as an island inside the menu bar, with the same size and translucency as macOS menu bar pills, dimmed on screens whose menu bar is inactive)
- macOS 27 or later

## Permissions

NotchNoti needs the permissions below. You can check their status and open each one from Settings → General.

| Permission | Why |
|---|---|
| Accessibility | Reading and hiding notification banners, volume and brightness, fn key |
| Full Disk Access | Reading the notification list and KakaoTalk profile photos |
| System Audio Recording | Music waveform and other people’s voices in the call waveform (not needed if you turn off Live Waveform and Call Waveform) |
| Microphone | Your voice in the call waveform (loudness is read only during a Discord call and never saved; others’ voices still show without it) |
| Screen Recording | Reading numbers on the screen for the calculator, and scroll capture (only needed if either is on; the screen is never sent, and only scroll captures you copy or save stay on this Mac) |

Since v0.7, releases are signed with the same certificate, so permissions stay on after updates. Coming from v0.6 or earlier, turn them on once more.

## fn Key Setting

To use the emoji panel without the system emoji window also opening, set System Settings → Keyboard → "Press 🌐 key to" to **Do Nothing**. You can change it directly from Settings → Emoji.

## Privacy

- Notification content, profile photos, recent emoji, and clipboard history are stored only on this Mac.
- The only network traffic is checking for and downloading updates from GitHub, which carries no personal information.
- Send Feedback opens your browser with only the app version, macOS version, and language filled in. You can review or delete them before sending.
- A log file is written only when you launch with `--log <path>`, and it records character counts instead of notification content.

## Notes

NotchNoti uses features macOS doesn't make public (now playing info, display brightness, emoji names). Some features may stop working after a macOS update.

## Development

Building, the self check, and the code structure are described in the [Korean README](README.md#빌드).

## License

[MIT](LICENSE)
