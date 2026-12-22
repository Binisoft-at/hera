import Foundation
import MediaPlayer
#if os(iOS)
import AVFoundation
import UIKit
#endif

/// Lock screen, Control Center, headphone buttons and everything else outside of the page that can steer a session.
@MainActor
final class SessionRemote {
    struct Actions {
        var play: @MainActor () -> Void
        var pause: @MainActor () -> Void
        var toggle: @MainActor () -> Void
        var next: @MainActor () -> Void
        var previous: @MainActor () -> Void
        /// A call or an alarm. true = it began, false = it is over and the session may go on.
        var interrupted: @MainActor (Bool) -> Void
        var headphonesRemoved: @MainActor () -> Void
    }

    private var targets: [(MPRemoteCommand, Any)] = []
    private var observers: [NSObjectProtocol] = []

    func activate(_ actions: Actions) {
        deactivate()
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand, actions.play)
        add(center.pauseCommand, actions.pause)
        add(center.togglePlayPauseCommand, actions.toggle)
        add(center.nextTrackCommand, actions.next)
        add(center.previousTrackCommand, actions.previous)
        center.changePlaybackPositionCommand.isEnabled = false
        observe(actions)
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
        command.isEnabled = true
        let token = command.addTarget { _ in
            Task { @MainActor in action() }
            return .success
        }
        targets.append((command, token))
    }

    func deactivate() {
        for (command, token) in targets { command.removeTarget(token) }
        targets = []
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    /// - Parameter seconds: length of the step; nil = it waits for a tap.
    func show(title: String, subtitle: String, seconds: Double?, elapsed: Double, isRunning: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isRunning ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let seconds { info[MPMediaItemPropertyPlaybackDuration] = seconds } else { info[MPNowPlayingInfoPropertyIsLiveStream] = true }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isRunning ? .playing : .paused
    }

    #if os(iOS)
    private func observe(_ actions: Actions) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            let mayGoOn = options.contains(.shouldResume)
            MainActor.assumeIsolated {
                if type == .began { actions.interrupted(true) } else if mayGoOn { actions.interrupted(false) }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { actions.headphonesRemoved() }
        })
    }

    static func keepScreenOn(_ isOn: Bool) { UIApplication.shared.isIdleTimerDisabled = isOn }
    #else
    private func observe(_ actions: Actions) {}
    static func keepScreenOn(_ isOn: Bool) {}
    #endif
}
