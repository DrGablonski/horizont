import SwiftUI

// MARK: – Wortmarke

/// Marke: das App-Icon (Mondfinsternis über Bergen) als Kachel
/// (Sidebar-Kopf, Login).
struct BrandTile: View {
	var size: CGFloat = 32

	var body: some View {
		Image("BrandIcon")
			.resizable()
			.interpolation(.high)
			.aspectRatio(contentMode: .fit)
			.frame(width: size, height: size)
			.shadow(color: .black.opacity(0.35), radius: size * 0.18, y: 1)
	}
}

// MARK: – Eingabefelder

/// Feld-Rahmen mit Akzent-Fokusring (Login, Einstellungen).
struct FieldChrome: ViewModifier {
	var focused: Bool = false

	func body(content: Content) -> some View {
		content
			.padding(.horizontal, DS.Space.md)
			.padding(.vertical, 9)
			.background(
				RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
					.fill(DS.background.opacity(0.6))
			)
			.overlay(
				RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
					.strokeBorder(focused ? DS.accent : DS.border, lineWidth: focused ? 1.5 : 1)
			)
			.animation(.easeOut(duration: 0.12), value: focused)
	}
}

extension View {
	func fieldChrome(focused: Bool = false) -> some View {
		modifier(FieldChrome(focused: focused))
	}
}

/// Platzhalter für Eingabefelder: immer gedämpftes Grau (nie Akzentfarbe),
/// damit er nicht wie bereits eingetippter Text aussieht.
func dsPrompt(_ text: String) -> Text {
	Text(verbatim: text).foregroundStyle(DS.textTertiary)
}
