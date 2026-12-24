import HorizontKit
import SwiftUI

struct ArchiveView: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@State private var response: (request: Request, payload: Payload)?
	@State private var retryID = 0

	/// So hoch wie die oberste Zeile der Startseite samt Abstand.
	static let topMargin: CGFloat = 52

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
		return GeometryReader { geometry in
			let width = geometry.size.width - 2 * DS.pageInset
			VStack(alignment: .leading, spacing: DS.Space.lg) {
				CalendarHeader(date: $nav.date, weekly: $nav.weekly)
				if let error = failure(payload) ?? month?.error {
					ErrorBanner(message: error, retry: retry)
				}
				HStack(alignment: .top, spacing: 36) {
					CalendarGrid(date: $nav.date, weekly: nav.weekly, entries: entries)
						// Zahlen und Zeichen stehen bündig unter der Überschrift.
						.padding(.leading, -DS.Space.xs)
					dayPane(events: events, loading: payload == nil, configured: month?.configured,
					        incomplete: failure(payload) != nil || month?.error != nil)
						.frame(width: min(320, width * 0.3))
				}
			}
			.padding(.top, Self.topMargin)
			.padding(.horizontal, DS.pageInset)
			.padding(.bottom, DS.Space.xl)
		}
	}

	private func dayPane(events: [EventItem], loading: Bool, configured: Bool?, incomplete: Bool) -> some View {
		let today = Calendar.current.isDateInToday(nav.date)
		return VStack(alignment: .leading, spacing: DS.Space.xs) {
			HStack {
				Text(dayHeading(today: today))
					.font(.system(size: 15, weight: .medium))
					.foregroundStyle(DS.textPrimary)
					.accessibilityAddTraits(.isHeader)
				Spacer(minLength: DS.Space.sm)
				addMenu.disabled(configured == false)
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
					TimelineView(.periodic(from: .now, by: 60)) { context in
						LazyVStack(spacing: 0) {
							ForEach(events) { event in
								CalendarEventRow(event: event, endedBefore: today ? context.date : nil)
							}
						}
					}
				}
				.scrollBounceBehavior(.basedOnSize)
				.id(Fmt.dayKeyFormatter.string(from: nav.date))
			} else if configured == false {
				dayMessage("Kein Kalender eingerichtet.")
			} else if incomplete {
				dayMessage("Einträge für diesen Tag sind möglicherweise unvollständig.")
			} else {
				dayMessage("Nichts geplant")
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
	}

	private func dayHeading(today: Bool) -> String {
		let day = Date.FormatStyle.dateTime.day().month(.wide).locale(CalendarGrid.locale)
		return today ? "Heute, " + nav.date.formatted(day) : nav.date.formatted(day.weekday(.wide))
	}

	private var addMenu: some View {
		Menu {
			Button("Neue Aufgabe") { nav.newTask(on: nav.date) }
			Button("Neuer Termin") { nav.newEvent(on: nav.date) }
		} label: {
			Image(systemName: "plus").foregroundStyle(DS.textSecondary)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
		.help("Neuer Eintrag an diesem Tag")
		.accessibilityLabel("Neuer Eintrag an diesem Tag")
	}

	private func dayMessage(_ text: String) -> some View {
		Text(text)
			.font(DS.Typo.entry)
			.foregroundStyle(DS.textTertiary)
			.frame(minHeight: 36)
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
	var dateText: String? = nil
	/// Termine, die vor diesem Zeitpunkt endeten, treten zurück.
	var endedBefore: Date? = nil

	private var isPast: Bool {
		guard let endedBefore, event.kind != "task", !event.allDay else { return false }
		return EventItem.itemDate(event.endMs) < endedBefore
	}

	var body: some View {
		EventRowView(event: event, onToggle: {
			await store.toggleTask(event)
		}, onSelect: {
			nav.showDetail(event)
		}, isPast: isPast, dateText: dateText)
	}
}
