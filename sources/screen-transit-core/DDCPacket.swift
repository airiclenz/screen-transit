import Foundation

// -----------------------------------------------------------------------------
/// Pure DDC/CI packet math for the DDC module, extracted so the checksum and
/// framing logic can be regression-tested without touching hardware. Building
/// and parsing here must stay byte-for-byte identical to the I2C traffic
/// `DDCService` sends and expects — see `writeVCP`/`readVCP`/`setInput`.
///
/// This file is deliberately IOKit-free: it contains no dlsym, I2C, or IOAVService
/// plumbing, only the wire-format arithmetic behind an Input Switch.
enum DDCPacket {

    // -------------------------------------------------------------------------
    /// Builds a DDC/CI "Set VCP Feature" packet for the given feature code and
    /// value. Returns the six payload bytes
    /// `[length, opcode, code, valueHigh, valueLow, checksum]`.
    ///
    /// The checksum is seeded with the 8-bit I2C write address (`0x37 << 1`)
    /// XORed with the host source address `0x51`, matching the DDC/CI convention.
    static func buildSetVCP(code: UInt8, value: UInt16) -> [UInt8] {
        // DDC/CI checksum uses the 8-bit I2C write address (0x37 << 1).
        let checksumAddress: UInt8 = 0x6E
        let sourceAddress: UInt8 = 0x51
        // 0x80 | 4 payload bytes
        let length: UInt8 = 0x84
        let opcode: UInt8 = 0x03
        let valueHigh = UInt8(value >> 8)
        let valueLow = UInt8(value & 0xFF)

        let checksum = checksumAddress ^ sourceAddress ^ length
            ^ opcode ^ code ^ valueHigh ^ valueLow

        return [length, opcode, code, valueHigh, valueLow, checksum]
    }

    // -------------------------------------------------------------------------
    /// Builds a DDC/CI "Get VCP Feature" read request for the given feature code.
    /// Returns the four payload bytes `[length, opcode, code, checksum]`.
    ///
    /// Unlike the write checksum, the read-request checksum *excludes* the host
    /// source address `0x51` — it is seeded only with the write address `0x6E`.
    /// m1ddc and the DDC/CI spec agree on this asymmetry.
    static func buildReadRequest(code: UInt8) -> [UInt8] {
        let checksumAddress: UInt8 = 0x6E
        // 0x80 | 2 payload bytes
        let length: UInt8 = 0x82
        let opcode: UInt8 = 0x01

        // Read-request checksum excludes the source address, matching m1ddc.
        let checksum = checksumAddress ^ length ^ opcode ^ code

        return [length, opcode, code, checksum]
    }

    // -------------------------------------------------------------------------
    /// Validates a DDC/CI VCP feature read reply and returns the current value,
    /// or nil if the reply is malformed (wrong length, NACK, opcode mismatch,
    /// wrong feature code echoed, or a bad checksum).
    ///
    /// Expected reply: `[src=0x6E, len=0x88, op=0x02, result, code,
    ///                   type, maxHi, maxLo, curHi, curLo, checksum]`.
    /// The reply checksum is seeded with the display source address `0x50`.
    ///
    /// The future "verified switch outcome" enhancement (read VCP 0x60 back after
    /// an Input Switch and confirm the monitor honoured it) should be built on
    /// this function — it is the only place that decodes a reply.
    static func parseVCPReply(_ reply: [UInt8], expectedCode: UInt8) -> UInt16? {
        guard reply.count == 11 else { return nil }

        guard reply[0] == 0x6E, reply[2] == 0x02, reply[3] == 0x00,
              reply[4] == expectedCode
        else {
            return nil
        }

        let checksum = reply.dropLast().reduce(0x50, ^)
        guard checksum == reply[10] else { return nil }

        return (UInt16(reply[8]) << 8) | UInt16(reply[9])
    }

    // -------------------------------------------------------------------------
    /// Whether a display's currently reported VCP 0x60 value already matches the
    /// requested input code, used to skip a redundant Input Switch.
    ///
    /// VCP 0x60 is documented as 16-bit big-endian but is effectively single-byte.
    /// Some monitors (e.g. Dell U3423WE) populate curHi with a duplicate of curLo,
    /// so comparing the full 16-bit value never matches — compare the low byte.
    static func matchesLowByte(_ current: UInt16, _ inputCode: Int) -> Bool {
        Int(current & 0xFF) == inputCode
    }
}
