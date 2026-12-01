//
//  NetworkService.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation
import os

/// Actor-isolated network service using URLSession
actor NetworkService: NetworkServiceProtocol {
    private static let logger = Logger(subsystem: "com.claudemeter", category: "NetworkService")
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .default) {
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: configuration)
    }

    private static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "ClaudeMeter/\(version)"
    }()

    /// Whether a failed response is a Cloudflare bot challenge rather than an answer from Claude.ai.
    ///
    /// Cloudflare marks challenges with `cf-mitigated: challenge`; older edges only serve the
    /// "Just a moment..." interstitial page, so the HTML body is checked as a fallback.
    static func isCloudflareChallenge(response: HTTPURLResponse, body: Data) -> Bool {
        guard response.statusCode == 403 || response.statusCode == 503 else {
            return false
        }
        if let mitigated = response.value(forHTTPHeaderField: "cf-mitigated"),
           mitigated.lowercased() == "challenge" {
            return true
        }
        let isCloudflareServer = response.value(forHTTPHeaderField: "Server")?.lowercased() == "cloudflare"
        let bodyText = String(decoding: body.prefix(4096), as: UTF8.self)
        return isCloudflareServer && bodyText.contains("<title>Just a moment...</title>")
    }

    /// Perform a generic HTTP request
    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod = .get,
        authorization: RequestAuthorization
    ) async throws -> T {
        // Validate HTTPS
        guard endpoint.hasPrefix("https://") else {
            throw NetworkError.invalidURL
        }

        guard let url = URL(string: endpoint) else {
            throw NetworkError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue

        request.setValue("application/json", forHTTPHeaderField: "Accept")

        switch authorization {
        case .sessionKey(let sessionKey):
            // claude.ai web API expects browser-like requests
            request.setValue("sessionKey=\(sessionKey)", forHTTPHeaderField: "Cookie")
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            request.setValue("https://claude.ai", forHTTPHeaderField: "Referer")
            request.setValue("claude.ai", forHTTPHeaderField: "Origin")
            request.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
            request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
            request.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        case .claudeCodeToken(let token):
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(Constants.ClaudeCode.oauthBetaHeader, forHTTPHeaderField: "anthropic-beta")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        }

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }

        // Handle HTTP status codes
        guard (200...299).contains(httpResponse.statusCode) else {
            let responseBody = String(data: data, encoding: .utf8) ?? "<unable to decode>"
            Self.logger.error("HTTP \(httpResponse.statusCode) from \(endpoint): \(responseBody)")

            if Self.isCloudflareChallenge(response: httpResponse, body: data) {
                throw NetworkError.blockedByCloudflare
            }
            if httpResponse.statusCode == 401 {
                throw NetworkError.authenticationFailed
            }
            if httpResponse.statusCode == 429 {
                throw NetworkError.rateLimitExceeded
            }
            throw NetworkError.httpError(statusCode: httpResponse.statusCode)
        }

        // Decode response
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let result = try decoder.decode(T.self, from: data)
            return result
        } catch {
            let responseBody = String(data: data, encoding: .utf8) ?? "<unable to decode>"
            Self.logger.error("Failed to decode response from \(endpoint): \(error.localizedDescription)\nResponse: \(responseBody)")
            throw NetworkError.decodingFailed(underlyingError: error)
        }
    }
}
