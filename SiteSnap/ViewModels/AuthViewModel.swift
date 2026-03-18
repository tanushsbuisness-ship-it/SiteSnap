import SwiftUI
import Combine
import AuthenticationServices
import CryptoKit
import FirebaseAuth
import FirebaseCore
import GoogleSignIn

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var isLoggedIn: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let sessionStore = SessionStore.shared
    private var authStateHandle: AuthStateDidChangeListenerHandle?

    init() {
        // Sync with Firebase Auth state — covers session persistence across launches
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                self?.isLoggedIn = user != nil
            }
        }
    }

    deinit {
        if let handle = authStateHandle {
            Auth.auth().removeStateDidChangeListener(handle)
        }
    }

    // MARK: - Sign in with Apple

    func handleAppleSignIn(result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let auth):
            guard let appleCredential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = appleCredential.identityToken,
                  let tokenString = String(data: tokenData, encoding: .utf8) else { return }

            let firebaseCredential = OAuthProvider.appleCredential(
                withIDToken: tokenString,
                rawNonce: nil,
                fullName: appleCredential.fullName
            )

            isLoading = true
            Task {
                defer { isLoading = false }
                do {
                    let result = try await Auth.auth().signIn(with: firebaseCredential)
                    let name = [appleCredential.fullName?.givenName, appleCredential.fullName?.familyName]
                        .compactMap { $0 }.joined(separator: " ")
                    let session = UserSession(
                        userId: result.user.uid,
                        email: result.user.email,
                        displayName: name.isEmpty ? result.user.displayName : name,
                        provider: .apple
                    )
                    sessionStore.save(session)
                } catch {
                    errorMessage = "Sign in failed: \(error.localizedDescription)"
                }
            }

        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = "Sign in failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Google Sign-In (native GIDSignIn SDK)

    func signInWithGoogle() {
        guard let clientID = FirebaseApp.app()?.options.clientID else { return }
        guard let presenter = topViewController() else { return }

        isLoading = true
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.signIn(withPresenting: presenter) { [weak self] result, error in
            Task { @MainActor in
                defer { self?.isLoading = false }

                if let error = error as NSError?,
                   error.domain == GIDSignInError.errorDomain,
                   error.code == GIDSignInError.canceled.rawValue {
                    return // User cancelled — not an error
                }

                if let error = error {
                    self?.errorMessage = error.localizedDescription
                    return
                }

                guard let user = result?.user,
                      let idToken = user.idToken?.tokenString else {
                    self?.errorMessage = "Google Sign-In failed: missing token"
                    return
                }

                let credential = GoogleAuthProvider.credential(
                    withIDToken: idToken,
                    accessToken: user.accessToken.tokenString
                )

                do {
                    let authResult = try await Auth.auth().signIn(with: credential)
                    let session = UserSession(
                        userId: authResult.user.uid,
                        email: authResult.user.email,
                        displayName: authResult.user.displayName,
                        provider: .google
                    )
                    self?.sessionStore.save(session)
                } catch {
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func topViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first?.rootViewController else { return nil }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    // MARK: - Sign out

    func signOut() {
        try? Auth.auth().signOut()
        GIDSignIn.sharedInstance.signOut()
        sessionStore.clear()
        isLoggedIn = false
    }

    var currentUser: UserSession? {
        sessionStore.session
    }
}

private enum AuthError: Error {
    case credentialMissing
}
