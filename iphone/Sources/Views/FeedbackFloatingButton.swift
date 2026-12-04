import SwiftUI

/// Schwebender „Fehler melden“-Button über der Tab-Bar: frei per Finger
/// platzierbar; wird er bis an den linken/rechten Rand gewischt, verschwindet
/// er (in den Einstellungen aktivierbar). Position liegt dauerhaft auf dem Gerät.
struct FeedbackFloatingButton: View {
	@Binding var isPresented: Bool

	@AppStorage("hz.bugbtn.x") private var savedX: Double = -1
	@AppStorage("hz.bugbtn.y") private var savedY: Double = -1
	@AppStorage("hz.bugbtn.hidden") private var hidden = false

	/// Aktuelle Position während des laufenden Drags (nil = keine Geste aktiv).
	@State private var livePos: CGPoint? = nil
	/// Startpunkt des laufenden Drags.
	@State private var dragOrigin: CGPoint? = nil
	/// Startpunkt der laufenden Geste (erkennen eines neuen Drags).
	@State private var gestureStart: CGPoint? = nil

	private static let side: CGFloat = 46
	/// Abstand, bis ein Rand-„Wegwischen“ auslöst.
	private static let edgeTrigger: CGFloat = 34

	var body: some View {
		GeometryReader { geo in
			let size = geo.size
			if !hidden {
				button
					.position(position(in: size))
					.gesture(drag(in: size))
					.onTapGesture { isPresented = true }
					.accessibilityLabel("Fehler melden")
					.accessibilityAddTraits(.isButton)
					.accessibilityIdentifier("feedback.open")
			}
		}
		.allowsHitTesting(!hidden)
	}

	private var button: some View {
		Image(systemName: "ladybug.fill")
			.font(.system(size: 20, weight: .semibold))
			.foregroundStyle(DS.accent)
			.frame(width: Self.side, height: Self.side)
			.background(
				Circle()
					.fill(DS.cardElevated)
					.shadow(color: .black.opacity(0.18), radius: 6, y: 2)
			)
			.overlay(Circle().strokeBorder(DS.borderStrong, lineWidth: 1))
	}

	/// Gespeicherte Position (oben links), sonst Standard unten rechts über
	/// der Tab-Bar; immer in den sichtbaren Bereich gequetscht.
	private func position(in size: CGSize) -> CGPoint {
		if let livePos { return livePos }
		let fallback = CGPoint(x: size.width - Self.side, y: size.height - 150)
		let p = savedX < 0 ? fallback : CGPoint(x: savedX, y: savedY)
		return clamped(p, in: size)
	}

	private func clamped(_ p: CGPoint, in size: CGSize) -> CGPoint {
		let m = Self.side / 2 + 4
		return CGPoint(
			x: min(max(p.x, m), size.width - m),
			y: min(max(p.y, m + 40), size.height - m - 20)
		)
	}

	private func drag(in size: CGSize) -> some Gesture {
		DragGesture(minimumDistance: 10)
			.onChanged { value in
				// Neue Geste erkannt (auch nach abgebrochenem Drag): Ursprung frisch setzen.
				if dragOrigin == nil || gestureStart != value.startLocation {
					dragOrigin = position(in: size)
					gestureStart = value.startLocation
				}
				guard let origin = dragOrigin else { return }
				livePos = clamped(
					CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height),
					in: size
				)
			}
			.onEnded { value in
				defer { dragOrigin = nil; livePos = nil; gestureStart = nil }
				guard let origin = dragOrigin ?? livePos else { return }
				let moved = CGPoint(
					x: origin.x + value.translation.width,
					y: origin.y + value.translation.height
				)
				// Ans Rand wischen = wegwischen (Button ausblenden).
				let nearEdge = moved.x < Self.edgeTrigger || moved.x > size.width - Self.edgeTrigger
				if nearEdge {
					withAnimation(.easeOut(duration: 0.18)) { hidden = true }
					return
				}
				let finalPos = clamped(moved, in: size)
				withAnimation(.easeOut(duration: 0.15)) {
					savedX = finalPos.x
					savedY = finalPos.y
				}
			}
	}
}
