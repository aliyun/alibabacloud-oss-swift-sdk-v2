
@testable import AlibabaCloudOSS
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class ClientImplTests: XCTestCase {
    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testClientImplConstructor() throws {
        let credentialsProvider = AnonymousCredentialsProvider()
        let endpoint = "oss-cn-hangzhou.aliyuncs.com"
        let config = Configuration.default()
            .withEndpoint(endpoint)
            .withCredentialsProvider(credentialsProvider)
        var client = ClientImpl(config)
        XCTAssertNotNil(client)

        // XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com", client.options.endpoint)
        XCTAssertEqual("", client.options.region)

        client = ClientImpl(config, [{ $0.region = "cn-hangzhou" }])
        // XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com", client.options.endpoint)
        XCTAssertEqual("cn-hangzhou", client.options.region)

        client = ClientImpl(
            config,
            [
                { $0.region = "cn-hangzhou" },
                // { $0.endpoint = "oss-cn-beijing.aliyuncs.com" },
                { $0.region = "cn-beijing" },
            ]
        )
        // XCTAssertEqual("oss-cn-beijing.aliyuncs.com", client.options.endpoint)
        XCTAssertEqual("cn-beijing", client.options.region)
    }

    func testResolveEndpoint() {
        // endpoint
        var endpoint = "oss-cn-beijing.aliyuncs.com"
        var config = Configuration.default()
            .withEndpoint(endpoint)
        var client = ClientImpl(config)
        XCTAssertNotNil(client.options.endpoint)

        // invalid endpoint
        endpoint = ""
        config = Configuration.default()
            .withEndpoint(endpoint)
        client = ClientImpl(config)
        XCTAssertNil(client.options.endpoint)

        // region
        let region = "cn-beijing"
        config = Configuration.default()
            .withRegion(region)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.endpoint?.host, "oss-\(region).aliyuncs.com")
        XCTAssertEqual(client.options.endpoint?.scheme, "https")

        config = Configuration.default()
            .withRegion(region)
            .withUseInternalEndpoint(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.endpoint?.host, "oss-\(region)-internal.aliyuncs.com")
        XCTAssertEqual(client.options.endpoint?.scheme, "https")

        config = Configuration.default()
            .withRegion(region)
            .withUseAccelerateEndpoint(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.endpoint?.host, "oss-accelerate.aliyuncs.com")
        XCTAssertEqual(client.options.endpoint?.scheme, "https")

        config = Configuration.default()
            .withRegion(region)
            .withUseDualStackEndpoint(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.endpoint?.host, "\(region).oss.aliyuncs.com")
        XCTAssertEqual(client.options.endpoint?.scheme, "https")

        // ssl
        config = Configuration.default()
            .withRegion(region)
            .withHttpProtocal(.http)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.endpoint?.host, "oss-\(region).aliyuncs.com")
        XCTAssertEqual(client.options.endpoint?.scheme, "http")
    }

    func testResolveRetryer() {
        let maxRetryCount = 10
        var config = Configuration.default()
            .withRetryMaxAttempts(maxRetryCount)
        var client = ClientImpl(config)
        XCTAssertNotNil(client.options.retryer)
        XCTAssertEqual(client.options.retryer.maxAttempts(), maxRetryCount)

        config = Configuration.default()
            .withRetryer(TestRetryer())
            .withRetryMaxAttempts(maxRetryCount)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.retryer.maxAttempts(), 1)
    }

    func testResolveSigner() {
        var config = Configuration.default()
        var client = ClientImpl(config)
        XCTAssertTrue(client.options.signer.self is SignerV4)

        config = Configuration.default()
            .withSignerVersion(.v1)
        client = ClientImpl(config)
        XCTAssertTrue(client.options.signer.self is SignerV1)
        
        config = Configuration.default()
            .withSigner(RemoteSignerV1(delegate: SignatureDelegateImp()))
        client = ClientImpl(config)
        XCTAssertTrue(client.options.signer.self is RemoteSignerV1)
        
        config = Configuration.default()
            .withSigner(RemoteSignerV4(delegate: SignatureDelegateImp()))
        client = ClientImpl(config)
        XCTAssertTrue(client.options.signer.self is RemoteSignerV4)
    }

    func testResolveAddressStyle() {
        // default
        var config = Configuration.default()
        var client = ClientImpl(config)
        XCTAssertEqual(client.options.addressStyle, .virtualHosted)

        // cname
        config = Configuration.default()
            .withUseCname(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.addressStyle, .cname)

        // path
        config = Configuration.default()
            .withUsePathStyle(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.addressStyle, .path)

        // virtual-hosted-alias
        config = Configuration.default()
            .withUseVirtualHostedAlias(true)
        client = ClientImpl(config)
        XCTAssertEqual(client.options.addressStyle, .virtualHostedAlias)

        // ip
        config = Configuration.default()
            .withEndpoint("192.169.0.1")
        client = ClientImpl(config)
        XCTAssertEqual(client.options.addressStyle, .path)

        //config = Configuration.default()
        //    .withEndpoint("fe80::200:ff:fe00:400")
        //client = ClientImpl(config)
        //XCTAssertEqual(client.options.addressStyle, .path)
    }

    func testResolveFeatureFlags() {
        // default
        var config = Configuration.default()
        var client = ClientImpl(config)
        XCTAssertTrue(client.options.featureFlags.contains(.correctClockSkew))
        XCTAssertTrue(client.options.featureFlags.contains(.autoDetectMimeType))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckDownload))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckUpload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableMD5))

        // CRC64CheckUpload
        config = Configuration.default()
            .withUploadCRC64Validation(true)
        client = ClientImpl(config)
        XCTAssertTrue(client.options.featureFlags.contains(.correctClockSkew))
        XCTAssertTrue(client.options.featureFlags.contains(.autoDetectMimeType))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckDownload))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckUpload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableMD5))

        config = Configuration.default()
            .withUploadCRC64Validation(false)
        client = ClientImpl(config)
        XCTAssertTrue(client.options.featureFlags.contains(.correctClockSkew))
        XCTAssertTrue(client.options.featureFlags.contains(.autoDetectMimeType))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckDownload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableCRC64CheckUpload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableMD5))

        // CRC64CheckUpload
        config = Configuration.default()
            .withDownloadCRC64Validation(true)
        client = ClientImpl(config)
        XCTAssertTrue(client.options.featureFlags.contains(.correctClockSkew))
        XCTAssertTrue(client.options.featureFlags.contains(.autoDetectMimeType))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckDownload))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckUpload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableMD5))

        config = Configuration.default()
            .withDownloadCRC64Validation(false)
        client = ClientImpl(config)
        XCTAssertTrue(client.options.featureFlags.contains(.correctClockSkew))
        XCTAssertTrue(client.options.featureFlags.contains(.autoDetectMimeType))
        XCTAssertFalse(client.options.featureFlags.contains(.enableCRC64CheckDownload))
        XCTAssertTrue(client.options.featureFlags.contains(.enableCRC64CheckUpload))
        XCTAssertFalse(client.options.featureFlags.contains(.enableMD5))
    }

    func testConfigUserAgent() {
        let config = Configuration.default()
        let client = ClientImpl(config)
        XCTAssertNotNil(client.innerOptions)
        XCTAssertNotNil(client.innerOptions.userAgent)
    }

    func testBuildHostPath() {
        // virtual hosted
        var input = OperationInput()
        var host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .virtualHosted
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/", host)

        input.bucket = "test-bucket"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .virtualHosted
        )
        XCTAssertEqual("test-bucket.oss-cn-hangzhou.aliyuncs.com/", host)

        input.bucket = "test-bucket"
        input.key = "special/test-key+123"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .virtualHosted
        )
        XCTAssertEqual("test-bucket.oss-cn-hangzhou.aliyuncs.com/special/test-key%2B123", host)

        // path style
        input = OperationInput()
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .path
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/", host)

        input.bucket = "test-bucket"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .path
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/test-bucket/", host)

        input.bucket = "test-bucket"
        input.key = "special/test-key+123"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .path
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/test-bucket/special/test-key%2B123", host)

        // cname
        input = OperationInput()
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .cname
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/", host)

        input.bucket = "test-bucket"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .cname
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/", host)

        input.bucket = "test-bucket"
        input.key = "special/test-key+123"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .cname
        )
        XCTAssertEqual("oss-cn-hangzhou.aliyuncs.com/special/test-key%2B123", host)

        // virtualHostedAlias is agentic-only, the plain client falls back to virtual-hosted
        input = OperationInput()
        input.bucket = "test-bucket"
        input.key = "test-key"
        host = input.buildHostPath(
            host: "oss-cn-hangzhou.aliyuncs.com",
            addressStyle: .virtualHostedAlias
        )
        XCTAssertEqual("test-bucket.oss-cn-hangzhou.aliyuncs.com/test-key", host)
    }

    func testQueryString() {
        var input = OperationInput()
        var query = input.queryString()
        XCTAssertEqual("", query)

        input = OperationInput(
            parameters: [
                "key1": "value1+123",
                "key2+": "value2/123",
                "key3": "value3",
                "key4": "",
                "key5": nil,
            ]
        )
        query = input.queryString()
        XCTAssertTrue(query.contains("key1=value1%2B123"))
        XCTAssertTrue(query.contains("key2%2B=value2%2F123"))
        XCTAssertTrue(query.contains("key3=value3"))
        XCTAssertTrue(query.contains("key4="))
        XCTAssertTrue(query.contains("key5="))
    }

    func testPresignV1Success() async throws {
        let endpoint = "oss-cn-beijing.aliyuncs.com"
        var config = Configuration.default()
            .withSignerVersion(.v1)
            .withEndpoint(endpoint)
            .withCredentialsProvider(StaticCredentialsProvider(accessKeyId: "ak",
                                                               accessKeySecret: "sk"))
        var client = ClientImpl(config)

        var input = OperationInput(method: "PUT")
        let expiration = Date().addingTimeInterval(10 * 60)
        input.metadata.set(key: AttributeKeys.expirationTime, value: expiration)
        var result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertTrue(result.url!.contains("OSSAccessKeyId"))
        XCTAssertTrue(result.url!.contains("Signature"))
        XCTAssertTrue(result.url!.contains("Expires"))
        XCTAssertEqual(expiration, result.expiration)

        // default expiration
        input = OperationInput(method: "PUT")
        result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertTrue(result.url!.contains("OSSAccessKeyId"))
        XCTAssertTrue(result.url!.contains("Signature"))
        XCTAssertTrue(result.url!.contains("Expires"))
        XCTAssertLessThanOrEqual(expiration, result.expiration!)

        // CredentialsProvider is null
        config = Configuration.default()
            .withSignerVersion(.v1)
            .withEndpoint(endpoint)
        client = ClientImpl(config)
        input = OperationInput(method: "PUT")
        result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertFalse(result.url!.contains("OSSAccessKeyId"))
        XCTAssertFalse(result.url!.contains("Signature"))
        XCTAssertFalse(result.url!.contains("Expires"))
        XCTAssertNil(result.expiration)

        // CredentialsProvider is AnonymousCredentialsProvider
        config = Configuration.default()
            .withSignerVersion(.v1)
            .withEndpoint(endpoint)
            .withCredentialsProvider(AnonymousCredentialsProvider())
        result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertFalse(result.url!.contains("OSSAccessKeyId"))
        XCTAssertFalse(result.url!.contains("Signature"))
        XCTAssertFalse(result.url!.contains("Expires"))
        XCTAssertNil(result.expiration)
    }

    func testPresignV4Success() async throws {
        let endpoint = "oss-cn-beijing.aliyuncs.com"
        let region = "cn-beijing"
        var config = Configuration.default()
            .withSignerVersion(.v4)
            .withRegion(region)
            .withEndpoint(endpoint)
            .withCredentialsProvider(StaticCredentialsProvider(accessKeyId: "ak", accessKeySecret: "sk"))
        var client = ClientImpl(config)

        var input = OperationInput(method: "PUT")
        let expiration = Date().addingTimeInterval(10 * 60)

        // default expiration
        var result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertTrue(result.url!.contains("x-oss-signature-version"))
        XCTAssertTrue(result.url!.contains("x-oss-expires"))
        XCTAssertTrue(result.url!.contains("x-oss-credential"))
        XCTAssertTrue(result.url!.contains("x-oss-signature"))
        XCTAssertLessThanOrEqual(expiration, result.expiration!)

        // CredentialsProvider is null
        config = Configuration.default()
            .withRegion(region)
            .withEndpoint(endpoint)
        client = ClientImpl(config)
        result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertFalse(result.url!.contains("x-oss-signature-version"))
        XCTAssertFalse(result.url!.contains("x-oss-expires"))
        XCTAssertFalse(result.url!.contains("x-oss-credential"))
        XCTAssertFalse(result.url!.contains("x-oss-signature"))
        XCTAssertNil(result.expiration)

        // CredentialsProvider is AnonymousCredentialsProvider
        config = Configuration.default()
            .withEndpoint(endpoint)
            .withRegion(region)
            .withCredentialsProvider(AnonymousCredentialsProvider())
        client = ClientImpl(config)
        result = try await client.presignInner(with: &input)
        XCTAssertEqual(result.method, "PUT")
        XCTAssertFalse(result.url!.contains("x-oss-signature-version"))
        XCTAssertFalse(result.url!.contains("x-oss-expires"))
        XCTAssertFalse(result.url!.contains("x-oss-credential"))
        XCTAssertFalse(result.url!.contains("x-oss-signature"))
        XCTAssertNil(result.expiration)
    }

    func testPresignFail() async throws {
        let endpoint = "oss-cn-beijing.aliyuncs.com"
        let region = "cn-beijing"

        // Credentials is null
        var config = Configuration.default()
            .withRegion(region)
            .withEndpoint(endpoint)
            .withCredentialsProvider(StaticCredentialsProvider(accessKeyId: "", accessKeySecret: ""))
        var client = ClientImpl(config)
        var input = OperationInput()
        try await assertThrowsAsyncError(await client.presignInner(with: &input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Credentials is null or empty.", clientError?.message)
        }

        // expiration is error
        config = Configuration.default()
            .withRegion(region)
            .withEndpoint(endpoint)
            .withCredentialsProvider(StaticCredentialsProvider(accessKeyId: "ak", accessKeySecret: "sk"))
        client = ClientImpl(config)
        input = OperationInput()
        input.metadata.set(key: AttributeKeys.expirationTime, value: Date().addingTimeInterval(8 * 24 * 3600))
        try await assertThrowsAsyncError(await client.presignInner(with: &input)) {
            let clientError = $0 as? ClientError
            XCTAssertTrue(clientError!.message.contains("Expires should be not greater than 604800(seven days),"))
        }
    }

    func testVerifyOperation() {
        let config = Configuration.default()
            .withRegion("cn-hangzhou")
            .withCredentialsProvider(AnonymousCredentialsProvider())
        let client = ClientImpl(config)

        var input = OperationInput()
        input.bucket = "-bucket"
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Bucket name is invalid, got -bucket.", clientError?.message)
        }

        input.bucket = "bucket-"
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Bucket name is invalid, got bucket-.", clientError?.message)
        }

        input.bucket = "bucKet"
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Bucket name is invalid, got bucKet.", clientError?.message)
        }

        input.bucket = "12"
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Bucket name is invalid, got 12.", clientError?.message)
        }

        input.bucket = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijkl"
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Bucket name is invalid, got abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijkl.", clientError?.message)
        }

        input.bucket = "bucket-name"
        XCTAssertNoThrow(try client.verifyOperation(input: input))

        input.key = ""
        XCTAssertThrowsError(try client.verifyOperation(input: input)) {
            let clientError = $0 as? ClientError
            XCTAssertEqual("Object name is invalid, got .", clientError?.message)
        }

        input.key = "key"
        XCTAssertNoThrow(try client.verifyOperation(input: input))
    }

    func testExecutePreservesLogicalInputAndPassesResolvedRequestAndOptions() async throws {
        let sent = Data([0, 0x80, 0xFF])
        let received = Data("written".utf8)
        let transport = ScriptedOSSTransport([
            ResponseMessage(statusCode: 201, headers: ["x-oss-request-id": "request-1"], content: .data(received)),
        ])
        let config = Configuration.default().withRegion("cn-hangzhou").withEndpoint("unused.example.invalid")
            .withCredentialsProvider(AnonymousCredentialsProvider()).withUserAgent("client-fixture").withRetryer(NopRetryer())
        let client = ClientImpl(config, [{ options in
            options.executeMW = transport
            options.bucketNameResolver = { input in
                XCTAssertEqual(input.bucket, "logical-bucket")
                return "physical-bucket"
            }
            options.endpointProvider = { input in
                XCTAssertEqual(input.bucket, "logical-bucket")
                XCTAssertEqual(input.key, "folder/key +")
                return "https://route.example.invalid:8443/custom/folder/key%20%2B"
            }
        }])
        var input = OperationInput(operationName: "PutObject", method: "PUT",
                                   headers: ["X-Fixture": "header", "User-Agent": "overridden"],
                                   parameters: ["param+": "two /"], body: .data(sent),
                                   bucket: "logical-bucket", key: "folder/key +")
        let expiry = Date(timeIntervalSince1970: 2_000_000_000)
        input.metadata.set(key: AttributeKeys.expirationTime, value: expiry)
        input.metadata.set(key: AttributeKeys.progressDelegate,
                           value: ProgressDelegateDesc(delegate: ProgressClosure { _, _, _ in }, upload: true))
        let handler = RecordingClientResponseHandler()
        input.metadata.append(key: AttributeKeys.responseHandler, value: handler)
        var options = OperationOptions(retryMaxAttempts: 4, readWriteTimeout: 17)
        options.saveToURL = true

        let output = try await client.execute(with: &input, args: options)
        XCTAssertEqual(output.input?.bucket, "logical-bucket")
        XCTAssertEqual(output.input?.operationName, "PutObject")
        XCTAssertEqual(output.statusCode, 201)
        XCTAssertEqual(output.headers, ["x-oss-request-id": "request-1"])
        XCTAssertEqual(try output.body?.readData(), received)
        XCTAssertEqual(handler.statusCodes, [201])
        XCTAssertEqual(transport.requests.count, 1)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.method, "PUT")
        XCTAssertEqual(request.requestUri.absoluteString, "https://route.example.invalid:8443/custom/folder/key%20%2B?param%2B=two%20%2F")
        XCTAssertEqual(request.headers["x-fixture"], "header")
        XCTAssertTrue(request.headers["user-agent"]?.hasSuffix(" /client-fixture") == true)
        XCTAssertNil(request.headers["User-Agent"])
        XCTAssertEqual(try request.content?.readData(), sent)
        let context = try XCTUnwrap(transport.contexts.first)
        XCTAssertEqual(context.signingContext?.bucket, "physical-bucket")
        XCTAssertEqual(context.signingContext?.key, "folder/key +")
        XCTAssertEqual(context.signingContext?.expirationTime, expiry)
        XCTAssertEqual(context.retryMaxAttempts, 4)
        XCTAssertEqual(context.readWriteTimeout, 17)
        XCTAssertEqual(context.saveToURL, true)
        XCTAssertEqual(context.progressDelegate?.upload, true)
    }

    func testPreflightAndInvalidEndpointProviderDoNotReachTransport() async {
        let transport = ScriptedOSSTransport()
        let config = Configuration.default().withRegion("cn-hangzhou")
        let client = ClientImpl(config, [{ options in
            options.executeMW = transport
            options.endpointProvider = { _ in "https://[" }
        }])
        var input = OperationInput(method: "GET", bucket: "bad_Bucket", key: "key")
        await assertThrowsAsyncError(try await client.execute(with: &input)) {
            XCTAssertEqual(($0 as? ClientError)?.code, "ValidationError")
            XCTAssertEqual(($0 as? ClientError)?.message, "Bucket name is invalid, got bad_Bucket.")
        }
        input.bucket = "valid-bucket"
        await assertThrowsAsyncError(try await client.execute(with: &input)) {
            XCTAssertEqual(($0 as? ClientError)?.code, "RequestError")
            XCTAssertEqual(($0 as? ClientError)?.message, "Request error: Build url fail. url: https://[")
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testCredentialsFailurePreservesUnderlyingErrorAndDoesNotReachTransport() async {
        let transport = ScriptedOSSTransport()
        let config = Configuration.default().withRegion("cn-hangzhou")
            .withCredentialsProvider(FailingClientCredentialsProvider()).withRetryer(NopRetryer())
        let client = ClientImpl(config, [{ $0.executeMW = transport }])
        var input = OperationInput(method: "GET", bucket: "test-bucket", key: "key")
        await assertThrowsAsyncError(try await client.execute(with: &input)) {
            let error = $0 as? ClientError
            XCTAssertEqual(error?.code, "CredentialsFetchError")
            XCTAssertEqual((error?.innerError as? UnitTestError)?.message, "fixture credentials unavailable")
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testSessionConfigurationMapsProxySchemesTimeoutsAndConnectionLimit() throws {
        for (proxy, schemes) in [("proxy.example.invalid:8181", ["HTTP", "HTTPS"]),
                                 ("http://proxy.example.invalid:8181", ["HTTP"]),
                                 ("https://proxy.example.invalid:8181", ["HTTPS"])] {
            let config = Configuration.default().withProxyHost(proxy).withTimeoutIntervalForRequest(7)
                .withTimeoutIntervalForResource(23).withMaxConnectionsPerHost(3)
            let (session, owner) = ClientImpl.resolveURLSession(config)
            defer { session.invalidateAndCancel() }
            XCTAssertTrue(owner)
            XCTAssertEqual(session.configuration.timeoutIntervalForRequest, 7)
            XCTAssertEqual(session.configuration.timeoutIntervalForResource, 23)
            XCTAssertEqual(session.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(session.configuration.httpMaximumConnectionsPerHost, 3)
            XCTAssertEqual(session.delegateQueue.maxConcurrentOperationCount, 3)
            XCTAssertTrue(session.delegate is OSSURLSessionDelegate)
            let dictionary = try XCTUnwrap(session.configuration.connectionProxyDictionary)
            for scheme in ["HTTP", "HTTPS"] {
                if schemes.contains(scheme) {
                    XCTAssertEqual(dictionary["\(scheme)Enable"] as? Bool, true, proxy)
                    XCTAssertEqual(dictionary["\(scheme)Proxy"] as? String, "proxy.example.invalid", proxy)
                    XCTAssertEqual(dictionary["\(scheme)Port"] as? Int, 8181, proxy)
                } else {
                    XCTAssertNil(dictionary["\(scheme)Enable"], proxy)
                    XCTAssertNil(dictionary["\(scheme)Proxy"], proxy)
                    XCTAssertNil(dictionary["\(scheme)Port"], proxy)
                }
            }
        }
    }

    func testVerifyOperationEndpointAndInitError() {
        // No region and no endpoint -> endpoint cannot be resolved.
        let noEndpoint = ClientImpl(
            Configuration.default().withCredentialsProvider(AnonymousCredentialsProvider())
        )
        XCTAssertThrowsError(try noEndpoint.verifyOperation(input: OperationInput())) {
            XCTAssertNotNil($0 as? ClientError)
        }

        // A deferred init error is surfaced before any input validation.
        let badAccount = ClientImpl(
            Configuration.default()
                .withRegion("cn-hangzhou")
                .withCredentialsProvider(AnonymousCredentialsProvider())
                .withAccountId("abc")
        )
        XCTAssertThrowsError(try badAccount.verifyOperation(input: OperationInput())) {
            XCTAssertEqual("ValidationError", ($0 as? ClientError)?.code)
        }
    }
}

private struct FailingClientCredentialsProvider: CredentialsProvider {
    func getCredentials() async throws -> Credentials {
        throw UnitTestError("fixture credentials unavailable")
    }
}

private final class RecordingClientResponseHandler: ResponseHandler {
    private(set) var statusCodes: [Int] = []

    func onResponse(request _: RequestMessage, response: ResponseMessage) throws {
        statusCodes.append(response.statusCode)
    }
}

class TestRetryer: Retryer {
    func isErrorRetryable(error _: Error) -> Bool {
        false
    }

    func maxAttempts() -> Int {
        1
    }

    func retryDelay(attempt _: Int, error _: Error) -> TimeInterval {
        0
    }
}

class SignatureDelegateImp: SignatureDelegate {
    func signature(info: [String : String]) async throws -> [String : String] {
        return [:]
    }
}
