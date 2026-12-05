# Dew — a tiny, permission-free menu bar icon hider for macOS

English | [简体中文](README.zh-CN.md)

[![Download DMG](https://img.shields.io/github/v/release/HAOGRE/Dew?label=Download%20DMG&style=for-the-badge)](https://github.com/HAOGRE/Dew/releases/latest)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue?style=for-the-badge)
![Universal](https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey?style=for-the-badge)
![MIT License](https://img.shields.io/badge/license-MIT-green?style=for-the-badge)

**Dew hides the menu bar icons you rarely use behind a calm side curtain. Click once to bring them back.**
It is a lightweight, free and open-source alternative to menu bar managers like **Bartender**, **Ice**, **Thaw** and **Hidden Bar**, built for people who want a clean menu bar without granting any system permissions.

- **No permissions at all**: no Accessibility, no Screen Recording, no Input Monitoring
- **No permanent divider**: the toggle icon itself is the boundary, and its position never moves or jumps
- **Five crisp vector icon styles**: **Door**, **Pocket (`⫿`)**, **Dewdrop**, **Dots (`•••`)**, and **Chevron (`‹ ›`)** — switch anytime from the right-click menu
- **Tiny & self-contained**: ~2.5 MB universal DMG (including native macOS 26/27 Icon Composer Liquid Glass `AppIcon.icon` supporting Light, Dark, Clear, and Tinted appearances); entire app logic in one Swift file ([`Sources/Dew/Dew.swift`](Sources/Dew/Dew.swift)), zero third-party libraries, zero private APIs
- **macOS 26 and macOS 27**, universal binary for Apple silicon and Intel
- **Follows your system language** (English: **Dew** / 简体中文: **侧幕**)

## Download and install

1. Download `Dew-x.y.z.dmg` from [**Releases**](https://github.com/HAOGRE/Dew/releases/latest), open it, and drag **Dew** into **Applications** (displayed as **侧幕** on Simplified Chinese systems).
2. Dew is not notarized by Apple, so the first launch shows an "unverified developer" prompt.
   Open **System Settings → Privacy & Security** and click **Open Anyway** near the bottom.
   Or run once in Terminal: `xattr -dr com.apple.quarantine /Applications/Dew.app`
3. Optional: right-click the Dew icon → **Launch at Login**.

Run Dew from **Applications**. macOS remembers menu bar positions per app path: moving `Dew.app` later makes its status item start over at the far left (right-click it → **Repair Hidden Area…** if needed, then ⌘-drag your icons back).

## How to use

1. A toggle icon appears at the left of your menu bar icons on first launch. **Hold ⌘ and drag** icons you rarely use **to the left of Dew** to hide them *(drag icons left — don't drag Dew itself to the right)*.
2. While holding **⌘** in the menu bar, hidden icons automatically expand and a subtle `1pt` boundary mark appears so you can see the exact threshold.
3. **Click Dew** (or the empty space left of it) to reveal hidden icons. Click it again, or click empty space outside the drawer, to hide them.
4. With **Hide Automatically** on, hidden icons slide away 1 second after your pointer leaves the menu bar (never while a menu or menu-bar popover is open).
5. **Right-click Dew** for settings: Hide Automatically, **Icon Style** (*Door / Pocket / Dewdrop / Dots / Chevron*), **Icon Spacing** (*Compact / Medium / System Default*), Repair Hidden Area (shown automatically whenever needed), and Launch at Login.

When a newly launched app places an icon in the menu bar for the first time, Dew automatically expands for 20 seconds so you don't miss it.

## Dew vs. Bartender, Ice, Thaw and Hidden Bar

| | Dew | Bartender | Ice / Thaw | Hidden Bar |
|---|---|---|---|---|
| Price | Free, open source | Paid | Free, open source | Free, open source |
| System permissions | None | Accessibility + Screen Recording | Accessibility + Screen Recording | None |
| Visible divider bar | None | Optional | Optional | Required (`\|`) |

Dew deliberately does one thing well: hide and show. It has no always-hidden second bar, no global hotkey, and never moves other apps' icons behind your back. Icons you never want to see at all can be turned off directly in **System Settings → Menu Bar**.

## Build & test from source

```sh
swift test     # runs the unit test suite (layout geometry, multi-display math, ghost shield, icon styles)
./build.sh     # builds build/Dew.app
./release.sh   # builds the universal DMG in dist/
```

Requires Xcode / Swift 6.2 or later.

## How it works

Dew places a fixed-width toggle item in `NSStatusBar.system` with four `1pt` invisible spacer items immediately to its left (using a per-app `NSStatusItemSpacing = 0` preference so expanded icons sit flush against the toggle with no gap). To hide, Dew widens the spacers (respecting macOS 27's half-screen per-item width cap across multi-display and notched setups) in a two-step choreography so icons smoothly slide left without flashing macOS's `«` overflow mark; to show, it shrinks them back to `1pt`.

Transparent non-activating `ClickCatcher` panels suppress macOS 27's status-item capsule press highlight, let you click the empty space left of the toggle to expand, and shield fading icons during the `0.7s` slide-out window (across both manual clicks and auto-hide) so clicking recently vacated space reopens the drawer instead of triggering a half-faded icon's popover. Every measurement and edge case is documented in [README.zh-CN.md](README.zh-CN.md) and [`Sources/Dew/Dew.swift`](Sources/Dew/Dew.swift).

## Known limitations

- **Full-screen apps & auto-hidden menu bar**: transparent click-catcher overlays step aside whenever the menu bar may hide so they never intercept clicks meant for app content; pressing Dew or the empty bar in full-screen shows macOS's native capsule highlight. Holding **⌘** also steps aside so native dragging works.
- **Crowded narrow screens**: if a narrow display (e.g. 1280pt wide) cannot fit all expanded icons at once, macOS places the overflow into its native `«` menu while keeping Dew's toggle visible.
- **Dismissing hint bubbles with Esc**: `Esc` closes Dew's hint popover only while Dew is the active app (global key listening would require Input Monitoring permission; hints also close on click or after 20 seconds).
- **Hardware coverage**: verified frame-by-frame on macOS 27.2 (including virtual 2560pt/3600pt multi-display setups and resolution switches); macOS 26 fallback and physical notched MacBooks rely on public AppKit geometry APIs (`auxiliaryTopRightArea`).

## License

[MIT](LICENSE)

---

**Keywords**: macOS menu bar manager, hide menu bar icons, menu bar organizer, status bar icon hider, Bartender alternative, Ice alternative, Thaw alternative, Hidden Bar alternative, Dozer alternative, free, open source, no permissions, macOS 26 Tahoe, macOS 27.
