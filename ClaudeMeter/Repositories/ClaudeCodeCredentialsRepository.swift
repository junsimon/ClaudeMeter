//
//  ClaudeCodeCredentialsRepository.swift
//  ClaudeMeter
//

import Foundation
import Security

/// Reads the Claude Code sign-in from the login Keychain. Never writes to it.
actor ClaudeCodeCredentialsRepository: ClaudeCodeCredentialsRepositoryProtocol {
    static let serviceName = "Claude Code-credentials"

    func load() async throws -> ClaudeCodeCredentials {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw ClaudeCodeCredentialsError.unreadable
            }
            return try ClaudeCodeCredentials.parse(data)
        case errSecItemNotFound:
            throw ClaudeCodeCredentialsError.notSignedIn
        default:
            throw ClaudeCodeCredentialsError.accessDenied(OSStatus: status)
        }
    }
}
