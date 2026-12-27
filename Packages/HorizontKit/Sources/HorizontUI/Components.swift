#if canImport(UIKit) && os(iOS)
import SwiftUI

// MARK: – Chips

/// Kleines Pillen-Label (Kategorie, Zähler, Status).
public struct Chip: View {
	private let text: String
	private let color: Color
	private let systemImage: String?

	public init(text: String, color: Color = DS.textSecondary, systemImage: String? = nil) {
		self.text = text
		self.color = color
		self.systemImage = systemImage
	}

	public var body: some View {
		HStack(spacing: DS.Space.xs) {
			if let systemImage {
				Image(systemName: systemImage).font(.system(size: 9, weight: .semibold))
			}
			Text(text).font(DS.Typo.chip)
		}
		.foregroundStyle(color)
		.padding(.horizontal, 7)
		.padding(.vertical, 3)
		.background(Capsule().fill(color.opacity(0.16)))
		.accessibilityElement(children: .combine)
	}
}

/// Fläche der antippbaren Werte in Kachel und Eingabezeile (Datum, Zeit, Kategorie).
public struct PillStyle: ViewModifier {
	private let color: Color

	public init(color: Color = DS.textPrimary) { self.color = color }

	public func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
		content
			.font(.subheadline)
			.foregroundStyle(color)
			.padding(.horizontal, DS.Space.md)
			.padding(.vertical, 6)
			.frame(minHeight: 32)
			.background(DS.fillSubtle, in: shape)
			.contentShape(shape)
	}
}

// MARK: – Eingabefelder

/// Platzhalter für Eingabefelder: immer gedämpftes Grau (nie Akzentfarbe),
/// damit er nicht wie bereits eingetippter Text aussieht.
public func dsPrompt(_ text: String) -> Text {
	Text(verbatim: text).foregroundStyle(DS.textTertiary)
}

/// Gemeinsamer Stil für ein- und mehrzeilige Eingabefelder. Der Rahmen zeigt
/// den Fokus in der Akzentfarbe.
public struct FieldStyle: ViewModifier {
	@Environment(\.isEnabled) private var isEnabled
	@FocusState private var focused: Bool

	public init() {}

	public func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
		content
			.textFieldStyle(.plain)
			// Sonst zeichnet TextEditor seine Systemfläche.
			.scrollContentBackground(.hidden)
			.foregroundStyle(isEnabled ? DS.textPrimary : DS.textSecondary)
			.focused($focused)
			.padding(.horizontal, DS.Space.md)
			.padding(.vertical, 10)
			.frame(minHeight: DS.touchTarget)
			.background(DS.fillSubtle, in: shape)
			.overlay {
				shape.strokeBorder(focused ? DS.accent : DS.border, lineWidth: focused ? 1.5 : 1)
					.allowsHitTesting(false)
			}
			.animation(.easeOut(duration: 0.12), value: focused)
	}
}

extension View {
	/// Für TextField, SecureField und TextEditor, immer direkt am einzelnen Feld.
	public func dsField() -> some View { modifier(FieldStyle()) }

	/// Fläche und Kontur der Eingabezeile. Deckend, damit nichts durchscheint.
	public func composerField(focused: Bool) -> some View {
		// Capsule zeichnet mit Kontur an den Enden kleine Striche.
		let shape = RoundedRectangle(cornerRadius: 24, style: .circular)
		return padding(.horizontal, DS.Space.lg)
			.frame(minHeight: 48)
			.background {
				shape.fill(DS.background)
				shape.fill(DS.fillSubtle)
			}
			.overlay(shape.strokeBorder(focused ? DS.accent : DS.borderStrong).allowsHitTesting(false))
			.contentShape(shape)
	}

	/// Abstand der Eingabezeile zum unteren Rand.
	public func composerPlacement() -> some View {
		padding(.top, DS.Space.sm).padding(.bottom, DS.Space.md)
	}
}

// MARK: – Buttons

/// Gefüllter Primärbutton (Anmelden, Speichern) in der Akzentfarbe.
public struct PrimaryButtonStyle: ButtonStyle {
	@Environment(\.isEnabled) private var isEnabled

