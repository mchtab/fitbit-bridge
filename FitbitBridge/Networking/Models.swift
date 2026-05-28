import Foundation

// MARK: - Shared

struct DataSource: Decodable {
    let recordingMethod: String?
    let device: Device?
    let platform: String?

    struct Device: Decodable {
        let displayName: String?
    }
}

struct Interval: Decodable {
    let startTime: Date
    let endTime: Date
}

// MARK: - Domain models the rest of the app uses

struct StepDataPoint {
    let start: Date
    let end: Date
    let count: Int
    let device: String?
}

struct HeartRatePoint {
    let time: Date
    let bpm: Double
    let device: String?
}

struct DailyTotal {
    let day: Date
    let value: Double
}

struct SleepSession {
    let start: Date
    let end: Date
    let device: String?
    let stages: [Stage]

    struct Stage {
        let start: Date
        let end: Date
        let kind: Kind

        enum Kind: String {
            case awake = "AWAKE"
            case light = "LIGHT"
            case deep = "DEEP"
            case rem = "REM"
            case unknown = "UNKNOWN"
        }
    }
}

// MARK: - Google Health API response shapes

struct StepsRawResponse: Decodable {
    let dataPoints: [Point]?
    let nextPageToken: String?

    struct Point: Decodable {
        let dataSource: DataSource?
        let steps: Body?
    }

    struct Body: Decodable {
        let interval: Interval
        let count: String
    }
}

struct DailyRollUpResponse: Decodable {
    let dataPoints: [Point]?

    struct Point: Decodable {
        let steps: Body?
    }

    struct Body: Decodable {
        let interval: Interval
        let count: String
    }
}

struct HeartRateResponse: Decodable {
    let dataPoints: [Point]?
    let nextPageToken: String?

    struct Point: Decodable {
        let dataSource: DataSource?
        let heartRate: Body?
    }

    struct Body: Decodable {
        let sampleTime: SampleTime
        let beatsPerMinute: String
    }

    struct SampleTime: Decodable {
        let physicalTime: Date
    }
}

struct SleepResponse: Decodable {
    let dataPoints: [Point]?
    let nextPageToken: String?

    struct Point: Decodable {
        let dataSource: DataSource?
        let sleep: Body?
    }

    struct Body: Decodable {
        let interval: Interval
        let stages: [StageWire]?
    }

    struct StageWire: Decodable {
        let interval: Interval
        let stage: String?
    }
}
