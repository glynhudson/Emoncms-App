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
          switch self.readAllCredentials() {
          case .success(let creds):
            result(creds)
          case .failure(let message):
            result(FlutterError(code: "KEYCHAIN_READ_ERROR", message: message, details: nil))
          }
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
            switch self.readAllCredentials() {
            case .success(var current):
              current.removeValue(forKey: accountId)
              result(self.writeAllCredentials(current))
            case .failure(let message):
              result(FlutterError(code: "KEYCHAIN_READ_ERROR", message: message, details: nil))
            }
          } else {
            result(true)
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private enum KeychainReadResult {
    case success([String: [String: String]])
    case failure(String)
  }

  private func readAllCredentials() -> KeychainReadResult {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return .success([:])
    }
    guard status == errSecSuccess else {
      return .failure("Keychain read failed (OSStatus \(status))")
    }
    guard let data = item as? Data,
          let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else {
      return .failure("Stored Keychain credential payload could not be parsed")
    }
    return .success(decoded)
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
    let updateAttributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
    if updateStatus == errSecSuccess {
      return true
    }
    if updateStatus == errSecItemNotFound {
      var insertAttributes = query
      insertAttributes[kSecValueData as String] = data
      insertAttributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      return SecItemAdd(insertAttributes as CFDictionary, nil) == errSecSuccess
    }
    return false
  }
}
