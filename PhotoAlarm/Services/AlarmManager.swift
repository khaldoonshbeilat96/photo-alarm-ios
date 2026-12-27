import AVFoundation
import AudioToolbox
import Foundation
import UIKit
import UserNotifications

@MainActor
final class AlarmNotificationManager: NSObject, ObservableObject {
    static let shared = AlarmNotificationManager()

    @Published var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published var isTimeSensitiveEnabled: Bool = false

    private var player: AVAudioPlayer?
    private var vibrateTimer: Timer?
    private var muteUntil: Date = .distantPast

    var onAlarmOpenedFromNotification: ((AlarmItem) -> Void)?

    private override init() {
        super.init()
    }

    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        refreshAuthorizationStatus()
    }

    func refreshAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                self.authorizationStatus = settings.authorizationStatus
                if #available(iOS 15.0, *) {
                    self.isTimeSensitiveEnabled = settings.timeSensitiveSetting == .enabled
                } else {
                    self.isTimeSensitiveEnabled = settings.authorizationStatus == .authorized
                }
            }
        }
    }

    func requestPermission() {
        var options: UNAuthorizationOptions = [.alert, .sound, .badge]
        if #available(iOS 15.0, *) {
            options.insert(.timeSensitive)
        }
        UNUserNotificationCenter.current().requestAuthorization(options: options) { _, _ in
            Task { @MainActor in
                self.refreshAuthorizationStatus()
            }
        }
    }

    func cancelAlarm(id: UUID) {
        let center = UNUserNotificationCenter.current()
        var ids = ["alarm_\(id.uuidString)"]
        for wd in 1...7 {
            ids.append("alarm_\(id.uuidString)_d\(wd)")
        }
        for step in 0...5 {
            ids.append("alarm_chain_\(id.uuidString)_\(step)")
        }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func rescheduleAll(alarms: [AlarmItem]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for alarm in alarms where alarm.enabled {
            scheduleAlarm(alarm)
        }
    }

    /// Schedules an offline local notification using bundled 28-second `alarm.wav`.
    /// Uses `.timeSensitive` interruption level so it breaks through Focus/Summary modes.
    func scheduleAlarm(_ alarm: AlarmItem) {
        let center = UNUserNotificationCenter.current()
        let baseContent = makeContent(for: alarm)

        if alarm.repeatDays.isEmpty {
            let triggerDate = alarm.nextTriggerDate()
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: triggerDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "alarm_\(alarm.id.uuidString)", content: baseContent, trigger: trigger)
            center.add(req)

            // Chain 4 follow-up notifications every 30s so locked iPhones keep ringing loudly (~2.5 minutes)
            for step in 1...4 {
                let followDate = triggerDate.addingTimeInterval(Double(step) * 30.0)
                let fComps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: followDate)
                let fTrigger = UNCalendarNotificationTrigger(dateMatching: fComps, repeats: false)
                let fReq = UNNotificationRequest(identifier: "alarm_chain_\(alarm.id.uuidString)_\(step)", content: baseContent, trigger: fTrigger)
                center.add(fReq)
            }
        } else {
            for wd in alarm.repeatDays {
                var comps = DateComponents()
                comps.weekday = wd
                comps.hour = alarm.hour
                comps.minute = alarm.minute
                comps.second = 0
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let req = UNNotificationRequest(identifier: "alarm_\(alarm.id.uuidString)_d\(wd)", content: baseContent, trigger: trigger)
                center.add(req)
            }
        }
    }

    /// Schedules a 5-second test notification so the user can lock the iPhone immediately and test it.
    func scheduleTestAlarm(from alarm: AlarmItem, delaySeconds: TimeInterval = 5) {
        let center = UNUserNotificationCenter.current()
        var testAlarm = alarm
        testAlarm.id = UUID(uuidString: "00000000-0000-0000-0000-000000009999") ?? alarm.id
        testAlarm.label = "اختبار المنبه: \(alarm.label)"
        let content = makeContent(for: testAlarm)

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delaySeconds, repeats: false)
        let req = UNNotificationRequest(identifier: "alarm_test_now", content: content, trigger: trigger)
        center.add(req)
    }

    private func makeContent(for alarm: AlarmItem) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = alarm.label.isEmpty ? "المنبه يرن الآن!" : alarm.label
        content.body = "اضغط لفتح الكاميرا وإطفاء المنبه (\(alarm.missionSummary))"
        content.sound = UNNotificationSound(named: UNNotificationSoundName("alarm.wav"))
        content.categoryIdentifier = "PHOTO_ALARM_RING"

        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1.0
        }

        if let data = try? JSONEncoder().encode(alarm),
           let jsonStr = String(data: data, encoding: .utf8) {
            content.userInfo = ["alarmJson": jsonStr]
        }
        return content
    }

    // MARK: - Foreground Loud Looping Alarm Audio (bypasses Silent switch!)

    func startLoudRinging(volume: Float = 0.95) {
        stopLoudRinging()
        muteUntil = .distantPast
        UIApplication.shared.isIdleTimerDisabled = true

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
        } catch {}

        if let url = Bundle.main.url(forResource: "alarm", withExtension: "wav") {
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.numberOfLoops = -1
                p.volume = max(0.2, min(1.0, volume))
                p.prepareToPlay()
                p.play()
                player = p
            } catch {}
        }

        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        vibrateTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if Date() < self.muteUntil {
                    self.player?.volume = 0
                } else {
                    self.player?.volume = max(0.2, min(1.0, volume))
                    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                }
            }
        }
    }

    func muteTemporarily(seconds: TimeInterval = 10) {
        muteUntil = Date().addingTimeInterval(seconds)
        player?.volume = 0
    }

    func stopLoudRinging(cancelFollowUpsFor alarmId: UUID? = nil) {
        vibrateTimer?.invalidate()
        vibrateTimer = nil
        player?.stop()
        player = nil
        UIApplication.shared.isIdleTimerDisabled = false

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: ["alarm_test_now"])
        if let id = alarmId {
            let chainIds = (1...4).map { "alarm_chain_\(id.uuidString)_\($0)" }
            center.removePendingNotificationRequests(withIdentifiers: chainIds)
            center.removeDeliveredNotifications(withIdentifiers: ["alarm_\(id.uuidString)"] + chainIds)
        }
    }

    private func decodeAlarm(from userInfo: [AnyHashable: Any]) -> AlarmItem? {
        guard let str = userInfo["alarmJson"] as? String,
              let data = str.data(using: .utf8),
              let alarm = try? JSONDecoder().decode(AlarmItem.self, from: data) else {
            return nil
        }
        return alarm
    }
}

extension AlarmNotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        Task { @MainActor in
            if let alarm = self.decodeAlarm(from: userInfo) {
                self.onAlarmOpenedFromNotification?(alarm)
            }
        }
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            if let alarm = self.decodeAlarm(from: userInfo) {
                self.onAlarmOpenedFromNotification?(alarm)
            }
        }
        completionHandler()
    }
}
