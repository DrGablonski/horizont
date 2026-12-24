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
		delete(account, accessGroup: accessGroup)
		let attributes = query(account, accessGroup: accessGroup, extra: [
			kSecValueData as String: Data(value.utf8),
			kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
		])
		let status = SecItemAdd(attributes as CFDictionary, nil)
		#if os(macOS)
		if status == errSecMissingEntitlement, accessGroup == nil {
			_ = quietly { SecItemAdd(loginKeychain(attributes), nil) }
		}
		#endif
	}

	public static func get(_ account: String, accessGroup: String? = nil) -> String? {
		let q = query(account, accessGroup: accessGroup, extra: [
			kSecReturnData as String: true,
			kSecMatchLimit as String: kSecMatchLimitOne
		])
		var out: AnyObject?
		var status = SecItemCopyMatching(q as CFDictionary, &out)
		#if os(macOS)
		if status != errSecSuccess, accessGroup == nil {
			status = quietly { SecItemCopyMatching(loginKeychain(q), &out) }
		}
		#endif
		guard status == errSecSuccess, let data = out as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}

	public static func delete(_ account: String, accessGroup: String? = nil) {
		let q = query(account, accessGroup: accessGroup)
		SecItemDelete(q as CFDictionary)
		#if os(macOS)
		guard accessGroup == nil else { return }
		_ = quietly {
			// SecItemDelete lehnt Einträge eines anderen Builds ab, die Referenz geht.
			var item: AnyObject?
			var search = q
			search[kSecReturnRef as String] = true
			let status = SecItemCopyMatching(loginKeychain(search), &item)
			guard status == errSecSuccess, let item else { return status }
			return SecKeychainItemDelete(item as! SecKeychainItem)
		}
		#endif
	}

	#if os(macOS)
	/// Ad hoc signierte Mac-Builds dürfen die moderne Keychain nicht nutzen
	/// (errSecMissingEntitlement). Ohne den Anmeldeschlüsselbund als Ausweich
	/// ginge die Anmeldung bei jedem Neustart verloren. Einträge gehören dort dem
	/// Build, der sie angelegt hat; nach einem Update ist eine Anmeldung nötig.
	private static func loginKeychain(_ query: [String: Any]) -> CFDictionary {
		var q = query
		q[kSecUseDataProtectionKeychain as String] = nil
		q[kSecAttrAccessible as String] = nil
		return q as CFDictionary
	}

	/// Unterdrückt Passwortabfragen des Systems, sie würden die App blockieren.
	private static func quietly(_ run: () -> OSStatus) -> OSStatus {
		SecKeychainSetUserInteractionAllowed(false)
		defer { SecKeychainSetUserInteractionAllowed(true) }
		return run()
	}
	#endif
}
#endif
