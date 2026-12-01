//
//  NetworkServiceProtocol.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation

/// HTTP methods supported by the network service
enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
}

/// How a request is authenticated
enum RequestAuthorization: Equatable, Sendable {
    /// claude.ai web API: browser `sessionKey` cookie.
    case sessionKey(String)
    /// Anthropic API: Claude Code OAuth access token.
    case claudeCodeToken(String)
}

/// Protocol for network operations
protocol NetworkServiceProtocol: Actor {
    /// Perform a generic HTTP request
    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        authorization: RequestAuthorization
    ) async throws -> T
}

extension NetworkServiceProtocol {
    /// Perform a claude.ai request authenticated with a browser session key
    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        sessionKey: String
    ) async throws -> T {
        try await request(endpoint, method: method, authorization: .sessionKey(sessionKey))
    }
}
