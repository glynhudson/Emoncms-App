import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let secureChannelName = "org.emoncms.myapps/secure_storage"
  private let keychainService = "org.emoncms.myapps.credentials"
  private let keychainAccount = "accounts_secrets_v1"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "EmoncmsSecureStorage")?.messenger() {
      let channel = FlutterMethodChannel(name: secureChannelName, binaryMessenger: messenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "readAllCredentials":
          result(self.readAllCredentials())
        case "writeAllCredentials":
          guard let args = call.arguments as? [String: Any],
                let raw = args["credentials"] as? [String: [String: String]] else {
            result(false)
            return
          }
          result(self.writeAllCredentials(raw))
        case "deleteAccountCredentials":
          if let args = call.arguments as? [String: Any],
             let accountId = args["accountId"] as? String,
             !accountId.isEmpty {
            var current = self.readAllCredentials()
            current.removeValue(forKey: accountId)
            _ = self.writeAllCredentials(current)
          }
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func readAllCredentials() -> [String: [String: String]] {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess,
          let data = item as? Data,
          let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else {
      return [:]
    }
    return decoded
  }

  private func writeAllCredentials(_ credentials: [String: [String: String]]) -> Bool {
    guard let data = try? JSONSerialization.data(withJSONObject: credentials) else {
      return false
    }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount,
    ]
    SecItemDelete(query as CFDictionary)
    var attributes = query
    attributes[kSecValueData as String] = data
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
  }
}
