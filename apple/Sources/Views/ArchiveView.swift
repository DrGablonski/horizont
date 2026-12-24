import HorizontKit
import SwiftUI

struct ArchiveView: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@State private var response: (request: Request, payload: Payload)?
	@State private var retryID = 0
	@State private var showsDay = false

	private enum Scope: Equatable {
		case month(String)
		case search(String)
	}

	private struct Request: Equatable {
		let scope: Scope
		let reloadID: Int
		let revision: Int
		let retryID: Int
	}

	private enum Payload {
		case month(ArchiveMonth)
		case search(CalendarResults)
		case failure(String)
	}

	var body: some View {
		let term = nav.query.trimmingCharacters(in: .whitespacesAndNewlines)
		let scope: Scope = term.isEmpty ? .month(Fmt.monthKey(nav.date)) : .search(term)
		let request = Request(scope: scope, reloadID: nav.reloadID, revision: store.revision, retryID: retryID)
		let payload = visiblePayload(for: request)

		Group {
			switch scope {
			case .month:
				calendar(payload)
			case .search(let term):
				CalendarSearchView(
					term: term, results: searchResults(payload),
					failure: failure(payload), retry: retry
				)
			}
		}
		.task(id: request) { await load(request) }
	}

	/// Gleicher Monat mit neuer Revision oder neuem Ladeversuch: bisherige Einträge
	/// bleiben bis zur Antwort stehen, damit das Abhaken nicht flackert.
	private func visiblePayload(for request: Request) -> Payload? {
		guard let response else { return nil }
		if response.request == request { return response.payload }
		if case .month = request.scope, response.request.scope == request.scope,
		   case .month = response.payload {
			return response.payload
		}
		return nil
	}

	private func calendar(_ payload: Payload?) -> some View {
		@Bindable var nav = nav
		let month = monthResult(payload)
		let entries = (month?.days ?? []).reduce(into: [String: [EventItem]]()) { days, group in
			days[group.dayKey] = group.events.filter { nav.isIncluded($0.calendarId) }
		}
		let events = entries[Fmt.dayKeyFormatter.string(from: nav.date)] ?? []
		let grid = { (fillsHeight: Bool) in
			CalendarGrid(date: $nav.date, weekly: $nav.weekly, entries: entries, fillsHeight: fillsHeight) {
				showsDay = true
			}
		}
		let dayPane = dayPane(events: events, loading: payload == nil, configured: month?.configured,
		                      incomplete: failure(payload) != nil || month?.error != nil)

		return GeometryReader { geometry in
			let wide = geometry.size.width >= 720
			VStack(alignment: .leading, spacing: DS.Space.md) {
				if let error = failure(payload) ?? month?.error {
					ErrorBanner(message: error, retry: retry)
				}
				if wide {
					HStack(alignment: .top, spacing: DS.Space.lg) {
						grid(true)
						dayPane
							.frame(width: min(320, geometry.size.width * 0.36))
					}
					.frame(maxHeight: .infinity)
				} else if showsDay {
					Button {
						showsDay = false
					} label: {
						Label("Zum Kalender", systemImage: "chevron.left")
					}
					.ghostButton()
					dayPane
				} else {
					ScrollView {
						grid(false)
						Button("Tag anzeigen") { showsDay = true }
							.ghostButton()
							.padding(.top, DS.Space.sm)
					}
				}
			}
			.padding(DS.Space.lg)
		}
	}

	private func dayPane(events: [EventItem], loading: Bool, configured: Bool?, incomplete: Bool) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			HStack {
				Text(CalendarGrid.dayTitle(nav.date))
					.font(DS.Typo.cardTitle)
					.foregroundStyle(DS.textPrimary)
				Spacer(minLength: DS.Space.sm)
				if !events.isEmpty {
					Button {
						nav.newEvent(on: nav.date)
					} label: {
						Label("Neuer Termin", systemImage: "plus")
							.labelStyle(.iconOnly)
					}
					.ghostButton()
					.help("Neuer Termin")
				}
			}
			if loading {
				HStack(spacing: DS.Space.sm) {
					ProgressView()
						.controlSize(.small)
					dayMessage("Kalender wird geladen …")
				}
				.accessibilityElement(children: .combine)
			} else if !events.isEmpty {
				ScrollView {
					LazyVStack(spacing: DS.Space.xs) {
						ForEach(events) { event in CalendarEventRow(event: event) }
					}
				}
				.id(Fmt.dayKeyFormatter.string(from: nav.date))
			} else if configured == false {
				dayMessage("Kein Kalender eingerichtet.")
			} else if incomplete {
				dayMessage("Einträge für diesen Tag sind möglicherweise unvollständig.")
				Button("Termin anlegen") { nav.newEvent(on: nav.date) }
			} else {
				dayMessage("Keine Einträge an diesem Tag.")
				Button("Termin anlegen") { nav.newEvent(on: nav.date) }
			}
		}
		.padding(DS.Space.lg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.dsCard()
	}

	private func dayMessage(_ text: String) -> some View {
		Text(text).font(.callout).foregroundStyle(DS.textSecondary)
	}

	private func monthResult(_ payload: Payload?) -> ArchiveMonth? {
		if case .month(let month) = payload { return month }
		return nil
	}

	private func searchResults(_ payload: Payload?) -> CalendarResults? {
		if case .search(let results) = payload { return results }
		return nil
	}

	private func failure(_ payload: Payload?) -> String? {
		if case .failure(let message) = payload { return message }
		return nil
	}

	private func retry() { retryID += 1 }

	@MainActor
	private func load(_ request: Request) async {
		do {
			let payload: Payload
			switch request.scope {
			case .month(let key):
				let month = try await store.calendarMonth(key)
				guard month.monthKey == key else { throw APIError.decoding }
				payload = .month(month)
			case .search(let term):
				guard (2...200).contains(term.utf16.count) else { return }
				try await Task.sleep(for: .milliseconds(300))
				payload = .search(try await store.search(term))
			}
			try Task.checkCancellation()
			response = (request, payload)
		} catch {
			guard !Task.isCancelled else { return }
			response = (request, .failure(error.localizedDescription))
		}
	}
}

struct CalendarEventRow: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	let event: EventItem

	var body: some View {
		EventRowView(event: event, onToggle: {
			await store.toggleTask(event)
		}, onSelect: {
			nav.showDetail(event)
		})
	}
}
