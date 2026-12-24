import HorizontKit
import SwiftUI

struct CalendarSearchView: View {
	@Environment(MacNavigation.self) private var nav
	let term: String
	let results: CalendarResults?
	let failure: String?
	let retry: () -> Void

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.lg) {
				Text("Suche")
					.font(DS.Typo.pageTitle)
				Text("Termine von einem Jahr zurück bis ein Jahr voraus. Aufgaben und Workflows ohne Zeitgrenze.")
					.font(.callout)
					.foregroundStyle(DS.textSecondary)

				switch term.utf16.count {
				case 0..<2:
					message("Gib mindestens zwei Zeichen ein.")
				case 201...:
					message("Der Suchbegriff darf höchstens 200 Zeichen lang sein.")
				default:
					if let failure {
						ErrorBanner(message: failure, retry: retry)
					} else if let results {
						hits(results)
					} else {
						ProgressView("Suche läuft …")
					}
				}
			}
			.frame(maxWidth: 760, alignment: .leading)
			.padding(DS.Space.xl)
			.frame(maxWidth: .infinity)
		}
	}

	@ViewBuilder
	private func hits(_ results: CalendarResults) -> some View {
		let events = results.events.filter { nav.isIncluded($0.calendarId) }
		if let error = results.error {
			ErrorBanner(message: "Die Suchergebnisse sind möglicherweise unvollständig. \(error)", retry: retry)
		}
		if results.truncated == true {
			Label("Die Suche liefert höchstens 200 Termine und Aufgaben. Grenze den Suchbegriff weiter ein.",
			      systemImage: "info.circle")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
		}
		if events.isEmpty && results.workflows.isEmpty && results.error == nil {
			message("Keine sichtbaren Treffer für „\(term)“.")
		}
		if !events.isEmpty {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				Text("Termine und Aufgaben").font(DS.Typo.cardTitle)
				LazyVStack(alignment: .leading, spacing: DS.Space.md) {
					ForEach(events) { event in
						VStack(alignment: .leading, spacing: 0) {
							Text(eventDay(event))
								.font(DS.Typo.meta)
								.foregroundStyle(DS.textSecondary)
								.padding(.horizontal, DS.Space.sm)
							CalendarEventRow(event: event)
						}
					}
				}
			}
			.padding(DS.Space.lg)
			.dsCard()
		}
		if !results.workflows.isEmpty {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				Text("Workflows").font(DS.Typo.cardTitle)
				ForEach(results.workflows) { workflow in
					Button {
						nav.query = ""
						nav.selectWorkflow(workflow.id)
					} label: {
						HStack {
							Label(workflow.title, systemImage: "checklist")
								.font(DS.Typo.rowTitle)
							Spacer(minLength: DS.Space.sm)
							Image(systemName: "chevron.right")
								.foregroundStyle(DS.textSecondary)
								.accessibilityHidden(true)
						}
						.frame(maxWidth: .infinity, alignment: .leading)
						.contentShape(Rectangle())
					}
					.ghostButton()
				}
			}
			.padding(DS.Space.lg)
			.dsCard()
		}
	}

	private func message(_ text: String) -> some View {
		Text(text).font(.callout).foregroundStyle(DS.textSecondary)
	}

	private func eventDay(_ event: EventItem) -> String {
		let start = Date(timeIntervalSince1970: Double(event.startMs) / 1000)
		if event.kind == "task" {
			if let date = event.dueKey.flatMap(Fmt.dayKey) {
				return "Fällig am " + CalendarGrid.dayTitle(date)
			}
			guard event.startMs != 0 else { return "Ohne Fälligkeit" }
			return "Fällig am " + CalendarGrid.dayTitle(start) + " um " + Fmt.time(event.startMs)
		}
		return CalendarGrid.dayTitle(start)
	}
}
