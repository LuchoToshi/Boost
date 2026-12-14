import Foundation
import Testing
@testable import BrightnessBoostCore

@Suite("Reported display status")
struct DisplayStatusTests {
    /// Shaped like the real `StatusInfo` dump from the MacBook Air M5 (docs/measurements.md).
    static func statusInfo(scaler: Double = 0.6, nits: Double = 315.0013, cap: Double = 525,
                           matrix: [Double] = [0.9185346, 0.06826418, 0.01320126,
                                               -0.003226129, 0.8619692, 0.001869046,
                                               -0.007367036, -0.02747802, 0.7207333]) -> [String: Any] {
        let display: [String: Any] = [
            "CBDisplayInfo": ["builtIn": 1, "CBDisplayInfoDisplayID": 1],
            "NitsPhysical": NSNumber(value: nits),
            "DisplayBrightnessCap": NSNumber(value: cap),
            "EcoModeState": 1,
            "DynamicSlider": ["Auto-brightness": 1, "Enabled": 1, "Illuminance": "8.835415",
                              "OnBattery": 1, "Scaler": NSNumber(value: scaler)],
            "EDRState": ["AvailableHeadroom": "1.66666", "Headroom": 1, "MaxHeadroom": 2,
                         "HDRMax": 525, "PanelMax": "525.0021", "SDR": "315.0013"],
        ]
        let color: [String: Any] = [
            "ColorAdaptationActive": 1,
            "ColorRamp": ["ColorRampTarget": matrix.map { NSNumber(value: $0) }],
        ]
        let entry: [String: Any] = [
            "Display": display,
            "BrightnessControlCapabilities": ["MaxNits": "525.0020751953125"],
            "ColorModule": ["ColorModule": color],
        ]
        return ["CBDisplays": ["37D8832A-2D66-02CA-B9F7-8F30A301B230": entry]]
    }

    @Test func parsesTheMeasuredDimRoomState() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo()))
        #expect(abs(status.nits! - 315) < 0.01)
        #expect(abs(status.panelMaxNits! - 525) < 0.01)
        #expect(status.capNits == 525)
        #expect(status.dynamicSliderEnabled == true)
        #expect(status.dynamicSliderScaler == 0.6)
        #expect(abs(status.illuminanceLux! - 8.835415) < 1e-6)
        #expect(status.onBattery == true)
        #expect(status.ecoMode == true)
        #expect(status.edrMaxHeadroom == 2)
        #expect(status.edrPeakNits == 525)
        #expect(status.trueToneActive == true)
    }

    @Test func dimRoomLeavesRealHeadroom() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo()))
        #expect(abs(status.normalMaxNits! - 315) < 0.01)
        #expect(abs(status.boostHeadroomNits - 210) < 0.01)
    }

    @Test func fullCapMeansNoHeadroom() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo(scaler: 1, nits: 525)))
        #expect(status.boostHeadroomNits == 0)
    }

    @Test func headroomUnderOnePercentCountsAsNone() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo(scaler: 0.995)))
        #expect(status.boostHeadroomNits == 0)
    }

    @Test func aLowerSystemCapLowersTheCeiling() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo(cap: 400)))
        #expect(status.ceilingNits == 400)
        #expect(abs(status.boostHeadroomNits - 85) < 0.01)
    }

    @Test func trueToneWhiteGainsComeFromTheMatrixRows() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo()))
        let gains = try #require(status.whiteGains)
        #expect(abs(gains[0] - 1.0) < 0.001)
        #expect(abs(gains[1] - 0.8606) < 0.001)
        #expect(abs(gains[2] - 0.6859) < 0.001)
        #expect(status.whiteIsAttenuated)
    }

    @Test func identityMatrixIsNativeWhite() throws {
        let status = try #require(DisplayStatus(statusInfo: Self.statusInfo(matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1])))
        #expect(status.whiteGains == [1, 1, 1])
        #expect(!status.whiteIsAttenuated)
    }

    @Test func unknownShapeGivesNoStatusInsteadOfGuesses() {
        #expect(DisplayStatus(statusInfo: [:]) == nil)
        #expect(DisplayStatus(statusInfo: ["CBDisplays": ["x": ["NoDisplay": 1]]]) == nil)
    }

    @Test func missingValuesStayNil() throws {
        let status = try #require(DisplayStatus(statusInfo: ["CBDisplays": ["x": ["Display": [String: Any]()]]]))
        #expect(status.nits == nil)
        #expect(status.ceilingNits == nil)
        #expect(status.normalMaxNits == nil)
        #expect(status.boostHeadroomNits == 0)
        #expect(status.whiteGains == nil)
    }
}
