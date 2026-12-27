#if canImport(UserNotifications)
import Foundation
@preconcurrency import UserNotifications

/// Lokale Terminerinnerungen für iPhone/iPad (opt-in, nur dieses Gerät).
/// macOS hat eine eigene Lösung (`ReminderEngine`) und nutzt diese Klasse nicht.
@MainActor
public final class TerminReminders: NSObject, UNUserNotificationCenterDelegate {
	public static let shared = TerminReminders()

	private static let enabledKey = "hz.reminder.enabled"
	private static let leadKey = "hz.reminder.lead"
	private nonisolated static let entryKey = "eventID"

	/// Eine Mitteilung wurde angetippt; die App holt den Eintrag per `takePendingEntry()`.
	public nonisolated static let openEntry = Notification.Name("hz.openEntry")
	private static var pendingEntry: String?

	/// `EventItem.id` der angetippten Mitteilung, nur einmal.
	public static func takePendingEntry() -> String? {
		defer { pendingEntry = nil }
		return pendingEntry
	}

	/// Merkt den Eintrag vor, bis die Hauptansicht ihn öffnen kann.
	public static func open(entry id: String) {
		pendingEntry = id
		NotificationCenter.default.post(name: openEntry, object: nil)
	}

	private var home: MainEventsResponse?
	/// Macht laufende Planungen ungültig, sobald eine neuere ansteht.
	private var generation = 0
	private var running: Task<Void, Never>?

	private var center: UNUserNotificationCenter { .current() }

	private override init() {
		super.init()
		UNUserNotificationCenter.current().delegate = self
	}

	public var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

	public var leadMinutes: Int {
		UserDefaults.standard.object(forKey: Self.leadKey) as? Int ?? 15
	}

	/// Schaltet ein oder aus. false = das System erlaubt keine Mitteilungen.
	public func setEnabled(_ on: Bool) async -> Bool {
		if on {
			let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
			guard granted else { return false }
		}
		UserDefaults.standard.set(on, forKey: Self.enabledKey)
		await replan()
		return true
	}

	public func setLead(_ minutes: Int) async {
		UserDefaults.standard.set(minutes, forKey: Self.leadKey)
		await replan()
	}

	/// Mit neu geladenen Daten planen; unvollständige Antworten ändern nichts.
	public func sync(_ home: MainEventsResponse) async {
		// Nach dem Abmelden eintreffende Antworten nicht mehr einplanen.
		guard ReminderPlan.isComplete(home), Keychain.get("username") != nil else { return }
		self.home = home
		await replan()
	}

	/// Abmelden: ausstehende und zugestellte Erinnerungen entfernen.
	public func clear() async {
		home = nil
		await replan(removeDelivered: true)
	}

	/// Planungen laufen nacheinander, damit sich Entfernen und Anlegen
	/// zweier Durchläufe nicht überschneiden.
	private func replan(removeDelivered: Bool = false) async {
		// Ohne Daten (z. B. Schalter vor dem ersten Laden) nichts verwerfen,
		// außer beim Ausschalten oder Abmelden.
		guard home != nil || !isEnabled || removeDelivered else { return }
		generation += 1
		let current = generation
		let previous = running
		let task = Task {
			await previous?.value
			await apply(generation: current, removeDelivered: removeDelivered)
		}
		running = task
		await task.value
	}

	private func apply(generation current: Int, removeDelivered: Bool) async {
		// Entfernen läuft auch für überholte Abmeldungen.
		if removeDelivered {
			let delivered = await center.deliveredNotifications()
				.map(\.request.identifier)
				.filter { $0.hasPrefix(ReminderPlan.idPrefix) }
			center.removeDeliveredNotifications(withIdentifiers: delivered)
		}
		let pending = await center.pendingNotificationRequests()
			.map(\.identifier)
			.filter { $0.hasPrefix(ReminderPlan.idPrefix) }
		guard current == generation else { return }
		center.removePendingNotificationRequests(withIdentifiers: pending)

		guard isEnabled, let home else { return }
		let status = await center.notificationSettings().authorizationStatus
		guard status == .authorized || status == .provisional else { return }
		for reminder in ReminderPlan.plan(home: home, leadMinutes: leadMinutes, now: Date()) {
			guard current == generation else { return }
			let content = UNMutableNotificationContent()
			content.title = reminder.title
			content.body = reminder.body
			content.sound = .default
			content.userInfo = [Self.entryKey: reminder.eventID]
			let trigger = UNTimeIntervalNotificationTrigger(
				timeInterval: max(1, reminder.fireDate.timeIntervalSinceNow), repeats: false)
			try? await center.add(UNNotificationRequest(
				identifier: reminder.id, content: content, trigger: trigger))
		}
	}

	/// Auch bei geöffneter App anzeigen.
	public nonisolated func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification,
		withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
	) {
		completionHandler([.banner, .list, .sound])
	}

	/// Antippen öffnet den Eintrag.
	public nonisolated func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse,
		withCompletionHandler completionHandler: @escaping () -> Void
	) {
		if let id = response.notification.request.content.userInfo[Self.entryKey] as? String {
			Task { @MainActor in Self.open(entry: id) }
		}
		completionHandler()
	}
}
#endif
