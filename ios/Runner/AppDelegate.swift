import UIKit
import Flutter
import CallKit
import flutter_daemon

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        FlutterDaemonPlugin.registerBackgroundProcessing()
        if #available(iOS 10.0, *) {
          UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
        }

        DispatchQueue.main.async { [weak self] in
            self?.makeSecure()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSceneWillDeactivate(_:)),
            name: UIScene.willDeactivateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSceneDidActivate(_:)),
            name: UIScene.didActivateNotification,
            object: nil
        )

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }


  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

      let legacyMigrationChannel = FlutterMethodChannel(
                name: "com.cakewallet.cakewallet/legacy_wallet_migration",
                binaryMessenger: messenger)
            legacyMigrationChannel.setMethodCallHandler({
                (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in

                switch call.method {
                case "decrypt":
                    guard let args = call.arguments as? Dictionary<String, Any>,
                          let data = args["bytes"] as? FlutterStandardTypedData,
                          let key = args["key"] as? String,
                          let salt = args["salt"] as? String else {
                        result(nil)
                        return
                    }

                    let content = decrypt(data: data.data, key: key, salt: salt)
                    result(content)
                case "read_user_defaults":
                    guard let args = call.arguments as? Dictionary<String, Any>,
                          let key = args["key"] as? String,
                          let type = args["type"] as? String else {
                        result(nil)
                        return
                    }

                    var value: Any?

                    switch (type) {
                    case "string":
                        value = UserDefaults.standard.string(forKey: key)
                    case "int":
                        value = UserDefaults.standard.integer(forKey: key)
                    case "bool":
                        value = UserDefaults.standard.bool(forKey: key)
                    default:
                        break
                    }

                    result(value)
                default:
                    result(FlutterMethodNotImplemented)
                }
            })

            let utilsChannel = FlutterMethodChannel(
                name: "com.cake_wallet/native_utils",
                binaryMessenger: messenger)
            utilsChannel.setMethodCallHandler({ [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
                switch call.method {
                case "sec_random":
                    guard let args = call.arguments as? Dictionary<String, Any>,
                          let count = args["count"] as? Int else {
                        result(nil)
                        return
                    }

                    result(secRandom(count: count))

                case "setIsAppSecure":
                    guard let args = call.arguments as? Dictionary<String, Bool>,
                        let isAppSecure = args["isAppSecure"] else {
                        result(nil)
                        return
                    }

                    if isAppSecure {
                         self?.textField.isSecureTextEntry = true
                    } else {
                        self?.textField.isSecureTextEntry = false
                    }

                    result(nil)

                case "setSensitiveScreen":
                    guard let args = call.arguments as? Dictionary<String, Bool>,
                          let isSensitive = args["isSensitiveScreen"] else {
                        result(nil)
                        return
                    }

                    self?.updateSensitiveScreen(isSensitive)
                    result(nil)

                case "setSensitivePlaceholder":
                    if let args = call.arguments as? Dictionary<String, Any>,
                       let typedData = args["pngBytes"] as? FlutterStandardTypedData,
                       let image = UIImage(data: typedData.data) {
                        self?.updatePrivacyPlaceholder(image)
                    } else {
                        self?.updatePrivacyPlaceholder(nil)
                    }
                    result(nil)

                case "keychain_read_status":
                    guard let args = call.arguments as? Dictionary<String, Any>,
                          let key = args["key"] as? String else {
                        result(nil)
                        return
                    }

                    result(keychainReadStatus(key: key))

                case "is_on_phone_call":
                    result(self?.phoneCallStatus.isOnPhoneCall ?? false)
                default:
                    result(FlutterMethodNotImplemented)
                }
            })

            FlutterEventChannel(name: "com.cake_wallet/phone_call_status", binaryMessenger: messenger)
                .setStreamHandler(phoneCallStatus)
  }
    
    private var textField = UITextField()
    private var privacyCoverView: UIView?
    private var privacyPlaceholderImage: UIImage?
    private var isSensitiveScreen = false
    private let phoneCallStatus = PhoneCallStatusStreamHandler()

@objc private func handleSceneWillDeactivate(_ notification: Notification) {
    if isSensitiveScreen {
        showPrivacyCover()
    }
}

@objc private func handleSceneDidActivate(_ notification: Notification) {
    hidePrivacyCover()
}

private func updateSensitiveScreen(_ isSensitive: Bool) {
    isSensitiveScreen = isSensitive

    if !isSensitive {
        hidePrivacyCover()
    } else if UIApplication.shared.applicationState != .active {
        showPrivacyCover()
    }
}

private func updatePrivacyPlaceholder(_ image: UIImage?) {
    privacyPlaceholderImage = image

    if privacyCoverView != nil {
        hidePrivacyCover()
        if isSensitiveScreen && UIApplication.shared.applicationState != .active {
            showPrivacyCover()
        }
    }
}

private func showPrivacyCover() {
    guard privacyCoverView == nil, let window = self.window ?? keyWindow() else { return }

    let cover = UIView(frame: window.bounds)
    cover.backgroundColor = .systemBackground
    cover.isOpaque = true
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]

    if let image = privacyPlaceholderImage {
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFill
        imageView.frame = cover.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.addSubview(imageView)
    }

    window.addSubview(cover)
    privacyCoverView = cover
}

private func hidePrivacyCover() {
    privacyCoverView?.removeFromSuperview()
    privacyCoverView = nil
}
    
private func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }
}

override var window: UIWindow? {
    get { super.window ?? keyWindow() }
    set { super.window = newValue }
}

private func makeSecure() {
    guard let window = self.window ?? keyWindow() else { return }

    if (!window.subviews.contains(textField)) {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: textField.frame.self.width, height: textField.frame.self.height))
        window.addSubview(textField)
        window.layer.superlayer?.addSublayer(textField.layer)

        textField.layer.sublayers?.last?.addSublayer(window.layer)
        textField.leftView = view
        textField.leftViewMode = .always
    }
}

}

// OSStatus of the exact query flutter_secure_storage's iOS `read` runs (cake-tech fork ca897a08:
// no service or access group, synchronizable false, returning data). The plugin discards this
// status and reports every failure as nil. Only the status leaves this function, never the data.
private func keychainReadStatus(key: String) -> Int {
    let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrAccount: key,
        kSecAttrSynchronizable: false,
        kSecReturnData: true,
    ]

    var ref: AnyObject?
    return Int(SecItemCopyMatching(query as CFDictionary, &ref))
}

final class PhoneCallStatusStreamHandler: NSObject, FlutterStreamHandler, CXCallObserverDelegate {
    private let callObserver = CXCallObserver()
    private var eventSink: FlutterEventSink?

    var isOnPhoneCall: Bool {
        callObserver.calls.contains { !$0.hasEnded && ($0.hasConnected || $0.isOutgoing) }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        callObserver.setDelegate(self, queue: nil)
        events(isOnPhoneCall)
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        callObserver.setDelegate(nil, queue: nil)
        eventSink = nil
        return nil
    }

    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        eventSink?(isOnPhoneCall)
    }
}
