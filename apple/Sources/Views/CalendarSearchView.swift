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
				CalendarPageTitle(title: "Suche.")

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
			.padding(.top, ArchiveView.topMargin)
			.padding(.horizontal, DS.pageInset)
			.padding(.bottom, DS.Space.xl)
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}

	@ViewBuilder
	private func hits(_ results: CalendarResults) -> some View {
		let events = results.events.filter { nav.isIncluded($0.calendarId) }
		let appointments = events.filter { $0.kind != "task" }
		// Gleiche Grenze wie auf dem Server: Laufende Termine zählen als kommend.
		let now = Date()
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
		eventGroup("Kommend", appointments.filter { EventItem.itemDate($0.endMs) >= now })
		eventGroup("Vergangen", appointments.filter { EventItem.itemDate($0.endMs) < now })
		eventGroup("Aufgaben", events.filter { $0.kind == "task" })
		if !results.workflows.isEmpty {
			group("Workflows") {
				ForEach(results.workflows) { workflowRow($0) }
			}
		}
		Text("Termine von einem Jahr zurück bis ein Jahr voraus. Aufgaben und Workflows ohne Zeitgrenze.")
			.font(DS.Typo.meta)
			.foregroundStyle(DS.textTertiary)
	}

	@ViewBuilder
	private func eventGroup(_ title: String, _ events: [EventItem]) -> some View {
		if !events.isEmpty {
			group(title) {
				ForEach(events) { CalendarEventRow(event: $0, dateText: eventDay($0)) }
			}
		}
	}

	private func group<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
		LazyVStack(alignment: .leading, spacing: 0) {
			Text(title)
				.font(.system(size: 15, weight: .medium))
				.foregroundStyle(DS.textSecondary)
				.accessibilityAddTraits(.isHeader)
				.padding(.bottom, DS.Space.xs)
			rows()
		}
	}

	/// Gleiche Spalten wie `EventRowView`.
	private func workflowRow(_ workflow: Workflow) -> some View {
		Button {
			nav.query = ""
			nav.selectWorkflow(workflow.id)
		} label: {
			HStack(spacing: 6) {
				Image(systemName: "checklist")
					.foregroundStyle(DS.textSecondary)
					.frame(width: 24, height: 36)
					.accessibilityHidden(true)
				Text(workflow.title)
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textPrimary)
				Spacer(minLength: DS.Space.sm)
				Image(systemName: "chevron.right")
					.font(.caption)
					.foregroundStyle(DS.textTertiary)
					.accessibilityHidden(true)
			}
			.padding(.trailing, 6)
			.contentShape(Rectangle())
		}
		.buttonStyle(HoverableRowStyle())
		.padding(.leading, -4)
	}

	private func message(_ text: String) -> some View {
		Text(text).font(.callout).foregroundStyle(DS.textSecondary)
	}

	private func eventDay(_ event: EventItem) -> String {
		guard event.kind == "task" else { return CalendarGrid.dayTitle(EventItem.itemDate(event.startMs)) }
		return event.taskDueDate.map { "Fällig am " + CalendarGrid.dayTitle($0) } ?? "Ohne Fälligkeit"
	}
}
