#if targetEnvironment(macCatalyst)
import os
import UIKit

/// Keeps the app visible to macOS, because HomeKit sends no changes to an app that isn't visible.
///
/// While another app's full-screen window is in front, the app's window isn't on the visible Space. Then macOS
/// treats the app as not visible, at the latest from the next display sleep until the display wakes. A clear helper
/// window on every Space, also on the full-screen Spaces of other apps, keeps the app visible. A Hide, for example
/// from the Dock or from Hide Others in another app, also makes the app not visible, so the app shows itself again
/// at once.
///
/// Mac Catalyst has no API for AppKit windows, so this code uses AppKit through the Objective-C runtime.
@MainActor
final class AppVisibility: NSObject
{
  static let shared = AppVisibility()

  /// The helper window: an AppKit panel of one point at the lower-left corner of the main screen.
  private(set) var helperWindow: NSObject?
  /// How many times the app showed itself again after a Hide.
  private(set) var undoneHides = 0
  private var isStarted = false

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HomeSensors", category: "Window")

  // Values from AppKit's NSWindow.h and NSGraphics.h.
  static let canJoinAllSpaces: UInt = 1 << 0
  static let stationary: UInt = 1 << 4
  static let ignoresCycle: UInt = 1 << 6
  static let fullScreenAuxiliary: UInt = 1 << 8
  /// A borderless panel that doesn't make the app active when it's clicked.
  private static let nonactivatingPanel: UInt = 1 << 7
  private static let bufferedBacking: UInt = 2
  private static let floatingLevel = 3

  /// The AppKit application object, NSApplication.shared.
  static var application: NSObject?
  {
    let selector = NSSelectorFromString("sharedApplication")
    guard let type = NSClassFromString("NSApplication") as? NSObject.Type, type.responds(to: selector) else
    {
      return nil
    }

    return type.perform(selector)?.takeUnretainedValue() as? NSObject
  }

  /// Makes the helper window and starts to undo Hide. Calls after the first one do nothing.
  func start()
  {
    guard !isStarted else
    {
      return
    }

    isStarted = true
    NotificationCenter.default.addObserver(self, selector: #selector(didHide), name: NSNotification.Name("NSApplicationDidHideNotification"), object: nil)
    if let window = Self.makeHelperWindow()
    {
      helperWindow = window
      Self.logger.notice("Made the helper window that keeps the app visible on every Space")
    }
    else
    {
      // The app works as before: HomeKit sends no changes while another app's full-screen window is in front.
      Self.logger.error("Couldn't make the helper window that keeps the app visible on every Space")
    }
  }

  @objc private func didHide()
  {
    let unhide = NSSelectorFromString("unhideWithoutActivation")
    guard let application = Self.application, application.responds(to: unhide) else
    {
      Self.logger.error("The app was hidden, and it couldn't show itself again")
      return
    }

    application.perform(unhide)
    undoneHides += 1
    Self.logger.notice("The app was hidden. It showed itself again, because HomeKit sends no changes to a hidden app.")
  }

  /// Makes a clear panel of one point that is on every Space, takes no clicks, and stays when the app is hidden.
  /// Returns nil if AppKit doesn't have a method that the panel needs.
  private static func makeHelperWindow() -> NSObject?
  {
    let initializer = NSSelectorFromString("initWithContentRect:styleMask:backing:defer:")
    let clearColor = NSSelectorFromString("clearColor")
    guard let panelType = NSClassFromString("NSPanel") as? NSObject.Type,
      panelType.instancesRespond(to: initializer),
      let colorType = NSClassFromString("NSColor") as? NSObject.Type,
      colorType.responds(to: clearColor),
      let clear = colorType.perform(clearColor)?.takeUnretainedValue(),
      let allocated = panelType.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject,
      let method = allocated.method(for: initializer)
    else
    {
      return nil
    }

    // The initializer takes a structure, so perform(_:) can't call it. It uses up the allocated object and returns
    // a retained one.
    typealias Initializer = @convention(c) (AnyObject, Selector, CGRect, UInt, UInt, Bool) -> Unmanaged<AnyObject>?
    let initialize = unsafeBitCast(method, to: Initializer.self)
    let frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    guard let panel = initialize(allocated, initializer, frame, nonactivatingPanel, bufferedBacking, false)?.takeRetainedValue() as? NSObject else
    {
      return nil
    }

    let settings: [(key: String, value: Any)] = [
      ("collectionBehavior", NSNumber(value: canJoinAllSpaces | stationary | ignoresCycle | fullScreenAuxiliary)),
      ("level", NSNumber(value: floatingLevel)),
      ("ignoresMouseEvents", NSNumber(value: true)),
      ("canHide", NSNumber(value: false)),
      ("hidesOnDeactivate", NSNumber(value: false)),
      ("releasedWhenClosed", NSNumber(value: false)),
      ("opaque", NSNumber(value: false)),
      ("hasShadow", NSNumber(value: false)),
      ("backgroundColor", clear),
    ]
    for setting in settings
    {
      let setter = NSSelectorFromString("set\(setting.key.prefix(1).uppercased())\(setting.key.dropFirst()):")
      guard panel.responds(to: setter) else
      {
        return nil
      }

      panel.setValue(setting.value, forKey: setting.key)
    }

    let orderFront = NSSelectorFromString("orderFrontRegardless")
    guard panel.responds(to: orderFront) else
    {
      return nil
    }

    panel.perform(orderFront)
    return panel
  }
}
#endif
