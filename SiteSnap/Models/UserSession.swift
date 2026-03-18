import Foundation

enum AuthProvider: String, Codable {
    case apple
    case google
}

struct UserSession: Codable {
    let userId: String
    let email: String?
    let displayName: String?
    let provider: AuthProvider
    let createdAt: Date

    init(userId: String, email: String? = nil, displayName: String? = nil, provider: AuthProvider) {
        self.userId = userId
        self.email = email
        self.displayName = displayName
        self.provider = provider
        self.createdAt = Date()
    }
}

final class SessionStore {
    static let shared = SessionStore()
    private let key = "userSession"
    private init() {}

    var session: UserSession? {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(UserSession.self, from: data)
        }
        set {
            if let value = newValue, let data = try? JSONEncoder().encode(value) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    var isLoggedIn: Bool { session != nil }

    func save(_ session: UserSession) {
        self.session = session
    }

    func clear() {
        self.session = nil
    }
}
