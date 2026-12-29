import Foundation
import Observation
import BinisoftKit
import HeraCore

/// Sends test notes into the person's own Claude account, once they have connected it. Only the words go: the way takes no pictures.
@MainActor
@Observable
final class TestNoteSender {
    struct Result {
        var count = 0
        var problem: String?
    }

    private(set) var isConnected = false
    private(set) var isSending = false
    /// Where the last notes went.
    private(set) var lastChat: URL?

    @ObservationIgnored private let isDemo: Bool

    private static let chatKey = "hera.testNotes.chat"

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 40
        settings.httpShouldSetCookies = false
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        return URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
    }()

    init(isDemo: Bool) { self.isDemo = isDemo }

    private var line: TestNoteLine? { SecretStore.data(.notes).flatMap { try? JSONDecoder().decode(TestNoteLine.self, from: $0) } }

    /// The keychain can also bring the connection from the person's other device.
    func look() {
        guard !isDemo else { return }
        isConnected = line != nil
        lastChat = UserDefaults.standard.url(forKey: Self.chatKey)
    }

    func connect(_ line: TestNoteLine) -> Bool {
        if !isDemo {
            guard let data = try? JSONEncoder().encode(line), SecretStore.save(data, .notes) else { return false }
            forgetChat()
        }
        isConnected = true
        return true
    }

    func disconnect() {
        if !isDemo {
            SecretStore.delete(.notes)
            forgetChat()
        }
        isConnected = false
    }

    private func forgetChat() {
        UserDefaults.standard.removeObject(forKey: Self.chatKey)
        lastChat = nil
    }

    // MARK: Sending

    /// What has arrived is noted after each letter. If the next one fails, nothing goes out twice.
    func send(_ shelf: TestNoteShelf) async -> Result {
        guard !isSending else { return Result() }
        isSending = true
        defer { isSending = false }
        var result = Result()
        for letter in TestNoteBundle(shelf.unsent, on: Date()).letters() {
            result.problem = await send(letter.text)
            if result.problem != nil { break }
            shelf.wereSent(letter.notes)
            result.count += letter.notes.count
        }
        return result
    }

    /// nil when it arrived, otherwise what to do about it.
    private func send(_ text: String) async -> String? {
        guard !isDemo else { try? await Task.sleep(for: .milliseconds(600)); return nil }
        guard let line, let body = try? TestNoteLine.body(text) else { isConnected = false; return tr("The connection is missing. Set it up again.", "Die Verbindung fehlt. Richte sie neu ein.") }
        var call = URLRequest(url: line.url)
        call.httpMethod = "POST"
        call.allHTTPHeaderFields = line.headers
        call.httpBody = body
        do {
            let (data, response) = try await Self.session.data(for: call)
            guard let response = response as? HTTPURLResponse else { return Self.unclear }
            AppLog.info("Test notes: \(response.statusCode)", category: "notes")
            return explain(TestNoteLine.answer(status: response.statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After"), body: data))
        } catch {
            let code = (error as? URLError)?.code
            AppLog.info("Test notes didn't get through (\(code?.rawValue ?? 0))", category: "notes")
            return code == .notConnectedToInternet || code == .cannotFindHost || code == .cannotConnectToHost ? tr("You're offline. The notes stay here.", "Du bist offline. Die Notizen bleiben hier.") : Self.unclear
        }
    }

    /// The service has no way to notice that something comes twice, so Hera doesn't try again by herself.
    private static var unclear: String {
        tr("No answer came back. Look into the chat first, they may have arrived.", "Es kam keine Antwort. Sieh zuerst im Chat nach, vielleicht sind sie angekommen.")
    }

    private func explain(_ answer: TestNoteLine.Answer) -> String? {
        switch answer {
        case .arrived(let chat):
            if let chat {
                lastChat = chat
                UserDefaults.standard.set(chat, forKey: Self.chatKey)
            }
            return nil
        case .wrongToken: return tr("Claude doesn't accept the token. Generate a new one for the task and paste it here.", "Claude nimmt den Token nicht an. Erzeuge für die Aufgabe einen neuen und füge ihn hier ein.")
        case .noAccess: return tr("Your Claude account has no access to this. It needs a paid plan with Claude Code on the web.", "Dein Claude-Account hat darauf keinen Zugriff. Er braucht ein bezahltes Abo mit Claude Code im Web.")
        case .taskIsGone: return tr("The task no longer exists in your Claude account.", "Die Aufgabe gibt es in deinem Claude-Account nicht mehr.")
        case .taskIsPaused: return tr("The task is paused in your Claude account. Switch it on there.", "Die Aufgabe ist in deinem Claude-Account pausiert. Schalte sie dort ein.")
        case .tooMany(let minutes?): return tr("That was too often. Try again in \(minutes) min.", "Das war zu oft. Versuch es in \(minutes) Min. noch einmal.")
        case .tooMany: return tr("That was too often. Try again in an hour.", "Das war zu oft. Versuch es in einer Stunde noch einmal.")
        case .busy: return tr("Claude is busy right now. Try again in a few minutes.", "Claude ist gerade überlastet. Versuch es in ein paar Minuten noch einmal.")
        case .refused(let status): return tr("Claude didn't accept it (\(status)).", "Claude hat es nicht angenommen (\(status)).")
        }
    }

    /// The token is for one address and for no other.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
