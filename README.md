# <img src="icon.svg" width="28" height="28" alt="icon" /> Mac Gesture

**Custom multi-finger trackpad gestures for macOS.**

![macOS 12+](https://img.shields.io/badge/macOS-12%2B-black?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.7+-F05138?logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)
![Build](https://github.com/is-harshul/mac-gesture/actions/workflows/release.yml/badge.svg)
![GitHub Release](https://img.shields.io/github/v/release/is-harshul/mac-gesture?label=Latest)

---

## ⬇️ Download

**[Download Latest Release (DMG)](https://github.com/is-harshul/mac-gesture/releases/latest)**

### First-time setup after download:

1. Open the DMG → drag **MacGesture.app** into **Applications**
2. **Remove the quarantine flag** (required because the app is not notarized):
   ```bash
   xattr -cr /Applications/MacGesture.app
   ```
3. Open MacGesture → grant **Accessibility** permission when prompted
4. Tap your trackpad!

> Without the `xattr` step, macOS will show "the app is damaged" — this is normal for unsigned apps downloaded from the internet. You only need to do this once per version.

---

## What It Does

Mac Gesture maps **3-finger, 4-finger, and 5-finger trackpad taps** to configurable actions — each independently. Each finger count supports up to **three consecutive taps** (`1T` / `2T` / `3T`), and every tap slot can run a different action. Tap with 4 fingers once for a new tab, twice to close a tab, three times to reopen it — or bind **any keyboard shortcut** you want: ⌘⇧S, ⌥F4, or whatever your apps support.

Version 4.3 added **4-finger vertical swipes**. Version 4.4 added **3-finger vertical swipes** in a matching `3F ↕` section: swipe up for Mission Control and down for App Exposé by default. Both swipe sections have independent Up/Down actions and their own master switch.

Version 4.5 added slow-swipe support and optional **scroll blocking**: while 3 or 4 fingers are down, MacGesture can drop trackpad scroll events so a slow vertical swipe reaches Mission Control/App Exposé without scrolling the page first.

Version 4.5.1 tightened the initial guard: the HID-level scroll tap plus a 30ms pre-roll catch scroll events from a very fast swipe. Version 4.5.2 also blocks the inertial **momentum scroll** that arrives after a fast swipe and lowers the minimum recognized movement duration to 10ms so one-frame flicks still register. Version 4.5.3 added **Invert Mouse Scrolling**: with macOS Natural Scrolling on, only physical mouse-wheel events are reversed so the trackpad keeps its natural feel.

All your existing pinch and drag gestures continue working. Swipes other than the configured 3/4-finger vertical gestures still pass through to macOS.

**Invert Mouse Scrolling** (Settings, off by default): with macOS Natural Scrolling enabled, only a physical mouse wheel is reversed, so the trackpad keeps its natural feel while the mouse scrolls the traditional way. It has no effect while Natural Scrolling is disabled or while MacGesture is disabled.

Swipe actions trigger after the gesture finishes; they do not track your fingers frame-by-frame like a native trackpad gesture. Mission Control and App Exposé still use the standard macOS opening animation.

### Default Configuration

| Gesture | 1 tap (`1T`) | 2 taps (`2T`) | 3 taps (`3T`) |
|---|---|---|---|
| **3-finger** | Search Google / Open Link | Off | Off |
| **4-finger** | New Tab | Close Tab | Reopen Closed Tab |
| **5-finger** | Off | Off | Off |

Vertical swipes have their own defaults:

| Swipe | 3-finger | 4-finger |
|---|---|---|
| **↑ Up** | Mission Control | New Tab |
| **↓ Down** | App Exposé | Close Tab |

Every slot can be changed from the menu-bar panel, including a per-slot custom keyboard shortcut.

### Available Actions

Each tap slot and each 3/4-finger swipe direction can be mapped to any of these:

| Category | Actions |
|---|---|
| **Mouse** | Middle Click · Right Click |
| **Web** | Search Google / Open Link — search the selected text, or open the link under the cursor in a new tab. Enable **Open Links in Background Tab** in Settings to keep the current tab active instead of switching to the new one. |
| **Browser** | Close Tab `⌘W` · New Tab `⌘T` · Reopen Closed Tab `⇧⌘T` · Refresh `⌘R` |
| **Edit** | Copy `⌘C` · Paste `⌘V` · Undo `⌘Z` |
| **System** | Mission Control · App Exposé · Launchpad · Spotlight `⌘Space` |
| **Custom** | **Keyboard Shortcut** — bind any key combo (⌘⇧S, ⌥F4, etc.) to a specific 3F/4F/5F `1T`/`2T`/`3T` slot or 3F/4F swipe direction |
| **Off** | Disabled (gesture passes through to macOS) |

### Tap vs Swipe Detection

Mac Gesture distinguishes taps from swipes/pinches using two filters:

| Check | What it does | Default |
|---|---|---|
| **Duration** | Rejects anything held too long | ≤ 120ms |
| **Movement** | Rejects if fingers drift | ≤ 3mm |

Real taps are 30–100ms with almost no movement. Swipes are 200ms+. The combination catches all taps and rejects everything else.

A 3- or 4-finger vertical swipe is recognized separately: it must move at least 8% of the trackpad height, be clearly more vertical than horizontal, and take 10ms–3s from the start of movement. Holding still before swiping does not count toward the swipe duration. Other swipes are left alone.

| Gesture | Result |
|---|---|
| Quick 3/4/5-finger tap | ✅ Fires the configured tap action |
| 3F vertical swipe up/down | ✅ Fires the configured `3F ↕` action (when enabled) |
| 4F vertical swipe up/down | ✅ Fires the configured `4F ↕` action (when enabled) |
| Slow vertical swipe | ✅ Recognized (movement duration is measured separately) |
| Other multi-finger swipes | ❌ Ignored — passes through to macOS |
| Multi-finger pinch | ❌ Ignored — passes through to macOS |
| Long press | ❌ Ignored (exceeds tap duration) |

---

## Installation

### Download (Recommended)

Grab the DMG from the [latest release](https://github.com/is-harshul/mac-gesture/releases/latest), open it, and drag to Applications.

### Build from Source

```bash
git clone https://github.com/is-harshul/mac-gesture.git
cd mac-gesture
chmod +x build.sh
./build.sh
cp -r build/MacGesture.app /Applications/
open /Applications/MacGesture.app
```

**Requirements:** macOS 12+, Xcode Command Line Tools (`xcode-select --install`). Optional: `brew install librsvg` for icon generation.

### Accessibility Permission

On first launch, grant Accessibility access:

**System Settings → Privacy & Security → Accessibility → toggle MacGesture ON**

> Mac Gesture uses `CGEvent` to simulate mouse/keyboard events. It has zero network access and never collects any data.

### Open at Login

**Enabled by default (macOS 13.0+)**. MacGesture automatically registers itself to launch at login on first run. You can toggle this in the menu bar settings.

For manual setup on older systems:

`System Settings → General → Login Items → + → MacGesture`

---

## Configuration

Click the trackpad icon in the menu bar. The tabs are **3F**, **3F↕**, **4F**, **4F↕**, and **5F**:

- **3F / 4F / 5F** — choose a tap slot (`1T`, `2T`, `3T`), then pick its action.
- **3F↕ / 4F↕** — choose `↑ Up` or `↓ Down`, then pick its action.
- Each finger section has its own master switch.
- **Block Scrolling During 3F/4F Swipe** drops trackpad scroll events while 3/4 fingers are down.
- The same panel also contains tap duration, movement tolerance, multi-tap window, Open at Login, Debug Logging, and Accessibility status.

### Custom Keyboard Shortcuts

Assign **any keyboard shortcut** to 3, 4, or 5 finger taps, or to any 3F/4F swipe direction. In the popover, select "Custom Keyboard Shortcut" for the desired slot, then click **Click to record shortcut...** and press your key combo (⌘⇧S, ⌥F4, ⌃Space, etc.). Every slot and swipe direction has its own shortcut.

### Tap Duration & Movement Tolerance

These settings are shared across all gesture types (3/4/5 finger):

**Tap Duration** — max time fingers can be on the trackpad:

| Setting | Value |
|---|---|
| Very fast | 80ms |
| Fast | 100ms |
| **Default** | **120ms** |
| Comfortable | 150ms |
| Relaxed | 200ms |
| Generous | 250ms |
| Very generous | 350ms |

**Movement Tolerance** — max finger drift allowed:

| Setting | Value |
|---|---|
| Strict | ~1.5mm |
| **Default** | **~3mm** |
| Loose | ~5mm |
| Very Loose | ~8mm |
| Disabled | No check |

All preferences persist across restarts.

---

## How It Works

### Touch Detection

Mac Gesture loads Apple's private `MultitouchSupport.framework` via `dlopen`. This provides raw touch data at ~60–100 fps, before macOS processes it into system gestures.

### Gesture Algorithm

```
When 3+ fingers land:
  → Record start time, finger count, centroid position
  → Track peak finger count + centroid movement each frame

When the first finger lifts:
  → Check for a 3- or 4-finger vertical swipe:
     • peak fingers == exactly 3 or 4
     • movement duration between 10ms and 3s
     • vertical movement ≥ 8% of trackpad height
     • vertical movement ≥ 1.5× horizontal movement

  → Otherwise check for a tap:
     • duration > 20ms
     • duration < threshold (default 120ms)
     • peak fingers == exactly 3/4/5
     • centroid drift < tolerance (default 3mm)
     • an action is configured for that finger count

  ✅ Fire the matching swipe/tap action
  ❌ Reject otherwise → gesture passes through to macOS
```

### Why It Doesn't Conflict with macOS Gestures

Tap detection only fires on sub-120ms touches with <3mm of drift. The 3/4-finger swipe detector requires deliberate vertical movement, so it cannot fire from a tap. Vertical swipes from 5 fingers are ignored.

macOS still receives every touch independently. For a clean `3F ↕` gesture, disable native 3-finger **Mission Control** and **App Exposé** in **System Settings → Trackpad → More Gestures**. For `4F ↕`, disable any native 4-finger vertical gesture. You can keep 3-finger horizontal swipe between spaces.

With scroll blocking enabled, MacGesture uses a HID-level scroll event tap to drop **continuous trackpad scroll events** while 3/4 fingers are down. A 30ms pre-roll guard catches the first events of a very fast swipe, and a momentum guard drops the inertial scroll that follows a fast 3F/4F swipe. Two-finger scrolling starts after that tiny delay, so it still works normally; starting a new two-finger gesture clears the old momentum guard. Mouse-wheel events are unaffected. If several fingers rest on the trackpad during a two-finger scroll, scrolling pauses until enough fingers lift.

---

## Debugging

```bash
/Applications/MacGesture.app/Contents/MacOS/MacGesture
```

Enable **Debug Logging** from the menu:

```
👆 4-finger touch started at (0.450, 0.520)
✅ 4-FINGER TAP! 67ms, moved 0.0042 → Middle Click
🖱️ Middle-click at (834, 502)

👆 3-finger touch started at (0.320, 0.410)
✅ 3-FINGER TAP! 54ms, moved 0.0018 → Copy  (⌘C)
⌨️ Key combo executed

👆 5-finger touch started at (0.500, 0.500)
❌ Rejected 5F: 245ms, moved 0.0031 — duration(245ms)

👆 4-finger touch started at (0.500, 0.400)
👋 4-FINGER SWIPE UP! 310ms, dx 0.0120, dy 0.2310
➡️ 4F Swipe Up → New Tab  (⌘T)

👆 3-finger touch started at (0.480, 0.450)
👋 3-FINGER SWIPE DOWN! total 1680ms, move 620ms, dx 0.0080, dy -0.2050
➡️ 3F Swipe Down → App Exposé
```

---

## Troubleshooting

### "The app is damaged and can't be opened" / "modified or damaged"
This is macOS quarantine — run this in Terminal, then try again:
```bash
xattr -cr /Applications/MacGesture.app
```

### Taps aren't detected
- Verify **Accessibility permission** is on
- **After updates/rebuilds:** toggle Accessibility OFF → ON for MacGesture (binary hash changes, macOS revokes the old grant)
- Run from Terminal, check for `✅ Device 0: started`
- Use **Restart Touch Detection** from the menu

### 3-finger tap conflicts with 3-finger drag
- Make sure you're doing a quick tap (< 120ms), not a press-and-hold
- If needed, increase **Tap Duration** to give yourself more time
- Or disable 3-finger tap and use only 4/5-finger gestures

### 3/4-finger swipes trigger when I don't want them
- Open **3F ↕** or **4F ↕** and turn off its master switch
- Or set the unwanted direction to **Disabled (Off)**
- The detector requires a deliberate vertical movement of at least 8% of the trackpad height
- Turn off **Block Scrolling During 3F/4F Swipe** if extra resting fingers pause two-finger scrolling

### 3-finger swipe opens Mission Control by itself
- macOS is still handling native 3-finger Mission Control/App Exposé
- Set both to **Off** in **System Settings → Trackpad → More Gestures**, then let `3F ↕` handle them

### Some finger counts work but not others
- Check the menu — each gesture is configured independently
- A gesture set to "Disabled (Off)" won't fire

---

## CI/CD

Every push to `main` triggers [GitHub Actions](.github/workflows/release.yml):

1. Runs `./release.sh` (build + DMG)
2. Creates/updates a GitHub Release with the DMG

To publish a new version: bump version in `Info.plist`, push to `main`.

---

## Project Structure

```
mac-gesture/
├── .github/workflows/release.yml   # CI: auto-release on push
├── Sources/main.swift               # Complete app
├── Info.plist                       # Bundle metadata + version
├── icon.svg                         # App icon
├── build.sh                         # Compile + bundle + sign
├── setup-signing.sh                 # One-time stable signing identity
├── install.sh                       # Build + install + relaunch
├── release.sh                       # Build + DMG
├── package_dmg.sh                   # DMG packaging
├── generate_icon.sh                 # SVG → .icns
├── DISTRIBUTION.md                  # Notarization guide
├── LICENSE
├── .gitignore
└── README.md
```

Single Swift file. No Xcode project. No dependencies.

---

## Contributing

Ideas:

- **More actions** — screenshot, do not disturb, volume mute, lock screen
- **Per-gesture duration/movement** — separate thresholds for 3/4/5-finger taps
- **SwiftUI settings window**

---

## License

[MIT](LICENSE)

- Original MacGesture codebase: © 2026 Mac Gesture Contributors
- Multi-tap extension and v4.2.0–v4.5.3 modifications: © 2026 Urcydo and DeepSeek V4.1 Flash (running on the OpenCode harness)
