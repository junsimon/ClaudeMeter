//
//  AppError.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation

/// Application-level errors with user-facing messages
enum AppError: LocalizedError {
    case noSessionKey
    case networkError(NetworkError)
    case keychainError(KeychainError)
    case sessionKeyInvalid
    case apiResponseInvalid
    case organizationNotFound
    case cacheCorrupted
    case claudeCodeNotSignedIn
    case claudeCodeSignInNeedsRefresh
    case claudeCodeKeychainAccessDenied

    var errorDescription: String? {
        switch self {
        case .noSessionKey:
            return "No session key found. Please complete setup."
        case .networkError(let error):
            return error.localizedDescription
        case .keychainError(let error):
            return error.localizedDescription
        case .sessionKeyInvalid:
            return "Session key is invalid or expired. Please update in settings."
        case .apiResponseInvalid:
            return "Unable to parse usage data from server."
        case .organizationNotFound:
            return "No organizations found for this account."
        case .cacheCorrupted:
            return "Cached data is corrupted. Fetching fresh data..."
        case .claudeCodeNotSignedIn:
            return "Claude Code isn't signed in on this Mac. Sign in to Claude Code, or switch the usage source in Settings."
        case .claudeCodeSignInNeedsRefresh:
            return "Claude Code's sign-in needs refreshing. Open Claude Code, then retry."
        case .claudeCodeKeychainAccessDenied:
            return "ClaudeMeter wasn't allowed to read the Claude Code sign-in from the Keychain."
        }
    }

    /// Whether error is recoverable without user action
    var isRecoverable: Bool {
        switch self {
        case .networkError, .cacheCorrupted, .apiResponseInvalid, .claudeCodeSignInNeedsRefresh:
            return true
        case .noSessionKey, .sessionKeyInvalid, .organizationNotFound, .keychainError,
             .claudeCodeNotSignedIn, .claudeCodeKeychainAccessDenied:
            return false
        }
    }

    /// User action to resolve error
    var recoveryAction: String? {
        switch self {
        case .noSessionKey:
            return "Complete Setup"
        case .sessionKeyInvalid:
            return "Update Session Key"
        case .networkError:
            return "Retry"
        case .organizationNotFound:
            return "Check Account"
        default:
            return nil
        }
    }
}
