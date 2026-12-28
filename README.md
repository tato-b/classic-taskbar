# Classic Taskbar

A Windows 10-style taskbar for macOS, written in Swift and AppKit with no dependencies. It has a Start menu, app buttons with window previews, a system tray and a Show Desktop button.

![The taskbar with the Start menu open](docs/desktop.png)

| Search | Window previews | Calendar |
| --- | --- | --- |
| ![Start menu search results](docs/start-search.png) | ![Previews of two Finder windows](docs/thumbnails.png) | ![Calendar flyout](docs/calendar.png) |

Labels instead of icons, one button per window:

![Taskbar buttons with labels](docs/never-combine.png)

The pictures are drawn by the app itself with made-up windows (`--render-preview --demo`). On a real screen the bar is slightly transparent, and with Screen Recording allowed the previews show the live windows.

## Features

- **Start menu** with all apps, instant search, pinning and power options. Opens with Ctrl+Esc.
- **Taskbar buttons** for pinned and running apps, combined or one per window, with previews on hover and jump lists on right-click. Drag to reorder.
- **Click to minimize**, with windows shrinking into their button and growing back out of it.
- **System tray** with network, Bluetooth, volume, battery, input language, clock and calendar.
- **Show Desktop** at the far right. The second click brings everything back as it was.
- **Every display** gets a bar, or only the ones you choose.

[docs/USAGE.md](docs/USAGE.md) describes all of it, including the settings.

## Requirements

- macOS 14 Sonoma or later
- To build it yourself: the Xcode Command Line Tools (`xcode-select --install`). Xcode isn't needed.

It is developed and used on Apple silicon with macOS 27. The code also compiles for Intel and targets macOS 14, but it hasn't been run on either.

## Install

### Download

Get `ClassicTaskbar.zip` (Apple silicon) from the [latest release](https://github.com/tato-b/classic-taskbar/releases/latest), unzip it and move the app to your Applications folder.

The app is not notarized by Apple, so macOS blocks it the first time. Try to open it once, then go to **System Settings > Privacy & Security** and click **Open Anyway**.

### Build

```sh
git clone https://github.com/tato-b/classic-taskbar.git
cd classic-taskbar
scripts/build-app.sh
open build/ClassicTaskbar.app
```

If another taskbar such as uBar is running, quit it first, or the two overlap. To quit Classic Taskbar, right-click an empty part of it.

## Permissions

The taskbar works without any of these, with fewer features. A window explains them on first launch, and you can open it again from the settings.

| Permission | What it is for |
| --- | --- |
| **Accessibility** | Raising, minimizing and closing single windows, window titles, minimized windows, and new windows on middle click. Without it, whole apps are hidden and shown instead. |
| **Screen Recording** | Window previews and the minimize animation. Pictures stay in memory and are never saved. |
| **Bluetooth** | The Bluetooth menu. |
| **Automation** | macOS may ask once when you first use Restart, Shut down, Log out or Sleep. |

macOS ties permissions to the app's signature. If you build the app yourself, they are forgotten after each build unless you [sign it with a certificate of your own](docs/DEVELOPMENT.md#stable-signing).

## Known limitations

- **Maximized windows can reach under the bar**, because macOS doesn't let apps reserve screen space. A window manager with a 40-point gap at the bottom [solves this](docs/USAGE.md#screen-space-and-maximizing).
- **Windows on other Spaces** are listed only when macOS reports their title, and clicking one activates its app, not that exact window.
- **Notification Center** has no public API. The button presses the menu bar clock through Accessibility. If the menu bar is hidden, it opens the Notifications settings instead.
- **Menu bar icons of other apps** can't be shown in the tray.
- **The Wi-Fi name** isn't shown, since macOS requires the Location permission for it.
- **No unread badges** or flashing buttons. Other apps' badges aren't available to an app like this one.
- **Not implemented:** Start tiles, recent files in jump lists, Aero Peek, dropping files on the bar, a different set of buttons for each display, and a light theme.
- Interaction has no automated tests. The self-test covers the logic only.

## Contributing

Bug reports and pull requests are welcome. For a bug, say what you clicked, what you expected and what happened, and add the macOS version. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains the code and how to check a change. When macOS and Windows 10 disagree, Windows 10 wins.

Changes are listed in the [changelog](CHANGELOG.md).

## Related projects

- [classic-explorer](https://github.com/tato-b/classic-explorer): a Windows 10-style file explorer for macOS
- [gnome-screenshot-mac](https://github.com/tato-b/gnome-screenshot-mac): Ubuntu's Print Screen tool for macOS

## License

[MIT](LICENSE). The app contains no Microsoft logos, fonts, icons or other assets. Glyphs are Apple's SF Symbols, and the Start button is a neutral grid. This project is not affiliated with Microsoft or Apple.
