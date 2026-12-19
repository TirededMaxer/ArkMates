#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir=Examples/models/mochi_sunset
mkdir -p "$dir"
bash Scripts/exporter.sh
swift Scripts/Companion.swift "$dir" --sunset
.build/arkmates-export "$dir/Mochi.atlas" "$dir/Mochi.json" json "$dir/Mochi.arkmotion"
