import Foundation
import HeraBase

extension ExchangeReadError {
    /// `reason` in the shared file is German; this one follows Hera's language.
    public var explanation: String {
        switch self {
        case .empty: tr("The file is empty", "Die Datei ist leer")
        case .notJSON, .notAnObject, .elementNotAnObject: tr("The file isn't readable", "Die Datei ist nicht lesbar")
        case .missingField(let name): tr("“\(name)” is missing", "„\(name)“ fehlt")
        case .wrongType(let name): tr("“\(name)” has the wrong type", "„\(name)“ hat den falschen Typ")
        // Newer formats are read as far as Hera knows them; only what never was a format is refused.
        case .unsupportedVersion(let version): tr("“\(version)” is no format Hera knows", "„\(version)“ ist kein Format, das Hera kennt")
        case .sourceMismatch: tr("The file is in another app's folder", "Die Datei liegt im Ordner einer anderen App")
        case .dayMismatch, .badDay: tr("The date in the file is wrong", "Das Datum in der Datei stimmt nicht")
        }
    }
}
