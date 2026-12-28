@testable import AlibabaCloudOSS
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class URLSessionMiddlewareTests: XCTestCase {
    func testDataAndStreamRequestsBecomeURLRequestsAndPreserveResponses() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let middleware = URLSessionMiddleware(session)
        let payload = Data([0, 0x80, 0xFF])
        let cases: [(String, ByteStream, Bool)] = [
            ("/data", .data(payload), true),
            ("/stream", .stream(InputStream(data: payload)), false),
        ]
        for (path, content, upload) in cases {
            let request = try makeRequest(path, method: "PUT", content: content)
            let progress = ProgressDelegateDesc(delegate: ProgressClosure { _, _, _ in }, upload: upload)
            let response = try await middleware.execute(request: request, context: ExecuteContext(progressDelegate: progress))
            XCTAssertEqual(response.statusCode, 202)
            XCTAssertEqual(response.headers[caseInsensitive: "x-fixture"], "response")
            XCTAssertEqual(try response.content?.readData(), payload)
            XCTAssertEqual(response.request?.requestUri, request.requestUri)
            XCTAssertEqual(response.request?.method, "PUT")
        }
    }

    func testFileUploadReturnsInMemoryResponse() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("local file upload fixture".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let middleware = URLSessionMiddleware(session)
        let response = try await middleware.execute(request: makeRequest("/upload", method: "POST", content: .file(source)),
                                                    context: ExecuteContext())
        XCTAssertEqual(response.statusCode, 202)
        guard case let .data(body)? = response.content else {
            return XCTFail("Upload response must be in memory")
        }
        XCTAssertEqual(body, Data("uploaded".utf8))
    }

    func testTransportAndNonHTTPFailuresHaveDifferentResponseErrors() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let middleware = URLSessionMiddleware(session)
        let failing = try makeRequest("/transport-error")
        await assertThrowsAsyncError(try await middleware.execute(request: failing, context: ExecuteContext())) {
            let error = $0 as? ClientError
            XCTAssertEqual(error?.code, "ResponseError")
            XCTAssertEqual(error?.message, "Response error: send request failed")
            XCTAssertEqual((error?.innerError as? URLError)?.code, .notConnectedToInternet)
            XCTAssertTrue(error?.description.contains("Caused by:") == true)
        }
        let nonHTTP = try makeRequest("/non-http-response")
        await assertThrowsAsyncError(try await middleware.execute(request: nonHTTP, context: ExecuteContext())) {
            let error = $0 as? ClientError
            XCTAssertEqual(error?.code, "ResponseError")
            XCTAssertEqual(error?.message, "Response error: Failed to convert URLResponse to HttpResponse")
            XCTAssertNil(error?.innerError)
            XCTAssertEqual(error?.description, error?.message)
        }
    }

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MiddlewareFixtureURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return URLSession(configuration: config)
    }

    private func makeRequest(_ path: String, method: String = "GET", content: ByteStream? = nil) throws -> RequestMessage {
        let url = try XCTUnwrap(URL(string: "https://middleware.example.invalid\(path)"))
        return RequestMessage(method: method, requestUri: url, headers: ["X-Fixture": "request"], content: content)
    }
}

/// Every request on the fixture session is intercepted; unknown routes fail without falling back to the network.
private final class MiddlewareFixtureURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Fixture"), "request")
        switch url.path {
        case "/data", "/stream":
            XCTAssertEqual(request.httpMethod, "PUT")
            if let data = request.httpBody {
                respond(to: url, data: data)
            } else if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 2)
                var data = Data()
                var count = stream.read(&bytes, maxLength: bytes.count)
                while count > 0 {
                    data.append(contentsOf: bytes.prefix(count))
                    count = stream.read(&bytes, maxLength: bytes.count)
                }
                XCTAssertEqual(count, 0)
                respond(to: url, data: data)
            } else {
                client?.urlProtocol(self, didFailWithError: URLError(.requestBodyStreamExhausted))
            }
        case "/upload":
            XCTAssertEqual(request.httpMethod, "POST")
            respond(to: url, data: Data("uploaded".utf8))
        case "/transport-error":
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case "/non-http-response":
            let response = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        default:
            XCTFail("Unexpected URLSession request: \(url)")
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
        }
    }

    override func stopLoading() {}

    private func respond(to url: URL, data: Data) {
        guard let response = HTTPURLResponse(url: url, statusCode: 202, httpVersion: "HTTP/1.1",
                                             headerFields: ["X-Fixture": "response", "Content-Length": String(data.count)]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
