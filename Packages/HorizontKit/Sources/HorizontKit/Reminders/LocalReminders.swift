#if canImport(UserNotifications)
import Foundation
@preconcurrency import UserNotifications

/// Lokale Mitteilungen von iPhone und iPad (opt-in, nur dieses Gerät). Was wann
/// kommt, entscheidet `ReminderPlan`; hier landet es beim System.
/// macOS hat eine eigene Lösung (`ReminderEngine`) und nutzt diese Klasse nicht.
@MainActor
public final class LocalReminders: NSObject, UNUserNotificationCenterDelegate {
	public static let shared = LocalReminders()

	private static let logKey = "hz.notify.log"
	private nonisolated static let targetKey = "target"
	private nonisolated static let contentKey = "content"
	private nonisolated static let fireKey = "fireAt"
	private nonisolated static let testPrefix = "hz.test."

	// MARK: – Antippen

	/// Eine Mitteilung wurde angetippt; die App holt das Ziel per `takePendingTarget()`.
	public nonisolated static let openTarget = Notification.Name("hz.openTarget")
	private static var pendingTarget: ReminderTarget?

	/// Ziel der angetippten Mitteilung, nur einmal.
	public static func takePendingTarget() -> ReminderTarget? {
		defer { pendingTarget = nil }
		return pendingTarget
	}

	/// Merkt das Ziel vor, bis die Hauptansicht es öffnen kann.
	public static func open(_ target: ReminderTarget) {
		pendingTarget = target
		NotificationCenter.default.post(name: openTarget, object: nil)
	}

	// MARK: – Zustand

	private var home: MainEventsResponse?
	private var signedOut = false
	/// Macht wartende Planungen überflüssig, sobald eine neuere ansteht.
	private var generation = 0
	private var running: Task<Void, Never>?

	private var center: UNUserNotificationCenter { .current() }

	private override init() {
		super.init()
		UNUserNotificationCenter.current().delegate = self
	}

	public var settings: ReminderSettings { .load() }

	/// Speichert und plant sofort neu.
	public func update(_ settings: ReminderSettings) async {
		settings.save()
		await replan()
	}

