@testable import AlibabaCloudOSS
import XCTest

class LogAgentTests: XCTestCase {
    
    func testLogAgent() {
        var logger = LogAgentTest(level: .trace)
        logger.trace("trace")
        logger.debug("debug")
        logger.info("info")
        logger.warn("warn")
        logger.error("error")
        var output =
        """
        [alibabacloud-swift-sdk-v2] trace trace AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 8\
        [alibabacloud-swift-sdk-v2] debug debug AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 9\
        [alibabacloud-swift-sdk-v2] info info AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 10\
        [alibabacloud-swift-sdk-v2] warn warn AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 11\
        [alibabacloud-swift-sdk-v2] error error AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 12
        """
        XCTAssertEqual(logger.data, output.data(using: .utf8))
        
        logger = LogAgentTest(level: .info)
        logger.trace("trace")
        logger.debug("debug")
        logger.info("info")
        logger.warn("warn")
        logger.error("error")
        output =
        """
        [alibabacloud-swift-sdk-v2] info info AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 26\
        [alibabacloud-swift-sdk-v2] warn warn AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 27\
        [alibabacloud-swift-sdk-v2] error error AlibabaCloudOSSUnitTests/LogAgentTests.swift AlibabaCloudOSSUnitTests testLogAgent() 28
        """
        XCTAssertEqual(logger.data, output.data(using: .utf8))
    }

    func testRequestDescriptionIncludesMethodURLAndHeaders() throws {
        let url = try XCTUnwrap(URL(string: "https://bucket.example.invalid/object%20key"))
        let request = RequestMessage(method: "PUT", requestUri: url, headers: [
            "content-type": "application/octet-stream", "x-oss-meta-fixture": "value",
        ])

        let description = request.description
        XCTAssertTrue(description.contains("method: PUT"))
        XCTAssertTrue(description.contains("url: \(url.absoluteString)"))
        XCTAssertTrue(description.contains("content-type: application/octet-stream"))
        XCTAssertTrue(description.contains("x-oss-meta-fixture: value"))
    }

    func testResponseDescriptionIncludesStatusAndHeadersWithOrWithoutRequest() throws {
        let url = try XCTUnwrap(URL(string: "https://bucket.example.invalid/object"))
        let request = RequestMessage(method: "HEAD", requestUri: url)
        let cases: [RequestMessage?] = [request, nil]
        for request in cases {
            let response = ResponseMessage(statusCode: 503, headers: [
                "x-oss-request-id": "request-42", "retry-after": "3",
            ], request: request)
            let description = response.description

            XCTAssertTrue(description.contains("status code: 503"))
            XCTAssertTrue(description.contains("x-oss-request-id: request-42"))
            XCTAssertTrue(description.contains("retry-after: 3"))
            if request != nil {
                XCTAssertTrue(description.contains("request url: \(url.absoluteString)"))
            } else {
                XCTAssertFalse(description.contains("request url:"))
            }
        }
    }
}

final class LogAgentTest: LogAgent, @unchecked Sendable {
    let level: LogAgentLevel
    
    var data = Data()

    public init(level: LogAgentLevel) {
        self.level = level
    }

    public var name: String { return "NSLog" }

    public func log(
        level: LogAgentLevel,
        message: @autoclosure () -> String,
        metadata: @autoclosure () -> [String: String]?,
        source: @autoclosure () -> String,
        file: String,
        function: String,
        line: UInt
    ) {
        if level >= self.level {
            let message = "[\(SdkInfo.sdkName)] \(level.rawValue) \(message()) \(file) \(source()) \(function) \(line)"
            data.append(message.data(using: .utf8)!)
        }
    }
}
