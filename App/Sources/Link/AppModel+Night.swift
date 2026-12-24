#if os(iOS)
import Foundation
import HeraCore

extension AppModel {
    /// Gives the watch what it needs to calculate the coming night by itself.
    func sendNight() async {}
    /// The night as the watch calculated it.
    func takeNight(_ night: HeraSnapshot) {}
}
#endif
