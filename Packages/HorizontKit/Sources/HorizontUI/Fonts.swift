#if canImport(UIKit) && os(iOS)
import CoreText
import Foundation

/// Manrope liegt als Ressource im Paket und wird zur Laufzeit angemeldet. Das
/// braucht keinen Info.plist-Eintrag und gilt so auch im xtool-Build und in
/// Widgets (jeder Prozess meldet für sich an).
public enum HorizontFont {
	public static let display = "Manrope-Bold"

	private static let registration: Void = {
		guard let url = Bundle.module.url(forResource: display, withExtension: "ttf") else {
			assertionFailure("Manrope-Bold.ttf fehlt im Paket")
			return
		}
		CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
	}()

	/// Mehrfach aufrufbar. `DS.Typo.display` ruft es selbst auf.
	public static func register() { _ = registration }
}
#endif
