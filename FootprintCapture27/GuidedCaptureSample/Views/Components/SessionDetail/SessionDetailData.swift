import CoreLocation
import Foundation
import os

private let logger = Logger(subsystem: GuidedCaptureSampleApp.subsystem, category: "SessionDetailData")

// Read the folder once per presentation. SwiftUI may rebuild the view on every
// reconstruction progress update, even when the capture files haven't changed.
struct SessionDetailData {
    let folder: URL
    let images: [URL]
    var modelURL: URL?
    var pointCloudType: PointCloudType?
    var metadata: TraceMetadata?
    let metadataReadFailed: Bool
    let location: CLLocation?

    static func load(from folder: URL) async -> Self {
        let images: [URL]
        do {
            images = try GalleryRecord.imageURLs(in: folder)
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            logger.error("Failed to read capture images: \(error)")
            images = []
        }

        var metadata: TraceMetadata?
        var metadataReadFailed = false
        do {
            let data = try Data(contentsOf: folder.appendingPathComponent("metadata.json"))
            metadata = try JSONDecoder().decode(TraceMetadata.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            // A draft without metadata can still be edited.
        } catch {
            // A read failure must not turn an existing record into a blank draft.
            logger.error("Failed to read capture metadata: \(error)")
            metadataReadFailed = true
        }

        let priority: [PointCloudType] = [.research, .enhanced, .standard, .traditional]
        let pointCloudType = priority.first {
            let file = folder.appendingPathComponent($0.rawValue)
            return (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        let sourceLocation = metadata == nil ? savedLocation(in: folder) : metadata?.location
        let location = sourceLocation.flatMap { CLLocationCoordinate2DIsValid($0.coordinate) ? $0 : nil }
        return Self(folder: folder, images: images, modelURL: GalleryRecord.modelURL(in: folder),
                    pointCloudType: pointCloudType, metadata: metadata,
                    metadataReadFailed: metadataReadFailed, location: location)
    }

    private static func savedLocation(in folder: URL) -> CLLocation? {
        // Check if there's location info saved separately
        let locationFile = folder.appendingPathComponent("scan_location.json")
        do {
            let data = try Data(contentsOf: locationFile)
            guard let locationData = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let latitude = locationData["latitude"] as? Double,
                  let longitude = locationData["longitude"] as? Double else {
                return nil
            }

            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
            let altitude = locationData["altitude"] as? Double ?? 0
            let horizontalAccuracy = locationData["horizontalAccuracy"] as? Double ?? 0
            let verticalAccuracy = locationData["verticalAccuracy"] as? Double ?? 0
            let timestamp = locationData["timestamp"] as? TimeInterval ?? Date().timeIntervalSince1970

            return CLLocation(
                coordinate: coordinate,
                altitude: altitude,
                horizontalAccuracy: horizontalAccuracy,
                verticalAccuracy: verticalAccuracy,
                timestamp: Date(timeIntervalSince1970: timestamp)
            )
        } catch {
            return nil
        }
    }
}
