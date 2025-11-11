import UIKit
import Flutter
import Foundation

@main
@objc class AppDelegate: FlutterAppDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private var flutterResult: FlutterResult?
    private var imagePicker: UIImagePickerController?
    private var eventSink: FlutterEventSink?

    private let channelName = "com.example.platform_channels_poc"
    private let themeChannelName = "theme_mode"

    override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)

        guard let controller = window?.rootViewController as? FlutterViewController else {
            fatalError("rootViewController is not a FlutterViewController")
        }

        let methodChannel = FlutterMethodChannel(
            name: channelName,
            binaryMessenger: controller.binaryMessenger
        )

        methodChannel.setMethodCallHandler { [weak self, weak controller] call, result in
            guard let self = self, let controller = controller else {
                result(FlutterError(
                    code: "NO_CONTROLLER",
                    message: "FlutterViewController not available",
                    details: nil
                ))
                return
            }

            switch call.method {
            case "getFullDeviceInfo":
                result(self.getFullDeviceInfo())

            case "pickImage":
                self.flutterResult = result
                self.showImagePicker(from: controller)

            default:
                result(FlutterMethodNotImplemented)
            }
        }

        let eventChannel = FlutterEventChannel(
            name: "com.example.batteryStream",
            binaryMessenger: controller.binaryMessenger
        )
        eventChannel.setStreamHandler(self)

        let themeChannel = FlutterBasicMessageChannel(
            name: themeChannelName,
            binaryMessenger: controller.binaryMessenger,
            codec: FlutterStandardMessageCodec.sharedInstance()
        )

        themeChannel.setMessageHandler { [weak self] message, reply in
            guard let self = self else {
                reply(nil)
                return
            }

            if let request = message as? String, request == "getDarkModeStatus" {
                reply(self.isDeviceInDarkMode())
            } else {
                reply(nil)
            }
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    private func getFullDeviceInfo() -> [String: Any] {
        var info: [String: Any] = [:]

        info["osVersion"] = UIDevice.current.systemName + " " + UIDevice.current.systemVersion
        info["deviceModel"] = UIDevice.current.model
        info["manufacturer"] = "Apple"
        info["brand"] = "Apple"
        info["deviceId"] = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"

        let level = UIDevice.current.batteryLevel
        info["batteryLevel"] = level >= 0 ? "\(Int(level * 100))%" : "unknown"

        info["powerSavingMode"] = ProcessInfo.processInfo.isLowPowerModeEnabled ? "true" : "false"
        info["language"] = Locale.current.languageCode ?? "unknown"
        info["timeZone"] = TimeZone.current.identifier

        return info
    }

    private func showImagePicker(from controller: UIViewController) {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            flutterResult?(FlutterError(
                code: "SOURCE_UNAVAILABLE",
                message: "Photo library is not available",
                details: nil
            ))
            flutterResult = nil
            return
        }

        let picker = UIImagePickerController()
        picker.delegate = self
        picker.sourceType = .photoLibrary
        imagePicker = picker

        controller.present(picker, animated: true)
    }

    func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)

        guard let imageUrl = info[.imageURL] as? URL else {
            flutterResult?(FlutterError(
                code: "PICK_IMAGE_ERROR",
                message: "Failed to retrieve the image URL",
                details: nil
            ))
            flutterResult = nil
            return
        }

        let fileName = imageUrl.lastPathComponent
        let documentsDirectory = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first!

        let destinationURL = documentsDirectory.appendingPathComponent(fileName)

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: imageUrl, to: destinationURL)
            flutterResult?(destinationURL.absoluteString)
        } catch {
            flutterResult?(FlutterError(
                code: "FILE_COPY_ERROR",
                message: "Failed to copy image to app directory",
                details: error.localizedDescription
            ))
        }

        flutterResult = nil
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        flutterResult?(FlutterError(
            code: "PICK_IMAGE_CANCELLED",
            message: "Selection was cancelled",
            details: nil
        ))
        flutterResult = nil
    }


    private func isDeviceInDarkMode() -> Bool {
        if let window = UIApplication.shared.windows.first {
            return window.traitCollection.userInterfaceStyle == .dark
        }
        return false
    }
}


extension AppDelegate: FlutterStreamHandler {
    public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        self.eventSink = events

        UIDevice.current.isBatteryMonitoringEnabled = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(batteryChanged),
            name: UIDevice.batteryLevelDidChangeNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(batteryChanged),
            name: UIDevice.batteryStateDidChangeNotification,
            object: nil
        )

        sendBatteryLevel()
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        NotificationCenter.default.removeObserver(
            self,
            name: UIDevice.batteryLevelDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.removeObserver(
            self,
            name: UIDevice.batteryStateDidChangeNotification,
            object: nil
        )

        eventSink = nil
        return nil
    }

    @objc private func batteryChanged(_ note: Notification) {
        sendBatteryLevel()
    }

    private func sendBatteryLevel() {
        guard let eventSink = eventSink else { return }

        let raw = UIDevice.current.batteryLevel
        if raw < 0 {
            eventSink(-1)
        } else {
            eventSink(Int(raw * 100))
        }
    }
}
