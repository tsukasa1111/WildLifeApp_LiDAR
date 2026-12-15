#!/bin/bash
# Compare the 400k ASCII reader with the last version before the parser change.
# The optional local PLY is read only. Never log its file name, coordinates or colors.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=${CLOUD_BASELINE:-b7203e414e530fb4e01f43f6248f6fad9c519f52}
reader=FootprintCapture27/GuidedCaptureSample/PointCloudPreview.swift
if ! [[ $base =~ ^[0-9a-f]{7,40}$ ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    echo "比較元にはローカルにあるコミットのハッシュを指定してください。" >&2
    exit 1
fi
if [[ $# -ge 1 ]]; then
    sample=$1
else
    python3 FootprintCapture27/QualityTests/cloud_fixture.py "$work"
    sample=$(find "$work/Checkpoint" -name point_cloud.ply -print -quit)
fi
git show "$base:$reader" | sed 's/PointCloud/BaselineCloud/g' > "$work/Baseline.swift"
# On Apple Silicon, set CLOUD_SIMULATOR_ID to a booted test iPhone simulator.
flags=(-O -swift-version 5)
if [[ -n "${CLOUD_SIMULATOR_ID:-}" ]]; then
    SDKROOT=$(xcrun --sdk iphonesimulator --show-sdk-path)
    export SDKROOT
    flags+=(-sdk "$SDKROOT" -target arm64-apple-ios18.0-simulator)
fi
swiftc "${flags[@]}" "$work/Baseline.swift" "$reader" \
    FootprintCapture27/QualityTests/CloudReadBenchmark.swift -o "$work/benchmark"
if [[ -n "${CLOUD_SIMULATOR_ID:-}" ]]; then
    xcrun simctl spawn "$CLOUD_SIMULATOR_ID" "$work/benchmark" "$sample"
else
    "$work/benchmark" "$sample"
fi