	/// Fragt beim ersten Mal nach der Erlaubnis. false = das System erlaubt nichts.
	public func requestAuthorization() async -> Bool {
		(try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
	}

	public func authorizationStatus() async -> UNAuthorizationStatus {
		await center.notificationSettings().authorizationStatus
	}

	/// Nach der Anmeldung: Antworten dürfen wieder geplant werden.
	public func activate() {
		signedOut = false
	}

	/// Mit neu geladenen Daten planen; unvollständige Antworten ändern nichts.
	public func sync(_ home: MainEventsResponse) async {
		// Nach dem Abmelden eintreffende Antworten nicht mehr einplanen.
		guard !signedOut, ReminderPlan.isComplete(home) else { return }
		self.home = home
		await replan()
	}

	/// Erledigt oder gelöscht: sofort aus den geplanten Mitteilungen nehmen,
	/// auch wenn das Nachladen danach scheitert.
	public func forget(key: String) async {
		home = home?.removingReminderEntry(key: key)
		await enqueue { await Self.removeFromPending(key: key) }
	}

	/// „Erinnerungen zurücksetzen“: Zugestelltes darf noch einmal kommen.
	public func resetLog() async {
		await enqueue { UserDefaults.standard.removeObject(forKey: Self.logKey) }
		await replan()
	}

	/// Abmelden: ausstehende und zugestellte Mitteilungen entfernen.
	public func clear() async {
		signedOut = true
		home = nil
		generation += 1
		await enqueue { [center] in
			func ours(_ id: String) -> Bool {
				([ReminderPlan.idPrefix, Self.testPrefix] + ReminderPlan.legacyPrefixes).contains(where: id.hasPrefix)
			}
			center.removePendingNotificationRequests(withIdentifiers:
				await center.pendingNotificationRequests().map(\.identifier).filter(ours))
			center.removeDeliveredNotifications(withIdentifiers:
				await center.deliveredNotifications().map(\.request.identifier).filter(ours))
			UserDefaults.standard.removeObject(forKey: Self.logKey)
		}
	}

	/// Wie viel gerade geplant ist und was als Nächstes kommt.
	public func overview() async -> (count: Int, next: Date?) {
		await running?.value
		let pending = await center.pendingNotificationRequests()
			.filter { $0.identifier.hasPrefix(ReminderPlan.idPrefix) }
		let next = pending.compactMap { $0.content.userInfo[Self.fireKey] as? TimeInterval }.min()
		return (pending.count, next.map(Date.init(timeIntervalSince1970:)))
	}

	/// Schickt die Vorlage sofort, unabhängig vom Merkzettel.
	/// false = das System erlaubt keine Mitteilungen.
	public func sendPreview(_ kind: ReminderPlan.Preview, home: MainEventsResponse?) async throws -> Bool {
		guard await requestAuthorization() else { return false }
		let settings = settings
		let preview = ReminderPlan.preview(kind, home: home, settings: settings, now: Date())
		try await center.add(UNNotificationRequest(
			identifier: Self.testPrefix + UUID().uuidString,
			content: Self.content(preview, sound: settings.sound), trigger: nil))
		return true
	}

	// MARK: – Planen

	/// Alles, was das Mitteilungszentrum ändert, läuft nacheinander.
	private func enqueue(_ work: @escaping @MainActor () async -> Void) async {
		let previous = running
		let task = Task { @MainActor in
			await previous?.value
			await work()
		}
		running = task
		await task.value
	}

	private func replan() async {
		generation += 1
		let current = generation
		await enqueue { [weak self] in
			guard let self, current == generation else { return }
			await apply()
		}
	}

	private func apply() async {
		let settings = settings
		let status = await authorizationStatus()
		let allowed = settings.master && (status == .authorized || status == .provisional)
		// Ohne Daten (z. B. Schalter vor dem ersten Laden) nichts verwerfen.
		if allowed && home == nil { return }

		let now = Date()
		let log = UserDefaults.standard.dictionary(forKey: Self.logKey) as? [String: TimeInterval] ?? [:]
		var plan: [PlannedReminder] = []
		if allowed, let home {
			plan = ReminderPlan.plan(home: home, settings: settings, now: now,
			                         delivered: ReminderLog.delivered(log, now: now))
		}
		// Erst Veraltetes weg, sonst reicht das Kontingent kurz nicht. Bleibendes
		// ersetzt `add` unter derselben Kennung, ohne Lücke.
		center.removePendingNotificationRequests(withIdentifiers: ReminderLog.stale(
			pending: await center.pendingNotificationRequests().map(\.identifier),
			planned: Set(plan.map(\.id)), log: log, now: now))
		var scheduled: [PlannedReminder] = []
		for reminder in plan {
			let request = Self.request(
				id: reminder.id, content: Self.content(reminder.content, sound: settings.sound),
				fireDate: reminder.fireDate)
			if (try? await center.add(request)) != nil { scheduled.append(reminder) }
		}
		UserDefaults.standard.set(ReminderLog.update(log, scheduled: scheduled, now: now), forKey: Self.logKey)
	}

	private nonisolated static func content(_ reminder: ReminderContent, sound: Bool) -> UNMutableNotificationContent {
		let content = UNMutableNotificationContent()
		content.title = reminder.title
		content.body = reminder.body
		content.sound = sound ? .default : nil
		content.userInfo = [targetKey: reminder.target.value]
		if let data = try? JSONEncoder().encode(reminder) { content.userInfo[contentKey] = data }
		return content
	}

	private nonisolated static func request(id: String, content: UNMutableNotificationContent,
	                                        fireDate: Date) -> UNNotificationRequest {
		content.userInfo[fireKey] = fireDate.timeIntervalSince1970
		let trigger = UNTimeIntervalNotificationTrigger(
			timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
		return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
	}

	/// Nimmt den Eintrag aus allen ausstehenden Mitteilungen. Braucht nur das
	/// Mitteilungszentrum, deshalb auch aus der Widget-Erweiterung aufrufbar.
	public nonisolated static func removeFromPending(key: String) async {
		let center = UNUserNotificationCenter.current()
		for request in await center.pendingNotificationRequests() {
			let info = request.content.userInfo
			guard request.identifier.hasPrefix(ReminderPlan.idPrefix),
			      let data = info[contentKey] as? Data,
			      let old = try? JSONDecoder().decode(ReminderContent.self, from: data),
			      let fire = info[fireKey] as? TimeInterval else { continue }
			let next = old.removing(key: key)
			guard next != old else { continue }
			guard let next else {
				center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
				continue
			}
			try? await center.add(self.request(
				id: request.identifier, content: content(next, sound: request.content.sound != nil),
				fireDate: Date(timeIntervalSince1970: fire)))
		}
	}

	// MARK: – Delegate

	/// Auch bei geöffneter App anzeigen.
	public nonisolated func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification,
		withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
	) {
		completionHandler([.banner, .list, .sound])
	}

	/// Antippen öffnet die passende Stelle.
	public nonisolated func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse,
		withCompletionHandler completionHandler: @escaping () -> Void
	) {
		let info = response.notification.request.content.userInfo
		// „eventID“: Mitteilungen früherer Versionen.
		let target = (info[Self.targetKey] as? String).flatMap(ReminderTarget.init(value:))
			?? (info["eventID"] as? String).map(ReminderTarget.entry)
		if let target {
			Task { @MainActor in Self.open(target) }
		}
		completionHandler()
	}
}
#endif
