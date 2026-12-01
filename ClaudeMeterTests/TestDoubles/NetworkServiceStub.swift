//
//  NetworkServiceStub.swift
//  ClaudeMeterTests
//
//  Created by Edd on 2026-01-09.
//

import Foundation
@testable import ClaudeMeter

actor NetworkServiceStub: NetworkServiceProtocol {
    private let responseData: Data
    private let error: Error?
    private(set) var requestCount: Int = 0
    private(set) var lastEndpoint: String?
    private(set) var lastAuthorization: RequestAuthorization?

    init(responseData: Data, error: Error? = nil) {
        self.responseData = responseData
        self.error = error
    }

    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        authorization: RequestAuthorization
    ) async throws -> T {
        requestCount += 1
        lastEndpoint = endpoint
        lastAuthorization = authorization

        if let error {
            throw error
        }

        let decoder = JSONDecoder()
        return try decoder.decode(T.self, from: responseData)
    }
}
