import SwiftUI

@main
struct WifiNetApp: App {
    @StateObject private var session = Session.shared

    init() { Notifier.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if !session.isLoggedIn {
                LoginView()
            } else if session.role == "shipadmin" {
                ShipAdminView()
            } else {
                MemberHomeView()
            }
        }
        .onChange(of: phase) { p in
            if p == .background { Notifier.schedule() }
        }
    }
}
