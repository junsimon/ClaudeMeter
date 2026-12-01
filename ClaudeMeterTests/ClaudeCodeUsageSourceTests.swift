//
//  ClaudeCodeUsageSourceTests.swift
//  ClaudeMeterTests
//

import XCTest
@testable import ClaudeMeter

final class ClaudeCodeUsageSourceTests: XCTestCase {
    private let token = "test-claude-code-token"

    // MARK: - Credentials parsing

    func test_parse_readsTokenAndMillisecondExpiry() throws {
        let data = Data(#"{"claudeAiOauth":{"accessToken":"abc","refreshToken":"r","expiresAt":1767225600000,"scopes":["user:inference"]}}"#.utf8)

        let credentials = try ClaudeCodeCredentials.parse(data)

        XCTAssertEqual(credentials.accessToken, "abc")
        XCTAssertEqual(credentials.expiresAt, Date(timeIntervalSince1970: 1_767_225_600))
    }

    func test_parse_withoutClaudeAILogin_isNotSignedIn() {
        let data = Data(#"{"mcpOAuth":{}}"#.utf8)
        XCTAssertThrowsError(try ClaudeCodeCredentials.parse(data)) { error in
            XCTAssertEqual(error as? ClaudeCodeCredentialsError, .notSignedIn)
        }
    }

    func test_parse_garbage_isUnreadable() {
        XCTAssertThrowsError(try ClaudeCodeCredentials.parse(Data("not json".utf8))) { error in
            XCTAssertEqual(error as? ClaudeCodeCredentialsError, .unreadable)
        }
    }

    func test_isExpired_comparesAgainstNow() {
        let now = Date()
        XCTAssertTrue(ClaudeCodeCredentials(accessToken: "a", expiresAt: now.addingTimeInterval(-1)).isExpired(now: now))
        XCTAssertFalse(ClaudeCodeCredentials(accessToken: "a", expiresAt: now.addingTimeInterval(60)).isExpired(now: now))
        XCTAssertFalse(ClaudeCodeCredentials(accessToken: "a", expiresAt: nil).isExpired(now: now))
    }

    // MARK: - Response decoding

    func test_usageResponse_acceptsNumericResetTimesAndExtraFields() throws {
        let data = Data("""
        {
          "five_hour": {"utilization": 12.0, "resets_at": 1767225600},
          "seven_day": {"utilization": 40.0, "resets_at": "2026-01-08T00:00:00Z"},
          "seven_day_opus": null,
          "limits": [{"kind": "weekly_scoped", "percent": 3}]
        }
        """.utf8)

        let usage = try JSONDecoder().decode(UsageAPIResponse.self, from: data).toDomain()

        XCTAssertEqual(usage.sessionUsage?.utilization, 12)
        XCTAssertEqual(usage.sessionUsage?.resetAt, Date(timeIntervalSince1970: 1_767_225_600))
        XCTAssertEqual(usage.weeklyUsage.utilization, 40)
    }

    // MARK: - Per-model weekly limits

    func test_usageResponse_decodesModelScopedWeeklyLimits() throws {
        let data = Data("""
        {
          "five_hour": {"utilization": 12.0, "resets_at": "2026-01-01T05:00:00Z"},
          "seven_day": {"utilization": 40.0, "resets_at": "2026-01-08T00:00:00Z"},
          "limits": [
            {"kind": "weekly_scoped", "percent": 3, "resets_at": 1767225600,
             "scope": {"model": {"display_name": "Fable 5"}}},
            {"kind": "weekly_scoped", "percent": 55.5, "resets_at": "2026-01-08T00:00:00.000Z",
             "scope": {"model": {"display_name": "Opus"}}},
            {"kind": "something_new", "percent": 99, "scope": {"model": {"display_name": "Ignored"}}},
            {"kind": "weekly_scoped", "percent": 10},
            {"kind": "weekly_scoped", "scope": {"model": {"display_name": "NoPercent"}}},
            {"kind": "weekly_scoped", "percent": 10, "scope": {"model": {"display_name": "   "}}},
            "garbage",
            {"kind": "weekly_scoped", "percent": 5, "resets_at": "not a date",
             "scope": {"model": {"display_name": "BadDate"}}}
          ],
          "seven_day_opus": {"utilization": 80, "resets_at": "2026-01-08T00:00:00Z"}
        }
        """.utf8)

        let usage = try JSONDecoder().decode(UsageAPIResponse.self, from: data).toDomain()

        XCTAssertEqual(usage.weeklyUsage.utilization, 40)
        let limits = try XCTUnwrap(usage.modelLimits)
        // seven_day_opus is not added again because `limits` already reports Opus.
        XCTAssertEqual(limits.map(\.displayName), ["Fable 5", "Opus"])
        XCTAssertEqual(limits[0].usage.utilization, 3)
        XCTAssertEqual(limits[0].usage.resetAt, Date(timeIntervalSince1970: 1_767_225_600))
        XCTAssertEqual(limits[1].usage.utilization, 55.5)
        XCTAssertEqual(limits[1].usage.resetAt, ISO8601DateFormatter().date(from: "2026-01-08T00:00:00Z"))
    }

    func test_usageResponse_fallsBackToSevenDayOpus() throws {
        let data = Data("""
        {
          "seven_day": {"utilization": 40.0, "resets_at": "2026-01-08T00:00:00Z"},
          "seven_day_opus": {"utilization": 25, "resets_at": 1767225600}
        }
        """.utf8)

        let usage = try JSONDecoder().decode(UsageAPIResponse.self, from: data).toDomain()

        XCTAssertEqual(usage.modelLimits, [
            ModelUsageLimit(
                displayName: "Opus",
                usage: UsageLimit(utilization: 25, resetAt: Date(timeIntervalSince1970: 1_767_225_600))
            )
        ])
    }

    func test_usageResponse_malformedExtrasDoNotBreakCoreLimits() throws {
        let data = Data("""
        {
          "seven_day": {"utilization": 40.0, "resets_at": "2026-01-08T00:00:00Z"},
          "seven_day_opus": "unexpected",
          "limits": {"not": "an array"}
        }
        """.utf8)

        let usage = try JSONDecoder().decode(UsageAPIResponse.self, from: data).toDomain()

        XCTAssertEqual(usage.weeklyUsage.utilization, 40)
        XCTAssertNil(usage.modelLimits)
    }

    func test_usageResponse_withoutExtras_hasNoModelLimits() throws {
        let data = Data(#"{"seven_day":{"utilization":40,"resets_at":"2026-01-08T00:00:00Z"},"seven_day_opus":{"utilization":null,"resets_at":null},"limits":[]}"#.utf8)

        let usage = try JSONDecoder().decode(UsageAPIResponse.self, from: data).toDomain()

        XCTAssertNil(usage.modelLimits)
    }

    func test_usageData_decodesOlderCacheWithoutModelLimits() throws {
        let data = Data(#"{"weekly_usage":{"utilization":40,"reset_at":0},"last_updated":0}"#.utf8)

        let usage = try JSONDecoder().decode(UsageData.self, from: data)

        XCTAssertEqual(usage.weeklyUsage.utilization, 40)
        XCTAssertNil(usage.modelLimits)
    }

    func test_usageData_roundTripsModelLimits() throws {
        let original = UsageData(
            sessionUsage: nil,
            weeklyUsage: UsageLimit(utilization: 40, resetAt: Date(timeIntervalSince1970: 1_767_225_600)),
            sonnetUsage: nil,
            lastUpdated: Date(timeIntervalSince1970: 1_767_000_000),
            modelLimits: [
                ModelUsageLimit(
                    displayName: "Fable 5",
                    usage: UsageLimit(utilization: 3, resetAt: Date(timeIntervalSince1970: 1_767_225_600))
                )
            ]
        )

        let decoded = try JSONDecoder().decode(UsageData.self, from: JSONEncoder().encode(original))

        XCTAssertEqual(decoded, original)
    }

    func test_claudeCodeSource_carriesModelLimitsThroughService() async throws {
        let responseData = Data(#"{"seven_day":{"utilization":50,"resets_at":"2026-01-08T00:00:00Z"},"limits":[{"kind":"weekly_scoped","percent":7,"resets_at":1767225600,"scope":{"model":{"display_name":"Fable 5"}}}]}"#.utf8)
        let service = try await makeService(
            networkService: NetworkServiceStub(responseData: responseData),
            credentials: .success(ClaudeCodeCredentials(accessToken: token, expiresAt: nil))
        )

        let usage = try await service.fetchUsage(forceRefresh: true)

        XCTAssertEqual(usage.modelLimits?.map(\.displayName), ["Fable 5"])
        XCTAssertEqual(usage.modelLimits?.first?.usage.utilization, 7)
    }

    // MARK: - UsageService

    func test_claudeCodeSource_fetchesWithBearerTokenWithoutSessionKey() async throws {
        let responseData = Data(#"{"five_hour":{"utilization":20,"resets_at":"2026-01-01T00:00:00Z"},"seven_day":{"utilization":50,"resets_at":"2026-01-08T00:00:00Z"}}"#.utf8)
        let networkService = NetworkServiceStub(responseData: responseData)
        let service = try await makeService(
            networkService: networkService,
            credentials: .success(ClaudeCodeCredentials(accessToken: token, expiresAt: Date().addingTimeInterval(3600)))
        )

        let usage = try await service.fetchUsage(forceRefresh: true)

        let endpoint = await networkService.lastEndpoint
        let authorization = await networkService.lastAuthorization
        XCTAssertEqual(endpoint, Constants.ClaudeCode.usageURL)
        XCTAssertEqual(authorization, .claudeCodeToken(token))
        XCTAssertEqual(usage.weeklyUsage.utilization, 50)
    }

    func test_claudeCodeSource_expiredToken_asksForRefreshWithoutRequest() async throws {
        let networkService = NetworkServiceStub(responseData: Data())
        let service = try await makeService(
            networkService: networkService,
            credentials: .success(ClaudeCodeCredentials(accessToken: token, expiresAt: Date().addingTimeInterval(-60)))
        )

        await assertThrows(.claudeCodeSignInNeedsRefresh) {
            _ = try await service.fetchUsage(forceRefresh: true)
        }
        let requestCount = await networkService.requestCount
        XCTAssertEqual(requestCount, 0)
    }

    func test_claudeCodeSource_rejectedToken_asksForRefresh() async throws {
        let networkService = NetworkServiceStub(responseData: Data(), error: NetworkError.authenticationFailed)
        let service = try await makeService(
            networkService: networkService,
            credentials: .success(ClaudeCodeCredentials(accessToken: token, expiresAt: nil))
        )

        await assertThrows(.claudeCodeSignInNeedsRefresh) {
            _ = try await service.fetchUsage(forceRefresh: true)
        }
    }

    func test_claudeCodeSource_notSignedIn_reportsIt() async throws {
        let service = try await makeService(
            networkService: NetworkServiceStub(responseData: Data()),
            credentials: .failure(ClaudeCodeCredentialsError.notSignedIn)
        )

        await assertThrows(.claudeCodeNotSignedIn) {
            _ = try await service.fetchUsage(forceRefresh: true)
        }
    }

    func test_claudeCodeSource_keychainDenied_reportsIt() async throws {
        let service = try await makeService(
            networkService: NetworkServiceStub(responseData: Data()),
            credentials: .failure(ClaudeCodeCredentialsError.accessDenied(OSStatus: errSecAuthFailed))
        )

        await assertThrows(.claudeCodeKeychainAccessDenied) {
            _ = try await service.fetchUsage(forceRefresh: true)
        }
    }

    // MARK: - Settings

    func test_oldSettingsWithoutUsageSource_keepBrowserSessionKey() throws {
        let data = Data(#"{"refresh_interval": 120, "is_first_launch": false}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(settings.usageSource, .claudeAI)
        XCTAssertEqual(settings.refreshInterval, 120)
    }

    func test_unknownUsageSource_fallsBackToDefaultWithoutLosingOtherSettings() throws {
        let data = Data(#"{"refresh_interval": 300, "usage_source": "carrier_pigeon"}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(settings.usageSource, .claudeAI)
        XCTAssertEqual(settings.refreshInterval, 300)
    }

    func test_usageSourcePersists() async throws {
        let suiteName = "ClaudeCodeUsageSourceTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let repository = SettingsRepository(userDefaults: userDefaults)
        var settings = AppSettings.default
        settings.usageSource = .claudeCode

        try await repository.save(settings)
        let loaded = await repository.load()

        XCTAssertEqual(loaded.usageSource, .claudeCode)
    }

    // MARK: - AppModel

    @MainActor
    func test_choosingClaudeCodeSignIn_completesSetupWithoutSessionKeyAndLoadsUsage() async {
        let expectedUsage = UsageData(
            sessionUsage: nil,
            weeklyUsage: UsageLimit(utilization: 30, resetAt: Date().addingTimeInterval(3600)),
            sonnetUsage: nil,
            lastUpdated: Date()
        )
        let settingsRepository = SettingsRepositoryFake()
        let appModel = AppModel(
            settingsRepository: settingsRepository,
            keychainRepository: KeychainRepositoryFake(),
            usageService: UsageServiceStub(fetchUsageResult: .success(expectedUsage)),
            notificationService: NotificationServiceSpy()
        )
        await appModel.bootstrap()
        XCTAssertFalse(appModel.isSetupComplete)

        await appModel.useClaudeCodeSignIn()

        let saved = await settingsRepository.load()
        XCTAssertEqual(saved.usageSource, .claudeCode)
        XCTAssertTrue(appModel.isSetupComplete)
        XCTAssertEqual(appModel.usageData, expectedUsage)
    }

    // MARK: - Helpers

    private func makeService(
        networkService: NetworkServiceStub,
        credentials: Result<ClaudeCodeCredentials, Error>
    ) async throws -> UsageService {
        let settingsRepository = SettingsRepositoryFake()
        var settings = AppSettings.default
        settings.usageSource = .claudeCode
        try await settingsRepository.save(settings)

        return UsageService(
            networkService: networkService,
            cacheRepository: CacheRepositoryFake(),
            keychainRepository: KeychainRepositoryFake(),
            settingsRepository: settingsRepository,
            claudeCodeCredentialsRepository: ClaudeCodeCredentialsRepositoryStub(result: credentials)
        )
    }

    private func assertThrows(
        _ expected: AppError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch let error as AppError {
            XCTAssertEqual(String(describing: error), String(describing: expected), file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }
}
