#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cd build
archive=Sparkle-2.11.1.tar.xz
if [[ ! -f $archive ]]; then
  curl -fLsS --retry 3 "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/$archive" -o "$archive.part"
  mv "$archive.part" "$archive"
fi
echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $archive" | shasum -a 256 -c -
mkdir -p sparkle
tar -xf "$archive" -C sparkle
