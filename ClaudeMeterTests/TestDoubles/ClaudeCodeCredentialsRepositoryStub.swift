//
//  ClaudeCodeCredentialsRepositoryStub.swift
//  ClaudeMeterTests
//

import Foundation
@testable import ClaudeMeter

actor ClaudeCodeCredentialsRepositoryStub: ClaudeCodeCredentialsRepositoryProtocol {
    private let result: Result<ClaudeCodeCredentials, Error>

    init(result: Result<ClaudeCodeCredentials, Error>) {
        self.result = result
    }

    func load() async throws -> ClaudeCodeCredentials {
        try result.get()
    }
}
