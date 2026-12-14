/*
Trace Metadata
動物痕跡のメタデータ構造体
*/

import Foundation
import CoreLocation

struct TraceMetadata: Codable, Identifiable {
    let id: UUID
    let hasFootprint: Bool
    let animalType: String
    let traceType: String
    let weather: String?
    let substrate: String?
    let notes: String?
    let location: CLLocation?
    let timestamp: Date
    
    enum CodingKeys: String, CodingKey {
        case id, hasFootprint, animalType, traceType, weather, substrate, notes, timestamp
        case latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy
    }
    
    init(hasFootprint: Bool, animalType: String, traceType: String, weather: String? = nil, substrate: String? = nil, notes: String? = nil, location: CLLocation? = nil, timestamp: Date = Date(), id: UUID = UUID()) {
        self.id = id
        self.hasFootprint = hasFootprint
        self.animalType = animalType
        self.traceType = traceType
        self.weather = weather
        self.substrate = substrate
        self.notes = notes
        self.location = location
        self.timestamp = timestamp
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        hasFootprint = try container.decodeIfPresent(Bool.self, forKey: .hasFootprint) ?? true
        animalType = try container.decode(String.self, forKey: .animalType)
        traceType = try container.decode(String.self, forKey: .traceType)
        weather = try container.decodeIfPresent(String.self, forKey: .weather)
        substrate = try container.decodeIfPresent(String.self, forKey: .substrate)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        
        // Decode explicit formats rather than accepting Date's default 2001 epoch
        // for a Unix timestamp, which silently shifts the recorded date.
        if let timestampString = try? container.decode(String.self, forKey: .timestamp) {
            guard let date = Self.recordedDate(timestampString) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .timestamp, in: container, debugDescription: "Invalid ISO 8601 timestamp"
                )
            }
            timestamp = date
        } else if let rawTimestamp = try? container.decode(Double.self, forKey: .timestamp) {
            timestamp = rawTimestamp >= 1_000_000_000
                ? Date(timeIntervalSince1970: rawTimestamp)
                : Date(timeIntervalSinceReferenceDate: rawTimestamp)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .timestamp, in: container, debugDescription: "Missing timestamp"
            )
        }
        
        // Decode location if present
        if let latitude = try container.decodeIfPresent(Double.self, forKey: .latitude),
           let longitude = try container.decodeIfPresent(Double.self, forKey: .longitude) {
            let altitude = try container.decodeIfPresent(Double.self, forKey: .altitude) ?? 0
            let horizontalAccuracy = try container.decodeIfPresent(Double.self, forKey: .horizontalAccuracy) ?? 0
            let verticalAccuracy = try container.decodeIfPresent(Double.self, forKey: .verticalAccuracy) ?? 0
            
            location = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                altitude: altitude,
                horizontalAccuracy: horizontalAccuracy,
                verticalAccuracy: verticalAccuracy,
                timestamp: timestamp
            )
        } else {
            location = nil
        }
    }
    
    private static func recordedDate(_ value: String) -> Date? {
        // The app writes UTC seconds. Reject calendar rollovers and trailing text,
        // while still reading older offsets and fractional seconds.
        if let date = try? Date.ISO8601FormatStyle().parse(value), date.ISO8601Format() == value {
            return date
        }
        guard value.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})$"#,
                          options: .regularExpression) != nil else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.isLenient = false
        formatter.dateFormat = value.contains(".") ? "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX" : "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return formatter.date(from: value)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(hasFootprint, forKey: .hasFootprint)
        try container.encode(animalType, forKey: .animalType)
        try container.encode(traceType, forKey: .traceType)
        try container.encodeIfPresent(weather, forKey: .weather)
        try container.encodeIfPresent(substrate, forKey: .substrate)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(timestamp, forKey: .timestamp)
        
        // Encode location if present
        if let location = location {
            try container.encode(location.coordinate.latitude, forKey: .latitude)
            try container.encode(location.coordinate.longitude, forKey: .longitude)
            try container.encode(location.altitude, forKey: .altitude)
            try container.encode(location.horizontalAccuracy, forKey: .horizontalAccuracy)
            try container.encode(location.verticalAccuracy, forKey: .verticalAccuracy)
        }
    }
}
