import Foundation
import Security

struct TVReviewIdentity: Decodable, Equatable {
    let username: String
    let displayName: String?
    let displayNameIsPlaceholder: Bool?
    var needsSetup: Bool { displayNameIsPlaceholder == true }
    var label: String { displayName.flatMap { $0.isEmpty ? nil : $0 } ?? username }
}

struct TVRecordingReview: Equatable {
    var rating = 0
    var text = ""
    var trimmed: Self { .init(rating: rating, text: text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    var canPublish: Bool { (1...10).contains(rating) && !trimmed.text.isEmpty }
}

enum TVReviewFailure: Error, LocalizedError {
    case rejected(String), response, unconfirmed, changed, changedUser, setup

    var errorDescription: String? {
        switch self {
        case .response: return "Tool Drive Project returned an unreadable response. Try again."
        case .unconfirmed: return "Tool Drive Project didn’t confirm the submission. Try again to check whether your review was saved."
        case .changed: return "Your review changed on Tool Drive Project. Reload the saved review before editing it again."
        case .changedUser: return "Sign in with the account that started this review."
        case .setup: return "Finish setting up your Tool Drive Project display name to publish a review."
        case .rejected("invalid_credentials"): return "Check your username and password and try again."
        case .rejected("account_not_verified"), .rejected("must_onboard"): return "Check your email to finish setting up your Tool Drive Project account, then sign in again."
        case .rejected("not_logged_in"): return "Sign in to Tool Drive Project to continue."
        case .rejected("recording_not_found"): return "This recording is no longer available on Tool Drive Project."
        case .rejected("display_name_not_set_yet"): return "Finish choosing your display name on Tool Drive Project."
        case .rejected: return "Tool Drive Project declined the request. Check the details and try again."
        }
    }
}

private final class TVAccountRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// The TV has no browser cookie store. Keep the account cookies in a private session and
// persist only cookies the site marks as durable, with their original expiration.
private enum TVAccountCookies {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "net.bentley734.itool.ToolDriveAccount",
        kSecAttrAccount as String: "tooldriveproject.net"
    ]

    static func restore(to jar: HTTPCookieStorage?) {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard let jar, SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let rows = try? PropertyListDecoder().decode([SavedCookie].self, from: data) else { return }
        for row in rows where row.expires > Date() {
            let properties: [HTTPCookiePropertyKey: Any] = [
                .name: row.name, .value: row.value, .domain: "tooldriveproject.net", .path: row.path,
                .secure: "TRUE", .expires: row.expires
            ]
            if let cookie = HTTPCookie(properties: properties) { jar.setCookie(cookie) }
        }
    }

    private struct SavedCookie: Codable {
        let name, value, path: String
        let expires: Date
    }

    static func save(_ jar: HTTPCookieStorage?) {
        let cookies = (jar?.cookies ?? []).compactMap { cookie -> SavedCookie? in
            guard ["tooldriveproject.net", ".tooldriveproject.net"].contains(cookie.domain.lowercased()),
                  !cookie.isSessionOnly, let expires = cookie.expiresDate, expires > Date() else { return nil }
            return .init(name: cookie.name, value: cookie.value, path: cookie.path, expires: expires)
        }
        guard !cookies.isEmpty else { clear(); return }
        guard let data = try? PropertyListEncoder().encode(cookies) else { return }
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attrs) { _, new in new } as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}

@MainActor
final class TVReviewService {
    private struct Reply<Value: Decodable>: Decodable {
        let ok: Bool
        let data: Value?
        let error: String?
    }
    private struct SessionInfo: Decodable { let loggedIn: Bool; let user: TVReviewIdentity? }
    private struct Empty: Decodable { init(from decoder: Decoder) {} }
    private struct Rating: Decodable {
        let recordingId, rating: Int?
        let text: String?
        let valid: Bool

        private enum Keys: String, CodingKey { case recordingId, rating, text }

        init(from decoder: Decoder) {
            let fields = try? decoder.container(keyedBy: Keys.self)
            func number(_ key: Keys) -> Int? {
                if let value = try? fields?.decode(Int.self, forKey: key) { return value }
                guard let string = try? fields?.decode(String.self, forKey: key),
                      !string.isEmpty, string.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                return Int(string)
            }
            func absent(_ key: Keys) -> Bool {
                fields?.contains(key) != true || (try? fields?.decodeNil(forKey: key)) == true
            }
            recordingId = number(.recordingId)
            rating = number(.rating)
            text = try? fields?.decode(String.self, forKey: .text)
            valid = (rating != nil || absent(.rating)) && (text != nil || absent(.text))
        }
    }
    private struct Ratings: Decodable { let ratings: [Rating] }
    private struct Reviews: Decodable { let reviews: [Rating] }

