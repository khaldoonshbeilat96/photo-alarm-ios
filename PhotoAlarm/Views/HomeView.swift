import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: AlarmStore
    @EnvironmentObject private var notifier: AlarmNotificationManager

    @State private var selectedTab = 0
    @State private var editingAlarm: AlarmItem? = nil
    @State private var showNewEditor = false
    @State private var now = Date()
    @State private var showTestToast = false
    @State private var solvedMessage: String? = nil

    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let brand = Color(red: 15/255, green: 118/255, blue: 110/255)

    var body: some View {
        TabView(selection: $selectedTab) {
            alarmsTab
                .tabItem { Label("المنبهات", systemImage: "alarm.fill") }
                .tag(0)

            PermissionsView()
                .tabItem { Label("الصلاحيات", systemImage: "bell.badge.fill") }
                .tag(1)

            HistoryView()
                .tabItem { Label("السجل", systemImage: "clock.arrow.circlepath") }
                .tag(2)
        }
        .tint(brand)
        .onReceive(clockTimer) { now = $0 }
        .sheet(isPresented: $showNewEditor) {
            AlarmEditorView(existing: nil)
                .environmentObject(store)
        }
        .sheet(item: $editingAlarm) { alarm in
            AlarmEditorView(existing: alarm)
                .environmentObject(store)
        }
        .fullScreenCover(item: $store.ringingAlarm) { alarm in
            RingingView(alarm: alarm) { durationSec, score, emergency in
                notifier.stopLoudRinging(cancelFollowUpsFor: alarm.id)
                store.recordSolved(alarm: alarm, durationSec: durationSec, score: score, emergency: emergency)
                store.ringingAlarm = nil
                if !emergency {
                    let mins = durationSec / 60
                    let secs = durationSec % 60
                    let durStr = String(format: "%02d:%02d", mins, secs)
                    solvedMessage = "صباح الخير! تم إطفاء المنبه خلال \(durStr) بنسبة تحقق \(score)%.\nسلسلتك الحالية: \(store.streak) يوم."
                }
            }
            .environmentObject(store)
            .environmentObject(notifier)
            .interactiveDismissDisabled(true)
        }
        .alert("تم بنجاح", isPresented: Binding(get: { solvedMessage != nil }, set: { if !$0 { solvedMessage = nil } })) {
            Button("حسناً") { solvedMessage = nil }
        } message: {
            Text(solvedMessage ?? "")
        }
        .overlay(alignment: .top) {
            if showTestToast {
                Text("تم ضبط منبه تجريبي بعد 5 ثوانٍ! اقفل الآيفون الآن.")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var alarmsTab: some View {
        NavigationStack {
            List {
                if notifier.authorizationStatus != .authorized {
                    Section {
                        Button {
                            selectedTab = 1
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("فعّل صلاحية الإشعارات الحساسة للوقت")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    Text("ضرورية ليرن المنبه والآيفون مقفل وبدون إنترنت.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(arabicDateString)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(clockMainString)
                                .font(.system(size: 46, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                            Text(":\(clockSecString)")
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(clockAmPm)
                                .font(.subheadline.bold())
                                .foregroundStyle(brand)
                        }

                        Text(nextAlarmText)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button {
                            let target = store.alarms.first ?? AlarmItem()
                            notifier.requestPermission()
                            notifier.scheduleTestAlarm(from: target, delaySeconds: 5)
                            withAnimation { showTestToast = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                                withAnimation { showTestToast = false }
                            }
                        } label: {
                            Label("اختبار الرنين بعد 5 ثوانٍ (اقفل الشاشة وجرّب!)", systemImage: "lock.rotation")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 6)
                }

                Section("منبهاتك") {
                    if store.alarms.isEmpty {
                        ContentUnavailableView(
                            "لا توجد منبهات",
                            systemImage: "alarm",
                            description: Text("اضغط + لإضافة أول منبه يطفي بالتصوير.")
                        )
                    } else {
                        ForEach(store.alarms) { alarm in
                            alarmRow(alarm)
                        }
                    }
                }
            }
            .navigationTitle("صوّر وأطفئ")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                        Text("\(store.streak)")
                            .font(.subheadline.bold())
                            .monospacedDigit()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
        }
    }

    private func alarmRow(_ alarm: AlarmItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if alarm.missionType == .ref, let img = store.loadReferenceImage(fileName: alarm.refFileName) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    let q = QuickMission.byId(alarm.quickId)
                    Circle()
                        .fill(q.color.opacity(0.2))
                        .frame(width: 42, height: 42)
                        .overlay(
                            Circle().fill(q.color).frame(width: 14, height: 14)
                        )
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(alarm.formatted12h)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(alarm.amPmLabel)
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    Text(alarm.label)
                        .font(.subheadline.weight(.semibold))
                    Text("\(alarm.missionSummary) • \(alarm.repeatSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .opacity(alarm.enabled ? 1 : 0.5)
                .contentShape(Rectangle())
                .onTapGesture { editingAlarm = alarm }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { alarm.enabled },
                    set: { _ in store.toggle(alarm) }
                ))
                .labelsHidden()
            }

            HStack {
                Text("الصوت \(Int((alarm.volume * 100).rounded()))%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    store.ringingAlarm = alarm
                    notifier.startLoudRinging(volume: alarm.volume)
                } label: {
                    Label("رنّ الآن", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("تعديل") {
                    editingAlarm = alarm
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private var clockMainString: String {
        let cal = Calendar.current
        let h = cal.component(.hour, from: now)
        let m = cal.component(.minute, from: now)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%02d:%02d", h12, m)
    }

    private var clockSecString: String {
        String(format: "%02d", Calendar.current.component(.second, from: now))
    }

    private var clockAmPm: String {
        Calendar.current.component(.hour, from: now) >= 12 ? "مساءً" : "صباحاً"
    }

    private var arabicDateString: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ar")
        fmt.dateStyle = .full
        return fmt.string(from: now)
    }

    private var nextAlarmText: String {
        let active = store.alarms.filter(\.enabled)
        guard let soonest = active.min(by: { $0.nextTriggerDate(from: now) < $1.nextTriggerDate(from: now) }) else {
            return "لا يوجد منبه مفعّل حالياً"
        }
        let mins = max(1, Int(ceil(soonest.nextTriggerDate(from: now).timeIntervalSince(now) / 60)))
        let d = mins / 1440
        let h = (mins % 1440) / 60
        let m = mins % 60
        var parts: [String] = []
        if d > 0 { parts.append("\(d) يوم") }
        if h > 0 { parts.append("\(h) س") }
        parts.append("\(m) د")
        return "المنبه القادم بعد \(parts.joined(separator: " و")) (\(soonest.label))"
    }
}
