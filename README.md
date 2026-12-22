# Keytone for macOS

Mechanical keyboard sounds for everything you type, in any app. Keytone is a native menu bar app with 71 keyboards and 76 sound sets, based on [1weiho/keytone](https://github.com/1weiho/keytone).

<img src="docs/keytone.png" width="820" alt="The Keytone window: the selected keyboard with its switch, volume and typing sounds controls, above a grid of keyboards to choose from">

**[Download the latest version](https://github.com/hnmnhnmn/keytone-macos/releases/latest)** (macOS 14 or later, Apple Silicon and Intel)

## Install
1. Open the `.dmg`, drag **Keytone** into **Applications**, then open it from there.
2. macOS blocks the first launch because the app is not notarized by Apple. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
3. Click **Allow access** in Keytone, turn it on under **Input Monitoring**, then click **It's on, reopen Keytone**.

Keytone starts at login. You can turn that off in its menu.

**Updating:** macOS asks for Input Monitoring again after each update. If Keytone is already on in the list but stays silent, remove it with the **−** button and add it again.

If that does not help, run this in Terminal, then click **Allow access** in Keytone again:

```sh
tccutil reset ListenEvent com.huy.keytone
```

## Languages
English, Tiếng Việt, 简体中文, 日本語, 한국어, Español, Français, Deutsch, Português (Brasil), Русский, हिन्दी.

Keytone follows your macOS language. To pick another one, use **Language** in the menu or the globe button in the window.

## Privacy
Keytone needs Input Monitoring to know when a key is pressed. It only reads key codes to play sounds. It does not store what you type or send anything over the network.

## Development
Needs the Swift toolchain from Xcode or its command line tools.

| Command | What it does |
|---|---|
| `./build.sh` | Builds `Keytone.app` and runs its self-test |
| `./build.sh --install` | Also copies it to `/Applications` |
| `./scripts/release.sh` | Packs `release/Keytone-<version>.dmg`, using the number in `VERSION` |
| `Keytone.app/Contents/MacOS/Keytone --play` | Plays a few keys through the speakers |

Builds are ad-hoc signed, so macOS asks for permission again after each one. With a signing certificate, use `SIGN_ID="..." ./build.sh` to avoid that.

The code is in `Sources/Keytone`:
- `KeyMonitor.swift` listens for keys system-wide. It skips key repeats and the synthetic keys sent by input methods.
- `SoundEngine.swift` plays the samples with small random changes in pitch, volume and panning. It sleeps after 30 seconds without typing.
- `KeyMap.swift` maps macOS key codes to key positions. `Catalog.swift` reads `Resources/catalog.json`.
- `L10n.swift` reads the translations in `Resources/strings.json`. To add a language, add it to both files and to `CFBundleLocalizations` in `build.sh`.
- `Model.swift`, `Views.swift` and `App.swift` hold the state and the interface.

## Credits and rights
The sounds and pictures come from [1weiho/keytone](https://github.com/1weiho/keytone) and the sources listed in `Resources/catalog.json`. The original repository has no license file, so check the rights before you redistribute or sell anything made from them.
