#if canImport(UIKit) && os(iOS)
import SwiftUI
import UIKit

extension View {
	/// Ein Tipp neben diese Eingabe schließt ihre Tastatur. Felder anderswo, etwa
	/// in einer aufgeklappten Kachel, bleiben unberührt.
	func dismissesKeyboardOnOutsideTap() -> some View {
		background { KeyboardDismissCatcher() }
	}
}

private struct KeyboardDismissCatcher: UIViewRepresentable {
	func makeUIView(context: Context) -> KeyboardDismissView { KeyboardDismissView() }
	func updateUIView(_ view: KeyboardDismissView, context: Context) {}
	static func dismantleUIView(_ view: KeyboardDismissView, coordinator: ()) { view.detach() }
}

private final class KeyboardDismissView: WindowGestureView {
	override func makeRecognizer() -> UIGestureRecognizer {
		let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
		tap.cancelsTouchesInView = false
		return tap
	}

	@objc private func tapped(_ recognizer: UITapGestureRecognizer) {
		recognizer.view?.endEditing(true)
	}

	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		guard sharesSurface(with: touch.view), !bounds.contains(touch.location(in: self)),
		      !(touch.view is UITextField || touch.view is UITextView),
		      let field = window?.firstResponderView else { return false }
		// Nur, wenn der Fokus in dieser Eingabe liegt.
		return bounds.intersects(convert(field.bounds, from: field))
	}

	override func gestureRecognizer(_ recognizer: UIGestureRecognizer,
	                                shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
		true
	}
}

extension UIView {
	/// Das Feld, das gerade die Tastatur hat.
	fileprivate var firstResponderView: UIView? {
		if isFirstResponder { return self }
		return subviews.lazy.compactMap(\.firstResponderView).first
	}
}
#endif
