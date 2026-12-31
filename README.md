# MenuTuck

An original macOS menu-bar icon hider, written from scratch. Click the
chevron to hide the icons left of the separator; click again (or hover) to
bring them back.

- **macOS 27+:** native hiding through Apple's private `MenuBarClientCore`
  assessment-mode allow-list (the same mechanism Vanilla 3 uses). Needs the
  app in `/Applications` and Accessibility / System & App Protection
  Override permission, unless you use the per-app list.
- **macOS 26 and earlier:** the classic expandable-separator technique.

No Screen Recording permission, no telemetry. The only network use is the
update check against this repo's GitHub Releases (in-app install, checksum-verified).

## Features

Optional, off by default (Preferences): hover-to-show, per-app hide list,
custom shortcut recorder, icon styles (chevron/dot/line/eye), hide system
icons, presentation mode (right-click menu), GitHub release update check,
first-run setup guide. Homebrew cask template in
`Casks/menutuck.rb`.

- Click the chevron to hide/show icons left of the `│` separator
- Optional always-hidden section (second separator; icons there only appear
  while Preferences is open)
- Auto-hide again after N seconds (default 5)
- Global keyboard shortcut (default Cmd+Shift+<, changeable in Preferences)
- Start at login (macOS 13+ `SMAppService`)
- Right-click the chevron for the menu

## Install

Download `MenuTuck.zip` from the
[Releases](../../releases) page, unzip it, and move `MenuTuck.app` to
`/Applications`. The build is ad-hoc signed (not notarized), so on first
launch right-click the app and choose **Open**, or allow it in
System Settings → Privacy & Security.

## Build from source (on a Mac)

Requires Xcode or Command Line Tools (`xcode-select --install`).

```bash
cd menu-tuck
./build.sh
open MenuTuck.app
```

First launch of an ad-hoc-signed app: if macOS blocks it, right-click the app
and choose Open, or allow it in System Settings → Privacy & Security.

Move `MenuTuck.app` to `/Applications` if you want start-at-login to stick.

## Arrange your icons

Hold **Cmd** and drag menu bar icons:

- Left of `│` → hidden when collapsed
- Between `│` and the chevron → shown when expanded
- Right of the chevron → always visible

With the always-hidden section enabled there are two `│` separators; icons
left of the leftmost one only show while Preferences is open.

## How this differs from Vanilla

- Vanilla 3 also uses Apple's private `MenuBarClientCore` framework and a
  system visibility assertion (with Device Control permission) to hide icons
  at the system level, plus screenshot covers to mask transitions. MenuTuck
  does not use private APIs, so on notched Macs hidden icons are pushed
  under/behind the notch area rather than removed by the system, and there
  is no screenshot blending.
- No license, no updater, no analytics — it's just your app.

## Requirements

macOS 13 or later (native hiding on macOS 27+). Universal binary (Apple Silicon + Intel).

## License

MIT — see [LICENSE](LICENSE).

## Stable signing (permissions survive updates)

Create a self-signed code-signing certificate named **MenuTuck Signing**
(Keychain Access > Certificate Assistant > Create a Certificate >
Self Signed Root / Code Signing). `build.sh` uses it automatically.
For GitHub releases, export it as a `.p12` and add repo secrets
`SIGNING_CERT_P12_BASE64` (base64 of the file) and
`SIGNING_CERT_PASSWORD`; the workflows import it before building.
