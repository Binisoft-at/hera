import Foundation
import BinisoftKit
import HeraCore

/// The bought audio files. They stay on this device: they are not part of a backup and don't go through iCloud, because the same text gives the same file again.
enum SpeechFiles {
    struct Usage: Equatable, Sendable {
        var files = 0
        var bytes: Int64 = 0

        var text: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    }

    /// Application Support/Voice
    static let folder: URL? = {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Voice", isDirectory: true)
    }()

    static func url(_ name: String) -> URL? { folder?.appendingPathComponent(name) }

    static func names() -> Set<String> {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return Set(names.filter { $0.hasSuffix(".mp3") })
    }

    static func usage() -> Usage {
        var usage = Usage()
        guard let folder else { return usage }
        for name in names() {
            let attributes = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)
            usage.files += 1
            usage.bytes += (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
        return usage
    }

    static func save(_ data: Data, as name: String) throws {
        guard var folder else { throw SpeechProblem.noSpace }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        do { try data.write(to: folder.appendingPathComponent(name), options: .atomic) } catch {
            AppLog.warning("Speech file wasn't saved: \(error.localizedDescription)", category: "voice")
            throw SpeechProblem.noSpace
        }
    }

    static func deleteAll() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}

/// The few requests Hera sends to ElevenLabs: always with the person's own key, never with anything but the spoken text.
enum SpeechNetwork {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForResource = 180
        return URLSession(configuration: configuration)
    }()

    static func send(_ call: HTTPCall?) async throws -> Data {
        guard let call else { throw SpeechProblem.voiceMissing }
        var request = URLRequest(url: call.url, timeoutInterval: call.timeout)
        request.httpMethod = call.method
        request.httpBody = call.body
        for (name, value) in call.headers { request.setValue(value, forHTTPHeaderField: name) }
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let problem = SpeechProblem.from(status: status, body: data) { throw problem }
            return data
        } catch let error as SpeechProblem {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw SpeechProblem.from(error)
        }
    }

    /// Buys one audio file and saves it. Tries again when ElevenLabs is busy.
    static func buy(_ request: SpeechRequest, key: String) async throws {
        var attempt = 0
        while true {
            do {
                let data = try await send(request.call(apiKey: key))
                guard data.count >= ElevenLabs.smallestAudio else { throw SpeechProblem.noAudio }
                try SpeechFiles.save(data, as: request.fileName)
                return
            } catch let problem as SpeechProblem {
                guard let delay = problem.retryDelay(attempt: attempt) else { throw problem }
                attempt += 1
                try await Task.sleep(for: .seconds(delay))
            }
        }
    }
}
