//
//  UsageSource.swift
//  ClaudeMeter
//

import Foundation

/// Where ClaudeMeter reads plan usage from.
enum UsageSource: String, Codable, CaseIterable, Sendable {
    /// claude.ai web API, authenticated with a browser session key.
    case claudeAI = "claude_ai"
    /// Anthropic API usage endpoint, authenticated with the Claude Code sign-in on this Mac.
    case claudeCode = "claude_code"

    var displayName: String {
        switch self {
        case .claudeAI:
            return "Browser session key"
        case .claudeCode:
            return "Claude Code sign-in"
        }
    }
}
