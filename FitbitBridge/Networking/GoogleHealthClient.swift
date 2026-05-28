import Foundation
import os

actor GoogleHealthClient {
    static let shared = GoogleHealthClient()

    private let logger = Logger(subsystem: Config.loggerSubsystem, category: "GoogleHealth")
    private let baseURL = URL(string: "https://health.googleapis.com/v4")!
    private let session: URLSession
    private let decoder: JSONDecoder

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = true
        self.session = URLSession(configuration: config)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = Self.parseISO8601(value) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(value)")
        }
        self.decoder = decoder
    }

    // MARK: - Steps

    func fetchSteps(since: Date, until: Date) async throws -> [StepDataPoint] {
        var results: [StepDataPoint] = []
        var pageToken: String? = nil
        repeat {
            var components = URLComponents(
                url: baseURL.appendingPathComponent("users/me/dataTypes/steps/dataPoints"),
                resolvingAgainstBaseURL: false
            )!
            var items: [URLQueryItem] = [
                URLQueryItem(name: "filter", value: filter(timeField: "steps.interval.start_time", since: since, until: until)),
                URLQueryItem(name: "pageSize", value: "1000")
            ]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            components.queryItems = items

            let request = URLRequest(url: components.url!)
            let response: StepsRawResponse = try await execute(request, label: "steps")

            for point in response.dataPoints ?? [] {
                guard let body = point.steps, let count = Int(body.count) else { continue }
                results.append(StepDataPoint(
                    start: body.interval.startTime,
                    end: body.interval.endTime,
                    count: count,
                    device: point.dataSource?.device?.displayName
                ))
            }
            pageToken = response.nextPageToken
        } while pageToken != nil
        return results
    }

    // MARK: - Daily step totals

    func fetchDailyStepTotals(start: Date, end: Date) async throws -> [DailyTotal] {
        let url = baseURL.appendingPathComponent("users/me/dataTypes/steps/dataPoints:dailyRollUp")
        let body: [String: Any] = [
            "range": [
                "start": civilTimeJSON(date: start),
                "end": civilTimeJSON(date: end)
            ],
            "windowSizeDays": 1
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let response: DailyRollUpResponse = try await execute(request, label: "stepsDailyRollUp")
        var results: [DailyTotal] = []
        for point in response.dataPoints ?? [] {
            guard let body = point.steps, let count = Int(body.count) else { continue }
            results.append(DailyTotal(day: body.interval.startTime, value: Double(count)))
        }
        return results
    }

    // MARK: - Heart rate

    func fetchHeartRate(since: Date, until: Date) async throws -> [HeartRatePoint] {
        var results: [HeartRatePoint] = []
        var pageToken: String? = nil
        repeat {
            var components = URLComponents(
                url: baseURL.appendingPathComponent("users/me/dataTypes/heart-rate/dataPoints"),
                resolvingAgainstBaseURL: false
            )!
            var items: [URLQueryItem] = [
                URLQueryItem(name: "filter", value: filter(timeField: "heart_rate.sample_time.physical_time", since: since, until: until)),
                URLQueryItem(name: "pageSize", value: "1000")
            ]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            components.queryItems = items

            let request = URLRequest(url: components.url!)
            let response: HeartRateResponse = try await execute(request, label: "heartRate")

            for point in response.dataPoints ?? [] {
                guard let body = point.heartRate,
                      let bpm = Double(body.beatsPerMinute) else { continue }
                results.append(HeartRatePoint(
                    time: body.sampleTime.physicalTime,
                    bpm: bpm,
                    device: point.dataSource?.device?.displayName
                ))
            }
            pageToken = response.nextPageToken
        } while pageToken != nil
        return results
    }

    // MARK: - Sleep (reconcile)

    func fetchSleep(since: Date, until: Date) async throws -> [SleepSession] {
        var results: [SleepSession] = []
        var pageToken: String? = nil
        repeat {
            var components = URLComponents(
                url: baseURL.appendingPathComponent("users/me/dataTypes/sleep/dataPoints:reconcile"),
                resolvingAgainstBaseURL: false
            )!
            var items: [URLQueryItem] = [
                URLQueryItem(name: "dataSourceFamily", value: "users/me/dataSourceFamilies/google-wearables"),
                URLQueryItem(name: "filter", value: filter(timeField: "sleep.interval.end_time", since: since, until: until)),
                URLQueryItem(name: "pageSize", value: "200")
            ]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            components.queryItems = items

            let request = URLRequest(url: components.url!)
            let response: SleepResponse = try await execute(request, label: "sleep")

            for point in response.dataPoints ?? [] {
                guard let body = point.sleep else { continue }
                let stages: [SleepSession.Stage] = (body.stages ?? []).map { wire in
                    SleepSession.Stage(
                        start: wire.interval.startTime,
                        end: wire.interval.endTime,
                        kind: SleepSession.Stage.Kind(rawValue: wire.stage ?? "UNKNOWN") ?? .unknown
                    )
                }
                results.append(SleepSession(
                    start: body.interval.startTime,
                    end: body.interval.endTime,
                    device: point.dataSource?.device?.displayName,
                    stages: stages
                ))
            }
            pageToken = response.nextPageToken
        } while pageToken != nil
        return results
    }

    // MARK: - Helpers

    private static func parseISO8601(_ value: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: value) { return date }
        let withoutFractional = ISO8601DateFormatter()
        withoutFractional.formatOptions = [.withInternetDateTime]
        return withoutFractional.date(from: value)
    }

    private func filter(timeField: String, since: Date, until: Date) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return "\(timeField) >= \"\(iso.string(from: since))\" AND \(timeField) < \"\(iso.string(from: until))\""
    }

    private func civilTimeJSON(date: Date) -> [String: Int] {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return [
            "year": components.year ?? 1970,
            "month": components.month ?? 1,
            "day": components.day ?? 1,
            "hours": components.hour ?? 0,
            "minutes": components.minute ?? 0,
            "seconds": components.second ?? 0,
            "nanos": 0
        ]
    }

    private func execute<T: Decodable>(_ initialRequest: URLRequest, label: String) async throws -> T {
        var request = initialRequest
        let token = try await GoogleAuthManager.shared.validAccessToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SyncError.requestFailed(label, "no HTTP response")
        }

        if http.statusCode == 401 {
            logger.warning("401 from \(label, privacy: .public); forcing refresh and retrying once")
            let refreshed = try await GoogleAuthManager.shared.forceRefreshAccessToken()
            request.setValue("Bearer \(refreshed)", forHTTPHeaderField: "Authorization")
            let (data2, response2) = try await session.data(for: request)
            guard let http2 = response2 as? HTTPURLResponse, (200..<300).contains(http2.statusCode) else {
                let raw = String(data: data2, encoding: .utf8) ?? "<binary>"
                throw SyncError.requestFailed(label, raw)
            }
            return try decoder.decode(T.self, from: data2)
        }

        guard (200..<300).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? "<binary>"
            logger.error("Request \(label, privacy: .public) failed (\(http.statusCode)): \(raw, privacy: .public)")
            throw SyncError.requestFailed(label, raw)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? "<binary>"
            logger.error("Decode \(label, privacy: .public) failed: \(error.localizedDescription, privacy: .public); body=\(raw, privacy: .public)")
            throw SyncError.decodingFailed(error.localizedDescription)
        }
    }
}
