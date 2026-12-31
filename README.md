# MenuTuck

Hide the menu bar icons you don't need, and bring them back with a click,
hover, or shortcut.

![MenuTuck](assets/screenshot-v2.png)

MenuTuck is a small, free macOS utility. It adds a chevron and a separator to
your menu bar. Icons to the left of the separator hide when you click the
chevron, and come back when you click it again.

## Install

1. Download `MenuTuck.zip` from the
   [Releases](https://github.com/SAIF0709/menutuck/releases) page.
2. Unzip it and move `MenuTuck.app` to `/Applications`.
3. Open it. The first time, macOS may block it because the app is not
   notarized — right-click the app and choose **Open**, or allow it in
   System Settings → Privacy & Security.

MenuTuck checks for updates by itself and can install them from inside the
app. Your settings and permissions are kept across updates.

## Use

Hold **Cmd** and drag menu bar icons to arrange them:

- Left of the separator → hidden when collapsed
- Between the separator and the chevron → shown when expanded
- Right of the chevron → always visible

Click the chevron to hide or show. Right-click it for Preferences and other
options. The default shortcut is **Cmd+Shift+<**, and you can change it in
Preferences.

On newer versions of macOS, MenuTuck needs to live in `/Applications` and
needs Accessibility permission (System Settings → Privacy & Security →
System & App Protection Override) to hide icons. The app will tell you if
something is missing. If you use the per-app hide list instead, no permission
is needed.

## Features

Everything below is optional and off by default unless noted:

- Hover over the chevron to show hidden icons
- Per-app hide list — pick apps in Preferences instead of arranging icons
- Always-hidden section for icons you almost never need
- Presentation mode — hide everything except the clock and Control Center
- Hide system icons too, keeping only the clock and Control Center
- Auto-hide again after a few seconds (on by default, 5 seconds)
- Custom keyboard shortcut
- Chevron, dot, or eye icon styles; line, dot, or blank separator
- Start at login, hide on launch
- Automatic update checks, with in-app install

## Requirements

macOS 13 or later. Universal binary (Apple Silicon and Intel).

No account, no ads, no data collected. The only network use is checking this
repo's GitHub Releases for updates.

## Build from source

Requires Xcode or the Command Line Tools (`xcode-select --install`).

```
./build.sh
open MenuTuck.app
```

Releases are signed with a stable self-signed certificate so that macOS
permissions survive updates. To do the same for your own builds, create a
code-signing certificate named **MenuTuck Signing** in Keychain Access
(Certificate Assistant → Create a Certificate → Self Signed Root / Code
Signing) and `build.sh` will use it automatically. For GitHub releases,
export it as a `.p12` and add the repo secrets `SIGNING_CERT_P12_BASE64`
(base64 of the file) and `SIGNING_CERT_PASSWORD`.

## License

MIT — see [LICENSE](LICENSE).
