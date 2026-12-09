import XCTest
@testable import ScreenTransitCore

final class MACAddressTests: CoreTestCase {

    // -------------------------------------------------------------------------
    /// The radio reports dash-separated lowercase addresses while Rules store
    /// the config form — normalise must map one onto the other exactly.
    func testNormalise_LowercaseDashSeparated_ReturnsUppercaseColonSeparated() {
        let radioReportedAddress = "aa-bb-cc-dd-ee-ff"

        let normalised = MACAddress.normalise(radioReportedAddress)

        XCTAssertEqual(normalised, "AA:BB:CC:DD:EE:FF")
    }

    // -------------------------------------------------------------------------
    /// The normalised form is the canonical device identifier and must always
    /// validate.
    func testIsValid_NormalisedAddress_ReturnsTrue() {
        let normalisedAddress = "AA:BB:CC:DD:EE:FF"

        let isValid = MACAddress.isValid(normalisedAddress)

        XCTAssertTrue(isValid)
    }

    // -------------------------------------------------------------------------
    /// Malformed device identifiers must be rejected so a Rule never watches
    /// an address the radio can never report.
    func testIsValid_MalformedAddresses_ReturnsFalse() {
        let malformedAddresses = [
            "AA:BB:CC:DD:EE",       // five octets
            "A:BB:CC:DD:EE:FF",     // one-hex-digit octet
            "GG:BB:CC:DD:EE:FF",    // non-hex characters
            "AABBCCDDEEFF",         // separator-free
        ]

        for address in malformedAddresses {
            XCTAssertFalse(
                MACAddress.isValid(address),
                "Expected '\(address)' to be rejected"
            )
        }
    }
}