	public init() {}

	public func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.font(.callout.weight(.semibold))
			.frame(maxWidth: .infinity)
			.padding(.vertical, 12)
			.background(
				RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
					.fill(isEnabled ? DS.accent : DS.fillSubtle)
			)
			.foregroundStyle(isEnabled ? DS.onAccent : DS.textSecondary)
			.opacity(configuration.isPressed ? 0.85 : 1)
			.scaleEffect(configuration.isPressed ? 0.985 : 1)
			.animation(.easeOut(duration: 0.12), value: configuration.isPressed)
			.hoverEffect(.lift)
	}
}

/// Randloser Icon-/Textbutton (Kopfzeilen, Reihenaktionen).
public struct GhostButtonStyle: ButtonStyle {
	public init() {}

	public func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.padding(.horizontal, DS.Space.sm)
			.padding(.vertical, DS.Space.xs + 2)
			.background(
				RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
					.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0))
			)
			.contentShape(Rectangle())
			.hoverEffect(.highlight)
	}
}

/// Antippbare Karte/Zeile mit sanfter Press-Skalierung.
public struct HoverableRowStyle: ButtonStyle {
	public init() {}

	public func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.background(
				Color.primary.opacity(configuration.isPressed ? 0.06 : 0),
				in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
			)
			.scaleEffect(configuration.isPressed ? 0.99 : 1)
			.animation(.easeOut(duration: 0.12), value: configuration.isPressed)
			.hoverEffect(.highlight)
	}
}

extension View {
	public func primaryButton() -> some View { buttonStyle(PrimaryButtonStyle()) }
	public func ghostButton() -> some View { buttonStyle(GhostButtonStyle()) }
}

// MARK: – Zustände

/// Einheitlicher Leerzustand (Icon, Titel, Text, optionale Aktion).
public struct EmptyStateView: View {
	private let title: String
	private let systemImage: String
	private let description: String?
	private let actionTitle: String?
	private let action: (() -> Void)?

	public init(title: String, systemImage: String, description: String? = nil,
	            actionTitle: String? = nil, action: (() -> Void)? = nil) {
		self.title = title
		self.systemImage = systemImage
		self.description = description
		self.actionTitle = actionTitle
		self.action = action
	}

	public var body: some View {
		VStack(spacing: DS.Space.md) {
			Image(systemName: systemImage)
				.font(.system(size: 44, weight: .light))
				.foregroundStyle(DS.textTertiary)
				.accessibilityHidden(true)
			Text(title)
				.font(.title3.weight(.semibold))
				.foregroundStyle(DS.textPrimary)
				.multilineTextAlignment(.center)
			if let description {
				Text(description)
					.font(.callout)
					.foregroundStyle(DS.textSecondary)
					.multilineTextAlignment(.center)
					.frame(maxWidth: 360)
			}
			if let actionTitle, let action {
				Button(actionTitle, action: action)
					.controlSize(.large)
					.tint(DS.accent)
					.padding(.top, DS.Space.xs)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.padding(DS.Space.xl)
	}
}

// MARK: – Fehler-Banner

public struct ErrorBanner: View {
	private let message: String
	private let retry: (() -> Void)?

	public init(message: String, retry: (() -> Void)? = nil) {
		self.message = message
		self.retry = retry
	}

	public var body: some View {
		HStack(spacing: DS.Space.sm) {
			Image(systemName: "exclamationmark.triangle.fill")
				.foregroundStyle(DS.danger)
				.accessibilityHidden(true)
			Text(message)
				.font(.callout)
				.foregroundStyle(DS.textPrimary)
				.fixedSize(horizontal: false, vertical: true)
			Spacer(minLength: DS.Space.sm)
			if let retry {
				Button("Erneut versuchen", action: retry)
					.controlSize(.small)
					.tint(DS.accent)
			}
		}
		.padding(DS.Space.md)
		.background(
			RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
				.fill(DS.danger.opacity(0.10))
		)
		.overlay(
			RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
				.strokeBorder(DS.danger.opacity(0.35), lineWidth: 1)
		)
	}
}
#endif
