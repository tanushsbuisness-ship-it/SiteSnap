import SwiftUI
internal import Photos

struct SettingsView: View {
    @EnvironmentObject private var authVM: AuthViewModel
    @StateObject private var subService = SubscriptionService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false
    @State private var showSignOutConfirm = false

    var body: some View {
        NavigationStack {
            List {
                // Account
                Section("Account") {
                    if let user = authVM.currentUser {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(.blue.opacity(0.15)).frame(width: 48, height: 48)
                                Text(user.displayName?.prefix(1).uppercased() ?? "U")
                                    .font(.title3.bold())
                                    .foregroundStyle(.blue)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.displayName ?? "User").font(.headline)
                                if let email = user.email {
                                    Text(email).font(.caption).foregroundStyle(.secondary)
                                }
                                Text("via \(user.provider.rawValue.capitalized)")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Subscription
                Section("Subscription") {
                    HStack {
                        Label("Status", systemImage: "star.circle")
                        Spacer()
                        Text(subscriptionStatusText)
                            .foregroundStyle(subscriptionStatusColor)
                            .font(.subheadline)
                    }

                    if subService.status == .trial {
                        HStack {
                            Label("Trial ends", systemImage: "clock")
                            Spacer()
                            Text("\(subService.daysLeftInTrial) day(s) left")
                                .foregroundStyle(.orange)
                                .font(.subheadline)
                        }
                    }

                    Button {
                        showPaywall = true
                    } label: {
                        Label("Manage Subscription", systemImage: "creditcard")
                    }

                    Button {
                        Task { await subService.restorePurchases() }
                    } label: {
                        Label("Restore Purchases", systemImage: "arrow.counterclockwise")
                    }
                }

                // Tags
                Section("Tags") {
                    NavigationLink(destination: ManageTagsView()) {
                        Label("Manage Tags", systemImage: "tag")
                    }
                }

                // Photos
                Section("Photos") {
                    let status = PhotoLibraryService.shared.authorizationStatus
                    HStack {
                        Label("Photos Access", systemImage: "photo")
                        Spacer()
                        Text(status == .authorized ? "Full Access" : status == .limited ? "Limited" : "Denied")
                            .foregroundStyle(status == .authorized ? .green : status == .limited ? .orange : .red)
                            .font(.subheadline)
                    }
                    if status == .denied || status == .restricted {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("Open Settings", systemImage: "arrow.up.right.square")
                        }
                    }
                }

                // Sign out
                Section {
                    Button(role: .destructive) {
                        showSignOutConfirm = true
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }

                Section {
                    Text("SiteSnap v1.0")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .confirmationDialog("Sign Out", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    authVM.signOut()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your projects and sorted photos will remain on this device.")
            }
            .task {
                await subService.checkSubscriptionStatus()
            }
        }
    }

    private var subscriptionStatusText: String {
        switch subService.status {
        case .trial: return "Free Trial"
        case .active: return "Pro"
        case .expired: return "Expired"
        case .unknown: return "Unknown"
        }
    }

    private var subscriptionStatusColor: Color {
        switch subService.status {
        case .trial: return .orange
        case .active: return .green
        case .expired: return .red
        case .unknown: return .secondary
        }
    }
}
