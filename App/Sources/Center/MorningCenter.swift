#if os(iOS)
import Foundation
import LocalAuthentication
import UIKit
import UserNotifications
import BinisoftKit
import HeraCore

/// Notices in the morning that somebody is up and says once how the night was. What counts as being up and what the message says is
/// decided in HeraCore (`WakeState`, `MorningStep`, `MorningMessage`); this only collects the signs and talks to iOS.
///
/// iOS wakes Hera for new sleep in Apple Health. She can't set a timer in the background, so a message that is due in a few minutes is
/// handed to iOS right away and taken back when the night turns out to go on.
@MainActor
@Observable
final class MorningCenter {
    private enum Key {
        static let isOn = "hera.morning.on"
        static let parts = "hera.morning.parts"
        static let memory = "hera.morning.memory"
    }

    /// The message of the morning, and one the person asks for to see how it looks.
    private static let message = NotificationDelegate.morning + "night", sample = NotificationDelegate.morning + "sample"
    private static let category = "hera.morning"

    var isOn: Bool { didSet { if !isDemo, isOn != oldValue { defaults.set(isOn, forKey: Key.isOn); lookSoon() } } }
    var parts: Set<MorningPart> { didSet { if !isDemo, parts != oldValue { defaults.set(parts.map(\.rawValue).sorted(), forKey: Key.parts); lookSoon() } } }
    /// What was said about the last morning. No health value.
    private(set) var memory: MorningMemory?
    private(set) var permission: UNAuthorizationStatus?

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored let isDemo: Bool
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var newest: Task<Void, Never>?
    /// Hera came to the front.
    @ObservationIgnored private var openedAt: Date?
    /// Since when the finished night has been on the screen.
    @ObservationIgnored private var shownSince: Date?
    @ObservationIgnored private var secondLook: Task<Void, Never>?

