#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Treffer zur Suche aus der Kopfleiste.
struct SearchPage: View {
	private struct Request: Equatable {
		let term: String
		let reloadID: Int
		let revision: Int
		let retryID: Int
	}

	let store: any HorizonStore
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.horizontalSizeClass) private var horizontal
	@State private var response: (term: String, results: CalendarResults?, failure: String?)?
	@State private var retryID = 0

	var body: some View {
		let term = nav.query.trimmingCharacters(in: .whitespacesAndNewlines)
		let request = Request(term: term, reloadID: nav.reloadID, revision: store.revision, retryID: retryID)
		VStack(alignment: .leading, spacing: 0) {
			PageTitle("Suche.")
				.pageTitlePlacement()
				.padding(.horizontal, DS.pageInset(horizontal))
			list(term)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.task(id: request) { await load(request) }
	}

	private func load(_ request: Request) async {
		guard (2...200).contains(request.term.utf16.count) else { return }
		do {
			try await Task.sleep(for: .milliseconds(300))
			let results = try await store.search(request.term)
			try Task.checkCancellation()
			response = (request.term, results, nil)
		} catch {
			guard !Task.isCancelled else { return }
			response = (request.term, nil, error.localizedDescription)
		}
	}

	private func retry() { retryID += 1 }

	private func list(_ term: String) -> some View {
		// Bisherige Treffer bleiben stehen, solange der Suchbegriff gleich ist.
		let current = response?.term == term ? response : nil
		return ScrollViewReader { proxy in
			ScrollView {
				VStack(alignment: .leading, spacing: DS.Space.lg) {
					switch term.utf16.count {
					case 0..<2:
						message("Gib mindestens zwei Zeichen ein.")
					case 201...:
						message("Der Suchbegriff darf höchstens 200 Zeichen lang sein.")
					default:
						if let failure = current?.failure {
							ErrorBanner(message: failure, retry: retry)
						} else if let results = current?.results {
							hits(results, term: term)
						} else {
							ProgressView("Suche läuft …")
						}
					}
				}
				.frame(maxWidth: 760, alignment: .leading)
				.padding(.horizontal, DS.pageInset(horizontal))
				.padding(.bottom, DS.Space.xl)
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollDismissesKeyboard(.interactively)
			.revealsEditor(proxy)
		}
	}

	@ViewBuilder
	private func hits(_ results: CalendarResults, term: String) -> some View {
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
				ForEach(events) {
					EntryRow(event: $0, slot: "suche.\($0.id)", dateText: eventDay($0))
				}
			}
		}
	}

	private func group<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
		LazyVStack(alignment: .leading, spacing: 0) {
			DayHeading(title)
			rows()
		}
	}

	private func workflowRow(_ workflow: Workflow) -> some View {
		Button {
			nav.openWorkflow(workflow.id)
			nav.select(.workflows)
		} label: {
			HStack(spacing: 6) {
				Image(systemName: "checklist")
					.foregroundStyle(DS.textSecondary)
					.frame(width: 24)
					.accessibilityHidden(true)
				Text(workflow.title)
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textPrimary)
					.multilineTextAlignment(.leading)
				Spacer(minLength: DS.Space.sm)
				Image(systemName: "chevron.right")
					.font(.caption)
					.foregroundStyle(DS.textTertiary)
					.accessibilityHidden(true)
			}
			.frame(minHeight: DS.touchTarget)
			.contentShape(Rectangle())
		}
		.buttonStyle(HoverableRowStyle())
		.padding(.leading, -4)
		.accessibilityIdentifier("search.workflow.\(workflow.id)")
	}

	private func message(_ text: String) -> some View {
		Text(text).font(.callout).foregroundStyle(DS.textSecondary)
	}

	private func eventDay(_ event: EventItem) -> String {
		guard event.kind == "task" else { return CalendarGrid.dayTitle(EventItem.itemDate(event.startMs)) }
		return event.taskDueDate.map { "Fällig am " + CalendarGrid.dayTitle($0) } ?? "Ohne Fälligkeit"
	}
}
#endif
