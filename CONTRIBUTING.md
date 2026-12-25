# Contributing

Thank you for helping. Atmosphere is a free, offline Mac app, and contributions keep it that way.

## Build and test

You need a Mac with Xcode 26 or later. No Apple Developer account or certificate is needed.

    swift test
    ./Scripts/build-app.sh
    open dist/Atmosphere.app

## Rules for changes

- No accounts, network code, analytics or paid services.
- No third-party dependencies without discussing them in an issue first.
- Sounds and art are made in code, or are CC0, public domain or CC BY files credited in
  [ASSETS.md](ASSETS.md) and the README.
- A feature that changes how the app behaves gets a switch in Settings, off by default.
- Logic that can be tested goes in `Sources/AtmosphereCore`, with a test.
- macOS 14 stays the minimum. Guard newer APIs with `if #available`.

## Pull requests

Open an issue first for anything large. Keep a pull request to one change, and say how you checked it.
Contributions are released under the [MIT License](LICENSE).

## Releasing (maintainers)

1. Update `VERSION` and `CHANGELOG.md`, and commit.
2. Tag the commit `v` plus the version, such as `v1.0.0`, and push the tag.

GitHub Actions tests, packages and publishes the release.
