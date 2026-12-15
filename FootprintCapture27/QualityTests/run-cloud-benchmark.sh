#!/bin/bash
# Compare the 400k ASCII reader with the last version before the parser change.
# The optional local PLY is read only. Never log its file name, coordinates or colors.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=b7203e414e530fb4e01f43f6248f6fad9c519f52
reader=FootprintCapture27/GuidedCaptureSample/PointCloudPreview.swift
if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    echo "比較元のコミット b7203e4 が必要です。" >&2
    exit 1
fi
if [[ $# -ge 1 ]]; then
    sample=$1
else
    python3 FootprintCapture27/QualityTests/cloud_fixture.py "$work"
    sample=$(find "$work/Checkpoint" -name point_cloud.ply -print -quit)
fi
git show "$base:$reader" | sed 's/PointCloud/BaselineCloud/g' > "$work/Baseline.swift"
swiftc -O -swift-version 5 "$work/Baseline.swift" "$reader" \
    FootprintCapture27/QualityTests/CloudReadBenchmark.swift -o "$work/benchmark"
"$work/benchmark" "$sample"
