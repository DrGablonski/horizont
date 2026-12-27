import SwiftUI

struct LoginView: View {
	@Environment(AuthStore.self) private var auth

	var body: some View {
		HorizontLogin(server: auth.serverURL, username: auth.lastUsername) { server, user, password in
			try await auth.login(server: server, username: user, password: password)
		} brand: {
			BrandTile(size: 60)
		}
	}
}
