import SwiftUI

struct FeedbackView: View {
	@Environment(AuthStore.self) private var auth

	var body: some View {
		if let client = auth.client { FeedbackDialog(serverURL: client.baseURL) }
	}
}
