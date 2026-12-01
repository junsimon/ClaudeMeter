//
//  UsageAPIResponse.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation

/// API response for usage data
///
/// Every limit is optional: Claude has moved plans from a 5-hour session limit plus a weekly limit
/// to weekly-only limits, so `five_hour` may be `null` or missing entirely.
struct UsageAPIResponse: Codable {
    let fiveHour: UsageLimitResponse?
    let sevenDay: UsageLimitResponse?
    let sevenDaySonnet: UsageLimitResponse?
    let sevenDayOpus: UsageLimitResponse?
    /// Typed limits reported by the Claude Code usage endpoint. Entries that are not
    /// model-scoped weekly limits, or are malformed, are dropped instead of failing the decode.
    let limits: [ScopedLimitResponse]?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case sevenDaySonnet = "seven_day_sonnet"
        case sevenDayOpus = "seven_day_opus"
        case limits
    }

    init(
        fiveHour: UsageLimitResponse?,
        sevenDay: UsageLimitResponse?,
        sevenDaySonnet: UsageLimitResponse?,
        sevenDayOpus: UsageLimitResponse? = nil,
        limits: [ScopedLimitResponse]? = nil
    ) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.sevenDaySonnet = sevenDaySonnet
        self.sevenDayOpus = sevenDayOpus
        self.limits = limits
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try container.decodeIfPresent(UsageLimitResponse.self, forKey: .fiveHour)
        sevenDay = try container.decodeIfPresent(UsageLimitResponse.self, forKey: .sevenDay)
        sevenDaySonnet = try container.decodeIfPresent(UsageLimitResponse.self, forKey: .sevenDaySonnet)
        // Extra limits must never break the core ones.
        sevenDayOpus = (try? container.decodeIfPresent(UsageLimitResponse.self, forKey: .sevenDayOpus)) ?? nil
        if let entries = try? container.decodeIfPresent([LossyScopedLimit].self, forKey: .limits) {
            limits = entries.compactMap(\.value)
        } else {
            limits = nil
        }
    }
}

/// A model-scoped weekly entry from the `limits` array, e.g.
/// `{"kind": "weekly_scoped", "percent": 3, "resets_at": 1767225600, "scope": {"model": {"display_name": "Opus"}}}`.
struct ScopedLimitResponse: Codable, Equatable {
    let displayName: String
    let percent: Double
    let resetsAt: String?

    enum CodingKeys: String, CodingKey {
        case kind
        case percent
        case resetsAt = "resets_at"
        case scope
    }

    private enum ScopeKeys: String, CodingKey {
        case model
    }

    private enum ModelKeys: String, CodingKey {
        case displayName = "display_name"
    }

    static let weeklyScopedKind = "weekly_scoped"

    init(displayName: String, percent: Double, resetsAt: String?) {
        self.displayName = displayName
        self.percent = percent
        self.resetsAt = resetsAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        guard kind == Self.weeklyScopedKind else {
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "Unsupported limit kind \(kind)"
            )
        }
        let model = try container
            .nestedContainer(keyedBy: ScopeKeys.self, forKey: .scope)
            .nestedContainer(keyedBy: ModelKeys.self, forKey: .model)
        let name = try model.decode(String.self, forKey: .displayName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .displayName, in: model, debugDescription: "Empty model name"
            )
        }
        displayName = name
        percent = try container.decode(Double.self, forKey: .percent)
        resetsAt = UsageLimitResponse.decodeResetTime(from: container, forKey: .resetsAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.weeklyScopedKind, forKey: .kind)
        try container.encode(percent, forKey: .percent)
        try container.encodeIfPresent(resetsAt, forKey: .resetsAt)
        var scope = container.nestedContainer(keyedBy: ScopeKeys.self, forKey: .scope)
        var model = scope.nestedContainer(keyedBy: ModelKeys.self, forKey: .model)
        try model.encode(displayName, forKey: .displayName)
    }
}

/// Decodes one `limits` element, turning anything unsupported into nil.
private struct LossyScopedLimit: Decodable {
    let value: ScopedLimitResponse?

    init(from decoder: Decoder) throws {
        value = try? ScopedLimitResponse(from: decoder)
    }
}

/// Individual usage limit response from API
struct UsageLimitResponse: Codable {
    let utilization: Double? // Percentage 0-100, can be null for inactive limits
    let resetsAt: String? // ISO8601 string, can be null

    enum CodingKeys: String, CodingKey {
        case utilization
        case resetsAt = "resets_at"
    }
}

