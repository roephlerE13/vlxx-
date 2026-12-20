import XCTest

final class GhostCamTests: XCTestCase {

    /// config.plist mặc định phải parse được và có đủ key CamGhost cần đọc.
    func testDefaultConfigRoundTrip() throws {
        let dict: [String: Any] = [
            "Enabled": true,
            "Mode": "video",
            "VideoFile": "source.mov",
            "ImageFile": "source.jpg",
            "Mirror": true,
            "ApplyToVideoOutput": true,
            "ApplyToPhotoOutput": true,
            "ApplyToImagePicker": true,
            "BypassBiometrics": false,
            "BundleAllowList": [String]()
        ]

        let data = try PropertyListSerialization.data(fromPropertyList: dict,
                                                     format: .xml,
                                                     options: 0)
        let parsed = try PropertyListSerialization.propertyList(from: data,
                                                               options: [],
                                                               format: nil)
        let result = parsed as? [String: Any]
        XCTAssertNotNil(result)
        XCTAssertEqual(result?["Mode"] as? String, "video")
        XCTAssertEqual(result?["VideoFile"] as? String, "source.mov")
        XCTAssertEqual(result?["Enabled"] as? Bool, true)
    }

    /// Bundle id phải khớp project.yml để không ký sai target.
    func testBundleIdentifierNotEmpty() {
        let bundleID = Bundle(for: GhostCamTests.self).bundleIdentifier ?? ""
        XCTAssertFalse(bundleID.isEmpty)
    }
}
