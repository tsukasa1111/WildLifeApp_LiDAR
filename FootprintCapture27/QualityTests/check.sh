#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app=GuidedCaptureSample
swiftc -swift-version 5 "$app/Utils/ImageDisplayRect.swift" "$app"/{GalleryRecord,GalleryThumbnailLoader,FootprintAnnotationStore,TraceMetadata,ScanLocationRequest}.swift \
    QualityTests/LibraryChecks.swift -o "$work/library"
"$work/library"
swiftc -O "$app/PointCloudPreview.swift" QualityTests/PointCloudChecks.swift -o "$work/cloud"
"$work/cloud"
swiftc -O "$app/PointCloudPreview.swift" "$app/Views/PointCloud3DView.swift" QualityTests/SceneChecks.swift -o "$work/scene"
"$work/scene"
