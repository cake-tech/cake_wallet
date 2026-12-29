import Cocoa
import FlutterMacOS
import IOKit.pwr_mgt

@main
class AppDelegate: FlutterAppDelegate {
    private var concealedChangeCount: Int?

    override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    override func applicationDidFinishLaunching(_ notification: Notification) {
        let controller : FlutterViewController = mainFlutterWindow?.contentViewController as! FlutterViewController

        let utilsChannel = FlutterMethodChannel(
            name: "com.cake_wallet/native_utils",
            binaryMessenger: controller.engine.binaryMessenger)
        utilsChannel.setMethodCallHandler({ [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
            switch call.method {
            case "sec_random":
                guard let args = call.arguments as? Dictionary<String, Any>,
                      let count = args["count"] as? Int else {
                    result(nil)
                    return
                }

                result(secRandom(count: count))
            case "setMinWindowSize":
                guard let self = self else {
                    result(false)
                    return
                }
                if let arguments = call.arguments as? [String: Any],
                   let width = arguments["width"] as? Double,
                   let height = arguments["height"] as? Double {
                    DispatchQueue.main.async {
                        self.mainFlutterWindow?.minSize = CGSize(width: width, height: height)
                    }
                    result(true)
                } else {
                    result(false)
                }
            case "saveFile":
                let args = call.arguments as? [String: Any]
                let panel = NSSavePanel()
                panel.message = args?["dialogTitle"] as? String ?? ""
                panel.nameFieldStringValue = args?["fileName"] as? String ?? ""
                showFilePanel(panel, on: self?.mainFlutterWindow, result: result)
            case "pickFile":
                showFilePanel(NSOpenPanel(), on: self?.mainFlutterWindow, result: result)
            case "copyConcealed":
                let pasteboard = NSPasteboard.general
                self?.concealedChangeCount = pasteboard.clearContents()
                pasteboard.setString(call.arguments as? String ?? "", forType: .string)
                pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
                result(nil)
            case "clearConcealed":
                // Reading the clipboard to compare it can make macOS ask the user for permission.
                if NSPasteboard.general.changeCount == self?.concealedChangeCount {
                    NSPasteboard.general.clearContents()
                }
                result(nil)
            case "isMinimizedOrHidden":
                result(NSApp.isHidden || self?.mainFlutterWindow?.isMiniaturized == true)
            default:
                result(FlutterMethodNotImplemented)
            }
        })
    }
}

@MainActor
private func showFilePanel(_ panel: NSSavePanel, on window: NSWindow?, result: @escaping FlutterResult) {
    let complete = { (response: NSApplication.ModalResponse) in
        result(response == .OK ? panel.url?.path : nil)
    }
    if let window = window {
        panel.beginSheetModal(for: window, completionHandler: complete)
    } else {
        complete(panel.runModal())
    }
}
