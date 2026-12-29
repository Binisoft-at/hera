import Foundation
import Observation
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#endif

/// Sends test notes with their pictures to the private repository that a chat with Claude follows, once the person has connected it.
@MainActor
@Observable
final class TestNoteSender {
    private(set) var isConnected = false
    private(set) var isSending = false
    /// Where the last notes can be seen.
    private(set) var lastComment: URL?

    @ObservationIgnored private let isDemo: Bool

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        // For each request without any progress. A video over a slow line may take longer altogether.
        settings.timeoutIntervalForRequest = 60
        settings.httpShouldSetCookies = false
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        return URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private static let carrier: TestNoteInbox.Carrier = { request in
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        return (status, data)
    }

    init(isDemo: Bool) { self.isDemo = isDemo }

    private var inbox: TestNoteInbox? { SecretStore.data(.notes).flatMap { try? JSONDecoder().decode(TestNoteInbox.self, from: $0) } }

    /// What is in the keychain can also come from another device or another Binisoft app.
    func look() {
        guard !isDemo else { return }
        isConnected = inbox != nil
    }

    /// Asks GitHub first, so what is kept is known to work.
    /// - Returns: nil when it worked, otherwise what to do about it.
    func connect(_ inbox: TestNoteInbox) async -> String? {
        if !isDemo {
            do {
                _ = try await inbox.inbox(Self.carrier)
            } catch {
                return explain(error)
            }
            guard let data = try? JSONEncoder().encode(inbox), SecretStore.save(data, .notes) else {
                return tr("The keychain refused it. Try again.", "Der Schlüsselbund hat ihn nicht angenommen. Versuch es noch einmal.")
            }
        }
        isConnected = true
        return nil
    }

    func disconnect() {
        if !isDemo { SecretStore.delete(.notes) }
        isConnected = false
        lastComment = nil
    }

    /// - Returns: nil when all open notes arrived, otherwise what to do about it.
    func send(_ shelf: TestNoteShelf, log: String) async -> String? {
        guard !isSending else { return nil }
        isSending = true
        defer { isSending = false }
        let bundle = TestNoteBundle(shelf.open, on: Date()), files = shelf.files(of: bundle)
        if isDemo {
            try? await Task.sleep(for: .milliseconds(600))
        } else {
            guard let inbox else { isConnected = false; return tr("The connection is missing. Set it up again.", "Die Verbindung fehlt. Richte sie neu ein.") }
            #if os(iOS)
            let time = UIApplication.shared.beginBackgroundTask(withName: "Test notes")
            defer { UIApplication.shared.endBackgroundTask(time) }
            #endif
            do {
                lastComment = try await inbox.send(bundle, log: log, at: Date(), load: { files[$0].flatMap { try? Data(contentsOf: $0) } }, carrier: Self.carrier)
            } catch {
                return explain(error)
            }
            AppLog.info("Test notes sent (\(bundle.notes.count), files: \(files.count))", category: "notes")
        }
        // Something typed in the meantime still has to go.
        shelf.wereExported(bundle.notes.filter { shelf.note($0.id) == $0 }.map(\.id))
        return nil
    }

    private func explain(_ error: Error) -> String {
        let failure = error as? TestNoteInbox.Failure ?? .busy
        AppLog.info("Test notes not sent (\(failure))", category: "notes")
        switch failure {
        case .wrongToken: return tr("GitHub doesn't accept the token. It may have expired. Make a new one and connect again.", "GitHub nimmt den Token nicht an. Vielleicht ist er abgelaufen. Erstelle einen neuen und verbinde noch einmal.")
        case .noAccess: return tr("The token doesn't reach the repository. It needs “Contents” and “Pull requests” with “Read and write”.", "Der Token kommt nicht an das Repository. Er braucht „Contents“ und „Pull requests“ mit „Read and write“.")
        case .isPublic: return tr("This repository isn't private. Your pictures can show health values, so nothing was sent.", "Dieses Repository ist nicht privat. Deine Bilder können Gesundheitswerte zeigen, darum wurde nichts gesendet.")
        case .noInbox: return tr("Hera has no inbox there yet. Ask Claude in the chat to set it up.", "Hera hat dort noch keinen Eingang. Bitte Claude im Chat, ihn anzulegen.")
        case .tooLarge: return tr("A file is too large for GitHub. Take it out and try again.", "Eine Datei ist zu groß für GitHub. Nimm sie heraus und versuch es noch einmal.")
        case .tooMany: return tr("That was too often for GitHub. Try again in an hour.", "Das war GitHub zu oft. Versuch es in einer Stunde noch einmal.")
        case .offline: return tr("No connection to GitHub. The notes stay here.", "Keine Verbindung zu GitHub. Die Notizen bleiben hier.")
        case .busy: return tr("GitHub has a problem right now. The notes stay here, try again later.", "GitHub hat gerade ein Problem. Die Notizen bleiben hier, versuch es später noch einmal.")
        case .refused(let status): return tr("GitHub didn't accept it (\(status)). The notes stay here.", "GitHub hat es nicht angenommen (\(status)). Die Notizen bleiben hier.")
        case .unclear: return tr("The last answer from GitHub got lost. Look into the chat first, the notes may have arrived.", "Die letzte Antwort von GitHub ging verloren. Sieh zuerst im Chat nach, vielleicht sind die Notizen angekommen.")
        }
    }

    /// The token is for one address and for no other.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
