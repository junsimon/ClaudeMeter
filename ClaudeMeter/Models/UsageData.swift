//
//  UsageData.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation

/// Complete usage data across all limit types
struct UsageData: Codable, Equatable, Sendable {
    /// 5-hour rolling session usage (nil for plans with weekly-only limits)
    let sessionUsage: UsageLimit?

    /// 7-day weekly usage across all models
    let weeklyUsage: UsageLimit

    /// 7-day Sonnet-specific usage (nil if not used)
    let sonnetUsage: UsageLimit?

    /// Timestamp of when this data was fetched
    let lastUpdated: Date

    /// Per-model weekly limits (for example "Opus" or a newer model), in API order.
    /// Only the Claude Code sign-in source reports these; nil when absent or from older caches.
    var modelLimits: [ModelUsageLimit]? = nil

    enum CodingKeys: String, CodingKey {
        case sessionUsage = "session_usage"
        case weeklyUsage = "weekly_usage"
        case sonnetUsage = "sonnet_usage"
        case lastUpdated = "last_updated"
        case modelLimits = "model_limits"
    }
}

/// A weekly limit scoped to one model, such as "Current week (Opus)" in Claude Code's `/usage`.
struct ModelUsageLimit: Codable, Equatable, Sendable, Identifiable {
    /// Model name as the API displays it, e.g. "Opus"
    let displayName: String

    let usage: UsageLimit

    var id: String { displayName }

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case usage
    }
}

extension UsageData {
    /// The limit that drives the menu bar icon and notifications:
    /// the 5-hour session when the plan has one, otherwise the weekly limit.
    var primaryUsage: UsageLimit {
        sessionUsage ?? weeklyUsage
    }

    /// Returns the primary usage level for menu bar display
    var primaryStatus: UsageStatus {
        primaryUsage.status
    }

    /// Human-readable staleness indicator
    var freshnessDescription: String {
        let elapsed = Date().timeIntervalSince(lastUpdated)
        if elapsed < 60 {
            return "just now"
        } else if elapsed < 3600 {
            return "\(Int(elapsed / 60)) minutes ago"
        } else {
            return "\(Int(elapsed / 3600)) hours ago"
        }
    }

    var isStale: Bool {
        Date().timeIntervalSince(lastUpdated) > Constants.Refresh.stalenessThreshold
    }
}
