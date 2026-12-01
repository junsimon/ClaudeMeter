//
//  ClaudeCodeCredentialsRepositoryProtocol.swift
//  ClaudeMeter
//

import Foundation

/// Read-only access to the Claude Code sign-in.
protocol ClaudeCodeCredentialsRepositoryProtocol: Actor {
    /// Reads the current Claude Code sign-in from the Keychain.
    func load() async throws -> ClaudeCodeCredentials
}
