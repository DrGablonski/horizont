#if canImport(UIKit) && os(iOS)
import Observation
import SwiftUI
import UIKit

/// Bewegt eine Ansicht zwischen nebeneinanderliegenden Seiten: den Zeiträumen der
/// Startseite, Monaten oder Wochen im Kalender und den Workflows. Beim Wischen
/// hängt die Stelle am Finger, danach federt sie auf ein Ziel ein.
///
/// Aufbau: `PagedTitle` für die Überschrift, `PeriodPages` für den Inhalt,
/// `periodFlight` an den Zeilen, `.periodSwipe(pager)` um alles herum.
@MainActor
@Observable
public final class PeriodPager {
	/// Aktuelle Stelle, während der Bewegung auch zwischen zwei Seiten.
	public private(set) var position: Double
	/// Seite, die gilt oder gerade angesteuert wird.
	public private(set) var goal: Int
	/// Seiten, die gerade zu sehen sind. Ändert sich nur an den Übergängen.
	public private(set) var visible: ClosedRange<Int>
	/// Breite der wischbaren Fläche, danach richten sich Weg und Flugweite.
	public internal(set) var width: Double = 390

	/// Erste und letzte Seite. Ohne Angabe geht es in beide Richtungen weiter.
	@ObservationIgnored public var limits: (() -> ClosedRange<Int>)?
	/// Meldet, um wie viele Seiten geblättert wurde.
	@ObservationIgnored public var onTurn: ((Int) -> Void)?
	@ObservationIgnored private let travel: LandscapeTravel
	/// Bei einem Sprung über mehrere Seiten erscheint nur das Ziel.
	@ObservationIgnored private var jumping = false
	@ObservationIgnored private var velocity = 0.0
	@ObservationIgnored private var lastFrame: CFTimeInterval = 0
	@ObservationIgnored private var link: CADisplayLink?

	public init(start: Int, travel: LandscapeTravel) {
		position = Double(start)
		goal = start
		visible = start...start
		self.travel = travel
	}

	public var range: ClosedRange<Int> { limits?() ?? (goal - 1000)...(goal + 1000) }

	public func go(to index: Int, push: Double = 0) {
		let range = range
		let next = min(max(index, range.lowerBound), range.upperBound)
		let turned = next - goal
		goal = next
		if turned != 0 { onTurn?(turned) }
		travelToGoal(push: push)
	}

	/// Sprung zu einer Seite, die der Aufrufer schon als neue Seite gesetzt hat.
	public func jump(by pages: Int) {
		guard pages != 0 else { return }
		stop()
		goal += pages
		if abs(pages) > 1 {
			jumping = true
			move(to: Double(goal) - (pages > 0 ? 0.9 : -0.9), travelling: false)
		}
		travelToGoal(push: 0)
	}

