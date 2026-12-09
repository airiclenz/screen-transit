import XCTest
@testable import ScreenTransitCore

// =============================================================================
/// Regression tests for the pure DDC/CI packet math behind an Input Switch.
/// These pin the exact wire bytes so a single flipped constant — which would
/// silently break every monitor on real hardware — fails the build instead.
final class DDCPacketTests: XCTestCase {

    // -------------------------------------------------------------------------
    /// Appends the correct DDC/CI reply checksum (seeded with the display
    /// source address 0x50) to a 10-byte reply head, so tests can construct
    /// well-formed replies without hand-computing every checksum.
    private func replyWithValidChecksum(_ head: [UInt8]) -> [UInt8] {
        precondition(head.count == 10, "reply head must be 10 bytes")
        let checksum = head.reduce(0x50, ^)
        return head + [checksum]
    }

    // MARK: - buildSetVCP

    // -------------------------------------------------------------------------
    /// The Set-VCP packet for input 15 must match the exact frame that ships on
    /// the wire, with checksum 0x6E^0x51^0x84^0x03^0x60^0x00^0x0F (== 0xD7).
    func testBuildSetVCPForInputFifteen() {
        let expectedChecksum: UInt8 =
            0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x60 ^ 0x00 ^ 0x0F

        let packet = DDCPacket.buildSetVCP(code: 0x60, value: 15)

        XCTAssertEqual(packet, [0x84, 0x03, 0x60, 0x00, 0x0F, expectedChecksum])
        XCTAssertEqual(expectedChecksum, 0xD7)
    }

    // -------------------------------------------------------------------------
    /// A two-byte value splits into high/low bytes and the checksum tracks both
    /// (0x6E^0x51^0x84^0x03^0x60^0x01^0x10 == 0xC9).
    func testBuildSetVCPTwoByteValue() {
        let packet = DDCPacket.buildSetVCP(code: 0x60, value: 0x0110)

        XCTAssertEqual(packet, [0x84, 0x03, 0x60, 0x01, 0x10, 0xC9])
    }

    // MARK: - buildReadRequest

    // -------------------------------------------------------------------------
    /// The read-request checksum *excludes* the source address 0x51, so the four
    /// exact bytes are `[0x82, 0x01, 0x60, 0x8D]`. Including 0x51 would yield
    /// 0xDC instead — asserting the literal bytes proves the exclusion.
    func testBuildReadRequestExcludesSourceAddress() {
        let request = DDCPacket.buildReadRequest(code: 0x60)

        XCTAssertEqual(request, [0x82, 0x01, 0x60, 0x8D])

        let checksumIfSourceIncluded: UInt8 = request[3] ^ 0x51
        XCTAssertNotEqual(request[3], checksumIfSourceIncluded)
    }

    // MARK: - parseVCPReply

    // -------------------------------------------------------------------------
    /// A well-formed reply for feature 0x60 reporting current value 15 parses.
    func testParseWellFormedReply() {
        let reply: [UInt8] = [
            0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0x12, 0x00, 0x0F, 0xC9
        ]

        XCTAssertEqual(DDCPacket.parseVCPReply(reply, expectedCode: 0x60), 15)
    }

    // -------------------------------------------------------------------------
    /// The current value is decoded big-endian as `curHi << 8 | curLo`: a reply
    /// carrying 0x0102 returns 258, not the byte-swapped 513.
    func testParseDecodesValueBigEndian() {
        let reply = replyWithValidChecksum(
            [0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0xFF, 0x01, 0x02]
        )

        XCTAssertEqual(DDCPacket.parseVCPReply(reply, expectedCode: 0x60), 258)
    }

    // -------------------------------------------------------------------------
    /// A corrupted checksum byte rejects the reply.
    func testParseRejectsCorruptedChecksum() {
        var reply = replyWithValidChecksum(
            [0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0x12, 0x00, 0x0F]
        )
        reply[10] ^= 0xFF

        XCTAssertNil(DDCPacket.parseVCPReply(reply, expectedCode: 0x60))
    }

    // -------------------------------------------------------------------------
    /// A NACK result byte (reply[3] != 0x00) rejects the reply even with an
    /// otherwise valid checksum.
    func testParseRejectsNACKResultByte() {
        let reply = replyWithValidChecksum(
            [0x6E, 0x88, 0x02, 0x01, 0x60, 0x00, 0x00, 0x12, 0x00, 0x0F]
        )

        XCTAssertNil(DDCPacket.parseVCPReply(reply, expectedCode: 0x60))
    }

    // -------------------------------------------------------------------------
    /// A reply echoing a different VCP code than requested rejects.
    func testParseRejectsEchoedCodeMismatch() {
        let reply = replyWithValidChecksum(
            [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x12, 0x00, 0x0F]
        )

        XCTAssertNil(DDCPacket.parseVCPReply(reply, expectedCode: 0x60))
    }

    // -------------------------------------------------------------------------
    /// A reply of the wrong length rejects (too short and too long).
    func testParseRejectsWrongLength() {
        let tooShort: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0x0F]
        let tooLong: [UInt8] = [
            0x6E, 0x88, 0x02, 0x00, 0x60, 0x00, 0x00, 0x12, 0x00, 0x0F, 0xC9, 0x00
        ]

        XCTAssertNil(DDCPacket.parseVCPReply(tooShort, expectedCode: 0x60))
        XCTAssertNil(DDCPacket.parseVCPReply(tooLong, expectedCode: 0x60))
    }

    // MARK: - matchesLowByte

    // -------------------------------------------------------------------------
    /// The Dell U3423WE low-byte rule: a reported 0x0F0F matches requested input
    /// 15 (low byte), but never matches the full 16-bit value 0x0F0F.
    func testMatchesLowByte() {
        XCTAssertTrue(DDCPacket.matchesLowByte(0x0F0F, 15))
        XCTAssertFalse(DDCPacket.matchesLowByte(0x0F0F, 0x0F0F))
    }
}
