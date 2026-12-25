# Atmosphere

Atmosphere is a free Mac app that plays the sound of real places behind scenes that move. Use it to work,
rest or fall asleep. It works offline, needs no account, and all of its source code is here.

**[Download for Mac](https://github.com/Karan071/Atmosphere/releases/latest)** |
[Try the sounds in your browser](https://karan071.github.io/Atmosphere/) |
[Report a problem](https://github.com/Karan071/Atmosphere/issues)

![Discover screen with a sakura featured card, search and a grid of scenes](docs/screenshots/discover.jpg)

| Immersive player | Focus settings |
|---|---|
| ![Flip clock counting down a focus round in the immersive player](docs/screenshots/player.jpg) | ![Pomodoro timer in Settings, with tabs for schedules and stats](docs/screenshots/focus.jpg) |

## Install

1. Download `Atmosphere-<version>.zip` from [Releases](https://github.com/Karan071/Atmosphere/releases/latest).
2. Open it and move **Atmosphere** to Applications.
3. Open the app. macOS says **"Atmosphere" Not Opened**. Choose **Done**, not **Move to Trash**.
4. Go to **System Settings > Privacy & Security**, scroll down to **Security**, and choose **Open Anyway**.

You only do this once.

macOS warns you because the app is signed without a paid Apple certificate, so Apple has not checked it.
The source is all here, and each release has a SHA-256 checksum:

    shasum -a 256 -c Atmosphere-<version>.zip.sha256

No account or login is needed. Atmosphere needs macOS 14 or later, on Apple silicon or Intel.

## Get started

1. In **Discover**, click a scene to play it. Click it again to pause.
2. In **Studio**, set the level of each sound, add others, or import your own audio.
3. Choose **Save as New Mix** to keep your version. It appears in **Saved**.
4. Choose **Immerse** to fill the window with the scene.
5. Set a sleep timer from the player or the menu bar, and the sound fades out when it ends.

The sound keeps playing when you close the window. Use the menu bar icon to control it or to quit.

## Scenes

| Scene | Category | What you hear |
|---|---|---|
| Rainy Library | Study | Soft rain against tall windows, a quiet room, far-off thunder. |
| Deep Focus | Work | Warm brown noise under a slow drone. |
| Cozy Cabin | Relax | A crackling fire while wind and rain pass outside. |
| Forest Morning | Nature | Birdsong, a small stream and stirring leaves. |
| Ocean Escape | Nature | Rolling waves, sea wind and distant gulls. |
| Midnight Coding | Work | A mellow synth pad with rain on the glass. |
| Japanese Cafe | Relax | A murmuring cafe on a rainy afternoon. |
| Mountain Night | Nature | High wind and crickets under the stars. |
| Train Journey | Travel | Wheels on the rails and the hum of the carriage. |
| Summer Evening | Nature | Crickets and a light breeze at dusk. |
| Gentle Rain | Relax | Light rain with a distant wind. |
| Sleep Sanctuary | Sleep | Deep brown noise and gentle rain to drift off to. |
| Hanami Afternoon | Sakura | Petals falling through a full canopy, birdsong and a light breeze. |
| Blossom Riverbank | Sakura | Slow water beneath a long row of cherry trees. |
| Spring Mountain | Sakura | A wide river, open wind and blossoms below the hills. |
| Night Blossom | Sakura | Soft rain on lit streets and pink trees after dark. |
| Lantern Hanami | Sakura | Torchlight, night insects and a quiet drone, after an old print. |

## Keyboard shortcuts

| Keys | Action |
|---|---|
| Space | Play or pause, except while typing or with keyboard navigation on |
| Command-Return | Play or pause |
| Command-Z | Undo a change to the sounds, picture or scene |
| Option-Command-Right Arrow | Next scene |
| Option-Command-Left Arrow | Previous scene |
| Escape | Leave the immersive player |
| Control-Command-F | Full screen, in the immersive player |
| Option-Command-P | Play or pause from any app. Turn it on in Settings > General. |

## Features

- 17 scenes to start from, five of them a sakura pack
- 14 real field recordings and 5 generated sounds, looped without an audible cut
- Layered looping audio with per-layer volume, mute, fades and a peak limiter
- Your own mixes, favorites, recently played and local audio import
- 16 photographic scenes with animated petals, rain, fire and water, and Reduce Motion support
- Liquid Glass controls on macOS 26 and later
- Immersive player, menu bar player and sleep timer
- Four app icons with light and dark versions, chosen in Settings > Icon
- Optional smart features, off by default, in Settings > Intelligence: living mix, visuals that follow
  the sound, time-of-day suggestions, habit learning and a smart sleep timer
- A Pomodoro timer, started from the Focus button in the player
- Optional schedules with a wake-up fade-in, and listening stats, in Settings > Focus
- A flip clock over the picture in the player while a focus or sleep timer runs, with its opacity in
  Settings > Focus
- Media keys, headphone buttons and Control Center, plus an optional Option-Command-P shortcut from any app
- Search across scenes and sounds, and sorting by favorites or name
- Mix sharing with small `.atmosphere` files

Schedules need the app open and the Mac awake.

## Share a mix

Choose **File > Export Current Mix**, and attach the `.atmosphere` file to an issue or send it to a friend.
To add one, open the file or choose **File > Import Mix**. The file is plain JSON with sounds, levels and a
picture. It never contains imported audio.

## Troubleshooting

**There is no Open Anyway button.** Open the app again, choose **Done**, and go straight back to
**Privacy & Security**. The button appears only after a blocked attempt, and for about an hour.

**The audio device did not respond.** This can happen just after the Mac wakes or when you change headphones
or speakers. Wait a moment and press Play again.

**A schedule did not start.** Atmosphere must be open and the Mac awake at that time.

**An imported sound shows a warning.** Atmosphere plays your file from where it is. If you moved it to another
disk or deleted it, import it again.

For anything else, [open an issue](https://github.com/Karan071/Atmosphere/issues) with your macOS version
and what you did just before the problem.

## Uninstall

Quit Atmosphere and move it to the Trash. To remove your mixes and settings too, run:

    rm -r ~/Library/Application\ Support/Atmosphere
    defaults delete io.github.atmosphere-app.Atmosphere

Your own audio files are not touched.

## Build and run

    ./Scripts/build-app.sh      # universal dist/Atmosphere.app
    open dist/Atmosphere.app
    swift test

You need Xcode 26 or later, or open `Package.swift` in it. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Layout

- `Sources/AtmosphereCore`: models, sound library, synthesis, audio engine, persistence, app state
- `Sources/Atmosphere`: SwiftUI and AppKit interface
- `Sources/AudioGuard`: turns audio hardware failures into errors that Swift can handle
- `Tests`: unit tests, including offline audio rendering
- `docs`: the [website](https://karan071.github.io/Atmosphere/)
- `Assets`: the app icon, redrawn with `swift Scripts/make-icon.swift`

## Releasing

`./Scripts/package.sh` writes the zip and checksum to `dist/`. Pushing a `v` tag that matches `VERSION`
makes GitHub Actions publish a release.

The [changelog](CHANGELOG.md) lists what is in each version.

## Privacy

No accounts, analytics or network code. Imported audio is referenced where it is and never copied.
If you turn on habit learning, listening stats or schedules, that data stays in the app's preferences on this Mac.

## License

The source code, the generated sounds, the app icons and the template definitions are released
under the [MIT License](LICENSE). Copyright (c) 2026 Karan071.

The MIT License does not cover the items below, which keep their own terms.

| Material | Terms |
|---|---|
| 16 scene photographs and artwork | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), public domain dedication. Credits below. |
| 14 sound recordings | CC0, Public Domain Mark or CC BY 4.0, as listed in the sound credits below. **Rain and Waves are CC BY 4.0: keep their credit if you reuse them.** |
| Interface symbols (SF Symbols) | Supplied by macOS under Apple's [Xcode and Apple SDKs Agreement](https://developer.apple.com/support/terms/). They are not part of this repository. |

The app has no third-party code dependencies. It links only Apple's system frameworks.
The screenshots above show these photographs and Apple's interface elements.

### Sound credits

| Sound | Recorded by | License | Source |
|---|---|---|---|
| Rain | alex36917 * | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | [Freesound 524605](https://freesound.org/people/alex36917/sounds/524605/) |
| Waves | Luftrum * | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | [Freesound 48412](https://freesound.org/people/Luftrum/sounds/48412/) |
| Birds | kvgarlic * | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | [Freesound 156826](https://freesound.org/people/kvgarlic/sounds/156826/) |
| Stream | gluckose * | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | [Freesound 333987](https://freesound.org/people/gluckose/sounds/333987/) |
| Fireplace | inchadney | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | [Internet Archive](https://archive.org/details/FireFavorite) |
| Thunder | Albert Murillo | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | [Internet Archive](https://archive.org/details/250677CroonerStorm) |
| Light Rain | alas23/sala | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Pakalniai, Lithuania](https://archive.org/details/aporee_15551_18103) |
| Wind | Felix Blume | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Tall Grass Prairie, Oklahoma](https://archive.org/details/aporee_38613_44126) |
| Breeze | Yponomeutaneko ! | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Trégastel, France](https://archive.org/details/aporee_45007_51137) |
| Leaves | Yponomeutaneko ! | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Ploumanach, France](https://archive.org/details/aporee_34703_39899) |
| Seagulls | reghal.y | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Montréal, Canada](https://archive.org/details/aporee_54263_62038) |
| Crickets | Piotrek Zyla | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Kraków, Poland](https://archive.org/details/aporee_51783_62256) |
| Cafe | Sam Murray | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [Perth, Australia](https://archive.org/details/aporee_38746_44264) |
| Train | Toby Cottrell | [Public Domain Mark](https://creativecommons.org/publicdomain/mark/1.0/) | [South Devon Railway, UK](https://archive.org/details/aporee_37970_43443) |

**Changes made:** each recording was trimmed to 63 to 92 seconds, filtered to remove low rumble, levelled
and converted to AAC. The app blends the end into the start so it loops.

\* Looped version prepared by the [Blanket](https://github.com/rafaelmardojai/blanket) project; the rain, waves
and birds were edited by Porrumentzio.

Room Ambience, Cabin Hum, Brown Noise, Ambient Drone and Ambient Synth are generated by the app.

### Image credits

CC0 does not require credit; these are listed with thanks and so each file's origin can be checked.
The files are in `Sources/AtmosphereCore/Resources/Scenes`, resized and recompressed.
Licenses are as stated on each Wikimedia Commons page when downloaded in December 2026.

| File | Author or holder | License | Source |
|---|---|---|---|
| `mountains.jpg` | Kemo Sahab kemovsahab | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Mountain_stars_%28Unsplash%29.jpg) |
| `forest.jpg` | Carmine De Fazio carminu | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Forest_under_fog_%28Unsplash%29.jpg) |
| `meadow.jpg` | Z3lvs | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Dirt_road_and_pink_sunset_clouds_over_dry_grassland_at_Murrieta_Creek,_Murrieta,_California.jpg) |
| `ocean.jpg` | Asaf R asafyrov | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Ocean_City_sunset_surfing_%28Unsplash%29.jpg) |
| `rainWindow.jpg` | W.carter | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Raindrops_on_a_window_in_Brastad_3.jpg) |
| `nightSky.jpg` | Photo by Felix Mittermeier | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Blue-universe-956981.jpg) |
| `cabin.jpg` | Wilfredo Rodríguez (Wilfredor) | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Wood_fire_in_a_brick_fireplace,_Quebec_City.jpg) |
| `library.jpg` | Michael D Beckwith from England | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Harewood_House_The_Old_Library_%2849671445282%29.jpg) |
| `cafe.jpg` | Drew Coffman | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Empty_coffee_shop_interior_with_wooden_table_and_water_skis.jpg) |
| `train.jpg` | Andy Li | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Train_window_of_the_West_Somerset_Railway_2025-07-27.jpg) |
| `abstract.jpg` | Johannes Groll followhansi | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Lofoten,_Norway_%28Unsplash%29.jpg) |
| `sakuraPark.jpg` | On-chan | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Cherry_blossom_in_Fukuokazeki_sakura_park.JPG) |
| `sakuraBloom.jpg` | ウィキ太郎 (Wiki Taro) | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Sakura_in_Yoyogi_Park_Tokyo_20170403.jpg) |
| `sakuraNight.jpg` | Syced | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Night_sakura_along_Shibuya_River.jpg) |
| `sakuraKyoto.jpg` | Hahifuheho | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Mt_Hiei_with_Cherry_Blossom.JPG) |
| `sakuraPrint.jpg` | Rijksmuseum | CC0 | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Kersenbloesem_%60s_avonds_in_het_Maruyama_park_Maruyama_no_yozakura_%28titel_op_object%29,_RP-P-1988-422.jpg) |

[ASSETS.md](ASSETS.md) is the register to update before adding any new recording or image.
