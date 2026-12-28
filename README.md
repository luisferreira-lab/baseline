# Baseline

![The Baseline strip along the bottom of the screen, with two enlarged views of its widgets](docs/hero.png)

<sub>Rendered by the app with sample data (`--demo`), over an illustrated background.</sub>

A thin strip of **live widgets along the bottom edge of your Mac's screen**. It
spans the full width, sits in a single row, and slides away when a window needs
the space. Touch the bottom edge with the pointer to bring it back.

Sibling project of [Outlines](https://github.com/luisferreira-lab/outlines),
which turns the edges of the trackpad into controls.

## Widgets

| Widget | What it does |
|---|---|
| Clock | Eleven faces, a different one each day or the one you pick, in four colors |
| Weather | Current conditions and the next hours for a city you choose, in °C or °F |
| Day strip | Today and the next days, up to two weeks; click to open the day in Calendar |
| Agenda | Next events today; click to join the meeting or open Calendar |
| Focus timer | 25, 50 or 90 minutes; survives sleep and relaunch |
| Ambient sound | Rain, sea, campfire or wind, generated live with no audio files |
| Now playing | Track, artwork, progress and controls for Spotify and Apple Music |
| CPU, memory, GPU, temperature | Line or ring |
| Network | Download and upload speed |
| Top apps | The busiest apps, by CPU or memory |
| Claude usage | Session and weekly limits, read from Claude Code |
| Apps | Pinned apps plus the ones currently open. Hover to preview their windows, right-click to keep or quit |
| Trash | Open it, drop files on it, or empty it |

Right-click a widget for its options, or right-click the strip to add widgets.
Drag to reorder.

**Drag the handle on a widget's right edge to widen it.** The extra room shows more, not
just bigger: more days, the next hours of weather, more events and apps, longer
charts, the date beside the clock. Double-click the handle to reset it.

![The eleven clock faces](docs/faces.png)

The interface is in English and Brazilian Portuguese, following the
system language. With more than one display, each gets its own strip; turn off
**Show on every display** to keep only the main one.

## Requirements
- macOS 14 or later (developed and tested on Apple Silicon, macOS 26.6)
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is only needed for the desktop widgets and Shortcuts actions.

## Build and run
```sh
make check   # build and run the self-check in the terminal
make run     # build, sign, install to ~/Applications and open
```
Other targets: `make app` (builds `build/Baseline.app`), `make install`, `make clean`.

### With desktop widgets and Shortcuts
```sh
brew install xcodegen
make xcode   # build with Xcode, sign with your free Apple account, install and open
```
This adds three macOS widgets (clock, focus and weather) and actions for Shortcuts
and Siri: start, pause or reset focus, play or stop a sound, change the clock face.
It needs an Apple Development certificate (Xcode > Settings > Accounts). The build
carries no provisioning profile, so there is no 7-day renewal as on iPhone.
Running `make run` later replaces this version with the plain one.

## Living with windows and the Dock
Only the system Dock can reserve screen space on macOS, so Baseline has to get
out of the way instead. Right-click the strip and use **When a window touches it**
to hide the strip (default), keep it behind windows, or keep it on top.

The Dock uses the same edge. Hide it (`Option + Command + D`) and move it to one
side in System Settings > Desktop & Dock.

## Permissions
Nothing is requested at launch. Each permission is asked for when you use the
widget that needs it:

| Permission | Used for |
|---|---|
| Calendar | Agenda |
| Automation | Now playing, opening a day in Calendar, emptying the Trash |
| Notifications | End of a focus session |
| Screen Recording | Window previews on pinned apps |
| Accessibility | Bringing the exact window you clicked in a preview to the front (optional) |

## Privacy
Settings stay on your Mac. The only services contacted are
[Open-Meteo](https://open-meteo.com), with the city you typed, and the artwork
address Spotify provides for the current track. Window previews stay in memory
and are discarded when the preview closes. Baseline does not use your location.

## Claude usage
The widget reads a small file that Claude Code's status line writes. Ask Claude Code:

> Set my status line to `~/Applications/Baseline.app/Contents/Resources/claude-usage.sh`.
> If I already have a status line, pass its command as arguments to that script.

It needs `jq`, and the numbers appear after the first response in a session.

## Stable signing identity
`make` signs with the identity named by `SIGN_ID`. If it is not in your keychain,
the app is signed ad-hoc and macOS **asks for the permissions again after every
build**. To avoid that, create a local self-signed code-signing identity once, as
described in the
[Outlines README](https://github.com/luisferreira-lab/outlines#stable-signing-identity),
then run `make SIGN_ID="My Local Signing" run`.

## Adding a widget
1. Write its SwiftUI view in a new file in `Sources/`.
2. Add one entry to `Catalog.all` in `Sources/Catalog.swift`, with its options and
   menu actions.

The strip, menus, drag and drop and saved settings pick it up from there.

## Warning: private and undocumented APIs
The temperature widget calls **private IOKit functions**, looked up at runtime,
and GPU usage reads undocumented registry fields. Both **may break with any macOS
update**; without a sensor, temperature falls back to the system's thermal level.
For the same reason the app cannot be distributed on the Mac App Store. Use at
your own risk.

## Contributing
See [CONTRIBUTING.md](CONTRIBUTING.md).

## License
MIT - see [LICENSE](LICENSE).

## Em português
Baseline é uma faixa fina de widgets na borda de baixo da tela do Mac, de ponta a
ponta e em uma linha só: relógio, clima, dias, agenda, foco, sons, música,
sensores do sistema, apps e lixeira. Ela some quando uma janela chega nela e volta
quando você encosta o mouse na borda. Requer macOS 14+ e as Command Line Tools
(o Xcode só é preciso para os widgets do macOS e os Atalhos, com `make xcode`). A interface segue o idioma do sistema, em português ou inglês. Use `make check` para validar e `make run` para instalar. Atenção: a
temperatura usa funções privadas da Apple, que podem quebrar em atualizações do
macOS.
