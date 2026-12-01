//
//  CloudflareChallengeTests.swift
//  ClaudeMeterTests
//

import XCTest
@testable import ClaudeMeter

final class CloudflareChallengeTests: XCTestCase {
    private let url = URL(string: "https://claude.ai/api/organizations")!
    private let challengePage = Data("<!DOCTYPE html><html><head><title>Just a moment...</title></head></html>".utf8)

    private func response(status: Int, headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/2", headerFields: headers)!
    }

    func test_403WithMitigatedHeader_isChallenge() {
        let response = response(status: 403, headers: ["cf-mitigated": "challenge", "Server": "cloudflare"])
        XCTAssertTrue(NetworkService.isCloudflareChallenge(response: response, body: challengePage))
    }

    func test_403FromCloudflareWithInterstitialPage_isChallenge() {
        let response = response(status: 403, headers: ["Server": "cloudflare"])
        XCTAssertTrue(NetworkService.isCloudflareChallenge(response: response, body: challengePage))
    }

    func test_403JsonFromClaudeAPI_isNotChallenge() {
        let body = Data(#"{"type":"error","error":{"type":"permission_error"}}"#.utf8)
        let response = response(status: 403, headers: ["Server": "cloudflare", "Content-Type": "application/json"])
        XCTAssertFalse(NetworkService.isCloudflareChallenge(response: response, body: body))
    }

    func test_otherStatusWithMitigatedHeader_isNotChallenge() {
        let response = response(status: 500, headers: ["cf-mitigated": "challenge"])
        XCTAssertFalse(NetworkService.isCloudflareChallenge(response: response, body: challengePage))
    }

    func test_challenge_failsFastWithClearMessageInsteadOfRetrying() async throws {
        let networkService = NetworkServiceStub(responseData: Data(), error: NetworkError.blockedByCloudflare)
        let keychainRepository = KeychainRepositoryFake()
        let settingsRepository = SettingsRepositoryFake()
        let service = UsageService(
            networkService: networkService,
            cacheRepository: CacheRepositoryFake(),
            keychainRepository: keychainRepository,
            settingsRepository: settingsRepository
        )
        try await keychainRepository.save(sessionKey: TestConstants.sessionKeyValue, account: "default")
        var settings = AppSettings.default
        settings.cachedOrganizationId = UUID(uuidString: TestConstants.organizationUUIDString)
        try await settingsRepository.save(settings)

        do {
            _ = try await service.fetchUsage(forceRefresh: true)
            XCTFail("Expected blockedByCloudflare error")
        } catch AppError.networkError(.blockedByCloudflare) {
            let requestCount = await networkService.requestCount
            XCTAssertEqual(requestCount, 1)
            XCTAssertEqual(
                AppError.networkError(.blockedByCloudflare).localizedDescription,
                NetworkError.blockedByCloudflare.errorDescription
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
