import Cocoa
import FlutterMacOS
import window_manager

class MainFlutterWindow: NSWindow {
  override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
    super.order(place, relativeTo: otherWin)
    hiddenWindowAtLaunch()
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.setContentSize(NSSize(width: 960, height: 680))
    self.minSize = NSSize(width: 640, height: 520)
    self.title = "QuickDrop"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.isMovableByWindowBackground = true

    let platformChannel = FlutterMethodChannel(
      name: "com.quickdrop.quickdrop/platform",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    platformChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "getDeviceName":
        result(Self.resolveDeviceName())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  private static func resolveDeviceName() -> String {
    if let localizedName = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines),
       !localizedName.isEmpty {
      return localizedName
    }

    let rawHost = ProcessInfo.processInfo.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
    if rawHost.lowercased().hasSuffix(".local") {
      let stripped = String(rawHost.dropLast(6)).trimmingCharacters(in: .whitespacesAndNewlines)
      if !stripped.isEmpty {
        return stripped
      }
    }
    return rawHost.isEmpty ? "Mac" : rawHost
  }
}
