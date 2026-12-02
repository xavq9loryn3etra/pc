import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The iPad app on a Mac: its window's full screen (see MacWindow).
  private var windowChannel: FlutterMethodChannel?
  private var closing = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The app starts the scene way (UIApplicationSceneManifest in Info.plist,
  /// FlutterSceneDelegate): apps built with the iOS 27 SDK that don't are
  /// stopped by iOS on launch (TestFlight crash reports, 1 Dec 2026). The
  /// window and its Flutter engine now come with the scene, after launch, so
  /// plugins and Popcorn's own channels are set up here.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let device = FlutterMethodChannel(
      name: "popcorn/device", binaryMessenger: messenger)
    device.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any]
      let path = args?["path"] as? String ?? NSHomeDirectory()
      if call.method == "freeBytes" {
        // Space left for downloads on the disk holding a path (see FreeSpace).
        let values = try? URL(fileURLWithPath: path)
          .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        result(values?.volumeAvailableCapacityForImportantUsage)
      } else if call.method == "excludeFromBackup" {
        // Keeps downloaded torrents out of iCloud/iTunes backups (see TorrentPaths).
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
          try url.setResourceValues(values)
          result(true)
        } catch {
          result(false)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    // Full screen for the player on a Mac, as the Windows app has it
    // (lib/services/window_full_screen.dart).
    let windowChannel = FlutterMethodChannel(
      name: "popcorn/window", binaryMessenger: messenger)
    self.windowChannel = windowChannel
    windowChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "isMac":
        result(MacWindow.isMac)
      case "isFullScreen":
        result(MacWindow.isFullScreen)
      case "setFullScreen":
        result(MacWindow.setFullScreen(call.arguments as? Bool ?? false))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    if MacWindow.isMac {
      // The player's button follows the window's own green button and
      // ⌃⌘F too. Never while the app is closing: a message sent to
      // Flutter after it has shut down crashes the app (the kind of crash
      // in Sentry POPCORN-4).
      NotificationCenter.default.addObserver(
        forName: UIApplication.willTerminateNotification, object: nil, queue: .main
      ) { [weak self] _ in
        self?.closing = true
      }
      for name in ["NSWindowDidEnterFullScreenNotification",
                   "NSWindowDidExitFullScreenNotification"] {
        NotificationCenter.default.addObserver(
          forName: Notification.Name(name), object: nil, queue: .main
        ) { [weak self] _ in
          guard let self = self, !self.closing,
                UIApplication.shared.applicationState != .background
          else { return }
          self.windowChannel?.invokeMethod("fullScreenChanged", arguments: MacWindow.isFullScreen)
        }
      }
    }
  }
}

/// The app's window when the iPad app runs on a Mac. UIKit has no call for
/// a window's full screen there, so this asks the Mac's own window (AppKit)
/// by name. Fine for Popcorn's internal TestFlight testing; App Store
/// review could object to it (owner's choice, 30 Nov 2026).
enum MacWindow {
  static var isMac: Bool {
    ProcessInfo.processInfo.isiOSAppOnMac || ProcessInfo.processInfo.isMacCatalystApp
  }

  private static let fullScreenMask: UInt = 1 << 14  // NSWindowStyleMaskFullScreen

  private static var window: NSObject? {
    guard isMac,
          let appClass = NSClassFromString("NSApplication") as? NSObject.Type,
          let app = appClass.perform(NSSelectorFromString("sharedApplication"))?
            .takeUnretainedValue() as? NSObject
    else { return nil }
    let toggle = NSSelectorFromString("toggleFullScreen:")
    for key in ["keyWindow", "mainWindow"] {
      if let window = app.value(forKey: key) as? NSObject, window.responds(to: toggle) {
        return window
      }
    }
    let windows = app.value(forKey: "windows") as? [NSObject] ?? []
    return windows.first { $0.responds(to: toggle) }
  }

  static var isFullScreen: Bool {
    guard let window = window,
          let mask = (window.value(forKey: "styleMask") as? NSNumber)?.uintValue
    else { return false }
    return mask & fullScreenMask != 0
  }

  /// Turns full screen on or off; false if there's no window to do it to.
  static func setFullScreen(_ on: Bool) -> Bool {
    guard let window = window else { return false }
    if isFullScreen != on {
      _ = window.perform(NSSelectorFromString("toggleFullScreen:"), with: nil)
    }
    return true
  }
}
