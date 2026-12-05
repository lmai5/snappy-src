# Snappy

A tiny menu-bar app that snaps windows like Windows does: drag a window to a screen edge or corner,
or use the keyboard, and pick what goes in the other half with Snap Assist.

## Use
- **Drag** a window to the left or right edge for a half, the top edge to maximize, or a corner for a
  quarter. A preview shows where it will land. Dragging a snapped window away restores its size.
- **Snap Assist**: after dragging a window into a half, pick another window for the other half
  (click a card, or ←/→ and ↩). Click anywhere else or press Esc to dismiss.
- **Keyboard** (defaults, all changeable):

  | Shortcut | Action |
  |---|---|
  | ⌃⌥← / ⌃⌥→ | Left / right half; again moves to the next display |
  | ⌃⌥↑ | Top quarter from a half, otherwise maximize |
  | ⌃⌥↓ | Bottom quarter from a half, restore if maximized, otherwise minimize |
  | ⌃⌥↩ | Maximize |
  | ⌃⌥⇧← / ⌃⌥⇧→ | Move to the left / right display |

Menu-bar icon:
- **Enable Snappy**: untick to pause all snapping; the shortcuts are released back to other apps.
- **Keyboard Shortcuts…**: record your own keys, or Restore Defaults.
- **Show Window Previews**: needs Screen Recording; turn off to show app icons in Snap Assist.
- **Launch at Login**
- **Support Snappy…**: opens the website's donation section.

## Free, with donations
Snappy is free. Donations go through Ko-fi (one page shared with Paneshift); the link lives only on the
website (`KOFI_URL` in `public/docs/index.html`), so it can change without an app update.

## Privacy
Window previews are captured only while Snap Assist is open, kept in memory, and never saved or sent
anywhere. The app makes no network requests.

## Build
```bash
./build.sh            # builds build/Snappy.app
./build.sh install    # also copies it to /Applications
swift Scripts/make-icon.swift   # regenerate Resources/AppIcon.icns (and public/docs/icon.png)
Scripts/monitor.sh 5            # print CPU / memory every 5 s
Scripts/uninstall.sh            # remove the app, its settings and permissions
Scripts/release.sh              # signed + notarized release zip (see RELEASING.md)
```
Requires macOS 14+. Grant **Accessibility** (required) and **Screen Recording** (Snap Assist previews
only) in System Settings → Privacy & Security. On first launch a setup window walks through both;
reopen it any time from the menu-bar icon → **Set Up Permissions…**

`build.sh` signs with your Apple Development certificate when one is installed, so permissions survive
rebuilds. Without a certificate it signs ad-hoc, and macOS drops the grants on every rebuild.

## Design notes
- AppKit only (no SwiftUI) to keep idle memory around 11 MB, with zero CPU at idle.
- Hotkeys use Carbon `RegisterEventHotKey` (no event tap). Drag snapping uses a passive global mouse
  monitor; the window's live position comes from the window server, because AX frames aren't updated
  until a title-bar drag ends.
- Windows are never stepped through AX frames (apps re-layout on each step and it looks choppy).
  Keyboard snaps glide the translucent preview to the target, then move the window once.
- Snap Assist, the shortcut editor, and the setup window exist only while open.
- Picking a window in Snap Assist focuses just that window via the private
  `_SLPSSetFrontProcessWithOptions` (loaded with `dlsym`); activating the app publicly would raise
  all of its windows. If the symbols are missing it falls back to the public way.

## License
MIT, see [LICENSE](LICENSE). Downloads, website and release notes: https://github.com/lmai5/snappy (https://lmai5.github.io/snappy/).
