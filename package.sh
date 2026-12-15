#! /bin/bash

# Make sure to use paths relative to script itself!
parent_path=$( cd "$(dirname "${BASH_SOURCE[0]}")" ; pwd -P )
cd "$parent_path"

# Reset dist folder
rm -rf dist
mkdir -p dist

# Build the windows helper
cargo build --release --manifest-path windows-helper/Cargo.toml --target x86_64-pc-windows-gnu

# Zip it
zip -r -j dist/wakatime-aseprite.aseprite-extension src
zip -j dist/wakatime-aseprite.aseprite-extension windows-helper/target/x86_64-pc-windows-gnu/release/windows-helper.exe 
