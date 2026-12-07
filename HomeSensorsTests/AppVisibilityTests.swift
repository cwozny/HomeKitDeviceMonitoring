#if targetEnvironment(macCatalyst)
import Foundation
import Testing
@testable import HomeSensors

@Suite("App visibility")
@MainActor
struct AppVisibilityTests
{
  @Test("The helper window is on every Space, also on full-screen Spaces, takes no clicks, and stays when the app is hidden")
  func helperWindow() throws
  {
    AppVisibility.shared.start()
    let window = try #require(AppVisibility.shared.helperWindow)
    let behavior = (window.value(forKey: "collectionBehavior") as? NSNumber)?.uintValue ?? 0
    let everySpace = AppVisibility.canJoinAllSpaces | AppVisibility.fullScreenAuxiliary
    let ignoresClicks = (window.value(forKey: "ignoresMouseEvents") as? NSNumber)?.boolValue ?? false
    let canHide = (window.value(forKey: "canHide") as? NSNumber)?.boolValue ?? true
    let isOnScreen = (window.value(forKey: "visible") as? NSNumber)?.boolValue ?? false
    #expect(behavior & everySpace == everySpace)
    #expect(ignoresClicks)
    #expect(!canHide)
    #expect(isOnScreen)
  }

  @Test("The app shows itself again after a Hide")
  func undoesHide() async throws
  {
    AppVisibility.shared.start()
    let application = try #require(AppVisibility.application)
    let before = AppVisibility.shared.undoneHides
    application.perform(NSSelectorFromString("hide:"), with: nil)
    var tries = 0
    while AppVisibility.shared.undoneHides == before && tries < 20
    {
      try await Task.sleep(for: .milliseconds(100))
      tries += 1
    }

    let isHidden = (application.value(forKey: "hidden") as? NSNumber)?.boolValue ?? true
    #expect(AppVisibility.shared.undoneHides == before + 1)
    #expect(!isHidden)
  }
}
#endif
