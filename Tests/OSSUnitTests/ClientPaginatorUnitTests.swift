@testable import AlibabaCloudOSS
import XCTest

final class ClientPaginatorUnitTests: XCTestCase {
    func testBucketsOverridePageSizeAndAdvanceMarker() async throws {
        let transport = ScriptedOSSTransport([
            page("ListAllMyBucketsResult", "<NextMarker>second-bucket</NextMarker><Buckets><Bucket><Name>first-bucket</Name></Bucket></Buckets>", truncated: true),
            page("ListAllMyBucketsResult", "<NextMarker>unused</NextMarker><Buckets><Bucket><Name>second-bucket</Name></Bucket></Buckets>", truncated: false),
        ])
        let request = ListBucketsRequest(prefix: "test-", marker: "start-bucket", maxKeys: 50)
        let pages = try await collectTwo(transport.makeClient().listBucketsPaginator(request, PaginatorOptions(limit: 1)))
        XCTAssertEqual(pages.map { $0.buckets?.first?.name }, ["first-bucket", "second-bucket"])
        XCTAssertEqual(request.maxKeys, 50)
        try assertRequests(transport, host: "oss.example.invalid", queries: [
            ["prefix": "test-", "marker": "start-bucket", "max-keys": "1"],
            ["prefix": "test-", "marker": "second-bucket", "max-keys": "1"],
        ])
    }

    func testObjectsV1PreserveRequestPageSizeAndDecodeNextMarker() async throws {
        let transport = ScriptedOSSTransport([
            page("ListBucketResult", "<EncodingType>url</EncodingType><NextMarker>dir%2Fa%2B</NextMarker><Contents><Key>dir%2Fa%2B</Key></Contents>", truncated: true),
            page("ListBucketResult", "<Contents><Key>dir/b</Key></Contents>"),
        ])
        let request = ListObjectsRequest(bucket: "test-bucket", marker: "start", maxKeys: 4, prefix: "dir/", encodingType: "url")
        let pages = try await collectTwo(transport.makeClient().listObjectsPaginator(request, PaginatorOptions()))
        XCTAssertEqual(pages.map { $0.contents?.first?.key }, ["dir/a+", "dir/b"])
        XCTAssertNil(pages[1].isTruncated)
        try assertRequests(transport, queries: [
            ["prefix": "dir/", "marker": "start", "max-keys": "4", "encoding-type": "url"],
            ["prefix": "dir/", "marker": "dir/a+", "max-keys": "4", "encoding-type": "url"],
        ])
    }

    func testObjectsV2PassesOpaqueContinuationTokenAndIteratorsStartIndependently() async throws {
        let first = page("ListBucketResult", "<EncodingType>url</EncodingType><NextContinuationToken>next%2B%2F%3D%252F</NextContinuationToken><Contents><Key>first</Key></Contents>", truncated: true)
        let transport = ScriptedOSSTransport([
            first, page("ListBucketResult", "<Contents><Key>second</Key></Contents>", truncated: false), first,
        ])
        let paginator = transport.makeClient().listObjectsV2Paginator(
            ListObjectsV2Request(bucket: "test-bucket", maxKeys: 6, continuationToken: "initial+="),
            PaginatorOptions(limit: 1))
        XCTAssertTrue(transport.requests.isEmpty, "Creating a paginator must not send a request")
        let pages = try await collectTwo(paginator)
        XCTAssertEqual(pages.map { $0.contents?.first?.key }, ["first", "second"])
        var anotherIterator = paginator.makeAsyncIterator()
        let firstAgain = try await anotherIterator.next()
        XCTAssertEqual(firstAgain?.contents?.first?.key, "first")
        let initial = ["list-type": "2", "max-keys": "1", "continuation-token": "initial+=", "encoding-type": "url"]
        var next = initial
        next["continuation-token"] = "next+/=%2F"
        try assertRequests(transport, queries: [initial, next, initial])
    }

    func testVersionsAdvanceBothMarkersAndDeserializeDeleteMarkers() async throws {
        let transport = ScriptedOSSTransport([
            page("ListVersionsResult", "<NextKeyMarker>folder/next+</NextKeyMarker><NextVersionIdMarker>v+/=</NextVersionIdMarker><Version><Key>folder/a</Key><VersionId>v1</VersionId></Version>", truncated: true),
            page("ListVersionsResult", "<DeleteMarker><Key>folder/b</Key><VersionId>v2</VersionId></DeleteMarker>", truncated: false),
        ])
        let request = ListObjectVersionsRequest(bucket: "test-bucket", keyMarker: "start-key", versionIdMarker: "start-version", prefix: "folder/")
        let pages = try await collectTwo(transport.makeClient().listObjectVersionsPaginator(request, PaginatorOptions(limit: 2)))
        XCTAssertEqual(pages[0].versions?.first?.versionId, "v1")
        XCTAssertEqual(pages[1].deleteMarkers?.first?.key, "folder/b")
        XCTAssertEqual(pages[1].deleteMarkers?.first?.versionId, "v2")
        try assertRequests(transport, queries: [
            ["versions": "", "encoding-type": "url", "key-marker": "start-key", "version-id-marker": "start-version", "prefix": "folder/", "max-keys": "2"],
            ["versions": "", "encoding-type": "url", "key-marker": "folder/next+", "version-id-marker": "v+/=", "prefix": "folder/", "max-keys": "2"],
        ])
    }

