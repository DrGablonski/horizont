// Keychain gibt es nur auf Apple-Plattformen; unter Linux (swift test in der
// CI) wird der Wrapper ausgelassen.
#if canImport(Security)
import Foundation
import Security

/// Minimales Keychain-Wrapper für Login-Zugangsdaten (App-Weiterlogin).
/// `accessGroup` teilt einen Eintrag mit einer App Group (z. B. Widget-
/// Extension); ohne accessGroup bleibt er bei der App alone.
public enum Keychain {
	private static let service = "de.hott.horizont"

	/// Basis-Query; der Access Group wird nur hinzugefügt, wenn sie gesetzt ist
	/// (nil = Keychain-Gruppe der App ohne groups-Entitlement).
	private static func query(_ account: String, accessGroup: String?,
	                          extra: [String: Any] = [:]) -> [String: Any] {
		var q: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: account,
			// Moderne Keychain-API: keine ACL-Nachfragen, kein Blockieren bei gesperrtem Bildschirm.
			kSecUseDataProtectionKeychain as String: true
		]
		if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
		for (k, v) in extra { q[k] = v }
		return q
	}

	public static func set(_ account: String, value: String, accessGroup: String? = nil) {
		let data = Data(value.utf8)
		var attributes = query(account, accessGroup: accessGroup)
		SecItemDelete(attributes as CFDictionary)
		attributes[kSecValueData as String] = data
		attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
		SecItemAdd(attributes as CFDictionary, nil)
	}

	public static func get(_ account: String, accessGroup: String? = nil) -> String? {
		let q = query(account, accessGroup: accessGroup, extra: [
			kSecReturnData as String: true,
			kSecMatchLimit as String: kSecMatchLimitOne
		])
		var out: AnyObject?
		guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
		      let data = out as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}

	public static func delete(_ account: String, accessGroup: String? = nil) {
		SecItemDelete(query(account, accessGroup: accessGroup) as CFDictionary)
	}
}
#endif
