import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentInteractionControllerDelegate {
  private var documentInteractionController: UIDocumentInteractionController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.quickdrop.quickdrop/platform",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "getDeviceName":
          result(UIDevice.current.name)
        case "openFile":
          guard
            let args = call.arguments as? [String: Any],
            let path = args["path"] as? String,
            !path.isEmpty
          else {
            result(FlutterError(code: "INVALID_ARGS", message: "path is required", details: nil))
            return
          }
          let isDirectory = (args["isDirectory"] as? Bool) ?? false
          DispatchQueue.main.async {
            self?.openSavedItem(path: path, isDirectory: isDirectory, result: result)
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func openSavedItem(path: String, isDirectory: Bool, result: @escaping FlutterResult) {
    if isDirectory {
      let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
      if let filesUrl = URL(string: "shareddocuments://\(encodedPath)"),
         UIApplication.shared.canOpenURL(filesUrl) {
        UIApplication.shared.open(filesUrl, options: [:]) { success in
          result(success)
        }
      } else {
        result(false)
      }
      return
    }

    let fileUrl = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
      result(FlutterError(code: "NOT_FOUND", message: "File not found at \(path)", details: nil))
      return
    }

    let interaction = UIDocumentInteractionController(url: fileUrl)
    interaction.delegate = self
    self.documentInteractionController = interaction

    if interaction.presentPreview(animated: true) {
      result(true)
      return
    }

    if let rootView = window?.rootViewController?.view {
      let presented = interaction.presentOpenInMenu(
        from: CGRect(x: rootView.bounds.midX, y: rootView.bounds.midY, width: 1, height: 1),
        in: rootView,
        animated: true
      )
      result(presented)
    } else {
      result(false)
    }
  }

  func documentInteractionControllerViewControllerForPreview(
    _ controller: UIDocumentInteractionController
  ) -> UIViewController {
    return window?.rootViewController ?? UIViewController()
  }
}
