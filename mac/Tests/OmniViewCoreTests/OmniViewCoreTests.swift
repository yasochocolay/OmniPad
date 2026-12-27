import XCTest
@testable import OmniViewCore

final class ModePickerTests: XCTestCase {
    private func mode(_ i: Int, _ w: Int, _ h: Int, _ fps: Double, _ px: String = "2vuy") -> VideoMode {
        VideoMode(formatIndex: i, rangeIndex: 0, width: w, height: h, fps: fps, pixelFormat: px)
    }

    func testPicks1080p60EvenWhenTheCardOffersMorePixels() {
        let modes = [mode(0, 3840, 2160, 60), mode(1, 1920, 1080, 30), mode(2, 1920, 1080, 60), mode(3, 1280, 720, 60)]
        XCTAssertEqual(ModePicker.best(in: modes)?.formatIndex, 2)
    }

    func testAccepts5994AsSixty() {
        let modes = [mode(0, 1280, 720, 60), mode(1, 1920, 1080, 59.94)]
        XCTAssertEqual(ModePicker.best(in: modes)?.formatIndex, 1)
        XCTAssertEqual(modes[1].label, "1080p · 60 fps")
    }

    func testPrefersUncompressedPicture() {
        let modes = [mode(0, 1920, 1080, 60, "dmb1"), mode(1, 1920, 1080, 60, "420v"), mode(2, 1920, 1080, 60, "2vuy")]
        XCTAssertEqual(ModePicker.best(in: modes)?.formatIndex, 2)
        XCTAssertEqual(ModePicker.best(in: Array(modes.prefix(2)))?.formatIndex, 1)
    }

    func testFallsBackToFluidityThenDefinition() {
        // Typical USB 2 adapter: 1080p30 and 720p60.
        let usb2 = [mode(0, 1920, 1080, 30), mode(1, 1280, 720, 60), mode(2, 640, 480, 60)]
        XCTAssertEqual(ModePicker.best(in: usb2)?.label, "720p · 60 fps")
        XCTAssertEqual(ModePicker.best(in: [mode(0, 640, 480, 60), mode(1, 1920, 1080, 30)])?.label, "1080p · 30 fps")
        XCTAssertNil(ModePicker.best(in: []))
    }

    func testPreferredFPSInsideARange() {
        XCTAssertEqual(ModePicker.preferredFPS(min: 1, max: 120), 60)
        XCTAssertEqual(ModePicker.preferredFPS(min: 60, max: 60), 60)
        XCTAssertEqual(ModePicker.preferredFPS(min: 30, max: 30), 30)
        XCTAssertEqual(ModePicker.preferredFPS(min: 120, max: 120), 120)
        XCTAssertEqual(ModePicker.preferredFPS(min: 59.94, max: 59.94), 59.94)
    }

    func testMenuHasNoDuplicatesAndStartsWithTheBest() {
        let modes = [mode(0, 1920, 1080, 60, "dmb1"), mode(1, 1920, 1080, 60), mode(2, 1280, 720, 60),
                     mode(3, 1920, 1080, 30), mode(4, 320, 240, 30), mode(5, 1920, 1080, 5)]
        let menu = ModePicker.menu(for: modes)
        XCTAssertEqual(menu.map(\.label), ["1080p · 60 fps", "720p · 60 fps", "1080p · 30 fps"])
        XCTAssertEqual(menu.first?.formatIndex, 1)
    }

    func testSavedChoiceIsUsedOnlyIfStillAvailable() {
        let modes = [mode(0, 1920, 1080, 60), mode(1, 1920, 1080, 30)]
        XCTAssertEqual(ModePicker.resolve(key: "1920x1080@30", in: modes)?.formatIndex, 1)
        XCTAssertEqual(ModePicker.resolve(key: "1280x720@60", in: modes)?.formatIndex, 0)
        XCTAssertEqual(ModePicker.resolve(key: nil, in: modes)?.formatIndex, 0)
    }

    func testLabelForUnusualShapes() {
        XCTAssertEqual(mode(0, 1920, 1200, 60).label, "1920 × 1200 · 60 fps")
    }
}

final class SourcePickerTests: XCTestCase {
    private let hd60 = [VideoMode(formatIndex: 0, rangeIndex: 0, width: 1920, height: 1080, fps: 60, pixelFormat: "2vuy")]
    private let hd30 = [VideoMode(formatIndex: 0, rangeIndex: 0, width: 1920, height: 1080, fps: 30, pixelFormat: "420v")]

