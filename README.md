# Dew — a tiny, permission-free menu bar icon hider for macOS

English | [简体中文](README.zh-CN.md)

[![Download DMG](https://img.shields.io/github/v/release/HAOGRE/Dew?label=Download%20DMG&style=for-the-badge)](https://github.com/HAOGRE/Dew/releases/latest)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue?style=for-the-badge)
![Universal](https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey?style=for-the-badge)
![MIT License](https://img.shields.io/badge/license-MIT-green?style=for-the-badge)

**Dew hides the menu bar icons you rarely use behind a single door icon. Click the door to bring them back.**
It is a lightweight, free and open-source alternative to menu bar managers like **Bartender**, **Ice**, **Thaw** and **Hidden Bar**, for people who want a clean menu bar without granting any permissions.

- **No permissions at all**: no Accessibility, no Screen Recording, no Input Monitoring
- **No divider**: the door itself is the boundary, and it never moves or jumps
- **Tiny**: about 220 KB to download; one Swift source file, no third-party libraries, no private APIs
- **macOS 26 and macOS 27**, universal binary for Apple silicon and Intel
- **Follows your system language** (English / 简体中文)

## Download and install

1. Download `Dew-x.y.z.dmg` from [**Releases**](https://github.com/HAOGRE/Dew/releases/latest), open it, and drag **Dew** into **Applications**.
2. Dew is not notarized by Apple, so the first launch is blocked with an "unverified developer" message.
   Open **System Settings → Privacy & Security** and click **Open Anyway** near the bottom.
   Or run this once in Terminal: `xattr -dr com.apple.quarantine /Applications/Dew.app`
3. Optional: right-click the door → **Launch at Login**.

Run Dew from **Applications**. macOS remembers menu bar positions per app location: if you later move Dew.app to another folder, the door starts over at the far left (right-click it → **Repair Hidden Area…** if needed, then ⌘-drag your icons back).

## How to use

1. A door icon appears in the menu bar. **Hold ⌘ and drag** any icon to the left of the door to hide it.
2. **Click the door** (or the empty space left of it) to show the hidden icons. Click it again, or anywhere else in the menu bar, to hide them.
3. With **Hide Automatically** on, they hide again one second after you leave the menu bar.
4. **Right-click the door** for settings: Hide Automatically, Icon Spacing, Launch at Login.

While you ⌘-drag in the menu bar, hidden icons show up so you can drag them in and out.
When a new app puts its icon in the menu bar for the first time, Dew shows the hidden icons for 20 seconds so you notice it.

## Dew vs. Bartender, Ice, Thaw and Hidden Bar

| | Dew | Bartender | Ice / Thaw | Hidden Bar |
|---|---|---|---|---|
| Price | Free, open source | Paid | Free, open source | Free, open source |
| System permissions | None | Accessibility and more | Accessibility and more | None |

What makes Dew different: no visible divider (the door is the boundary), the door never moves, the download is about 220 KB, and the whole app is one readable source file.

Dew deliberately does one thing: hide and show. It has no always-hidden section, no global hotkey, and it never moves icons for you. If you need those features, Bartender and Ice / Thaw are great choices.

## Build from source

```sh
./build.sh     # builds build/Dew.app
./release.sh   # builds the universal DMG in dist/
```

Requires Xcode / Swift 6.2 or later.

## License

[MIT](LICENSE)

## How it works

Dew creates a door status item plus a few invisible spacer items to its left. To hide, it widens the spacers until macOS has no room for the icons beyond them; to show, it shrinks them to 1 point. Everything uses public AppKit APIs. Every design decision, with the measurements behind it (animations, the click highlight, notched displays, multiple displays, full-screen apps), is documented in the [Chinese README](README.zh-CN.md) and in comments in [`Sources/Dew/main.swift`](Sources/Dew/main.swift).

## Known limitations

- Tested on macOS 27.2; macOS 26 support uses the long-standing approach other menu bar hiders use but is not tested on real hardware.
- Not tested on a MacBook with a notch or on real external displays (virtual displays only).
- Esc closes Dew's hint bubble only while Dew is the active app (watching keys in other apps would need Input Monitoring permission).

---

**Keywords**: macOS menu bar manager, hide menu bar icons, menu bar organizer, status bar icon hider, Bartender alternative, Ice alternative, Thaw alternative, Hidden Bar alternative, Dozer alternative, free, open source, no permissions, macOS 26 Tahoe, macOS 27.
