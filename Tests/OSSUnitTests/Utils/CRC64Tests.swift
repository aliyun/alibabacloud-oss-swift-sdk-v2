@testable import AlibabaCloudOSS
import XCTest

final class CRC64Tests: XCTestCase {
    func testXZCheckValueAndIncrementalUpdates() {
        let bytes = Array("123456789".utf8)
        // CRC-64/XZ catalogue check value (reflected ECMA polynomial).
        let expected: UInt64 = 0x995D_C9BB_DF19_39FA
        XCTAssertEqual(checksum(bytes), expected)
        var crc: UInt64 = 0
        for chunk in [Array(bytes[0..<2]), Array(bytes[2..<8]), Array(bytes[8...])] {
            crc = checksum(chunk, seed: crc)
        }
        XCTAssertEqual(crc, expected)
        XCTAssertEqual(checksum([], seed: crc), expected)
        XCTAssertEqual(checksum([]), 0)
    }

    func testAlignmentAndBlockBoundariesAgainstBitwiseReference() {
        let bytes = (0..<67).map { UInt8(truncatingIfNeeded: $0 * 131 + 29) }
        let seed: UInt64 = 0xA012_3456_789B_CDEF
        for offset in 0..<8 {
            for length in [1, 7, 8, 9, 16, 32, 67] {
                let prefix = Array(bytes.prefix(length))
                XCTAssertEqual(checksum(prefix, seed: seed, offset: offset), bitwiseCRC(prefix, seed: seed),
                               "offset \(offset), length \(length)")
            }
        }
    }

    func testCombiningChecksumsMatchesConcatenationAcrossLengths() {
        let bytes = (0..<271).map { UInt8(truncatingIfNeeded: $0 * 73 + 5) }
        let expected = bitwiseCRC(bytes, seed: 0)
        for suffixLength in [0, 1, 2, 3, 7, 8, 17, 128, 256, bytes.count] {
            let first = checksum(Array(bytes.dropLast(suffixLength)))
            let second = checksum(Array(bytes.suffix(suffixLength)))
            XCTAssertEqual(CRC64.default.crc64Combine(crc1: first, crc2: second, len2: uintmax_t(suffixLength)),
                           expected, "suffix length \(suffixLength)")
        }
    }

    private func checksum(_ bytes: [UInt8], seed: UInt64 = 0, offset: Int = 0) -> UInt64 {
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: max(1, bytes.count + offset), alignment: 8)
        defer { buffer.deallocate() }
        let start = buffer.advanced(by: offset)
        for (index, byte) in bytes.enumerated() {
            start.storeBytes(of: byte, toByteOffset: index, as: UInt8.self)
        }
        return CRC64.default.crc64(crc: seed, buf: start, len: bytes.count)
    }

    private func bitwiseCRC(_ bytes: [UInt8], seed: UInt64) -> UInt64 {
        let reflectedPolynomial: UInt64 = 0xC96C_5795_D787_0F42
        var crc = ~seed
        for byte in bytes {
            crc ^= UInt64(byte)
            for _ in 0..<8 {
                let bit = crc & 1
                crc >>= 1
                if bit != 0 { crc ^= reflectedPolynomial }
            }
        }
        return ~crc
    }
}
