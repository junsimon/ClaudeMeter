//
//  UsageService.swift
//  ClaudeMeter
//
//  Created by Edd on 2025-11-14.
//

import Foundation
import os

/// Actor-isolated usage service with retry logic
actor UsageService: UsageServiceProtocol {
    private static let logger = Logger(subsystem: "com.claudemeter", category: "UsageService")
    private let networkService: NetworkServiceProtocol
    private let cacheRepository: CacheRepositoryProtocol
    private let keychainRepository: KeychainRepositoryProtocol
    private let settingsRepository: SettingsRepositoryProtocol
    private let claudeCodeCredentialsRepository: ClaudeCodeCredentialsRepositoryProtocol

    private let maxRetries = Constants.Network.maxRetries
    private let baseURL = "https://claude.ai/api"

    init(
        networkService: NetworkServiceProtocol,
        cacheRepository: CacheRepositoryProtocol,
        keychainRepository: KeychainRepositoryProtocol,
        settingsRepository: SettingsRepositoryProtocol,
        claudeCodeCredentialsRepository: ClaudeCodeCredentialsRepositoryProtocol = ClaudeCodeCredentialsRepository()
    ) {
        self.networkService = networkService
        self.cacheRepository = cacheRepository
        self.keychainRepository = keychainRepository
        self.settingsRepository = settingsRepository
        self.claudeCodeCredentialsRepository = claudeCodeCredentialsRepository
    }

    /// Fetch usage data with cache integration and exponential backoff retry
    func fetchUsage(forceRefresh: Bool = false) async throws -> UsageData {
        let settings = await settingsRepository.load()
        switch settings.usageSource {
        case .claudeAI:
            return try await fetchClaudeAIUsage(forceRefresh: forceRefresh, settings: settings)
        case .claudeCode:
            return try await fetchClaudeCodeUsage(forceRefresh: forceRefresh)
        }
    }

    // MARK: - Usage sources

    private func fetchClaudeAIUsage(forceRefresh: Bool, settings: AppSettings) async throws -> UsageData {
        let sessionKeyString: String
        do {
            sessionKeyString = try await keychainRepository.retrieve(account: "default")
        } catch KeychainError.notFound {
            throw AppError.noSessionKey
        } catch let error as KeychainError {
            throw AppError.keychainError(error)
        }

        let sessionKey = try SessionKey(sessionKeyString)

        if let cachedData = await cachedUsage(forceRefresh: forceRefresh) {
            return cachedData
        }

        // Get organization ID
        let organizationId: UUID

        if let cachedOrgId = settings.cachedOrganizationId {
            organizationId = cachedOrgId
        } else if let orgId = sessionKey.organizationId {
            organizationId = orgId
        } else {
            // Fetch organizations to get ID
            let orgs = try await fetchOrganizations()
            guard let firstOrg = orgs.first,
                  let uuid = firstOrg.organizationUUID else {
                throw AppError.organizationNotFound
            }
            organizationId = uuid
        }

        return try await fetchWithRetry(
            endpoint: "\(baseURL)/organizations/\(organizationId)/usage",
            authorization: .sessionKey(sessionKey.value),
            authenticationError: .sessionKeyInvalid
        )
    }

    private func fetchClaudeCodeUsage(forceRefresh: Bool) async throws -> UsageData {
        let credentials: ClaudeCodeCredentials
        do {
            credentials = try await claudeCodeCredentialsRepository.load()
        } catch ClaudeCodeCredentialsError.accessDenied(let status) {
            Self.logger.error("Keychain refused access to Claude Code sign-in (status \(status))")
            throw AppError.claudeCodeKeychainAccessDenied
        } catch {
            throw AppError.claudeCodeNotSignedIn
        }

        if let cachedData = await cachedUsage(forceRefresh: forceRefresh) {
            return cachedData
        }

        // ClaudeMeter never refreshes the token itself (that would sign Claude Code out);
        // Claude Code refreshes it the next time it runs.
        guard !credentials.isExpired() else {
            throw AppError.claudeCodeSignInNeedsRefresh
        }

        return try await fetchWithRetry(
            endpoint: Constants.ClaudeCode.usageURL,
            authorization: .claudeCodeToken(credentials.accessToken),
            authenticationError: .claudeCodeSignInNeedsRefresh
        )
    }

    private func cachedUsage(forceRefresh: Bool) async -> UsageData? {
        if forceRefresh {
            await cacheRepository.invalidate()
            return nil
        }
        return await cacheRepository.get()
    }

    private func fetchWithRetry(
        endpoint: String,
        authorization: RequestAuthorization,
        authenticationError: AppError
    ) async throws -> UsageData {
        var lastError: Error?

        for attempt in 0..<maxRetries {
            do {
                let response: UsageAPIResponse = try await networkService.request(
                    endpoint,
                    method: .get,
                    authorization: authorization
                )

                let usageData = try response.toDomain()

                // Cache the result
                await cacheRepository.set(usageData)

                return usageData

            } catch NetworkError.networkUnavailable {
                Self.logger.warning("Network unavailable (attempt \(attempt + 1)/\(self.maxRetries))")
                lastError = NetworkError.networkUnavailable
                let delay = pow(Constants.Network.backoffBase, Double(attempt))
                try await Task.sleep(for: .seconds(delay))
            } catch NetworkError.rateLimitExceeded {
                // Rate limit hit - use longer exponential backoff
                Self.logger.warning("Rate limit exceeded (attempt \(attempt + 1)/\(self.maxRetries))")
                lastError = NetworkError.rateLimitExceeded
                let delay = pow(Constants.Network.rateLimitBackoffBase, Double(attempt))
                try await Task.sleep(for: .seconds(delay))
            } catch NetworkError.authenticationFailed {
                Self.logger.error("Authentication failed for \(endpoint)")
                throw authenticationError
            } catch let error as URLError where error.code == .timedOut ||
                                               error.code == .cannotConnectToHost ||
                                               error.code == .networkConnectionLost ||
                                               error.code == .notConnectedToInternet {
                // Retry on timeout and connection errors
                Self.logger.warning("URL error: \(error.localizedDescription) (attempt \(attempt + 1)/\(self.maxRetries))")
                lastError = error
                let delay = pow(Constants.Network.backoffBase, Double(attempt))
                try await Task.sleep(for: .seconds(delay))
            } catch {
                Self.logger.error("API request failed: \(error.localizedDescription)")
                throw AppError.networkError(error as? NetworkError ?? .invalidResponse)
            }
        }

        // If all retries failed, check for last known data
        if let lastKnown = await cacheRepository.getLastKnown() {
            Self.logger.warning("All retries failed, using cached data")
            return lastKnown
        }

        Self.logger.error("All retries failed, no cached data available")
        throw AppError.networkError(lastError as? NetworkError ?? .networkUnavailable)
    }

    // MARK: - Organizations

    /// Fetch list of organizations for the user
    func fetchOrganizations() async throws -> [Organization] {
        let sessionKeyString: String
        do {
            sessionKeyString = try await keychainRepository.retrieve(account: "default")
        } catch KeychainError.notFound {
            throw AppError.noSessionKey
        } catch let error as KeychainError {
            throw AppError.keychainError(error)
        }

        let sessionKey = try SessionKey(sessionKeyString)
        return try await fetchOrganizations(sessionKey: sessionKey)
    }

    /// Fetch list of organizations with explicit session key (for setup before keychain save)
    func fetchOrganizations(sessionKey: SessionKey) async throws -> [Organization] {
        let organizations: OrganizationListResponse = try await networkService.request(
            "\(baseURL)/organizations",
            method: .get,
            sessionKey: sessionKey.value
        )

        return organizations
    }

    /// Validate session key with Claude API
    func validateSessionKey(_ sessionKey: SessionKey) async throws -> Bool {
        do {
            let _: OrganizationListResponse = try await networkService.request(
                "\(baseURL)/organizations",
                method: .get,
                sessionKey: sessionKey.value
            )
            return true
        } catch NetworkError.authenticationFailed {
            return false
        } catch {
            throw error
        }
    }
}
