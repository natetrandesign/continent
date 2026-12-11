import CoreGraphics
import Foundation
import Testing
@testable import ContinentCore

@MainActor
final class Clock {
    var now = Date(timeIntervalSince1970: 1_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
struct ActivityCenterTests {
    let clock = Clock()
    let track = NowPlayingInfo(title: "Song", artist: "Artist", album: "Album", isPlaying: true, duration: 200, source: .music)

    func makeCenter() -> ActivityCenter {
        let clock = clock
        return ActivityCenter(now: { clock.now }, autoExpire: false)
    }

    @Test func emptyCenterShowsNothing() {
        #expect(makeCenter().current == nil)
    }

    @Test func headsUpWinsOverNowPlayingThenFallsBack() {
        let center = makeCenter()
        center.post(.nowPlaying(track))
        #expect(center.current?.kind == .nowPlaying)

        center.post(.volume(level: 0.5, muted: false), duration: 1.5)
        #expect(center.current?.kind == .volume)

        clock.advance(2)
        center.expire()
        #expect(center.current?.kind == .nowPlaying)
    }

    @Test func newestHeadsUpWins() {
        let center = makeCenter()
        center.post(.download(fileName: "a.zip", byteCount: 10, folderName: "Downloads"), duration: 4)
        clock.advance(0.5)
        center.post(.volume(level: 0.2, muted: false), duration: 1.5)
        #expect(center.current?.kind == .volume)
    }

    @Test func repostReplacesSameKind() {
        let center = makeCenter()
        center.post(.volume(level: 0.2, muted: false), duration: 1.5)
        center.post(.volume(level: 0.3, muted: false), duration: 1.5)
        #expect(center.activities.count == 1)
        #expect(center.current?.content == .volume(level: 0.3, muted: false))
    }

    @Test func lastingActivitiesNeverExpire() {
        let center = makeCenter()
        center.post(.nowPlaying(track))
        clock.advance(10_000)
        center.expire()
        #expect(center.current?.kind == .nowPlaying)
        center.dismiss(.nowPlaying)
        #expect(center.current == nil)
    }

    @Test func nextExpiryIsTheSoonest() {
        let center = makeCenter()
        center.post(.download(fileName: "a", byteCount: 1, folderName: "Downloads"), duration: 4)
        center.post(.volume(level: 0.1, muted: false), duration: 1.5)
        #expect(center.nextExpiry == clock.now.addingTimeInterval(1.5))
    }

    @Test func autoExpiryRemovesHeadsUp() async throws {
        let center = ActivityCenter()
        center.post(.volume(level: 0.4, muted: false), duration: 0.05)
        #expect(center.current != nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(center.current == nil)
    }

    @Test func batteryKindsShareOneSlot() {
        let center = makeCenter()
        center.post(.batteryLow(percent: 19), duration: 5)
        center.post(.charging(percent: 19), duration: 3)
        #expect(center.activities.count == 1)
        #expect(center.current?.content == .charging(percent: 19))
    }
}

struct NowPlayingParseTests {
    @Test func parsesMusicPayload() {
        let info = NowPlayingInfo.parse(
            ["Name": "Blue in Green", "Artist": "Miles Davis", "Album": "Kind of Blue",
             "Player State": "Playing", "Total Time": NSNumber(value: 337_000)],
            source: .music
        )
        #expect(info == NowPlayingInfo(
            title: "Blue in Green", artist: "Miles Davis", album: "Kind of Blue",
            isPlaying: true, duration: 337, source: .music
        ))
    }

    @Test func parsesPausedSpotifyPayload() {
        let info = NowPlayingInfo.parse(
            ["Name": "Song", "Artist": "Band", "Album": "LP", "Player State": "Paused",
             "Duration": NSNumber(value: 180_500), "Track ID": "spotify:track:1"],
            source: .spotify
        )
        #expect(info?.isPlaying == false)
        #expect(info?.duration == 180.5)
        #expect(info?.source == .spotify)
    }

    @Test func stoppedOrEmptyMeansNothingPlaying() {
        #expect(NowPlayingInfo.parse(["Player State": "Stopped"], source: .music) == nil)
        #expect(NowPlayingInfo.parse(["Player State": "Playing", "Name": ""], source: .music) == nil)
    }

    @Test func sameTrackIgnoresPlayState() {
        let a = NowPlayingInfo(title: "A", artist: "B", album: "C", isPlaying: true, duration: nil, source: .music)
        var b = a
        b.isPlaying = false
        b.artwork = Data([1])
        #expect(a.isSameTrack(as: b))
    }
}

struct IslandMetricsTests {
    let notched = NotchGeometry.layout(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
        safeAreaTop: 32, auxiliaryLeftWidth: 662, auxiliaryRightWidth: 662
    )

