# Using Classic Taskbar

The [README](../README.md) has the overview. This page has every feature, setting and side effect in detail.

- [Bar](#bar)
- [Start menu and search](#start-menu-and-search)
- [Taskbar buttons](#taskbar-buttons)
- [System tray](#system-tray)
- [Show Desktop](#show-desktop)
- [Menus and settings](#menus-and-settings)
- [Minimize animation](#minimize-animation)
- [Screen space and maximizing](#screen-space-and-maximizing)
- [Settings files](#settings-files)

## Bar

The bar is 40 points tall and sits at the bottom of every display, or only the ones you pick. It is always on top, appears on every Space and stays out of full-screen apps. Clicking it never takes the focus away from your window.

There is no menu bar icon, because the menu bar can be hidden entirely. Settings and Quit are in the taskbar's right-click menu. Opening the app a second time while it's running shows the settings window.

## Start menu and search

Open Start with the Start button, the search box or **Ctrl+Esc** (a Carbon hot key that needs no permission).

- The list is alphabetical with letter headers. It is built from `/Applications`, `/System/Applications`, their `Utilities` folders and `~/Applications`.
- Type to filter. ↑/↓ move the selection, Enter launches the top match and Esc closes the menu.
- Right-click an app to open it, pin or unpin it, or show it in Finder.
- The rail on the left has user, Documents, Pictures, Settings and Power. Power offers Lock, Sleep, Log out, Restart and Shut down.
- Restart, Shut down and Log out send loginwindow the same Apple events as the Apple menu, so macOS asks for confirmation and apps can ask to save or cancel.

The search box collapses to an icon on displays narrower than 1600 points. You can also set it to icon-only or hide it.

To open Start with the Windows key alone (Cmd on a PC keyboard), add a Karabiner-Elements rule that maps a lone `left_command` tap to `control + escape`.

## Taskbar buttons

- Pinned apps come first, then running apps, one icon per app. The combine setting is *always*, *when the taskbar is full* or *never* (one labeled button per window).
- A running app has an underline. The active app has a lighter background and a full-width underline, and an app with several windows looks stacked.
- **Left click** launches the app, brings it to the front, or minimizes its window if it is already active. With several windows it shows the previews. Ctrl+click cycles through the windows instead.
- **Hover** shows window previews. Click one to raise that window. Click its ✕, or middle-click it, to close the window.
- **Middle click** opens a new window by sending Cmd+N, or launches the app.
- **Right click** opens a jump list with the windows, a new window, Pin/Unpin, Close and Quit.
- **Drag** to reorder. The order of pinned apps is saved; running apps keep their place for the session. "Lock the taskbar" turns dragging off.

## System tray

- **Overflow arrow**, only when you have hidden tray icons in the settings.
- **Network**: Wi-Fi signal strength or Ethernet. Click for Wi-Fi settings.
- **Bluetooth**: a menu that turns it on or off and connects or disconnects paired devices.
- **Volume**: click for a slider, scroll to adjust, middle-click to mute.
- **Battery**: percentage and time remaining.
- **Input language**: `ENG`, `KA`, `RU` and so on, with a second line when two layouts share a language. Click to pick a layout, scroll to cycle.
- **Clock**: time over date. Click for a calendar.
- **Notifications**: opens Notification Center where possible, see [Known limitations](../README.md#known-limitations).

## Show Desktop

The first click on the sliver at the far right hides every app that has a window open. The second click brings back exactly those apps, in the same order, with the one you were using active. If you open something in between, the next click hides that too.

macOS doesn't let menu bar apps be hidden, so a window of one of those stays.

## Menus and settings

Right-click empty taskbar space for Task Manager (Activity Monitor), search options, the Task View button, Show the desktop, Lock the taskbar, settings and Quit. Right-click the Start button for a menu like the one of Win+X.

The settings window covers displays, combine mode, small buttons, search style, the Task View button, the minimize animation, tray icons, 12 or 24-hour clock, launch at login and the state of the permissions.

**Launch at login** uses `SMAppService` and is off by default. It registers the copy of the app you're running, so turn it off and on again if you move the app.

## Minimize animation

macOS always aims its minimize animation at the Dock. When you minimize or restore a window *from the taskbar*, Classic Taskbar covers the screen for about a third of a second with a picture of itself without the window, moves a picture of the window into (or out of) the button, and lets macOS do the real thing underneath. Turn it off with "Minimize windows into their taskbar button".

- It needs both Accessibility and Screen Recording. macOS's own animation is used without them, with Reduce Motion on, for full-screen windows, and when the pictures aren't ready within 80 ms of the click.
- The yellow button, Cmd+M, and windows minimized by apps and other tools keep macOS's animation.
- A playing video stands still while the cover is up.
- Pictures exist only in memory. A minimized window's picture is kept to grow it back, for up to 8 windows, and dropped when the window is restored or closed.
- The cover lets clicks through and disappears by itself within a second, even if the taskbar hangs or quits.

## Screen space and maximizing

macOS has no public way for an app to reserve screen space the way the Dock does. Windows don't know about the bar, so zooming a window can put its bottom edge under it.

A window manager that can leave a gap solves this. In [Rectangle](https://rectangleapp.com), set a gap of **40** at the bottom of the screen. The "small taskbar buttons" setting shrinks the icons but keeps the bar at 40 points, so the gap stays right.

An auto-hidden Dock still appears when the pointer reaches the bottom edge, behind the taskbar. Moving the Dock to a side avoids that. Classic Taskbar doesn't change the settings of Rectangle, the Dock or any other app.

## Settings files

Everything is stored as JSON in `~/Library/Application Support/ClassicTaskbar/`:

- `settings.json`: `enabledDisplays` (a list of display UUIDs, or `null` for all), `combineMode`, `smallIcons`, `clockStyle`, `launchAtLogin`, `locked`, `searchStyle`, `showTaskView`, `animateMinimize`, `hiddenTrayItems`, `permissionsExplained`.
- `pinned.json`: pinned apps in order, each with `bundleID`, `path` and `name`. The first run pins Finder, Safari, Ghostty (if installed) and System Settings.

Missing keys fall back to defaults and unknown ones are ignored. Quit the app before editing, or it may overwrite your changes.
