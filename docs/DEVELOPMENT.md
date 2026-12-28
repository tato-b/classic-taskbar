# Development notes

## Layout

```
Sources/TaskbarCore/       Pure logic without AppKit, covered by --self-test
Sources/ClassicTaskbar/
  App/                     Entry point, delegate, shared services, Ctrl+Esc hot key
  Bar/                     Bar window and layout, flyout base, Show Desktop, theme
  Start/                   Start menu, app catalog, power actions
  Tasks/                   Window model and scanner, Accessibility helpers, buttons, jump lists,
                           minimize animation
  Thumbnails/              ScreenCaptureKit capture, preview panel and hover logic
  Tray/                    Tray view, flyouts, services (audio, power, network, Bluetooth, input)
  Settings/                Settings controller and window, launch at login
  Permissions/             Permission checks and the window that explains them
  Diagnostics/             The command line modes below
scripts/build-app.sh       Release build, self-test, app bundle, signature
Resources/Info.plist       Bundle template; the script fills in the version
```

## Checking without the GUI

```sh
B=.build/release/ClassicTaskbar           # or build/ClassicTaskbar.app/Contents/MacOS/ClassicTaskbar
$B --self-test                            # logic checks; exits non-zero on failure
$B --dump-windows                         # the buttons and tray state the bar would show
$B --render-preview /tmp/preview          # PNGs of the bar and flyouts
$B --render-preview /tmp/preview --demo   # the same with made-up apps; the images in docs/ come from this
```

None of these shows a window, writes settings or asks for permissions. Run from a terminal, macOS checks the *terminal's* permissions, not the app's, so `--dump-windows` may show blank titles.

What the self-test can't cover is interaction: clicks, hovering, dragging and the animations need a try on a real screen. Quit any other copy of the app first, since a second one only opens the settings of the first.

## Stable signing

An ad-hoc signature changes with every build, so macOS forgets the Accessibility and Screen Recording grants after each rebuild. If your login keychain has a code-signing identity named **Classic Taskbar Local Signing**, `scripts/build-app.sh` signs with it and the grants survive. Set `SIGN_IDENTITY_NAME` to use another one.

To create one (self-signed, for this Mac only):

```sh
cd "$(mktemp -d)" && umask 077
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
/usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 -passout "pass:$P" -name "Classic Taskbar Local Signing"
security import id.p12 -k ~/Library/Keychains/login.keychain-db -P "$P" -T /usr/bin/codesign
rm key.pem id.p12 cert.cnf cert.pem
```

The certificate doesn't need to be trusted. After switching from ad-hoc signing, remove the old grants once and grant them again:

```sh
tccutil reset Accessibility io.github.tato-b.ClassicTaskbar
tccutil reset ScreenCapture io.github.tato-b.ClassicTaskbar
```

## Undocumented functions

These have no public equivalent. All are looked up at run time with a fallback, and none needs changes to System Integrity Protection.

- `_AXUIElementGetWindow` maps Accessibility windows to window IDs, as Rectangle and AltTab do.
- `SACLockScreenImmediate` locks the screen. The fallbacks are posting Ctrl+Cmd+Q and then display sleep.
- `IOBluetoothPreferenceGetControllerPowerState` and `IOBluetoothPreferenceSetControllerPowerState` read and switch Bluetooth power. Without them the menu has no on/off item.
