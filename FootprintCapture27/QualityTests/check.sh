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
swiftc -swift-version 5 "$app"/{UntilProcessingCompleteFilter,TraceMetadata,GalleryRecord,ReconstructionCloud}.swift \
    "$app/Views/Components/PointCloud/PointCloudType.swift" \
    "$app/Views/Components/SessionDetail/"{DetailReconstruction,SessionDetailData}.swift \
    QualityTests/ReconstructionChecks.swift -o "$work/reconstruction"
"$work/reconstruction"
swiftc -O "$app/ReconstructionCloud.swift" "$app/PointCloudPreview.swift" \
    QualityTests/CloudSourceChecks.swift -o "$work/sources"
"$work/sources"
