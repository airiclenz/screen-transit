import XCTest
@testable import ScreenTransitCore

final class DoctorServiceTests: CoreTestCase {

    private let deployLabel = "com.screen-transit.agent"
    private let brewLabels = ["sh.brew.screen-transit", "homebrew.mxcl.screen-transit"]

    // -------------------------------------------------------------------------
    /// Homebrew 7 uses `sh.brew.*`, older versions `homebrew.mxcl.*`; a
    /// running service under either label must count as loaded.
    func testLoadedBrewServiceLabel_EitherLabel_IsFound() {
        for label in brewLabels {
            let loaded: Set<String> = ["com.apple.something", label]

            let found = DoctorService.loadedBrewServiceLabel(in: loaded)

            XCTAssertEqual(found, label)
        }
    }

    // -------------------------------------------------------------------------
    /// With no Homebrew label loaded, no Homebrew service is reported.
    func testLoadedBrewServiceLabel_NoBrewLabel_ReturnsNil() {
        let loaded: Set<String> = ["com.apple.something", deployLabel]

        let found = DoctorService.loadedBrewServiceLabel(in: loaded)

        XCTAssertNil(found)
    }

    // -------------------------------------------------------------------------
    /// A single Homebrew service under either label is fine and named in
    /// the report.
    func testLoadedServicesReport_OnlyBrewService_IsOkUnderEitherLabel() {
        for label in brewLabels {
            let report = DoctorService.loadedServicesReport(loadedLabels: [label])

            XCTAssertFalse(report.isConflict)
            XCTAssertEqual(report.lines, ["[ OK ] One service loaded: \(label)  (Homebrew)"])
        }
    }

    // -------------------------------------------------------------------------
    /// The deploy.sh service and a Homebrew service under either label race
    /// on every Bluetooth event, so the pair must be a conflict.
    func testLoadedServicesReport_DeployAndBrewService_IsConflictUnderEitherLabel() {
        for label in brewLabels {
            let report = DoctorService.loadedServicesReport(
                loadedLabels: [deployLabel, label]
            )

            XCTAssertTrue(report.isConflict)
            XCTAssertTrue(report.lines.first?.hasPrefix("[FAIL]") ?? false)
            XCTAssertTrue(report.lines.contains { $0.contains(label) })
        }
    }

    // -------------------------------------------------------------------------
    /// With no service loaded, doctor warns but reports no conflict.
    func testLoadedServicesReport_NoService_WarnsWithoutConflict() {
        let report = DoctorService.loadedServicesReport(loadedLabels: [])

        XCTAssertFalse(report.isConflict)
        XCTAssertEqual(report.lines, ["[WARN] No screen-transit launchd service is loaded."])
    }
}
