# Atmosphere

Create your own atmosphere. An offline ambient soundscape app for macOS 14 and later.

## Build and run

    ./Scripts/build-app.sh      # universal dist/Atmosphere.app
    open dist/Atmosphere.app
    swift test

Or open `Package.swift` in Xcode.

## What is in 1.0

- 17 templates, five of them a sakura pack, defined in `Sources/AtmosphereCore/Resources/templates.json`
- Layered looping audio with per-layer volume, mute, fades and a peak limiter
- Custom presets, favorites, recently played and local audio import
- 16 photographic scenes with animated petals, rain, fire and water, and Reduce Motion support
- Liquid Glass controls on macOS 26 and later
- Immersive player, menu bar player and sleep timer

Focus/Pomodoro is planned for 1.1.

## Layout

- `Sources/AtmosphereCore`: models, synthesis, audio engine, persistence, app state
- `Sources/Atmosphere`: SwiftUI and AppKit interface
- `Tests`: unit tests, including offline audio rendering
- `Assets`: the app icon, redrawn with `swift Scripts/make-icon.swift`

## Distribution

The build script signs ad hoc, which is enough to run on the Mac that built it. A public release
needs a Developer ID signature and notarization, or users must approve the app in
System Settings > Privacy & Security.

## Privacy

No accounts, analytics or network code. Imported audio is referenced where it is and never copied.
