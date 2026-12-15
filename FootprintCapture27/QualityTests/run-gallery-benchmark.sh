#!/bin/bash
# macOS + Swift command line tools. A shallow checkout must include the baseline.
set -euo pipefail
cd "$(dirname "$0")/../.."
app=FootprintCapture27/GuidedCaptureSample
base=7061450ca8909b19223e612b5f7f55985be4e0d8
if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    echo "比較元のコミット 7061450 が必要です。履歴を含むチェックアウトで実行してください。" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/gallery-benchmark.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

# Compile the original directory walk, filter, sort and decoder without UIKit.
git show "$base:$app/TraceMetadata.swift" | sed 's/TraceMetadata/BaselineMetadata/g' > "$work/BaselineMetadata.swift"
{
    cat <<'SWIFT'
import Foundation
enum CaptureFolderManager { static let imagesFolderName = "Images/" }
struct BaselineGallery {
    let root: URL
    var animalFilter: AnimalFilter = .all
    var footprintFilter: FootprintFilter = .all
    var sortOrder: SortOrder = .newest
    func results() -> [URL] { filteredAndSortedURLs(captureFoldersWithImages ?? []) }
SWIFT
    git show "$base:$app/Views/Components/Gallery/GalleryView.swift" |
        sed -n '/^    enum AnimalFilter:/,/^    enum GridLayout:/p; /^    private func filteredAndSortedURLs/,/^}/p' |
        sed '/^    enum GridLayout:/d; s/URL\.documentsDirectory/root/g; s/TraceMetadata/BaselineMetadata/g'
} > "$work/BaselineGallery.swift"

# Compare warmed ImageIO cache lookups separately from the directory benchmark.
git show "758b74de6475f69e6d43777cc50e25c99ca0ec47:$app/GalleryThumbnailLoader.swift" |
    sed 's/GalleryThumbnailLoader/BaselineThumbnailLoader/g' > "$work/BaselineThumbnailLoader.swift"
cp "$app/Assets.xcassets/AppIcon.appiconset/appstore.png" "$work/thumbnail.png"
swiftc -O -swift-version 5 "$app/GalleryThumbnailLoader.swift" "$work"/Baseline*.swift "$app/TraceMetadata.swift" "$app/GalleryRecord.swift" \
    FootprintCapture27/QualityTests/GalleryBenchmark.swift -o "$work/benchmark"
cd "$work"
./benchmark
