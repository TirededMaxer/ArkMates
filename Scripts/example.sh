#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir=Examples/models/mochi_sunset
mkdir -p "$dir"
swift Scripts/Companion.swift "$dir" --sunset
python3 Scripts/sample_binary.py
