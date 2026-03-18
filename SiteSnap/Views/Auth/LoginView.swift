import SwiftUI
import AuthenticationServices

struct LoginView: View {
    @ObservedObject var authVM: AuthViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var showingTermsOfService = false
    @State private var showingPrivacyPolicy = false
    @State private var showingAccountDeletion = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Logo & title
            VStack(spacing: 16) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 72, weight: .thin))
                    .foregroundStyle(.blue)

                Text("SiteSnap")
                    .font(.system(size: 36, weight: .bold, design: .rounded))

                Text("Jobsite Photo Organizer")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Trial badge
            HStack {
                Image(systemName: "gift")
                Text("3-day free trial — no credit card required")
                    .font(.subheadline)
            }
            .foregroundStyle(.blue)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 32)

            Spacer().frame(height: 40)

            // Sign in buttons
            VStack(spacing: 12) {
                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    authVM.handleAppleSignIn(result: result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 54)
                .cornerRadius(14)

                Button {
                    authVM.signInWithGoogle()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "g.circle.fill")
                            .font(.title3)
                        Text("Continue with Google")
                            .font(.body.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }
                .foregroundStyle(.primary)
            }
            .padding(.horizontal, 32)

            if let error = authVM.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 12)
            }

            Spacer().frame(height: 48)

            VStack(spacing: 6) {
                Text("By logging in, you agree to our")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                HStack(spacing: 8) {
                    Button("Terms of Service") { showingTermsOfService = true }
                    Text("•").foregroundStyle(.secondary.opacity(0.5))
                    Button("Privacy Policy") { showingPrivacyPolicy = true }
                    Text("•").foregroundStyle(.secondary.opacity(0.5))
                    Button("Account Deletion") { showingAccountDeletion = true }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
            .padding(.bottom, 32)
        }
        .sheet(isPresented: $showingTermsOfService) {
            SafariView(url: URL(string: "https://sitesnapapp.netlify.app/terms")!)
        }
        .sheet(isPresented: $showingPrivacyPolicy) {
            SafariView(url: URL(string: "https://sitesnapapp.netlify.app/privacy")!)
        }
        .sheet(isPresented: $showingAccountDeletion) {
            SafariView(url: URL(string: "https://sitesnapapp.netlify.app/account-deletion")!)
        }
    }
}