	private func travelToGoal(push: Double) {
		guard link != nil || position != Double(goal) else { return }
		if push != 0 { velocity = push }
		guard link == nil else { return }
		lastFrame = CACurrentMediaTime()
		let next = CADisplayLink(target: self, selector: #selector(step))
		next.add(to: .main, forMode: .common)
		link = next
	}

	/// Folgt dem Finger, an den Enden mit kleinem Spielraum.
	public func drag(to value: Double) {
		stop()
		let range = range
		move(to: min(max(value, Double(range.lowerBound) - 0.07), Double(range.upperBound) + 0.07))
	}

	/// Finger losgelassen: kurzer Schwung oder gut ein Drittel Weg blättern um.
	/// `speed` in Seiten je Sekunde.
	public func release(from start: Int, speed: Double) {
		let moved = position - Double(start)
		var target = start
		if abs(speed) > 0.7 {
			if speed * moved >= 0 { target = start + (speed > 0 ? 1 : -1) }
		} else if abs(moved) > 0.35 {
			target = start + (moved > 0 ? 1 : -1)
		}
		go(to: target, push: min(max(speed, -5), 5))
	}

	public func stop() {
		link?.invalidate()
		link = nil
		velocity = 0
		jumping = false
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

	private func move(to value: Double, travelling: Bool = true) {
		if travelling { travel.distance += value - position }
		position = value
		let limits = self.range
		let bounded = min(max(value, Double(limits.lowerBound)), Double(limits.upperBound))
		let range = jumping ? goal...goal : Int(bounded.rounded(.down))...Int(bounded.rounded(.up))
		if range != visible { visible = range }
	}
}

/// Die sichtbaren Seiten übereinander. Ihre Bewegung kommt aus `periodFlight`.
public struct PeriodPages<Page: View>: View {
	private let pager: PeriodPager
	private let page: (Int) -> Page

	public init(pager: PeriodPager, @ViewBuilder page: @escaping (Int) -> Page) {
		self.pager = pager
		self.page = page
	}

	public var body: some View {
		ZStack(alignment: .top) {
			ForEach(pager.visible, id: \.self) { index in
				page(index)
					.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
					// Die abgehende Seite nimmt keine Berührungen mehr an.
					.allowsHitTesting(index == pager.goal)
					.accessibilityHidden(index != pager.goal)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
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
	let columns: Int
	let row: Int

	func body(content: Content) -> some View {
		let distance = Double(index) - pager.position
		// Vorn in Flugrichtung liegt die Spalte, die zuerst ankommt oder geht.
		let lag = Double(distance > 0 ? column : max(0, columns - 1 - column))
		let depth = Double(min(row, 9))
		content
			.opacity(max(0, 1 - abs(distance) * (1.95 + lag * 0.12 + depth * 0.03)))
			.offset(x: reduceMotion ? 0 : distance * pager.width * (1 + lag * 0.2 + depth * 0.04))
	}
}

/// Überschrift einer Seite, kommt klein herein und wächst auf volle Größe.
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
			.offset(x: reduceMotion ? 0 : distance * pager.width * (distance > 0 ? 0.7 : 0.6))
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
	/// - Parameters:
	///   - column: Spalte von links, bei `columns` Spalten.
	///   - row: Zeile von oben; tiefere Zeilen fliegen weiter.
	public func periodFlight(_ pager: PeriodPager, index: Int, column: Int = 0,
	                         columns: Int = 1, row: Int = 0) -> some View {
		modifier(PeriodFlight(pager: pager, index: index, column: column, columns: columns, row: row))
	}

	public func periodTitleFlight(_ pager: PeriodPager, index: Int) -> some View {
		modifier(PeriodTitleFlight(pager: pager, index: index))
	}

	public func periodAccentFade(_ pager: PeriodPager, index: Int) -> some View {
		modifier(PeriodAccentFade(pager: pager, index: index))
	}

	/// Waagerechtes Wischen (Finger oder Trackpad) auf dieser Fläche blättert.
	/// Senkrechtes Scrollen der Listen darin bleibt unberührt. Nur einmal je Pager.
	public func periodSwipe(_ pager: PeriodPager) -> some View {
		background {
			GeometryReader { geometry in
				PeriodSwipeCatcher(pager: pager)
					.onChange(of: geometry.size.width, initial: true) { _, width in
						pager.width = max(width, 1)
					}
			}
		}
	}
}

// MARK: – Wischen

private struct PeriodSwipeCatcher: UIViewRepresentable {
	let pager: PeriodPager

	func makeUIView(context: Context) -> PeriodSwipeView { PeriodSwipeView(pager: pager) }
	func updateUIView(_ view: PeriodSwipeView, context: Context) { view.pager = pager }
	static func dismantleUIView(_ view: PeriodSwipeView, coordinator: ()) { view.detach() }
}

private final class PeriodSwipeView: WindowGestureView {
	var pager: PeriodPager
	private var start = 0
	private var origin = 0.0

	init(pager: PeriodPager) {
		self.pager = pager
		super.init(frame: .zero)
	}

	override func makeRecognizer() -> UIGestureRecognizer {
		let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
		pan.maximumNumberOfTouches = 1
		pan.allowedScrollTypesMask = .all
		return pan
	}

	@objc private func pan(_ recognizer: UIPanGestureRecognizer) {
		let width = max(pager.width, 1)
		switch recognizer.state {
		case .began:
			start = pager.goal
			pager.stop()
			origin = pager.position
		case .changed:
			let value = origin - recognizer.translation(in: self).x / width
			pager.drag(to: min(max(value, Double(start - 1)), Double(start + 1)))
		case .ended:
			pager.release(from: start, speed: -recognizer.velocity(in: self).x / width)
		case .cancelled, .failed:
			pager.go(to: start)
		default:
			break
		}
	}

	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		guard sharesSurface(with: touch.view), visibleArea.contains(touch.location(in: self)) else { return false }
		// Der linke Rand gehört dem System (Zurückwischen, Seitenleiste).
		if touch.location(in: nil).x < 20 { return false }
		// Auf der Eingabezeile wechselt das Wischen den Bereich.
		if SectionSwipeView.claims(touch, in: window) { return false }
		var ancestor = touch.view
		while let view = ancestor {
			// Regler, Textauswahl und waagerechte Listen behalten ihre Geste.
			if view is UISlider { return false }
			if view is UITextField || view is UITextView, view.isFirstResponder { return false }
			if let scroll = view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 {
				return false
			}
			ancestor = view.superview
		}
		return true
	}

	override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
		guard let pan = recognizer as? UIPanGestureRecognizer,
		      visibleArea.contains(pan.location(in: self)) else { return false }
		let velocity = pan.velocity(in: self)
		return abs(velocity.x) > abs(velocity.y) * 1.2
	}

	/// Die Listen warten, bis klar ist, dass nicht geblättert wird.
	func gestureRecognizer(_ recognizer: UIGestureRecognizer,
	                       shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
		other is UIPanGestureRecognizer && other.view is UIScrollView
	}
}
#endif
