import AppKit
import SwiftUI

/// Bewegt die Startseite zwischen Vergangenheit (0), Jetzt (1) und Zukunft (2).
/// Beim Scrollen hängt die Stelle am Finger, danach federt sie auf ein Ziel ein.
@MainActor
@Observable
final class PeriodPager {
	static let last = 2

	/// Aktuelle Stelle, während der Bewegung auch zwischen zwei Zeiträumen.
	private(set) var position: Double = 1
	/// Zeitraum, der gilt oder gerade angesteuert wird.
	private(set) var goal = 1
	/// Zeiträume, die gerade zu sehen sind. Ändert sich nur an den Übergängen.
	private(set) var visible = 1...1

	@ObservationIgnored private var velocity = 0.0
	@ObservationIgnored private var lastFrame: CFTimeInterval = 0
	@ObservationIgnored private var link: CADisplayLink?
	/// Ansicht, die den Bildtakt liefert. Ohne sie wird sofort gewechselt.
	@ObservationIgnored weak var host: NSView?

	func go(to index: Int, push: Double = 0) {
		goal = min(max(index, 0), Self.last)
		guard let host, let window = host.window, window.occlusionState.contains(.visible) else {
			stop()
			move(to: Double(goal))
			return
		}
		if push != 0 { velocity = push }
		guard link == nil, position != Double(goal) else { return }
		lastFrame = CACurrentMediaTime()
		let next = host.displayLink(target: self, selector: #selector(step))
		next.add(to: .main, forMode: .common)
		link = next
	}

	/// Folgt dem Finger, an den Enden mit kleinem Spielraum.
	func drag(to value: Double) {
		stop()
		move(to: min(max(value, -0.07), Double(Self.last) + 0.07))
	}

	func stop() {
		link?.invalidate()
		link = nil
		velocity = 0
	}

	@objc private func step() {
		let now = CACurrentMediaTime()
		let elapsed = min(now - lastFrame, 1.0 / 30)
		lastFrame = now
		let stiffness = 130.0
		let damping = 2 * stiffness.squareRoot() * 0.92
		velocity += ((Double(goal) - position) * stiffness - velocity * damping) * elapsed
		let next = position + velocity * elapsed
		if abs(Double(goal) - next) < 0.0008, abs(velocity) < 0.01 {
			stop()
			move(to: Double(goal))
		} else {
			move(to: next)
		}
	}

	private func move(to value: Double) {
		position = value
		let bounded = min(max(value, 0), Double(Self.last))
		let range = Int(bounded.rounded(.down))...Int(bounded.rounded(.up))
		if range != visible { visible = range }
	}
}

// MARK: – Bewegung der Inhalte

/// Einträge fliegen seitlich, versetzt nach Spalte und Zeile. Das Alte ist
/// verschwunden, bevor das Neue erscheint.
private struct PeriodFlight: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let pager: PeriodPager
	let index: Int
	let column: Int
	let row: Int

	func body(content: Content) -> some View {
		let distance = Double(index) - pager.position
		// Vorn in Flugrichtung liegt die Spalte, die zuerst ankommt oder geht.
		let lag = Double(distance > 0 ? column : 2 - column)
		let depth = Double(min(row, 9))
		content
			.opacity(max(0, 1 - abs(distance) * (1.95 + lag * 0.12 + depth * 0.03)))
			.offset(x: reduceMotion ? 0 : distance * (430 + lag * 170 + depth * 34))
	}
}

/// Überschrift eines Zeitraums, kommt klein herein und wächst auf volle Größe.
private struct PeriodTitleFlight: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let pager: PeriodPager
	let index: Int

	func body(content: Content) -> some View {
		let distance = Double(index) - pager.position
		let away = min(1, abs(distance))
		content
			.scaleEffect(reduceMotion ? 1 : 1 - 0.42 * away, anchor: .bottomLeading)
			.opacity(1 - pow(away, 1.5))
			.offset(x: reduceMotion ? 0 : distance * (distance > 0 ? 300 : 250))
	}
}

/// Beiwerk der Überschrift, geht früher und kommt später als sie selbst.
private struct PeriodAccentFade: ViewModifier {
	let pager: PeriodPager
	let index: Int

	func body(content: Content) -> some View {
		content.opacity(max(0, 1 - abs(Double(index) - pager.position) * 2.6))
	}
}

extension View {
	func periodFlight(_ pager: PeriodPager, index: Int, column: Int = 0, row: Int = 0) -> some View {
		modifier(PeriodFlight(pager: pager, index: index, column: column, row: row))
	}

	func periodTitleFlight(_ pager: PeriodPager, index: Int) -> some View {
		modifier(PeriodTitleFlight(pager: pager, index: index))
	}

	func periodAccentFade(_ pager: PeriodPager, index: Int) -> some View {
		modifier(PeriodAccentFade(pager: pager, index: index))
	}
}

// MARK: – Trackpad, Mausrad und Pfeiltasten

/// Maße der Listen. Passt nicht alles hinein, scrollt zuerst sie.
struct PeriodListMetrics: Equatable {
	/// Lage der Liste in der Startseite.
	var frame: CGRect = .zero
	/// Lage des Inhalts je Zeitraum, bewegt sich beim Scrollen.
	var contents: [Int: CGRect] = [:]

