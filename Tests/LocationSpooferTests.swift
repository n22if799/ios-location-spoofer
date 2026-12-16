import XCTest
@testable import location_spoofer

final class CoordinateConverterTests: XCTestCase {

    /// Out-of-China coordinates must pass through unchanged (Riyadh).
    func testOutOfChinaIdentity() {
        let riyadh = CoordinateConverter.gcj02ToWgs84(lat: 24.7136, lng: 46.6753)
        XCTAssertEqual(riyadh.latitude, 24.7136, accuracy: 1e-9)
        XCTAssertEqual(riyadh.longitude, 46.6753, accuracy: 1e-9)

        let back = CoordinateConverter.wgs84ToGcj02(lat: 24.7136, lng: 46.6753)
        XCTAssertEqual(back.latitude, 24.7136, accuracy: 1e-9)
        XCTAssertEqual(back.longitude, 46.6753, accuracy: 1e-9)
    }

    /// Inside China the GCJ-02 offset must be non-zero but small (< 1 km).
    func testChinaOffsetApplied() {
        let gcj = CoordinateConverter.wgs84ToGcj02(lat: 39.9042, lng: 116.4074) // Beijing
        XCTAssertNotEqual(gcj.latitude, 39.9042, accuracy: 1e-6)
        XCTAssertNotEqual(gcj.longitude, 116.4074, accuracy: 1e-6)

        // Offset should stay under ~1 km in each axis (~0.01 degrees).
        XCTAssertLessThan(abs(gcj.latitude - 39.9042), 0.01)
        XCTAssertLessThan(abs(gcj.longitude - 116.4074), 0.01)
    }

    /// GCJ -> WGS -> GCJ must round-trip within 1e-5 degrees (~1 m).
    func testRoundTrip() {
        let points: [(Double, Double)] = [
            (39.9042, 116.4074),
            (31.2304, 121.4737),
            (22.5431, 114.0579),
            (30.5728, 104.0668),
        ]
        for (lat, lng) in points {
            let wgs = CoordinateConverter.gcj02ToWgs84(lat: lat, lng: lng)
            let gcj = CoordinateConverter.wgs84ToGcj02(lat: wgs.latitude, lng: wgs.longitude)
            XCTAssertEqual(gcj.latitude, lat, accuracy: 1e-5, "lat round trip for \(lat)")
            XCTAssertEqual(gcj.longitude, lng, accuracy: 1e-5, "lng round trip for \(lng)")
        }
    }
}

final class SpoofingStateTests: XCTestCase {

    func testPrimaryText() {
        XCTAssertEqual(SpoofingState.off.primaryText, "Off")
        XCTAssertEqual(SpoofingState.on(name: "Office").primaryText, "Active: Office")
        XCTAssertEqual(SpoofingState.failed(reason: "VPN error").primaryText, "Failed: VPN error")
        XCTAssertEqual(SpoofingState.pending(name: "Office", isClosing: false).primaryText, "Activating…")
        XCTAssertEqual(SpoofingState.pending(name: "Office", isClosing: true).primaryText, "Disabling…")
    }

    func testSubTextOnlyForPending() {
        XCTAssertNil(SpoofingState.off.subText)
        XCTAssertNil(SpoofingState.on(name: "x").subText)
        XCTAssertNil(SpoofingState.failed(reason: "x").subText)
        XCTAssertEqual(SpoofingState.pending(name: "x", isClosing: false).subText, "Please restart Location Services")
    }

    func testActionLabels() {
        XCTAssertNil(SpoofingState.off.actionLabel)
        XCTAssertNil(SpoofingState.pending(name: "x", isClosing: false).actionLabel)
        XCTAssertEqual(SpoofingState.on(name: "x").actionLabel, "Disable")
        XCTAssertEqual(SpoofingState.failed(reason: "x").actionLabel, "Retry")
    }

    func testEquatable() {
        XCTAssertEqual(SpoofingState.on(name: "a"), SpoofingState.on(name: "a"))
        XCTAssertNotEqual(SpoofingState.on(name: "a"), SpoofingState.on(name: "b"))
        XCTAssertEqual(SpoofingState.pending(name: "a", isClosing: true), SpoofingState.pending(name: "a", isClosing: true))
        XCTAssertNotEqual(SpoofingState.pending(name: "a", isClosing: true), SpoofingState.pending(name: "a", isClosing: false))
    }
}