    private let session: URLSession
    private let jar: HTTPCookieStorage?
    private let persistCookies: Bool
    private let validateRecording: (Int, Int) async throws -> Void

    init(configuration: URLSessionConfiguration = .ephemeral, persistCookies: Bool = true,
         validateRecording: @escaping (Int, Int) async throws -> Void) {
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 25
        self.jar = configuration.httpCookieStorage
        self.persistCookies = persistCookies
        if persistCookies { TVAccountCookies.restore(to: jar) }
        self.session = URLSession(configuration: configuration, delegate: TVAccountRedirectPolicy(), delegateQueue: nil)
        self.validateRecording = validateRecording
    }

    private func request<T: Decodable>(_ path: String, _ body: [String: Any]? = nil, as: T.Type) async throws -> T? {
        var request = URLRequest(url: URL(string: "https://tooldriveproject.net/api/" + path)!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, response.url == request.url else { throw TVReviewFailure.response }
        if persistCookies && response.value(forHTTPHeaderField: "Set-Cookie") != nil { TVAccountCookies.save(jar) }
        guard data.count <= 8 * 1024 * 1024,
              let reply = try? JSONDecoder().decode(Reply<T>.self, from: data) else { throw TVReviewFailure.response }
        guard reply.ok else { throw TVReviewFailure.rejected(reply.error ?? "") }
        guard (200..<300).contains(response.statusCode) else { throw TVReviewFailure.response }
        return reply.data
    }

    func identity() async throws -> TVReviewIdentity? {
        guard let info = try await request("auth/session.php", as: SessionInfo.self) else { throw TVReviewFailure.response }
        guard info.loggedIn else { return nil }
        guard let user = info.user, !user.username.isEmpty else { throw TVReviewFailure.response }
        return user
    }

    func login(username: String, password: String) async throws -> TVReviewIdentity {
        _ = try await request("auth/login.php", ["username": username, "password": password], as: Empty.self)
        guard let user = try await identity() else { throw TVReviewFailure.rejected("not_logged_in") }
        return user
    }

    func logout() async throws {
        defer {
            for cookie in jar?.cookies ?? [] { jar?.deleteCookie(cookie) }
            if persistCookies { TVAccountCookies.clear() }
        }
        _ = try await request("auth/logout.php", [:], as: Empty.self)
    }

    func requireUser(_ expected: String) async throws {
        guard let user = try await identity() else { throw TVReviewFailure.rejected("not_logged_in") }
        guard user.username == expected else { throw TVReviewFailure.changedUser }
        guard !user.needsSetup else { throw TVReviewFailure.setup }
    }

    private func savedDraft(sourceID: Int) async throws -> TVRecordingReview {
        guard let reviews = try await request("reviews/mine.php", as: Reviews.self) else { throw TVReviewFailure.response }
        let matches = reviews.reviews.filter { $0.recordingId == sourceID }
        guard matches.count <= 1, matches.first?.valid != false else { throw TVReviewFailure.response }
        let review = matches.first
        var rating = review?.rating ?? 0
        if rating == 0 {
            guard let ratings = try await request("ratings/mine.php", as: Ratings.self) else { throw TVReviewFailure.response }
            let scores = ratings.ratings.filter { $0.recordingId == sourceID }
            guard scores.count <= 1, scores.first?.valid != false else { throw TVReviewFailure.response }
            rating = scores.first?.rating ?? 0
        }
        guard (0...10).contains(rating) else { throw TVReviewFailure.response }
        return .init(rating: rating, text: review?.text ?? "")
    }

    func load(showID: Int, sourceID: Int, username: String) async throws -> TVRecordingReview {
        try await validateRecording(showID, sourceID)
        try await requireUser(username)
        let saved = try await savedDraft(sourceID: sourceID)
        try await requireUser(username)
        return saved
    }

    func publish(showID: Int, sourceID: Int, username: String, initial: TVRecordingReview, edited: TVRecordingReview) async throws {
        let draft = edited.trimmed
        guard draft.canPublish else { throw TVReviewFailure.rejected("invalid_review") }
        let current = try await load(showID: showID, sourceID: sourceID, username: username)
        if current.trimmed == draft { return } // Includes a retry after a lost acknowledgment.
        guard current == initial else { throw TVReviewFailure.changed }
        try Task.checkCancellation()
        do {
            _ = try await request("reviews/submit.php", ["recordingId": sourceID, "rating": draft.rating, "text": draft.text], as: Empty.self)
        } catch TVReviewFailure.rejected(let code) { throw TVReviewFailure.rejected(code) }
        catch { throw TVReviewFailure.unconfirmed }
    }
}
