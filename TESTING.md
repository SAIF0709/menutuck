# Testing MenuTuck on your Mac

## 1. Build

Unzip the project, open Terminal, then:

```bash
cd ~/Downloads/menu-tuck
./build.sh
open MenuTuck.app
```

If `swiftc` is missing, run `xcode-select --install`, wait for it to finish,
then run `./build.sh` again.

If macOS blocks the app, right-click `MenuTuck.app` → **Open** → **Open**.

You should see a chevron (`›`) and a `│` separator appear in the menu bar.

**macOS 27+ only:** quit MenuTuck, drag `MenuTuck.app` into `/Applications`,
and launch it from there (the system ignores hiding for apps elsewhere).
The first time you click the chevron it will ask for Accessibility
permission (macOS 27.3: System & App Protection Override — add MenuTuck
with the + button if needed, pick Override System Protections), then
click the chevron again.

## 2. Arrange icons

Hold **Cmd** and drag menu bar icons:

- Drag 2–3 icons to the **left** of the `│`
- Keep 1–2 icons to the **right** of the chevron

## 3. Checklist

- [ ] Click the chevron → icons left of `│` disappear
- [ ] Click the chevron again → they come back
- [ ] Wait 5 seconds after showing → they auto-hide
- [ ] Press **Cmd+Shift+<** → icons toggle
- [ ] Right-click the chevron → menu appears (Preferences, Quit)
- [ ] Preferences opens; enable "always-hidden section" → a second `│` appears
- [ ] Close Preferences → icons left of the second `│` stay hidden
- [ ] Quit from the right-click menu → chevron and separators disappear

## 4. If something fails

Copy the exact Terminal error (or describe what happened) and send it back
for a fix. A screenshot of your menu bar helps too.

## New in 1.1 (all optional, off by default)

- [ ] Preferences shows sections; per-app list shows your menu bar apps
- [ ] Hover toggle: hover chevron while hidden -> icons show
- [ ] Icon styles change the chevron (dot/line/eye)
- [ ] Record shortcut: Record, press e.g. Cmd+Option+M, then use it
- [ ] Per-app list: tick an app, enable the list, collapse -> only it hides
- [ ] System icons toggle: collapse -> Wi-Fi/battery/sound hide, clock stays
- [ ] Presentation Mode (right-click): everything hides except chevron+clock
- [ ] Setup Guide from right-click menu; app icon shows in Finder
