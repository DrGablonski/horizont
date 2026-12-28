#if canImport(UIKit) && os(iOS)
import SwiftUI
import UIKit

extension View {
	/// Waagerechtes Wischen auf der Eingabezeile wechselt den Bereich: nach links
	/// zum nächsten, nach rechts zum vorherigen.
	func swipesSections(enabled: Bool) -> some View {
		modifier(SectionSwipe(enabled: enabled))
	}
}

private struct SectionSwipe: ViewModifier {
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let enabled: Bool

	func body(content: Content) -> some View {
		content
			.offset(x: reduceMotion ? 0 : nav.barShift)
			// Hinter dem Versatz: Die Fläche der Geste bleibt stehen.
			.background { SectionSwipeCatcher(nav: nav, enabled: enabled, reduceMotion: reduceMotion) }
	}
}

private struct SectionSwipeCatcher: UIViewRepresentable {
	let nav: HorizonNavigation
	let enabled: Bool
	let reduceMotion: Bool

	func makeUIView(context: Context) -> SectionSwipeView { SectionSwipeView(nav: nav) }

	func updateUIView(_ view: SectionSwipeView, context: Context) {
		view.enabled = enabled
		view.reduceMotion = reduceMotion
	}

	static func dismantleUIView(_ view: SectionSwipeView, coordinator: ()) { view.detach() }
}

final class SectionSwipeView: WindowGestureView {
	private let nav: HorizonNavigation
	var enabled = true
	var reduceMotion = false
	private weak var pan: UIPanGestureRecognizer?

	fileprivate init(nav: HorizonNavigation) {
		self.nav = nav
		super.init(frame: .zero)
	}

	override func makeRecognizer() -> UIGestureRecognizer {
		let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
		pan.maximumNumberOfTouches = 1
		pan.allowedScrollTypesMask = .all
		self.pan = pan
		return pan
	}

	/// Gehört die Berührung einer Eingabezeile? Dann blättert die Seite nicht mit.
	static func claims(_ touch: UITouch, in window: UIWindow?) -> Bool {
		window?.gestureRecognizers?.contains {
			($0.delegate as? SectionSwipeView)?.accepts(touch) == true
		} == true
	}

	private func accepts(_ touch: UITouch) -> Bool {
		guard enabled, !nav.isSearching, sharesSurface(with: touch.view),
		      visibleArea.contains(touch.location(in: self)),
		      // Der linke Rand gehört dem System.
		      touch.location(in: nil).x >= 20 else { return false }
		// Mit Schreibmarke in dieser Zeile gehen Cursor und Textauswahl vor.
		if let field = window?.firstResponderView, bounds.intersects(convert(field.bounds, from: field)) {
			return false
		}
		return true
	}

	@objc private func panned(_ recognizer: UIPanGestureRecognizer) {
		let width = max(bounds.width, 1)
		let distance = recognizer.translation(in: self).x
		let start = nav.section
		switch recognizer.state {
		case .began, .changed:
			let open = start.neighbor(distance < 0 ? 1 : -1) != nil
			// Am Ende gibt die Zeile nur wenig nach.
			nav.barShift = open ? distance * 0.6 : distance / (1 + abs(distance) / 40) * 0.4
			if !reduceMotion {
				nav.sectionPager.drag(to: Double(start.index) - min(max(distance / width, -1), 1))
			}
		case .ended:
			let speed = recognizer.velocity(in: self).x
			// Ein kurzer schneller Wisch zählt, ein Zurückziehen bricht ab.
			let flicked = abs(speed) > 350 && speed * distance > 0 && abs(distance) > 15
			let pulledBack = abs(speed) > 350 && speed * distance < 0
			let step = distance < 0 ? 1 : -1
			if !pulledBack, flicked || abs(distance) > min(width * 0.25, 120), let next = start.neighbor(step) {
				turn(to: next, step: step, push: min(max(-speed / width, -5), 5))
			} else {
				settle()
			}
		case .cancelled, .failed:
			settle()
		default:
			break
		}
	}

	private func settle() {
		nav.sectionPager.go(to: nav.section.index)
		withAnimation(.snappy(duration: 0.3)) { nav.barShift = 0 }
	}

	private func turn(to next: HorizonNavigation.Section, step: Int, push: Double) {
		UIImpactFeedbackGenerator(style: .light).impactOccurred()
		nav.slide = step
		nav.sectionPager.go(to: next.index, push: reduceMotion ? 0 : push)
		let animation: Animation = reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.35)
		// Erst im nächsten Durchlauf: Die abgehende Seite muss die Richtung schon kennen.
		Task { @MainActor [nav] in
			withAnimation(animation) {
				nav.barShift = 0
				nav.select(next)
			}
		}
	}

	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		accepts(touch)
	}

	override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
		guard let pan, recognizer === pan else { return false }
		let velocity = pan.velocity(in: self)
		return abs(velocity.x) > abs(velocity.y) * 1.2
	}
}
#endif