    func testPrefersTheCaptureCard() {
        let webcam = VideoSource(id: "w", name: "Logitech StreamCam", modes: hd60)
        let card = VideoSource(id: "c", name: "Game Capture HD60 X", modes: hd60)
        XCTAssertEqual(SourcePicker.automatic(from: [webcam, card])?.id, "c")
    }

    func testRecognisesCheapAdaptersAndUnknownNames() {
        XCTAssertEqual(SourcePicker.automatic(from: [VideoSource(id: "u", name: "USB Video", modes: hd30)])?.id, "u")
        XCTAssertEqual(SourcePicker.automatic(from: [VideoSource(id: "x", name: "XYZ-1", modes: hd60)])?.id, "x")
    }

    func testNeverOpensAWebcamByItself() {
        XCTAssertNil(SourcePicker.automatic(from: [VideoSource(id: "w", name: "Logitech StreamCam", modes: hd60)]))
        XCTAssertNil(SourcePicker.automatic(from: [VideoSource(id: "w", name: "Some camera", modes: hd30)]))
        XCTAssertNil(SourcePicker.automatic(from: []))
    }
}

final class AudioMatcherTests: XCTestCase {
    func testUsesTheLinkMacOSGives() {
        let c = [AudioSource(id: "a", name: "Cam Link 4K"), AudioSource(id: "b", name: "Other", isLinked: true)]
        XCTAssertEqual(AudioMatcher.match(videoID: "x", videoName: "Cam Link 4K", candidates: c)?.id, "b")
    }

    func testMatchesTheUSBPort() {
        let c = [AudioSource(id: "AppleUSBAudioEngine:Vendor:USB Digital Audio:2100000:3", name: "USB Digital Audio"),
                 AudioSource(id: "AppleUSBAudioEngine:Vendor:USB Digital Audio:14200000:3", name: "USB Digital Audio")]
        let found = AudioMatcher.match(videoID: "0x14200000534d2109", videoName: "USB Video", candidates: c)
        XCTAssertEqual(found?.id, c[1].id)
        let other = AudioMatcher.match(videoID: "0x2100000534d2109", videoName: "USB Video", candidates: c)
        XCTAssertEqual(other?.id, c[0].id)
    }

    func testMatchesByName() {
        let c = [AudioSource(id: "m", name: "Blue Yeti"), AudioSource(id: "e", name: "Game Capture HD60 X")]
        XCTAssertEqual(AudioMatcher.match(videoID: "x", videoName: "Game Capture HD60 X", candidates: c)?.id, "e")
        XCTAssertEqual(AudioMatcher.match(videoID: "x", videoName: "HD60 X Video", candidates: c)?.id, "e")
    }

    func testGenericAdapter() {
        let c = [AudioSource(id: "m", name: "Blue Yeti"), AudioSource(id: "u", name: "USB Digital Audio")]
        XCTAssertEqual(AudioMatcher.match(videoID: "x", videoName: "USB Video", candidates: c)?.id, "u")
    }

    func testNeverPicksAnUnrelatedMicrophone() {
        let c = [AudioSource(id: "m", name: "Blue Yeti")]
        XCTAssertNil(AudioMatcher.match(videoID: "0x14200000534d2109", videoName: "USB Video", candidates: c))
        XCTAssertNil(AudioMatcher.match(videoID: "x", videoName: "USB Video", candidates: [AudioSource(id: "m", name: "USB Audio Device")]))
    }
}

final class FrameRateMeterTests: XCTestCase {
    func testMeasuresSixty() {
        let meter = FrameRateMeter()
        for i in 0..<180 { meter.frameArrived(at: Double(i) / 60) }
        XCTAssertEqual(meter.fps(now: 179.0 / 60), 60, accuracy: 1)
    }

    func testDropsToZeroWhenTheSignalStops() {
        let meter = FrameRateMeter()
        XCTAssertNil(meter.silence(now: 5))
        meter.frameArrived(at: 1)
        XCTAssertEqual(meter.fps(now: 4), 0)
        XCTAssertEqual(meter.silence(now: 4) ?? 0, 3, accuracy: 0.001)
        meter.reset()
        XCTAssertNil(meter.silence(now: 5))
    }
}
