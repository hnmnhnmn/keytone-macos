# Keytone for macOS and Windows

Mechanical keyboard sounds for everything you type, in any app. Keytone is a native app for the Mac menu bar and the Windows tray, with 71 keyboards, 13 classic switches from [kbsim](https://github.com/tplai/kbsim), 89 sound sets and 11 background sounds, based on [1weiho/keytone](https://github.com/1weiho/keytone).

<img src="docs/keytone.png" width="820" alt="The Keytone window: the selected keyboard with its switch, volume and typing sounds controls, above a grid of keyboards to choose from">

**[Try the sounds in your browser](https://hnmnhnmn.github.io/keytone-macos/)**

**[Download the latest version](https://github.com/hnmnhnmn/keytone-macos/releases/latest)**
- macOS 14 or later, Apple Silicon and Intel: `Keytone-<version>.dmg`
- Windows 10 (1809 or later) and 11: `Keytone-Setup-<version>.exe`

## Install on a Mac
1. Open the `.dmg`, drag **Keytone** into **Applications**, then open it from there.
2. macOS blocks the first launch because the app is not notarized by Apple. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
3. Click **Allow access** in Keytone, turn it on under **Input Monitoring**, then click **It's on, reopen Keytone**.

Keytone starts at login. You can turn that off in its menu.

**Updating:** macOS asks for Input Monitoring again after each update. If Keytone is already on in the list but stays silent, remove it with the **−** button and add it again.

If that does not help, run this in Terminal, then click **Allow access** in Keytone again:

```sh
tccutil reset ListenEvent com.huy.keytone
```

## Install on Windows
1. Open `Keytone-Setup-<version>.exe`. It installs for your account only and needs no administrator.
2. The installer is not signed, so SmartScreen may show "Windows protected your PC". Click **More info**, then **Run anyway**.

Keytone needs no permission on Windows and starts at login. Closing the window keeps it running in the tray: click the icon to open it, right-click it to quit. To update, run the new installer.

Windows does not let normal apps hear keys typed into programs that run as administrator, so those stay silent.

## Background sounds
Rain, thunderstorm, ocean waves, fireplace, night crickets, night train, vinyl crackle, lofi beat, lofi piano, lofi guitar and dreamy pads.

Pick one under **Background** in the menu or the window. It fades in when you type and out five seconds after you stop. Turn off **Only while typing** to keep it playing.

## Languages
English, Tiếng Việt, 简体中文, 日本語, 한국어, Español, Français, Deutsch, Português (Brasil), Русский, हिन्दी.

Keytone follows your system language. To pick another one, use **Language** in the menu or the window (the globe button on a Mac).

## Privacy
On a Mac, Keytone needs Input Monitoring to know when a key is pressed. On Windows it uses a keyboard hook. It only reads key codes to play sounds. It does not store what you type or send anything over the network.

## Development
### Mac
Needs the Swift toolchain from Xcode or its command line tools.

| Command | What it does |
|---|---|
| `./build.sh` | Builds `Keytone.app` and runs its self-test |
| `./build.sh --install` | Also copies it to `/Applications` |
| `./scripts/release.sh` | Packs `release/Keytone-<version>.dmg`, using the number in `VERSION` |
| `Keytone.app/Contents/MacOS/Keytone --play` | Plays a few keys through the speakers |

Builds are ad-hoc signed, so macOS asks for permission again after each one. With a signing certificate, use `SIGN_ID="..." ./build.sh` to avoid that.

`index.html` is the browser sound test, published with GitHub Pages. To try it locally, run `python3 -m http.server` here. `scripts/ambience.py` generates the background sounds, and `scripts/kbsim.py` imports the kbsim switches.

The Mac code is in `Sources/Keytone`:
- `KeyMonitor.swift` listens for keys system-wide. It skips key repeats and the synthetic keys sent by input methods.
- `SoundEngine.swift` plays the samples with small random changes in pitch, volume and panning. It also mixes in the background sound, and sleeps after 30 seconds without typing.
- `KeyMap.swift` maps macOS key codes to key positions. `Catalog.swift` reads `Resources/catalog.json`.
- `L10n.swift` reads the translations in `Resources/strings.json`. To add a language, add it to both files and to `CFBundleLocalizations` in `build.sh`.
- `Model.swift`, `Views.swift` and `App.swift` hold the state and the interface.

### Windows
The code is in `windows/` (C#, WPF, .NET Framework 4.8, which Windows already includes). It uses the same `Resources` as the Mac app. `KeyMonitor.cs`, `SoundEngine.cs` and `KeyMap.cs` match the Swift files of the same name.

GitHub Actions builds the installer and tests it on Windows: every sound, real key presses through a virtual sound card, the window in each language, and install, update and uninstall. See `.github/workflows/windows.yml`. To build it yourself on Windows with the .NET SDK, Python with Pillow, and Inno Setup 6:

```sh
python windows/assets.py
dotnet build windows/Keytone.csproj -c Release
iscc windows/Keytone.iss
```

## Credits and rights
The Switch Collection sounds come from [kbsim](https://github.com/tplai/kbsim) by Thomas Lai, under the MIT license in `Resources/licenses/kbsim.md`. They were trimmed and leveled for Keytone.

The other keyboard sounds and pictures come from [1weiho/keytone](https://github.com/1weiho/keytone) and the sources listed in `Resources/catalog.json`. The original repository has no license file, so check the rights before you redistribute or sell anything made from them. The background sounds are generated by `scripts/ambience.py` and contain no recordings.

The Windows app uses [NAudio](https://github.com/naudio/NAudio) and [WPF UI](https://github.com/lepoco/wpfui), both under the MIT license.