    func testMultipartUploadsAdvanceKeyAndUploadIDMarkers() async throws {
        let transport = ScriptedOSSTransport([
            page("ListMultipartUploadsResult", "<NextKeyMarker>next/key+</NextKeyMarker><NextUploadIdMarker>next-id+=</NextUploadIdMarker><Upload><Key>object</Key><UploadId>id1</UploadId></Upload>", truncated: true),
            page("ListMultipartUploadsResult", "<Upload><Key>next/key+</Key><UploadId>id2</UploadId></Upload>", truncated: false),
        ])
        let request = ListMultipartUploadsRequest(bucket: "test-bucket", maxUploads: 10, keyMarker: "start", uploadIdMarker: "start-id")
        let pages = try await collectTwo(transport.makeClient().listMultipartUploadsPaginator(request, PaginatorOptions(limit: 1)))
        XCTAssertEqual(pages.map { $0.uploads?.first?.uploadId }, ["id1", "id2"])
        XCTAssertEqual(pages[1].uploads?.first?.key, "next/key+")
        try assertRequests(transport, queries: [
            ["uploads": "", "encoding-type": "url", "max-uploads": "1", "key-marker": "start", "upload-id-marker": "start-id"],
            ["uploads": "", "encoding-type": "url", "max-uploads": "1", "key-marker": "next/key+", "upload-id-marker": "next-id+="],
        ])
    }

    func testPartsAdvanceNumericMarkerAndKeepUploadIDInRequests() async throws {
        let transport = ScriptedOSSTransport([
            page("ListPartsResult", "<NextPartNumberMarker>12</NextPartNumberMarker><Part><PartNumber>12</PartNumber><ETag>etag-12</ETag></Part>", truncated: true),
            page("ListPartsResult", "<Part><PartNumber>18</PartNumber><ETag>etag-18</ETag></Part>", truncated: false),
        ])
        let request = ListPartsRequest(bucket: "test-bucket", key: "folder/object+", uploadId: "id+/=", maxParts: 20, partNumberMarker: 7)
        let pages = try await collectTwo(transport.makeClient().listPartsPaginator(request, PaginatorOptions(limit: 1)))
        XCTAssertEqual(pages.map { $0.parts?.first?.partNumber }, [12, 18])
        try assertRequests(transport, path: "/folder/object%2B", queries: [
            ["uploadId": "id+/=", "encoding-type": "url", "part-number-marker": "7", "max-parts": "1"],
            ["uploadId": "id+/=", "encoding-type": "url", "part-number-marker": "12", "max-parts": "1"],
        ])
    }

    func testIteratorPropagatesServiceErrorOnLaterPage() async throws {
        let transport = ScriptedOSSTransport([
            page("ListBucketResult", "<NextMarker>next</NextMarker><Contents><Key>first</Key></Contents>", truncated: true),
            ScriptedOSSTransport.xml("<Error><Code>AccessDenied</Code><Message>Denied on second page</Message></Error>", status: 403),
        ])
        var iterator = transport.makeClient().listObjectsPaginator(ListObjectsRequest(bucket: "test-bucket")).makeAsyncIterator()
        let first = try await iterator.next()
        XCTAssertEqual(first?.contents?.first?.key, "first")
        await assertThrowsAsyncError(try await iterator.next()) {
            let error = $0 as? ServerError
            XCTAssertEqual(error?.statusCode, 403)
            XCTAssertEqual(error?.code, "AccessDenied")
            XCTAssertEqual(error?.message, "Denied on second page")
        }
        try assertRequests(transport, queries: [["encoding-type": "url"], ["encoding-type": "url", "marker": "next"]])
    }

    private func page(_ root: String, _ body: String, truncated: Bool? = nil) -> ResponseMessage {
        let flag = truncated.map { "<IsTruncated>\($0)</IsTruncated>" } ?? ""
        return ScriptedOSSTransport.xml("<\(root)>\(flag)\(body)</\(root)>")
    }

    private func collectTwo<Pages: AsyncSequence>(_ pages: Pages, file: StaticString = #filePath,
                                                   line: UInt = #line) async throws -> [Pages.Element] {
        var iterator = pages.makeAsyncIterator()
        let first = try await iterator.next()
        let second = try await iterator.next()
        let end = try await iterator.next()
        let stillEnded = try await iterator.next()
        XCTAssertNil(end, file: file, line: line)
        XCTAssertNil(stillEnded, file: file, line: line)
        return [try XCTUnwrap(first, file: file, line: line), try XCTUnwrap(second, file: file, line: line)]
    }

    private func assertRequests(_ transport: ScriptedOSSTransport, host: String = "test-bucket.oss.example.invalid",
                                path: String = "/", queries: [[String: String]], file: StaticString = #filePath,
                                line: UInt = #line) throws {
        XCTAssertEqual(transport.requests.count, queries.count, file: file, line: line)
        for (request, query) in zip(transport.requests, queries) {
            let components = try XCTUnwrap(URLComponents(url: request.requestUri, resolvingAgainstBaseURL: false), file: file, line: line)
            XCTAssertEqual(request.method, "GET", file: file, line: line)
            XCTAssertEqual(components.host, host, file: file, line: line)
            XCTAssertEqual(components.percentEncodedPath, path, file: file, line: line)
            XCTAssertEqual(decodedQuery(components), query, file: file, line: line)
        }
    }
}
