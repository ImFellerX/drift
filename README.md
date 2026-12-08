<div align="center">

# ❄︎ Drift

**Live, interactive snow for your Mac desktop.**

Snow falls over your desktop, settles on your windows and Dock, and slides off when you move things.
Scoop up snowballs, build snowmen, and keep an eye on the fox.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SpriteKit-F05138?logo=swift&logoColor=white)
![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

<img src="docs/demo.gif" width="800" alt="Drift demo: snow settling on windows, a snowball being thrown, a window shaken clear, a snowman, the fox, Santa and the snowplough">

</div>

---

## Features

### Snow that reacts to your desktop
- **Realistic snowfall** with depth. Near flakes are larger and faster, far flakes drift behind. Wind comes in gusts, and your pointer stirs the flakes as it moves.
- **Snow settles** on the tops of your windows and on the Dock. It builds into soft drifts and spills over the edges.
- **Drag a window** and its snow slides off and lands on whatever is below. A slow, careful drag keeps it.
- **Shake a window** back and forth and all its snow flies off.
- **Overlapping windows** are respected. Snow behind a window stays hidden behind it.

### Play in the snow
- **Snowballs:** click a pile of snow to scoop one up, then drag and let go to throw it. Thrown hard, it bursts into powder.
- **Snowmen:** stack three snowballs and they become a snowman with a scarf, carrot nose and stick arms.
- **The fox** wanders along the bottom of the screen. It sits and watches your pointer, naps, and shows hearts when you click it. If you leave a snowman alone too long, the fox pounces on it.
- **The snowplough** drives out when the snow gets deep and climbs onto the Dock to clear it.
- **Santa** flies across the sky during the holiday season, leaving a trail of sparkles.
- **Christmas trees:** plant up to three, then click them to hang ornaments.

### Matching wallpapers
Five winter wallpapers are painted by code at your display's native resolution and set on every screen in one click. **Restore My Wallpaper** puts your old one back.

| Moonlit Pines | Aurora Ridge | Cabin at Dusk |
|:---:|:---:|:---:|
| <img src="docs/moonlit-pines.jpg" width="260"> | <img src="docs/aurora-ridge.jpg" width="260"> | <img src="docs/cabin-dusk.jpg" width="260"> |

| Blue Hour Village | Misty Forest |
|:---:|:---:|
| <img src="docs/blue-hour-village.jpg" width="260"> | <img src="docs/misty-forest.jpg" width="260"> |

### Respectful of your Mac
- **Clicks pass through** the snow. Drift only catches a click when your pointer is on snow, a snowball, the fox or a tree.
- Works on **every display and every Space**, including full-screen apps.
- Drops to 30 fps in **Low Power Mode**, and pauses when the screen sleeps or locks.
- No network access and no tracking. Your settings stay on your Mac.

---

## Install

1. Download **`Drift.zip`** from the [latest release](../../releases/latest) and unzip it.
2. Move **Drift.app** into your **Applications** folder.
3. Open it. Drift isn't notarized by Apple, so the first time macOS may say it can't verify the developer. To get past this, either:
   - **Right-click** Drift.app → **Open** → **Open**, or
   - open **System Settings → Privacy & Security** and click **Open Anyway**.

A ❄︎ icon appears in your menu bar. That's where all the controls are.

### Optional: snow on the Dock
To make snow settle exactly on top of the Dock, choose **Enable Snow on the Dock…** from the menu and allow Drift under **System Settings → Privacy & Security → Accessibility**. Drift only uses this to read where the Dock is. Without it, snow settles along a line just above the Dock area.

---

## Controls

Everything is in the ❄︎ menu bar icon:

| Control | What it does |
|---|---|
| **Pause / Resume Snow** | Turns the whole effect on or off |
| **Snowfall · Wind · Flake size** | Live sliders |
| **Send Out a Snowman** | Drops a snowman onto the screen under your pointer |
| **Plant a Christmas Tree** | Up to three; click a tree to decorate it |
| **Call the Snowplough** | Clears the Dock and ground |
| **Send Santa** | Any time of year |
| **Shake All Snow Off** | Clears every window at once |
| **Wallpapers** | Pick a matching wallpaper, or restore your own |
| **Launch at Login** | Starts Drift automatically |

---

## Build from source

You need macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/ImFellerX/drift.git
cd drift
./build.sh          # builds build/Drift.app (universal)
open build/Drift.app
```

`./build.sh --zip` also packages `build/Drift.zip` for a release.

`./Tools/make-demo.sh` regenerates `docs/demo.gif`. It runs the real snow engine offscreen over a staged desktop, driven by a script.

### How it works

| File | Role |
|---|---|
| `AppDelegate.swift` | Menu bar UI, one transparent overlay window per display, sleep/power handling |
| `WindowTracker.swift` | Reads on-screen window frames 30× a second; reads the Dock's frame via Accessibility |
| `SnowScene.swift` | The simulation: flakes, falling clumps, snowballs, snowmen, fox, plough, Santa, interaction |
| `Pile.swift` | Height-map snowbanks with slumping, edge spills and occlusion clipping |
| `Characters.swift` | The fox, plough, sleigh, trees and snowman decorations, all drawn from shapes in code |
| `Wallpapers.swift` | Procedural wallpaper painter (Core Graphics) |

The overlay sits above normal windows and ignores the mouse. Each frame, Drift checks whether the pointer is over something you can interact with and only then takes clicks, so the rest of your desktop works as normal.

---

## Contributing

Issues and pull requests are welcome, whether it's a bug, a new wallpaper, or a new winter critter.

## Credits

Inspired by the snow effect in [Snowora](https://snowora.app). Drift is an independent, open-source project, not affiliated with Snowora. All of its code and artwork are original.

## License

[MIT](LICENSE)
