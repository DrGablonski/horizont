import SwiftUI

struct FeedbackView: View {
	@Environment(AppStore.self) private var store

	var body: some View {
		FeedbackDialog(serverURL: store.client.baseURL)
	}
}
