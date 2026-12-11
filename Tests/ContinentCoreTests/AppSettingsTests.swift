import Foundation
import Testing
@testable import ContinentCore

@MainActor
struct AppSettingsTests {
    @Test func defaultsThenPersists() throws {
        let defaults = try #require(UserDefaults(suiteName: "continent-settings-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        #expect(settings.hoverDelay == AppSettings.defaultHoverDelay)
        #expect(settings.hideMessageText)
        #expect(settings.showOnDisplaysWithoutNotch)

        settings.hoverDelay = 0.4
        settings.showOnDisplaysWithoutNotch = false

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.hoverDelay == 0.4)
        #expect(!reloaded.showOnDisplaysWithoutNotch)
    }
}
