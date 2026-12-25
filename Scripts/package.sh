#!/bin/bash
# Builds the app and zips it for a GitHub release, with a checksum beside it.
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/build-app.sh
name="Atmosphere-$(cat VERSION).zip"
rm -f dist/*.zip dist/*.sha256
# ditto keeps the signature and permissions that `zip` can lose.
ditto -c -k --keepParent dist/Atmosphere.app "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "Packaged dist/$name"
