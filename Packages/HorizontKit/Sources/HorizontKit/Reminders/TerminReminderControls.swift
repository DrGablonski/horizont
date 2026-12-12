#if os(iOS)
import SwiftUI
import UIKit

/// Einstellzeilen „Terminerinnerungen“ für iPhone und iPad; die Apps betten
/// sie in ihre jeweilige Sektion bzw. Karte ein.
public struct TerminReminderControls: View {
	private let home: MainEventsResponse?
	@Environment(\.openURL) private var openURL
	@State private var enabled = false
	@State private var lead = 15
	@State private var denied = false

	public init(home: MainEventsResponse?) {
		self.home = home
	}

	public var body: some View {
		Toggle("Terminerinnerungen", isOn: Binding(
			get: { enabled },
			set: { on in
				enabled = on
				Task {
					if let home { await TerminReminders.shared.sync(home) }
					let ok = await TerminReminders.shared.setEnabled(on)
					denied = !ok
					enabled = TerminReminders.shared.isEnabled
				}
			}
		))
		.onAppear {
			enabled = TerminReminders.shared.isEnabled
			lead = TerminReminders.shared.leadMinutes
		}
		if enabled {
			Picker("Vorlauf", selection: Binding(
				get: { lead },
				set: { minutes in
					lead = minutes
					Task { await TerminReminders.shared.setLead(minutes) }
				}
			)) {
				ForEach(ReminderPlan.leadOptions, id: \.self) { minutes in
					Text(Self.label(minutes)).tag(minutes)
				}
			}
		}
		if denied {
			Text("Mitteilungen sind für Horizont nicht erlaubt.")
				.font(.footnote)
				.foregroundStyle(.secondary)
			Button("Systemeinstellungen öffnen") {
				if let url = URL(string: UIApplication.openSettingsURLString) {
					openURL(url)
				}
			}
		}
		Text("Nur für Termine mit Uhrzeit. Geplant wird, wenn die App Daten lädt – Änderungen von anderen Geräten kommen erst dann an.")
			.font(.footnote)
			.foregroundStyle(.secondary)
	}

	private static func label(_ minutes: Int) -> String {
		switch minutes {
		case 0: return "Zum Beginn"
		case 60: return "1 Stunde vorher"
		case 120: return "2 Stunden vorher"
		case 1440: return "1 Tag vorher"
		default: return "\(minutes) Minuten vorher"
		}
	}
}
#endif
