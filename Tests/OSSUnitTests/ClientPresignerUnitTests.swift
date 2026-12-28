@testable import AlibabaCloudOSS
import XCTest

final class ClientPresignerUnitTests: XCTestCase {
    private let bucket = "test-bucket"
    private let key = "folder/雪 +#.txt"

    func testV4GetSignsSelectedHeadersAndEncodesPathAndQuery() async throws {
        let transport = ScriptedOSSTransport()
        let client = makeClient(transport, version: .v4)
        let expiration = Date().addingTimeInterval(3600)
        let result = try await client.presign(GetObjectRequest(
            bucket: bucket, key: key, range: "bytes=3-8", responseContentType: "text/plain; charset=utf-8",
            versionId: "version+/=", commonProp: RequestModelProp(
                headers: ["Content-MD5": "fixture-md5", "X-OSS-Meta-Color": "blue", "X-Ignored": "no"],
                parameters: ["extra#?+": "value#/+"])), expiration)
        let components = try assertObjectURL(result, method: "GET")
        let query = decodedQuery(components)
        XCTAssertEqual(query["versionId"], "version+/=")
        XCTAssertEqual(query["response-content-type"], "text/plain; charset=utf-8")
        XCTAssertEqual(query["extra#?+"], "value#/+")
        XCTAssertTrue(components.percentEncodedQuery?.contains("extra%23%3F%2B=value%23%2F%2B") == true)
        XCTAssertEqual(query["x-oss-signature-version"], "OSS4-HMAC-SHA256")
        XCTAssertEqual(query["x-oss-security-token"], "token+/=")
        let date = try XCTUnwrap(query["x-oss-date"])
        XCTAssertNotNil(date.range(of: #"^[0-9]{8}T[0-9]{6}Z$"#, options: .regularExpression))
        XCTAssertEqual(query["x-oss-credential"], "ak/\(date.prefix(8))/cn-hangzhou/oss/aliyun_v4_request")
        XCTAssertNotNil(query["x-oss-signature"]?.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression))
        XCTAssertEqual(query["x-oss-additional-headers"], "range")
        XCTAssertEqual(result.signedHeaders, ["content-md5": "fixture-md5", "x-oss-meta-color": "blue", "range": "bytes=3-8"])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let signedAt = try XCTUnwrap(formatter.date(from: date))
        let seconds = try XCTUnwrap(query["x-oss-expires"].flatMap(Int.init))
        // The URL date is rounded to seconds, so the signed interval may be one second shorter.
        XCTAssertEqual(signedAt.addingTimeInterval(Double(seconds)).timeIntervalSince1970,
                       expiration.timeIntervalSince1970, accuracy: 2)
        XCTAssertEqual(result.expiration, expiration)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testV1PutReturnsAbsoluteExpirationAndOnlyV1SignedHeaders() async throws {
        let transport = ScriptedOSSTransport()
        let client = makeClient(transport, version: .v1, securityToken: "token")
        let expiration = Date(timeIntervalSince1970: 2_000_000_000)
        let result = try await client.presign(PutObjectRequest(
            bucket: bucket, key: key, contentMd5: "fixture-md5", contentType: "text/plain",
            metadata: ["Color": "blue"], body: .data(Data("not sent".utf8)),
            commonProp: RequestModelProp(headers: ["Range": "bytes=0-3"])), expiration)
        let query = decodedQuery(try assertObjectURL(result, method: "PUT"))
        XCTAssertEqual(Set(query.keys), ["OSSAccessKeyId", "Expires", "Signature", "security-token"])
        XCTAssertEqual(query["OSSAccessKeyId"], "ak")
        XCTAssertEqual(query["Expires"], "2000000000")
        XCTAssertEqual(query["security-token"], "token")
        // Inspect the V1 signature bytes, not Foundation's escaping of base64 characters.
        let signature = try XCTUnwrap(query["Signature"]?.removingPercentEncoding)
        XCTAssertEqual(Data(base64Encoded: signature)?.count, 20)
        XCTAssertEqual(result.signedHeaders, ["content-type": "text/plain", "content-md5": "fixture-md5", "x-oss-meta-color": "blue"])
        XCTAssertEqual(result.expiration, expiration)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testHeadUsesDefaultExpiryAndMultipartWrappersKeepOperationSpecificFields() async throws {
        let transport = ScriptedOSSTransport()
        let client = makeClient(transport, version: .v4)
        let head = try await client.presign(HeadObjectRequest(bucket: bucket, key: key, versionId: "head+/="))
        let headQuery = decodedQuery(try assertObjectURL(head, method: "HEAD"))
        XCTAssertEqual(headQuery["versionId"], "head+/=")
        XCTAssertEqual(headQuery["x-oss-expires"], "900")
        XCTAssertEqual(head.signedHeaders, [:])

        let expiration = Date().addingTimeInterval(600)
        let uploadID = "upload+/="
        let initiate = try await client.presign(InitiateMultipartUploadRequest(bucket: bucket, key: key, storageClass: "IA"), expiration)
        let upload = try await client.presign(UploadPartRequest(bucket: bucket, key: key, partNumber: 7, uploadId: uploadID), expiration)
        let complete = try await client.presign(CompleteMultipartUploadRequest(bucket: bucket, key: key, completeAll: "yes", uploadId: uploadID), expiration)
        let abort = try await client.presign(AbortMultipartUploadRequest(bucket: bucket, key: key, uploadId: uploadID), expiration)
        let cases: [(PresignResult, String, [String: String], [String: String])] = [
            (initiate, "POST", ["uploads": ""], ["x-oss-storage-class": "IA"]),
            (upload, "PUT", ["partNumber": "7", "uploadId": uploadID], [:]),
            (complete, "POST", ["uploadId": uploadID], ["x-oss-complete-all": "yes"]),
            (abort, "DELETE", ["uploadId": uploadID], [:]),
        ]
        for (result, method, parameters, headers) in cases {
            let query = decodedQuery(try assertObjectURL(result, method: method))
            XCTAssertEqual(query.filter { !$0.key.hasPrefix("x-oss-") }, parameters)
            XCTAssertNotNil(query["x-oss-signature"])
            XCTAssertEqual(result.expiration, expiration)
            XCTAssertEqual(result.signedHeaders, headers)
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testUnsignedURLAndPresignValidationErrorsDoNotSendRequests() async throws {
        let transport = ScriptedOSSTransport()
        let result = try await transport.makeClient().presign(HeadObjectRequest(bucket: bucket, key: key, versionId: "v+1"))
        XCTAssertEqual(decodedQuery(try assertObjectURL(result, method: "HEAD")), ["versionId": "v+1"])
        XCTAssertNil(result.signedHeaders)
        XCTAssertNil(result.expiration)

        let client = makeClient(transport, version: .v4)
        await assertThrowsAsyncError(try await client.presign(GetObjectRequest(key: key))) {
            XCTAssertEqual(($0 as? ClientError)?.code, "ParameterError")
            XCTAssertEqual(($0 as? ClientError)?.message, "Missing required field, request.bucket.")
        }
        await assertThrowsAsyncError(try await client.presign(AbortMultipartUploadRequest(bucket: bucket))) {
            XCTAssertEqual(($0 as? ClientError)?.message, "Missing required field, request.key.")
        }
        await assertThrowsAsyncError(try await client.presign(HeadObjectRequest(bucket: bucket, key: key),
                                                           Date().addingTimeInterval(8 * 86_400))) {
            XCTAssertEqual(($0 as? ClientError)?.code, "PresignError")
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    private func assertObjectURL(_ result: PresignResult, method: String, file: StaticString = #filePath,
                                 line: UInt = #line) throws -> URLComponents {
        XCTAssertEqual(result.method, method, file: file, line: line)
        let components = try XCTUnwrap(URLComponents(string: result.url), file: file, line: line)
        XCTAssertEqual(components.scheme, "https", file: file, line: line)
        XCTAssertEqual(components.host, "test-bucket.oss.example.invalid", file: file, line: line)
        XCTAssertEqual(components.percentEncodedPath, "/folder/%E9%9B%AA%20%2B%23.txt", file: file, line: line)
        return components
    }

    private func makeClient(_ transport: ScriptedOSSTransport, version: SignerVersion,
                            securityToken: String = "token+/=") -> Client {
        Client(Configuration.default().withRegion("cn-hangzhou").withEndpoint("oss.example.invalid")
            .withSignerVersion(version).withAdditionalHeaders(["RANGE", "Absent"])
            .withCredentialsProvider(StaticCredentialsProvider(accessKeyId: "ak", accessKeySecret: "sk", securityToken: securityToken))) {
            $0.executeMW = transport
        }
    }
}