    init(isDemo: Bool) {
        self.isDemo = isDemo
        // Apple Health is on an iPad too, and two devices would say it twice.
        isOn = isDemo || UserDefaults.standard.object(forKey: Key.isOn) as? Bool ?? (UIDevice.current.userInterfaceIdiom == .phone)
        let stored = isDemo ? nil : UserDefaults.standard.stringArray(forKey: Key.parts)
        parts = stored.map { Set($0.compactMap(MorningPart.init)) } ?? MorningPart.standard
        guard !isDemo else { return }
        memory = defaults.data(forKey: Key.memory).flatMap { try? JSONDecoder().decode(MorningMemory.self, from: $0) }
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [], intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: MorningMessage.hidden, options: []),
        ])
    }

    // MARK: Permission

    /// Hera would like to send it and has never asked. She asks on Home, in her own words first.
    var asksForPermission: Bool {
        if isDemo { return LaunchOptions.current.isDemo && LaunchOptions.current.screen == "home:morning" }
        return isOn && permission == .notDetermined && canReadNights && UserDefaults.standard.bool(forKey: WelcomeView.seenKey)
    }

    private var isAllowed: Bool { permission == .authorized || permission == .provisional || permission == .ephemeral }
    private var canReadNights: Bool { app?.health.sync?.hasAccessBeenAsked == true }
    /// Hera speaks about the night, so Serena doesn't have to.
    private var sends: Bool { isOn && isAllowed && canReadNights }

    func ask() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await look()
    }

    // MARK: Looking

    /// Also called when the date has changed, and iOS says that in the background too. Then nobody has opened anything.
    func opened() {
        guard UIApplication.shared.applicationState != .background else { return }
        openedAt = Date()
    }

    func left() {
        shownSince = nil
        secondLook?.cancel()
    }

    private func lookSoon() { Task { await look() } }

    /// Is the night over, and is there something to say? One look after the other. In the background iOS waits for the end of it.
    func look() async {
        guard !isDemo else { return }
        let before = newest
        let look = Task {
            await before?.value
            await lookOnce()
        }
        newest = look
        await look.value
    }

    private func lookOnce() async {
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        defer { tellSerena() }
        guard let app, app.health.phase == .ready else { return }
        let now = Date(), today = DayKey(now)
        guard sends, let record = app.health.records[today] else {
            if let tellAt = memory?.tellAt, tellAt > now { withdraw(); keep(memory.map { MorningMemory(day: $0.day, isSeen: $0.isSeen) }) }
            return
        }
        let health = await app.health.healthDay(today)
        let state = WakeState(record, health: health, signs: signs(now: now))
        let next = MorningStep.next(state, on: today, memory: memory, shownFor: shownFor(state, now), now: now)
        switch next.step {
        case .nothing: break
        case .withdraw: withdraw()
        case .tell(let date, let isQuiet):
            guard let message = MorningMessage(record, parts: parts), await send(message, id: Self.message, at: date, isQuiet: isQuiet) else { return }
            if memory?.day != today || memory?.tellAt == nil { AppLog.info("Morning: awake (\(next.memory.sign?.rawValue ?? "?")), the message is on its way", category: "morning") }
        case .correct: await correct(record)
        }
        keep(next.memory)
    }

    /// Everything on this iPhone that says whether somebody is up.
    func signs(now: Date) -> WakeSigns {
        WakeSigns(now: now, openedAt: openedAt, isPhoneInUse: Self.isPhoneInUse, serena: Self.wake,
                  usualWake: app.flatMap { WakeHabit.usual($0.health[.wakeTime], on: DayKey(now)) })
    }

    /// How long the finished night has been on the screen. Another look follows when that is long enough.
    private func shownFor(_ state: WakeState, _ now: Date) -> TimeInterval? {
        guard UIApplication.shared.applicationState == .active, case .awake = state else { shownSince = nil; return nil }
        let since = shownSince ?? now
        if shownSince == nil {
            shownSince = now
            secondLook?.cancel()
            secondLook = Task {
                try? await Task.sleep(for: .seconds(MorningStep.seenAfter + 1))
                guard !Task.isCancelled else { return }
                await look()
            }
        }
        return now.timeIntervalSince(since)
    }

    /// Apple Health and most other data can only be read while the iPhone is unlocked, and then somebody is holding it. Without a passcode it is never locked.
    private static var isPhoneInUse: Bool {
        UIApplication.shared.isProtectedDataAvailable && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    static var wake: SerenaWake? { AppsState.folder.flatMap { SerenaWake.read(in: $0) } }

    private func keep(_ new: MorningMemory?) {
        guard new != memory else { return }
        memory = new
        defaults.set(try? JSONEncoder().encode(new), forKey: Key.memory)
    }

    // MARK: Sending

    private func send(_ message: MorningMessage, id: String, at date: Date? = nil, isQuiet: Bool = false) async -> Bool {
        let content = UNMutableNotificationContent()
        (content.title, content.subtitle, content.body) = (message.title, message.subtitle, message.body)
        content.categoryIdentifier = Self.category
        content.threadIdentifier = Self.category
        content.sound = isQuiet ? nil : .default
        content.interruptionLevel = isQuiet ? .passive : .active
        let trigger = date.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false) }
        do {
            // The same id takes the place of a message that is waiting or still lying there.
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            return true
        } catch {
            AppLog.warning("Morning: iOS didn't take the message: \(error.localizedDescription)", category: "morning")
            return false
        }
    }

    /// Later data change the numbers. Only a message that is still lying there is changed, and nobody hears it.
    private func correct(_ record: DayRecord) async {
        guard let message = MorningMessage(record, parts: parts),
              let shown = await UNUserNotificationCenter.current().deliveredNotifications().first(where: { $0.request.identifier == Self.message })?.request.content,
              (shown.title, shown.subtitle, shown.body) != (message.title, message.subtitle, message.body) else { return }
        _ = await send(message, id: Self.message, isQuiet: true)
    }

    private func withdraw() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.message])
        center.removeDeliveredNotifications(withIdentifiers: [Self.message])
    }

    /// The last night as a message, at once. False when there is none, or iOS doesn't allow it.
    func sendSample() async -> Bool {
        guard !isDemo, let message = lastMessage else { return false }
        return await send(message, id: Self.sample)
    }

    /// What the message would say about the last night.
    var lastMessage: MorningMessage? {
        guard let app else { return nil }
        let today = DayKey(Date())
        return (0..<14).lazy.compactMap { app.health.records[today - $0] }.compactMap { MorningMessage($0, parts: self.parts) }.first
    }

    /// The person deletes the health data: the message has some of them in it.
    func forget() {
        guard !isDemo else { return }
        withdraw()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.sample])
        keep(nil)
    }

    // MARK: Serena

    /// Leaves word in Hera's own folder that she speaks about the night, so Serena stays quiet.
    private func tellSerena() {
        guard let url = WidgetBridge.folder?.appendingPathComponent(MorningFile.name) else { return }
        let old = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(MorningFile.self, from: $0) }
        let new = MorningFile(sends: sends, memory: memory, now: Date())
        guard new.isWorthWriting(over: old) else { return }
        do {
            try new.data().write(to: url, options: .atomic)
            WidgetBridge.protect(url)
        } catch {
            AppLog.warning("Morning: the note for Serena wasn't written: \(error.localizedDescription)", category: "morning")
        }
    }
}
#endif
