import SwiftUI
import SwiftData
import FirebaseAuth
import FirebaseCore
import GoogleSignIn

@main
struct SiteSnapApp: App {
    init() {
        FirebaseApp.configure()
    }

    @StateObject private var authVM = AuthViewModel()
    @StateObject private var projectVM = ProjectViewModel()

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([Project.self, PhotoEntry.self, CustomTag.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(authVM)
                .environmentObject(projectVM)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

struct RootView: View {
    @EnvironmentObject private var authVM: AuthViewModel
    @StateObject private var subService = SubscriptionService.shared
    @Environment(\.modelContext) private var context

    var body: some View {
        Group {
            if authVM.isLoggedIn {
                ProjectsListView()
            } else {
                LoginView(authVM: authVM)
            }
        }
        // .task(id:) fires on first appear AND whenever isLoggedIn changes,
        // catching both "already logged in on launch" and fresh logins.
        .task(id: authVM.isLoggedIn) {
            guard authVM.isLoggedIn, let uid = Auth.auth().currentUser?.uid else { return }
            await FirebaseUserSyncService.shared.syncOnLogin(userId: uid, context: context)
        }
    }
}
