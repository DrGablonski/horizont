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

/// Platzhalter für Eingabefelder: immer gedämpftes Grau (nie Akzentfarbe),
/// damit er nicht wie bereits eingetippter Text aussieht.
func dsPrompt(_ text: String) -> Text {
	Text(verbatim: text).foregroundStyle(DS.textTertiary)
}
