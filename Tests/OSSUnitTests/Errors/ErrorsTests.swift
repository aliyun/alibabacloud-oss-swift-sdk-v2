
@testable import AlibabaCloudOSS
import XCTest

final class ErrorsTests: XCTestCase {
    func testOperationError() throws {
        let error = ServerError(
            statusCode: 400,
            headers: ["Date": "Mon, 01 Jan 2024 00:00:00 GMT"],
            errorFields: [:],
            requestTarget: "",
            snapshot: nil
        )
        let opErr = ClientError.operationError(name: "GetObject", innerError: error)

        let err = "\(opErr)"
        XCTAssertTrue(err.contains("Operation GetObject raised a error"))
        XCTAssertTrue(err.contains("Error returned by Service"))
        XCTAssertTrue(err.contains("Error Code: BadErrorResponse"))
        XCTAssertTrue(err.contains("Timestamp: 2024-01-01 00:00:00 +0000"))
        XCTAssertEqual(opErr.code, "OperationError")
        XCTAssertEqual((opErr.innerError as? ServerError)?.statusCode, 400)
    }

    func testServiceErrorCanDecodeHeadErrorHeaderAndUseHeaderFallbackFields() async {
        let xml = Data("<Error><Code>AccessDenied</Code><Message>Forbidden object</Message></Error>".utf8)
        let transport = ScriptedOSSTransport([
            ResponseMessage(statusCode: 403, headers: [
                "X-OSS-Error": xml.base64EncodedString(), "X-OSS-Request-ID": "req-42", "X-OSS-EC": "0003-0001",
            ]),
        ])
        let client = transport.makeClient()
        await assertThrowsAsyncError(try await client.getObjectMeta(GetObjectMetaRequest(bucket: "test-bucket", key: "dir/a+"))) {
            let error = $0 as? ServerError
            XCTAssertEqual(error?.statusCode, 403)
            XCTAssertEqual(error?.code, "AccessDenied")
            XCTAssertEqual(error?.message, "Forbidden object")
            XCTAssertEqual(error?.requestId, "req-42")
            XCTAssertEqual(error?.ec, "0003-0001")
            XCTAssertEqual(error?.snapshot, xml)
            XCTAssertEqual(error?.requestTarget, "HEAD https://test-bucket.oss.example.invalid/dir/a%2B?objectMeta=")
        }
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testServiceErrorKeepsStringFieldsWithNestedAccessDeniedDetail() async {
        let xml = """
        <Error>
          <Code>AccessDenied</Code>
          <Message>Access denied by bucket policy.</Message>
          <RequestId>req-42</RequestId>
          <EC>0003-0001</EC>
          <AccessDeniedDetail>
            <PolicyType>BucketPolicy</PolicyType>
            <AuthAction>oss:ListObjects</AuthAction>
          </AccessDeniedDetail>
        </Error>
        """
        let transport = ScriptedOSSTransport([ScriptedOSSTransport.xml(xml, status: 403)])
        let client = transport.makeClient()

        await assertThrowsAsyncError(try await client.listObjectsV2(ListObjectsV2Request(bucket: "test-bucket"))) {
            let error = $0 as? ServerError
            XCTAssertEqual(error?.statusCode, 403)
            XCTAssertEqual(error?.code, "AccessDenied")
            XCTAssertEqual(error?.message, "Access denied by bucket policy.")
            XCTAssertEqual(error?.requestId, "req-42")
            XCTAssertEqual(error?.ec, "0003-0001")
            XCTAssertNil(error?.errorFields["AccessDeniedDetail"])
            XCTAssertEqual(error?.snapshot, Data(xml.utf8))
        }
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testClientErrorCodesDriveDefaultRetryPolicy() {
        let cause = URLError(.timedOut)
        let cases: [(error: ClientError, code: String, retryable: Bool)] = [
            (.credentialsEmptyError(), "CredentialsError", false),
            (.credentialsFetchError(innerError: cause), "CredentialsFetchError", true),
            (.paramNullError(field: "key"), "ParameterError", false),
            (.serializationError(innerError: cause), "SerdeError", true),
            (.deserializationError(innerError: cause), "SerdeError", true),
            (.signatureResultRequiredError(field: "signature"), "RemoteSignatureError", true),
            (.signatureCallError(innerError: cause), "RemoteSignatureError", true),
            (.inconsistentError(clientCrc: 1, serverCrc: 2), "InconsistentError", true),
            (.requestError(detail: "invalid URL", innerError: cause), "RequestError", false),
            (.responseError(detail: "timed out", innerError: cause), "ResponseError", true),
        ]
        let retryer = StandardRetryer()
        for (error, code, retryable) in cases {
            XCTAssertEqual(error.code, code, error.message)
            XCTAssertEqual(retryer.isErrorRetryable(error: error), retryable, error.message)
        }
        XCTAssertFalse(retryer.isErrorRetryable(error: cause))
    }

    func testFieldErrorsIdentifyTheMissingField() {
        let parameterError = ClientError.paramNullError(field: "bucket")
        XCTAssertTrue(parameterError.message.contains("bucket"))
        let signatureError = ClientError.signatureResultRequiredError(field: "authorization")
        XCTAssertTrue(signatureError.message.contains("authorization"))
    }

    func testParseResponseErrorReportsBoundedSnapshotAndPreservesCause() {
        let underlying = URLError(.cannotDecodeRawData)
        let prefix = String(repeating: "a", count: 256)
        let error = ClientError.parseResponseBodyError(snapshot: Data((prefix + "tail").utf8), innerError: underlying)
        XCTAssertEqual(error.code, "SerdeError")
        XCTAssertEqual(error.message, "Parse response body fail. part response body:\n\(prefix)")
        XCTAssertEqual((error.innerError as? URLError)?.code, .cannotDecodeRawData)
        XCTAssertTrue(error.description.hasPrefix(error.message + "\nCaused by:\n"))

        let invalidUTF8 = ClientError.parseResponseBodyError(info: "Invalid XML", snapshot: Data([0xFF]))
        XCTAssertEqual(invalidUTF8.message, "Invalid XML part response body:\n")
        XCTAssertNil(invalidUTF8.innerError)
        XCTAssertEqual(invalidUTF8.description, invalidUTF8.message)
    }
}