    @Test func presentationsGrowOutFromTheNotch() {
        let idle = IslandMetrics.collapsedRect(for: notched, presentation: .idle)
        let wings = IslandMetrics.collapsedRect(for: notched, presentation: .wings)
        let peek = IslandMetrics.collapsedRect(for: notched, presentation: .peek)

        #expect(idle == notched.collapsedRect)
        #expect(wings.width == 188 + 2 * IslandMetrics.wingWidth)
        #expect(wings.height == 32)
        #expect(peek.height == 32 + IslandMetrics.peekRowHeight)
        for rect in [wings, peek] {
            #expect(rect.midX == idle.midX)
            #expect(rect.maxY == 982)
            #expect(notched.windowFrame.contains(rect))
        }
    }

    @Test func activityKindPicksPresentation() {
        #expect(CollapsedPresentation(nil) == .idle)
        let volume = LiveActivity(content: .volume(level: 1, muted: false), postedAt: .now, expiresAt: .now)
        #expect(CollapsedPresentation(volume) == .peek)
        let added = LiveActivity(content: .trayAdded(firstName: "a.pdf", count: 1), postedAt: .now, expiresAt: .now)
        #expect(CollapsedPresentation(added) == .peek)
        let failed = LiveActivity(content: .pasteFailed(text: "x"), postedAt: .now, expiresAt: .now)
        #expect(CollapsedPresentation(failed) == .peek)
        let low = LiveActivity(content: .usageLow(provider: .claude, leftPercent: 16), postedAt: .now, expiresAt: nil)
        #expect(CollapsedPresentation(low) == .statusWings)
    }

    @Test func statusWingsAreWiderThanMusicWings() {
        let wings = IslandMetrics.collapsedRect(for: notched, presentation: .wings)
        let status = IslandMetrics.collapsedRect(for: notched, presentation: .statusWings)
        #expect(status.width == 188 + 2 * IslandMetrics.statusWingWidth)
        #expect(status.width > wings.width)
        #expect(status.height == 32)
        #expect(status.midX == wings.midX)
    }

    @Test @MainActor func musicKeepsTheNotchOverALowPlan() {
        let center = ActivityCenter(autoExpire: false)
        center.post(.usageLow(provider: .claude, leftPercent: 12))
        #expect(center.current?.kind == .usageLow)
        center.post(.nowPlaying(NowPlayingInfo(title: "t", artist: "a", album: "b", isPlaying: true,
                                               duration: 1, source: .music, artwork: nil)))
        #expect(center.current?.kind == .nowPlaying)
        center.dismiss(.nowPlaying)
        #expect(center.current?.kind == .usageLow)
    }
}

struct BatteryAlertPolicyTests {
    @Test func alertsOncePerThresholdOnBattery() {
        var policy = BatteryAlertPolicy()
        #expect(policy.evaluate(.init(percent: 50, onBattery: true)) == nil)
        #expect(policy.evaluate(.init(percent: 20, onBattery: true)) == .low(percent: 20))
        #expect(policy.evaluate(.init(percent: 18, onBattery: true)) == nil)
        #expect(policy.evaluate(.init(percent: 10, onBattery: true)) == .low(percent: 10))
        #expect(policy.evaluate(.init(percent: 4, onBattery: true)) == .low(percent: 4))
        #expect(policy.evaluate(.init(percent: 3, onBattery: true)) == nil)
    }

    @Test func pluggingInResetsAndAnnounces() {
        var policy = BatteryAlertPolicy()
        _ = policy.evaluate(.init(percent: 15, onBattery: true))
        #expect(policy.evaluate(.init(percent: 15, onBattery: false)) == .pluggedIn(percent: 15))
        #expect(policy.evaluate(.init(percent: 16, onBattery: false)) == nil)
        #expect(policy.evaluate(.init(percent: 16, onBattery: true)) == .low(percent: 16))
    }

    @Test func noPluggedInAlertAtLaunch() {
        var policy = BatteryAlertPolicy()
        #expect(policy.evaluate(.init(percent: 80, onBattery: false)) == nil)
    }

    @Test func alreadyLowAtLaunchAlerts() {
        var policy = BatteryAlertPolicy()
        #expect(policy.evaluate(.init(percent: 8, onBattery: true)) == .low(percent: 8))
    }
}

struct DownloadDetectorTests {
    @Test func reportsFinishedFilesOnly() {
        var detector = DownloadDetector(existing: [.init(name: "old.pdf", byteCount: 1, isDirectory: false)])

        let started = detector.update([
            .init(name: "old.pdf", byteCount: 1, isDirectory: false),
            .init(name: "movie.mp4.crdownload", byteCount: 100, isDirectory: false),
            .init(name: ".DS_Store", byteCount: 6, isDirectory: false),
        ])
        #expect(started.isEmpty)

        let finished = detector.update([
            .init(name: "old.pdf", byteCount: 1, isDirectory: false),
            .init(name: "movie.mp4", byteCount: 5_000, isDirectory: false),
        ])
        #expect(finished.map(\.name) == ["movie.mp4"])

        #expect(detector.update([.init(name: "movie.mp4", byteCount: 5_000, isDirectory: false)]).isEmpty)
    }

    @Test func safariDownloadBundleIsPartial() {
        #expect(DownloadDetector.isPartial("report.pdf.download"))
        #expect(DownloadDetector.isPartial("file.PART"))
        #expect(!DownloadDetector.isPartial("archive.zip"))
    }
}
