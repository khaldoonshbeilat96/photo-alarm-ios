import SwiftUI

@main
struct PhotoAlarmApp: App {
    @StateObject private var store = AlarmStore()
    @StateObject private var notifier = AlarmNotificationManager.shared

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(notifier)
                .environment(\.layoutDirection, .rightToLeft)
                .onAppear {
                    notifier.configure()
                    notifier.onAlarmOpenedFromNotification = { alarm in
                        store.ringingAlarm = alarm
                        notifier.startLoudRinging(volume: alarm.volume)
                    }
                }
        }
    }
}
