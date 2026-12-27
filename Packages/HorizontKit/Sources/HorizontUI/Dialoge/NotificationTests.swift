#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit
import UserNotifications

/// Soforttests verwenden dieselbe Systemberechtigung wie Terminerinnerungen.
struct NotificationTests: View {
	let home: MainEventsResponse?
	@Environment(\.openURL) private var openURL
	@State private var sending = false
	@State private var denied = false
	@State private var error: String?

	private var events: [EventItem] {
		home?.panels.flatMap(\.days).flatMap(\.events) ?? []
	}

	var body: some View {
		Menu {
			Button("Testmitteilung") { send("Testmitteilung", body: "Horizont kann Mitteilungen anzeigen.") }
			Button("Nächster Termin", action: nextEvent)
			Button("Tagesplan", action: today)
			Button("Überfällige Aufgaben", action: overdue)
		} label: {
			Label("Testen", systemImage: "bell.badge")
				.frame(minHeight: DS.touchTarget)
		}
		.disabled(sending)

		if denied {
			Text("Mitteilungen sind für Horizont nicht erlaubt.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
			Button("Mitteilungen erlauben") {
				if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
			}
			.ghostButton()
		}
		if let error { ErrorBanner(message: error) }
	}

	private func nextEvent() {
		let now = Int(Date.now.timeIntervalSince1970 * 1000)
		let next = events.filter { $0.kind != "task" && !$0.allDay && $0.startMs >= now }
			.min { $0.startMs < $1.startMs }
		guard let next else {
			error = "Kein bevorstehender Termin mit Uhrzeit gefunden."
			return
		}
		send(next.summary, body: Fmt.time(next.startMs), entryID: next.id)
	}

	private func today() {
		let key = Fmt.dayKeyFormatter.string(from: .now)
		let entries = home?.panels.flatMap(\.days)
			.filter { $0.dayKey == key }.flatMap(\.events).filter { !$0.itemCompleted } ?? []
		send("Tagesplan", body: entries.isEmpty ? "Heute steht nichts an." : summaries(entries))
	}

	private func overdue() {
		let start = Calendar.current.startOfDay(for: .now)
		let entries = events.filter {
			$0.kind == "task" && !$0.itemCompleted && ($0.taskDueDate ?? start) < start
		}
		send("Überfällige Aufgaben", body: entries.isEmpty ? "Keine überfälligen Aufgaben." : summaries(entries))
	}

	private func summaries(_ entries: [EventItem]) -> String {
		let titles = entries.prefix(4).map(\.summary).joined(separator: "\n")
		return entries.count > 4 ? titles + "\n+\(entries.count - 4) weitere" : titles
	}

	private func send(_ title: String, body: String, entryID: String? = nil) {
		guard !sending else { return }
		sending = true
		error = nil
		Task {
			defer { sending = false }
			let center = UNUserNotificationCenter.current()
			do {
				guard try await center.requestAuthorization(options: [.alert, .sound]) else {
					denied = true
					return
				}
				denied = false
				let content = UNMutableNotificationContent()
				content.title = title
				content.body = body
				if let entryID { content.userInfo = ["eventID": entryID] }
				try await center.add(UNNotificationRequest(identifier: "hz.notification.test", content: content, trigger: nil))
			} catch {
				self.error = error.localizedDescription
			}
		}
	}
}
#endif
