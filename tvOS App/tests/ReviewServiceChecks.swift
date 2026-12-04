import Foundation

private final class ReviewTransport: URLProtocol {
    static var username: String?
    static var placeholder = false
    static var review = TVRecordingReview()
    static var quickScore = 0
    static var accepts = false
    static var loseAcknowledgment = false
    static var userAfterPersonalRead: String?
    static var posts = 0
    static var unexpectedRequest = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func fields() -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    override func startLoading() {
        guard let url = request.url, url.scheme == "https", url.host == "tooldriveproject.net" else {
            Self.unexpectedRequest = true
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        var reply: [String: Any] = ["ok": true]
        switch (request.httpMethod ?? "", url.path) {
        case ("POST", "/api/auth/login.php"):
            guard fields()["password"] as? String == "fixture-only" else { preconditionFailure("Password did not reach login") }
            Self.username = fields()["username"] as? String
        case ("POST", "/api/auth/logout.php"):
            Self.username = nil
        case ("GET", "/api/auth/session.php"):
            var info: [String: Any] = ["loggedIn": Self.username != nil]
            if let user = Self.username { info["user"] = ["username": user, "displayNameIsPlaceholder": Self.placeholder] }
            reply["data"] = info
        case ("GET", "/api/reviews/mine.php"):
            let row: [String: Any] = ["recordingId": "2801", "rating": String(Self.review.rating), "text": Self.review.text]
            let unrelated: [String: Any] = ["recordingId": 34, "rating": false, "text": 7]
            reply["data"] = ["reviews": Self.review == TVRecordingReview() ? [unrelated] : [unrelated, row]]
            if let replacement = Self.userAfterPersonalRead {
                Self.username = replacement
                Self.userAfterPersonalRead = nil
            }
        case ("GET", "/api/ratings/mine.php"):
            reply["data"] = ["ratings": [["recordingId": 2801, "rating": Self.quickScore]]]
        case ("POST", "/api/reviews/submit.php"):
            let body = fields()
            guard Set(body.keys) == ["recordingId", "rating", "text"], body["recordingId"] as? Int == 2801 else {
                preconditionFailure("Review body used the wrong recording or fields")
            }
            Self.posts += 1
            if Self.accepts {
                Self.review = .init(rating: body["rating"] as! Int, text: body["text"] as! String)
                if Self.loseAcknowledgment {
                    Self.loseAcknowledgment = false
                    client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
                    return
                }
            } else { reply = ["ok": false, "error": "insert_failed"] }
        default: Self.unexpectedRequest = true
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@main
private enum ReviewServiceChecks {
    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReviewTransport.self]
        let service = TVReviewService(configuration: config, persistCookies: false) { show, source in
            guard show == 1997062501, source == 2801 else { throw URLError(.badURL) }
        }
        let guest = try await service.identity()
        precondition(guest == nil)
        let user = try await service.login(username: "listener", password: "fixture-only")
        ReviewTransport.quickScore = 6
        func read() async throws -> TVRecordingReview {
            try await service.load(showID: 1997062501, sourceID: 2801, username: user.username)
        }
        let initial = try await read()
        let draft = TVRecordingReview(rating: 9, text: "  Good bass.\n")
        precondition(initial.rating == 6 && initial.text.isEmpty)
        func write(_ source: Int = 2801, _ edited: TVRecordingReview = draft) async throws {
            try await service.publish(showID: 1997062501, sourceID: source, username: user.username, initial: initial, edited: edited)
        }
        func rejects(_ operation: () async throws -> Void) async {
            do { try await operation(); preconditionFailure("Unexpected acceptance") }
            catch {}
        }
        await rejects { try await write(459) }
        await rejects { try await write(2801, .init(rating: 10, text: "  ")) }
        ReviewTransport.placeholder = true
        await rejects { try await write() }
        ReviewTransport.placeholder = false
        ReviewTransport.userAfterPersonalRead = "different"
        await rejects { _ = try await read() }
        ReviewTransport.username = "listener"
        ReviewTransport.userAfterPersonalRead = "different"
        await rejects { try await write() }
        ReviewTransport.username = "different"
        await rejects { try await write() }
        ReviewTransport.username = nil
        await rejects { try await write() }
        ReviewTransport.username = "listener"
        ReviewTransport.review = .init(rating: 3, text: "Changed elsewhere")
        await rejects { try await write() }
        precondition(ReviewTransport.posts == 0)
        ReviewTransport.review = .init()
        await rejects { try await write() }
        ReviewTransport.accepts = true
        ReviewTransport.loseAcknowledgment = true
        await rejects { try await write() }
        try await write()
        let result = try await read()
        precondition(result == draft.trimmed && ReviewTransport.posts == 2)
        try await service.logout()
        let signedOut = try await service.identity()
        precondition(signedOut == nil && !ReviewTransport.unexpectedRequest)
        print("Apple TV review sign-in, recording binding, edits, and uncertain delivery checks passed.")
    }
}