	func hasRoom(_ direction: Double, in period: Int) -> Bool {
		guard let content = contents[period] else { return false }
		return direction > 0 ? content.maxY > frame.maxY + 1 : content.minY < frame.minY - 1
	}
}

struct PeriodScrollCatcher: NSViewRepresentable {
	let pager: PeriodPager
	let metrics: PeriodListMetrics

	func makeNSView(context: Context) -> PeriodScrollView { PeriodScrollView(pager: pager) }

	func updateNSView(_ view: PeriodScrollView, context: Context) { view.metrics = metrics }

	static func dismantleNSView(_ view: PeriodScrollView, coordinator: ()) { view.detach() }
}

final class PeriodScrollView: NSView {
	private enum Gesture {
		/// Neuer Wischer, Richtung noch offen.
		case undecided
		/// Die Liste scrollt, samt Nachschwung.
		case list
		/// Der Zeitraum folgt dem Finger, ab dieser Stelle.
		case turning(from: Int)
		/// Gewechselt oder zurückgefedert, der Rest des Wischers zählt nicht.
		case finished
	}

	private let pager: PeriodPager
	var metrics = PeriodListMetrics()
	private var gesture = Gesture.finished
	private var monitor: Any?
	private var wheelSum = 0.0
	private var lastWheel: TimeInterval = 0
	private var lastTurn: TimeInterval = 0

	init(pager: PeriodPager) {
		self.pager = pager
		super.init(frame: .zero)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("Nur im Code erzeugt") }

	override var isFlipped: Bool { true }
	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		detach()
		guard window != nil else { return }
		pager.host = self
		monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
			let handled = MainActor.assumeIsolated {
				guard let self, let window = self.window, event.window === window, window.attachedSheet == nil
				else { return false }
				return event.type == .keyDown
					? self.turn(byKey: event)
					: self.scroll(event, at: self.convert(event.locationInWindow, from: nil))
			}
			return handled ? nil : event
		}
	}

	func detach() {
		if let monitor { NSEvent.removeMonitor(monitor) }
		monitor = nil
		if pager.host === self {
			pager.stop()
			pager.host = nil
			pager.go(to: pager.goal)
		}
	}

	/// Pfeiltasten wechseln, solange niemand Text bearbeitet.
	private func turn(byKey event: NSEvent) -> Bool {
		guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
		if let editor = window?.firstResponder as? NSText, !editor.string.isEmpty { return false }
		switch event.specialKey {
		case .leftArrow: pager.go(to: pager.goal - 1)
		case .rightArrow: pager.go(to: pager.goal + 1)
		default: return false
		}
		return true
	}

	/// `true`: Das Ereignis ist verbraucht und erreicht die Liste nicht mehr.
	func scroll(_ event: NSEvent, at point: CGPoint) -> Bool {
		if !event.momentumPhase.isEmpty {
			if case .list = gesture { return false }
			return bounds.contains(point)
		}
		if event.phase.isEmpty { return bounds.contains(point) && scrollWheel(event, at: point) }

		if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
			gesture = bounds.contains(point) ? .undecided : .list
		}
		if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
			if case .turning(let start) = gesture {
				let moved = pager.position - Double(start)
				pager.go(to: abs(moved) > 0.16 ? start + (moved > 0 ? 1 : -1) : start)
				gesture = .finished
				return true
			}
			if case .list = gesture { return false }
			return true
		}

		let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
		let delta = -Double(sideways ? event.scrollingDeltaX : event.scrollingDeltaY)
		if case .undecided = gesture, delta != 0 {
			gesture = !sideways && metrics.frame.contains(point) && metrics.hasRoom(delta, in: pager.goal)
				? .list : .turning(from: pager.goal)
		}
		switch gesture {
		case .list: return false
		case .undecided, .finished: return true
		case .turning(let start):
			let origin = Double(start)
			let next = min(max(pager.position + delta / 520, origin - 1), origin + 1)
			pager.drag(to: next)
			let target = start + (next > origin ? 1 : -1)
			if abs(next - origin) > 0.4, (0...PeriodPager.last).contains(target) {
				gesture = .finished
				pager.go(to: target, push: next > origin ? 2 : -2)
			}
			return true
		}
	}

	/// Mausrad ohne Anfang und Ende: eine Raste wechselt einmal.
	private func scrollWheel(_ event: NSEvent, at point: CGPoint) -> Bool {
		let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
		let delta = -Double(sideways ? event.scrollingDeltaX : event.scrollingDeltaY)
		guard delta != 0 else { return true }
		let pause = event.timestamp - lastWheel
		lastWheel = event.timestamp
		if !sideways, metrics.frame.contains(point), metrics.hasRoom(delta, in: pager.goal) {
			// Am Ende der Liste erst nach kurzer Pause weiterblättern.
			lastTurn = event.timestamp
			wheelSum = 0
			return false
		}
		if pause > 0.15 || wheelSum * delta < 0 { wheelSum = 0 }
		wheelSum += delta
		guard event.timestamp - lastTurn > 0.35,
		      abs(wheelSum) >= (event.hasPreciseScrollingDeltas ? 20 : 0.1) else { return true }
		lastTurn = event.timestamp
		pager.go(to: pager.goal + (wheelSum > 0 ? 1 : -1))
		wheelSum = 0
		return true
	}
}
