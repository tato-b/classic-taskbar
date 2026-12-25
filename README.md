# Classic Taskbar

A free, open-source taskbar for macOS in the style of the Windows 10 taskbar (dark theme): Start menu, combined app buttons with hover previews, a system tray with an input-language indicator and two-line clock, and a Show Desktop sliver. Written to replace uBar for someone whose muscle memory comes from Windows and Ubuntu.

![Taskbar](docs/bar.png)

| Start search | Hover previews | Calendar |
| --- | --- | --- |
| ![Start](docs/start-search.png) | ![Previews](docs/thumbnails.png) | ![Calendar](docs/calendar.png) |

The images are offscreen renders of the real views (`--render-preview --demo`) with made-up apps and window titles. The gray stands in for the desktop showing through the blur. With Screen Recording granted, the previews show live window images instead of the app icon.

> **Status:** the app builds cleanly and its logic passes `--self-test`. The bar and flyouts have been checked as offscreen renders, and `--dump-windows` has been checked against real windows. The GUI has **not** yet been launched on a real screen, so mouse and keyboard interaction is untested. Expect rough edges on first run.

Not affiliated with Microsoft or Apple. It uses no Microsoft logos, fonts, icons or other assets: glyphs are SF Symbols and the Start button is a neutral grid.

## Features

- **Bar** on the bottom of every display (or the ones you pick). It's 40 px tall, always on top and on every Space, and clicking it never steals focus. Dark blur, white glyphs, accent underlines. It stays out of full-screen apps, as on Win10.
- **Start menu** (Start button, the search box, or **Ctrl+Esc**):
  - An alphabetical list of apps with letter headers, built from `/Applications`, `/System/Applications`, the two `Utilities` folders and `~/Applications`.
  - Type to filter instantly ("Best match"). ↑/↓ move the selection, Enter launches the top match and Esc closes the menu.
  - Right-click an app for Open, Pin/Unpin to taskbar or Show in Finder.
  - The rail has user, Documents, Pictures, Settings and Power buttons. Power offers Lock, Sleep, Log out, Restart and Shut down.
  - Restart, Shut down and Log out send loginwindow the same Apple events as the Apple menu. macOS shows its usual confirmation, and apps can ask to save or cancel.
