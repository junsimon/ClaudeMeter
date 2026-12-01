//
//  ClaudeCodeCredentials.swift
//  ClaudeMeter
//

import Foundation

/// The Claude Code sign-in stored in the macOS Keychain under "Claude Code-credentials".
///
/// ClaudeMeter only reads this item. It never refreshes or rewrites the token: refreshing
/// rotates the refresh token, which would sign Claude Code out.
struct ClaudeCodeCredentials: Equatable, Sendable {
    let accessToken: String
    let expiresAt: Date?

    func isExpired(now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now
    }

    /// Parses the JSON Claude Code stores: `{"claudeAiOauth": {"accessToken": ..., "expiresAt": <ms since epoch>, ...}}`.
    static func parse(_ data: Data) throws -> ClaudeCodeCredentials {
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw ClaudeCodeCredentialsError.unreadable
        }

        guard let oauth = payload.claudeAiOauth,
              let token = oauth.accessToken?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            throw ClaudeCodeCredentialsError.notSignedIn
        }

        return ClaudeCodeCredentials(
            accessToken: token,
            expiresAt: oauth.expiresAt.map(Self.date(fromEpoch:))
        )
    }

    /// Claude Code stores milliseconds; accept seconds too in case the format changes.
    private static func date(fromEpoch value: Double) -> Date {
        let seconds = value > 100_000_000_000 ? value / 1000 : value
        return Date(timeIntervalSince1970: seconds)
    }

    private struct Payload: Decodable {
        let claudeAiOauth: OAuth?
    }

    private struct OAuth: Decodable {
        let accessToken: String?
        let expiresAt: Double?
    }
}

/// Errors reading the Claude Code sign-in.
enum ClaudeCodeCredentialsError: Error, Equatable {
    /// No Claude Code sign-in item, or it holds no claude.ai login.
    case notSignedIn
    /// The item exists but its contents could not be parsed.
    case unreadable
    /// Keychain refused access (for example the user clicked Deny).
    case accessDenied(OSStatus: OSStatus)
}
