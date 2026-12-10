import Foundation
import Testing
@testable import ContinentCore

struct SavedByContinentTests {
    final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 0) }

    @Test func answersOncePerNoteAndForgetsOldNotes() {
        let clock = Clock()
        let saved = SavedByContinent(window: 30, now: { clock.now })
        let photo = URL(fileURLWithPath: "/Users/me/Downloads/IMG_1.heic")
        let other = URL(fileURLWithPath: "/Users/me/Downloads/report.pdf")

        saved.note(photo)
        #expect(saved.consume(photo))
        #expect(!saved.consume(photo))
        #expect(!saved.consume(other))

        saved.note(photo)
        clock.now = clock.now.addingTimeInterval(31)
        #expect(!saved.consume(photo))
    }
}
