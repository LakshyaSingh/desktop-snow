<p align="center"><img src="docs/icon.png" width="112" alt="Desktop Snow icon"></p>
<h1 align="center">Desktop Snow</h1>
<p align="center">A little winter for your Mac. Snow falls over your desktop, settles on your windows,<br>and every so often Santa flies by.</p>

<p align="center"><img src="docs/hero.jpg" alt="Snow falling over a desktop with string lights, frosted corners, a snow-topped window, a lit Christmas tree and Santa's sleigh crossing the sky"></p>

## What it does

- **Snow with real weather.** A breeze that comes and goes, and gusts that sweep across the screen. It keeps falling while you switch Spaces, and over full-screen apps too if you like.
- **Snowdrifts.** Flakes settle along the Dock and the tops of your windows, even ones that fill the screen. Sweep the snow off with your pointer, or shake a window and it slides off. Close one and the lot comes down, landing on whatever is below.
- **Deeper while you're away.** Take a break and you'll come back to a buried desktop, with drifts along the foot of the screen. They shrink back about a minute after you return.
- **Santa.** A gilded sleigh and four galloping reindeer, with sleigh bells and a "Ho ho ho!". He visits more often on Christmas Eve.
- **A Christmas tree** in the corner of your desktop. It stays behind your windows, its presents peeking out beside the Dock. Click it to light it up. Now and then a snowman turns up beside it.
- **Frost.** Ice creeps in from the corners. Wipe it away with your pointer, or your finger on a Mac with a touch screen, and it slowly freezes over again.
- **String lights** under the menu bar that twinkle, and swing out of the way of your pointer.
- **Snow inside your wallpaper.** Flakes pass *behind* whatever stands in the foreground of the picture.
- **Fireworks** at midnight on New Year's Eve, or whenever you like.

Everything is click-through, so it never gets in the way.

<p align="center"><img src="docs/santa.gif" alt="Santa's sleigh pulled by galloping reindeer"></p>

| Christmas tree | Snowdrifts |
| :---: | :---: |
| ![A lit Christmas tree with presents in the corner of the desktop](docs/tree.jpg) | ![Snow lying along the top of a window](docs/drifts.jpg) |
| **Snow on the Dock** | **A visiting snowman** |
| ![Snow lying along the Dock and a window, with drifts gathering in the corners of the screen](docs/dock.jpg) | ![A smiling snowman in a Santa hat and striped scarf beside the lit Christmas tree](docs/snowman.jpg) |
| **Frost** | **Fireworks** |
| ![Feathery frost in a corner of the screen](docs/frost.jpg) | ![Fireworks bursting over a dimmed desktop](docs/fireworks.jpg) |

## Install

**[Download Desktop Snow](https://github.com/LakshyaSingh/desktop-snow/releases/latest)** for macOS 14 or later, on Apple silicon or Intel.

1. Open the `.dmg` and drag **Desktop Snow** into **Applications**.
2. Open it. The first time, macOS will say it can't check the app, because it isn't notarized by Apple (that needs a paid developer account). Click **Done**.
3. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

You only need to do that once. A snowflake then appears in your menu bar.

## Using it

**Click** the snowflake in the menu bar to turn everything on or off. **Right-click** it to choose what you'd like: snow, frost, lights, the tree and Santa each have their own tile.

Under **Options**, pick **Everywhere** for snow in front of your windows, even over full-screen apps, or **Desktop only** to keep the falling snow and frost behind them. Snow still settles on top of your windows, and Santa still flies in front. Nothing but falling snow ever shows over a full-screen app.

<p align="center"><img src="docs/menu.jpg" width="640" alt="The menu, in light and dark mode"></p>

## Easy on your Mac

Snow is slow, so there's no need to work hard at it.

- **It mostly sleeps.** Paths for the flakes are planned a second or two ahead and handed to macOS to animate. The app itself wakes about twice a second and uses around 1% of a CPU core on an M5 Pro.
- **It draws at 60 frames a second,** not 120. In testing that cut graphics power for plain snow from about 0.24 W to 0.14 W.
- **It eases off on battery,** in Low Power Mode or when the Mac runs hot: fewer flakes, 30 frames a second, steady lights.
- **It stops completely** when the screen is asleep or locked.
- **It respects Reduce Motion.** With that switched on in System Settings, nothing falls or twinkles. Snow just settles quietly.

## Privacy

It collects nothing. About once a day it asks GitHub whether there's a newer version, and tells you in the menu if there is; you can turn that off under **Options**. It also asks when you click **Check for Updates**. When you click **Update**, it downloads the new version from GitHub, checks that it's genuine, and reopens. It never goes online for anything else.

To let snow settle, it reads the *positions* of your windows and the Dock, never what's in them, and it asks for no special permissions. The wallpaper's foreground is found on your Mac with Apple's Vision framework. It keeps a small log of its own events in `~/Library/Logs/DesktopSnow.log`.

## How it's made

It's plain Swift with no dependencies. Most of the art is made by code too:

| | |
| --- | --- |
| **Santa's team** | Sculpted in 3D, with fur grown hair by hair, and rendered in Blender ([`art/blender`](art/blender)) to a 20-frame gallop |
| **Christmas tree** | Also Blender: 1.4 million needles, 330 fairy lights and six presents ([`tree.py`](art/blender/tree.py)) |
| **Snowman** | Modelled in Blender with crumbly snow, a plush hat, and a scarf knitted loop by loop ([`art/blender/snowman.py`](art/blender/snowman.py)) |
| **Frost** | *Grown*, by simulating ice crystals freezing in from the edges of a cold pane ([`art/frost.metal`](art/frost.metal)) |
| **Fireworks** | Every star follows its own path, with drag and gravity ([`Fireworks.swift`](Sources/Fireworks.swift)) |
| **Icon** | Layers for Icon Composer, written by [`make-icon.mjs`](make-icon.mjs) |

[`art/README.md`](art/README.md) explains how to make your own reindeer or frost.

One thing to know: to keep snow falling smoothly through a Space switch, [`OverlaySpace`](Sources/main.swift) uses a private macOS feature. If a future macOS removes it, the app falls back to ordinary windows. The Dock's outline comes from an undocumented call too ([`Desktop.swift`](Sources/Desktop.swift)); without it, the Dock would just stay bare. It also means the app couldn't go on the Mac App Store as it is.

## Credits

The sounds are real recordings, all public domain or CC0. Thank you to:

- **Joseph Sardin** ([BigSoundBank](https://bigsoundbank.com)) for Santa's laugh
- **The Midnite Wolf** for the sleigh bells
- **lezer** and **stephan** (PDSounds) for the fireworks

Details are in [`art/sounds/CREDITS.md`](art/sounds/CREDITS.md). Built with [Claude Code](https://claude.com/claude-code).

## Licence

[MIT](LICENSE). The sounds are public domain or CC0.