- **Search box** ("Type here to search") opens Start with the search field focused. On displays narrower than 1600 pt it collapses to an icon (as Win10 does), and you can switch it to icon-only or hide it.
- **Task View** button opens Mission Control.
- **Taskbar buttons**
  - Pinned apps plus running apps, combined per app as icons (the Win10 default).
  - Combine modes: always / when the taskbar is full / never (one labeled button per window).
  - A running app gets an underline. The active app gets a lighter background and a full-width underline. Multi-window apps get the stacked look.
  - Left click:
    - launches the app if it isn't running
    - activates it if it's in the background
    - minimizes the focused window (or hides the app) if it's already active
    - shows the window previews if the app has several windows (Ctrl+click cycles through the windows instead)
  - Windows minimized from the taskbar shrink into their button and grow back out of it (see [Minimize animation](#minimize-animation)).
  - Hover shows window previews after a short delay. Click a preview to raise that exact window (AXRaise), click its ✕ or middle-click it to close that window.
  - Middle-click opens a new window: Cmd+N is sent to the app, or the app is launched if it isn't running.
  - Right-click opens a jump-list menu: the window list, the app name (new window), Pin/Unpin, and Close window or Close all windows (a normal quit, so apps can ask to save).
  - Drag a button to reorder. The pinned order is saved, and running apps keep their place for the session. Pinned apps always stay ahead of unpinned ones (pin an app to move it into that group), and "Lock the taskbar" turns dragging off.
  - Minimized windows are listed. Windows on other Spaces are listed when macOS reports them (see known gaps).
- **System tray**:
  - an overflow chevron (only when you've hidden tray icons in settings)
  - network (Wi-Fi with signal strength, or Ethernet; a click opens Wi-Fi settings)
  - volume: a click opens a slider, scrolling adjusts it, middle-click mutes
  - battery, with a Win10-style percentage and time-remaining tooltip and a click-to-open flyout
  - input language: `ENG` / `KA` / `RU`, with a second line (`US` / `ABC`) when two layouts share a language. A click lists your keyboard layouts to switch, and scrolling cycles through them.
  - a two-line clock (time over date), with a full-date tooltip and a calendar flyout (live seconds, month navigation)
  - a notifications button (see known gaps)
- **Show Desktop sliver** at the far right edge. The first click hides every app with a window open. The second click unhides exactly those apps, in the same order, and reactivates the one you were using. If you open something in between, the next click hides that too, and the one after brings everything back. The taskbar itself never hides. macOS doesn't let menu bar apps be hidden, so a window of one of those stays.
- **Right-click on empty taskbar space**: Task Manager (Activity Monitor), Search options, Show Task View button, Show the desktop, Lock the taskbar, Taskbar settings, and Quit. Right-click the Start button for a Win+X–style menu.
- **Settings window**:
  - which displays get a bar
  - combine mode
  - small buttons
  - search style
  - Task View button
  - minimize animation
  - which tray icons show
  - 12/24-hour clock (or follow the system)
  - launch at login (off by default)
  - permission status
  - quit

There is no menu-bar icon (the menu bar can be hidden entirely), so settings and Quit live on the taskbar's right-click menus. Opening the app again while it's running also shows the settings window.

## Build and run

You need macOS 14 or later and the Xcode Command Line Tools (full Xcode isn't needed).

```sh
scripts/build-app.sh            # release build + self-test + build/ClassicTaskbar.app
scripts/build-app.sh --clean    # same, from scratch
```

Before the first run, **quit uBar**. Both bars sit at the bottom edge and would overlap. Then start the app:

```sh
open build/ClassicTaskbar.app
```

To quit, right-click empty taskbar space → **Quit Classic Taskbar**, or use the Quit button in Taskbar settings. Running the app a second time while it's already running just opens settings.

You can keep the app in `build/`, or copy it wherever you like. Each copy is a separate app as far as macOS permissions are concerned.

### Checking it without the GUI

```sh
B=.build/release/ClassicTaskbar     # or build/ClassicTaskbar.app/Contents/MacOS/ClassicTaskbar
$B --self-test                      # pure-logic checks; exits non-zero on failure
$B --dump-windows                   # the buttons and tray state the bar would show, then exits
$B --render-preview /tmp/preview    # PNGs of the bars and flyouts; no window is shown
$B --render-preview /tmp/preview --demo   # same with made-up apps (used for docs/)
```

None of these modes opens a window, writes settings or asks for permissions. `--dump-windows` needs no permissions, but window titles may be blank without Accessibility or Screen Recording. When run from a terminal, macOS checks the *terminal's* permissions, not the app's.

## Permissions

The taskbar works without any permission, with fewer features. On first launch, if something is missing, it shows a one-time window that explains what each permission does. You can reopen it later from Taskbar settings → Permissions. The app never changes privacy settings itself: its buttons open System Settings or show the standard macOS prompt.

| Permission | Where | What it enables |
| --- | --- | --- |
| **Accessibility** | System Settings › Privacy & Security › Accessibility | Raising the exact window you click, minimizing on click, closing windows from previews and the menu, listing minimized windows and window titles, middle-click Cmd+N, instant updates when windows open or close (AX observers), and Esc closing flyouts when focus is elsewhere. Without it the app falls back to hiding/unhiding whole apps and a 3-second refresh. |
| **Screen Recording** | System Settings › Privacy & Security › Screen & System Audio Recording | Window thumbnails (ScreenCaptureKit), the minimize animation, and titles of windows on other Spaces. Previews are captured on hover, kept in memory for a few seconds and never saved. Pictures for the animation are never saved either (see [Minimize animation](#minimize-animation)). macOS may ask you to relaunch the app after granting it. |
| Automation (loginwindow), maybe | prompted by macOS | macOS may ask once when you first use Restart, Shut down, Log out or Sleep from Start, since those are Apple events sent to loginwindow. |

**Rebuilding resets permissions.** The app is signed ad-hoc, so every rebuild changes its signature and macOS may silently ignore the old grant. If a granted permission stops working after a rebuild, remove Classic Taskbar from the list in System Settings and add it again (the **+** button, then `build/ClassicTaskbar.app`).

## Minimize animation

macOS always aims its minimize animation at the Dock, and offers no way to change that. When you minimize or restore a window *from the taskbar*, Classic Taskbar covers the screen for about a third of a second with a picture of itself without the window, moves a picture of the window into (or out of) the button, and lets macOS do the real thing underneath. The real window is never moved. Turn it off with "Minimize windows into their taskbar button" in the settings.

- It needs both Accessibility and Screen Recording. macOS's own animation is used without them, with Reduce Motion on, for full-screen windows, and when the pictures aren't ready within 80 ms of the click.
- The yellow button, Cmd+M, and windows minimized or restored by apps and other tools keep macOS's animation.
- A playing video stands still while the cover is up.
- Pictures exist only in memory. A minimized window's picture is kept to grow it back, for up to 8 windows, and dropped when the window is restored or closed. Growing back shows the window as it looked when it was minimized, then fades to its current content.
- The cover lets clicks through and disappears by itself within a second, even if the taskbar hangs or quits.

## Screen space and maximizing

macOS has no public way for a third-party app to reserve screen space the way the Dock does. Windows don't know about the bar, so a plain "zoom" or a full-height drag can end up under it.

This setup relies on **Rectangle**, which already leaves a **40 px gap at the bottom** when maximizing. That matches the bar height, so keep the gap at 40. The "small taskbar buttons" setting shrinks the icons but keeps the bar at 40 px for the same reason. The app doesn't change Rectangle or any other app's settings.

The auto-hidden **Dock** still pops up when the pointer reaches the bottom edge, and it appears *behind* the taskbar. If that bothers you, consider moving the Dock to a side or giving its auto-hide a long delay. Classic Taskbar doesn't change Dock settings.

## Keyboard

- **Ctrl+Esc** opens and closes Start (the Win10 shortcut). It's a Carbon hot key and needs no permission.
- To open Start with the Windows key alone (which acts as Cmd on a PC keyboard), you could add a Karabiner-Elements rule that maps "left_command alone" to `control + escape`. This repo doesn't change your Karabiner config. Check first that a lone Cmd tap isn't already bound to something else.

## Settings and data

Everything is stored as JSON in `~/Library/Application Support/ClassicTaskbar/`:

- `settings.json`: displays (`enabledDisplays`, a list of display UUIDs, or `null` for all), `combineMode`, `smallIcons`, `clockStyle`, `launchAtLogin`, `locked`, `searchStyle`, `showTaskView`, `animateMinimize`, `hiddenTrayItems`, `permissionsExplained`.
- `pinned.json`: pinned apps in order, each with `bundleID`, `path` and `name`. The first run seeds Finder, Safari, Ghostty (if installed) and System Settings.

Unknown or missing keys fall back to defaults, so hand edits are safe. Quit the app before editing, or it may overwrite your changes.

**Launch at login** uses `SMAppService` and is **off** by default. Turning it on registers whichever copy of the app you're running. If you later move the app, turn the option off and on again.

## Known gaps

- **No reserved screen space.** See above: maximizing depends on Rectangle's 40 px gap.
- **Windows on other Spaces.** The CoreGraphics list includes them, but without an Accessibility element, so they appear only when they have a title (that needs Screen Recording). Clicking one activates its app, and macOS switches to a Space with that app's windows if "When switching to an application, switch to a Space with open windows" is on. There's no public API to raise one specific window on another Space.
- **Minimized windows** have no live preview. The card shows the app icon instead.
- **Notification Center** has no public API. The button tries to press the menu-bar clock through Accessibility, which opens Notification Center. When the menu bar is hidden (as with yabai here), that element doesn't exist and the button opens Notifications settings instead.
- **Tray icons from other apps** (menu-bar extras) can't be hosted, so the overflow chevron only holds this app's own hidden tray icons.
- **Wi-Fi network name** isn't shown, because macOS requires Location permission to read the SSID. The tray shows Wi-Fi/Ethernet and signal strength.
- **No unread badges or flashing buttons.** Other apps' Dock badges and attention requests aren't available through public API.
- **Not implemented:** Start tiles, recent files in jump lists, the A–Z letter grid, Aero Peek on hover, dragging files or apps onto the bar to pin (right-click → Pin instead), and per-display button filtering (every bar shows all apps).
- **Middle-click new window** sends Cmd+N, which most apps use for a new window but not all. It needs Accessibility.
- **Two undocumented system functions** are used, both looked up at runtime with fallbacks and neither needing SIP changes:
  - `_AXUIElementGetWindow` maps AX windows to window IDs, as Rectangle and AltTab do.
  - `SACLockScreenImmediate` locks the screen. The fallbacks are posting Ctrl+Cmd+Q, then display sleep.
- **Screen Recording reminders.** Recent macOS versions periodically ask whether an app may keep recording the screen, and can show a recording indicator during captures.
- **Untested interaction.** See the status note at the top: the GUI was never launched during development.

## Project layout

```
Sources/TaskbarCore/            Pure logic, no AppKit, covered by --self-test
  Settings.swift                Settings + pinned JSON models and store
  TaskModel.swift               Task items, AX+CG window merge, ordering
  MinimizeLogic.swift           When to animate minimizing, where to, and how long pictures are kept
  TaskLayout.swift              Button layout per combine mode, flyout/preview geometry
  AppSearch.swift               Start menu sections and search ranking
  TrayLogic.swift               Input labels, volume/battery/network text, clock, calendar, Show Desktop state
Sources/ClassicTaskbar/
  App/                          Entry point, delegate, shared services, Ctrl+Esc hot key
  Bar/                          Bar window and layout, flyout base, Show Desktop, theme
  Start/                        Start menu panel, app catalog, power actions
  Tasks/                        Window model/scanner, AX helpers, buttons, strip, jump lists, actions,
                                minimize animation
  Thumbnails/                   ScreenCaptureKit capture, preview panel and hover logic
  Tray/                         Tray view, flyouts, services (CoreAudio, IOKit, Network, TIS)
  Settings/                     Settings controller/window, launch at login
  Permissions/                  Permission checks and the explanation window
  Diagnostics/                  --self-test, --dump-windows, --render-preview, icon renderer
scripts/build-app.sh            Release build → build/ClassicTaskbar.app (ad-hoc signed)
Resources/Info.plist            Bundle template (LSUIElement, usage strings)
```

## License

MIT. See [LICENSE](LICENSE).

## Stable signing (keep permissions across rebuilds)

An ad-hoc signature changes with every build, so macOS forgets the Accessibility and
Screen Recording grants after each rebuild. If your login keychain has a code-signing
identity named **Classic Taskbar Local Signing**, `scripts/build-app.sh` signs with it
instead, and the grants survive rebuilds. To create one (self-signed, local only):

```sh
cat > cert.cnf <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Classic Taskbar Local Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -config cert.cnf
P=$(/usr/bin/openssl rand -hex 12)
/usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 -passout pass:$P -name "Classic Taskbar Local Signing"
security import id.p12 -k ~/Library/Keychains/login.keychain-db -P $P -T /usr/bin/codesign
rm key.pem id.p12 cert.cnf
```

The certificate doesn't need to be trusted. After switching from ad-hoc signing, remove
the old Classic Taskbar entries once (`tccutil reset Accessibility io.github.tato-b.ClassicTaskbar`,
same for `ScreenCapture`) and grant again. A new bundle ID also needs both grants again, and "Launch at login" turned off and on once. Set `SIGN_IDENTITY_NAME` to use another identity.
