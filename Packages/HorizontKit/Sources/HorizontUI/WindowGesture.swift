#if canImport(UIKit) && os(iOS)
import UIKit

/// Unsichtbare Ansicht, die einen Gestenerkenner ans Fenster hängt. So bleiben
/// Knöpfe und Listen darüber und darunter unverändert bedienbar, und der Erkenner
/// gilt trotzdem nur für die Fläche dieser Ansicht.
class WindowGestureView: UIView, UIGestureRecognizerDelegate {
	private var recognizer: UIGestureRecognizer?

	override init(frame: CGRect) {
		super.init(frame: frame)
		isUserInteractionEnabled = false
		backgroundColor = .clear
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("Nur im Code erzeugt") }

	func makeRecognizer() -> UIGestureRecognizer { UITapGestureRecognizer() }

	override func didMoveToWindow() {
		super.didMoveToWindow()
		if let recognizer, recognizer.view !== window { detach() }
		guard let window, recognizer == nil else { return }
		let next = makeRecognizer()
		next.delegate = self
		window.addGestureRecognizer(next)
		recognizer = next
	}

	func detach() {
		if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
		recognizer = nil
	}

	/// Liegt die Berührung in derselben Oberfläche wie diese Ansicht? Blätter,
	/// Popover, Menüs und Rückfragen darüber zählen nicht dazu.
	func sharesSurface(with view: UIView?) -> Bool {
		var responder: UIResponder? = self
		while let current = responder, !(current is UIViewController) { responder = current.next }
		guard var controller = responder as? UIViewController, let view else { return false }
		while let parent = controller.parent { controller = parent }
		return view.isDescendant(of: controller.view)
	}

	/// Sichtbarer Teil der Fläche, ohne das, was eine Liste abschneidet.
	var visibleArea: CGRect {
		var area = bounds
		var ancestor = superview
		while let view = ancestor {
			if view.clipsToBounds { area = area.intersection(convert(view.bounds, from: view)) }
			ancestor = view.superview
		}
		return area
	}

	// Hier statt in den Unterklassen, damit diese es überschreiben können.
	func gestureRecognizer(_ recognizer: UIGestureRecognizer,
	                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
		false
	}
}
#endif
