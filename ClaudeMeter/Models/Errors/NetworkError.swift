//
//  NetworkError.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation

/// Errors that can occur during network operations
enum NetworkError: LocalizedError {
    case invalidURL
    case invalidResponse
    case authenticationFailed
    case rateLimitExceeded
    /// Cloudflare answered with a bot challenge instead of forwarding the request to Claude.ai
    case blockedByCloudflare
    case httpError(statusCode: Int)
    case decodingFailed(underlyingError: Error)
    case networkUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid API endpoint URL"
        case .invalidResponse:
            return "Server returned invalid response"
        case .authenticationFailed:
            return "Session key is invalid or expired"
        case .rateLimitExceeded:
            return "Rate limit exceeded. Please wait before retrying."
        case .blockedByCloudflare:
            return "Claude.ai is blocking automated requests (Cloudflare check). Usage can't be loaded right now."
        case .httpError(let code):
            return "Server error (status \(code))"
        case .decodingFailed:
            return "Failed to parse server response"
        case .networkUnavailable:
            return "No internet connection"
        }
    }
}
