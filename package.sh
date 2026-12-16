#! /bin/bash

# Make sure to use paths relative to script itself!
parent_path=$( cd "$(dirname "${BASH_SOURCE[0]}")" ; pwd -P )
cd "$parent_path"

# Reset dist folder
rm -rf dist
mkdir -p dist

# Zip it
zip -r -j dist/wakatime-aseprite.aseprite-extension src