extension UsageLimitResponse {
    /// Accepts `resets_at` as an ISO8601 string or as seconds since the epoch.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        utilization = try container.decodeIfPresent(Double.self, forKey: .utilization)
        resetsAt = Self.decodeResetTime(from: container, forKey: .resetsAt)
    }

    /// Reads a reset time given as an ISO8601 string or as seconds since the epoch,
    /// normalised to an ISO8601 string.
    static func decodeResetTime<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key
    ) -> String? {
        if let text = try? container.decodeIfPresent(String.self, forKey: key) {
            return text
        }
        if let seconds = try? container.decodeIfPresent(Double.self, forKey: key) {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.string(from: Date(timeIntervalSince1970: seconds))
        }
        return nil
    }
}

/// Mapping error for API response conversion
enum MappingError: LocalizedError {
    case invalidDateFormat
    case missingCriticalField(field: String)

    var errorDescription: String? {
        switch self {
        case .invalidDateFormat:
            return "Server returned invalid date format"
        case .missingCriticalField(let field):
            return "Server response missing critical field: \(field)"
        }
    }
}

/// Extension to map API response to domain model
extension UsageAPIResponse {
    func toDomain() throws -> UsageData {
        // Session (5-hour) limit is optional; plans with weekly-only limits omit it.
        let sessionLimit = try fiveHour.flatMap { session -> UsageLimit? in
            try makeLimit(
                from: session,
                field: "fiveHour.resetsAt",
                fallback: Constants.Pacing.sessionWindow
            )
        }

        let reportedWeeklyLimit = try sevenDay.flatMap { weekly -> UsageLimit? in
            try makeLimit(
                from: weekly,
                field: "sevenDay.resetsAt",
                fallback: Constants.Pacing.weeklyWindow
            )
        }

        let weeklyLimit: UsageLimit
        if let reportedWeeklyLimit {
            weeklyLimit = reportedWeeklyLimit
        } else if sessionLimit != nil {
            // Session data present but no weekly data: treat weekly as unused.
            weeklyLimit = UsageLimit(
                utilization: 0,
                resetAt: Date().addingTimeInterval(Constants.Pacing.weeklyWindow)
            )
        } else {
            // No usable limit at all — nothing meaningful to display.
            throw MappingError.missingCriticalField(field: "sevenDay")
        }

        let sonnetLimit = try sevenDaySonnet.flatMap { sonnet -> UsageLimit? in
            try makeLimit(
                from: sonnet,
                field: "sevenDaySonnet.resetsAt",
                fallback: Constants.Pacing.weeklyWindow
            )
        }

        return UsageData(
            sessionUsage: sessionLimit,
            weeklyUsage: weeklyLimit,
            sonnetUsage: sonnetLimit,
            lastUpdated: Date(),
            modelLimits: makeModelLimits()
        )
    }

    /// Model-scoped weekly limits from `limits`, plus `seven_day_opus` when `limits` doesn't
    /// already cover Opus. Entries with unparseable reset times are skipped. Nil when there are none.
    private func makeModelLimits() -> [ModelUsageLimit]? {
        var result: [ModelUsageLimit] = []
        var seenNames = Set<String>()

        for entry in limits ?? [] {
            let key = entry.displayName.lowercased()
            guard !seenNames.contains(key),
                  let resetDate = try? parseResetDate(
                      from: entry.resetsAt,
                      field: "limits.resets_at",
                      fallback: Constants.Pacing.weeklyWindow
                  ) else {
                continue
            }
            seenNames.insert(key)
            result.append(ModelUsageLimit(
                displayName: entry.displayName,
                usage: UsageLimit(utilization: entry.percent, resetAt: resetDate)
            ))
        }

        let coversOpus = seenNames.contains { $0.contains("opus") }
        if !coversOpus,
           let opus = sevenDayOpus,
           let opusLimit = try? makeLimit(
               from: opus,
               field: "sevenDayOpus.resetsAt",
               fallback: Constants.Pacing.weeklyWindow
           ) {
            result.append(ModelUsageLimit(displayName: "Opus", usage: opusLimit))
        }

        return result.isEmpty ? nil : result
    }

    /// Builds a domain limit, or returns nil when the API reports the limit without a utilization value.
    private func makeLimit(
        from response: UsageLimitResponse,
        field: String,
        fallback: TimeInterval
    ) throws -> UsageLimit? {
        guard let utilization = response.utilization else {
            return nil
        }
        let resetDate = try parseResetDate(from: response.resetsAt, field: field, fallback: fallback)
        return UsageLimit(utilization: utilization, resetAt: resetDate)
    }

    private func parseResetDate(
        from rawValue: String?,
        field: String,
        fallback: TimeInterval
    ) throws -> Date {
        guard let rawValue else {
            return Date().addingTimeInterval(fallback)
        }

        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractionalFormatter.date(from: rawValue) {
            return date
        }

        let plainFormatter = ISO8601DateFormatter()
        plainFormatter.formatOptions = [.withInternetDateTime]
        if let date = plainFormatter.date(from: rawValue) {
            return date
        }

        throw MappingError.missingCriticalField(field: field)
    }
}
