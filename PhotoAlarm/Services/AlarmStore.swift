import Foundation
import UIKit

@MainActor
final class AlarmStore: ObservableObject {
    @Published var alarms: [AlarmItem] = []
    @Published var history: [HistoryEntry] = []
    @Published var streak: Int = 0
    @Published var lastSolvedDate: String = ""
    @Published var ringingAlarm: AlarmItem? = nil

    private let alarmsKey = "photo_alarm_ios_alarms_v1"
    private let historyKey = "photo_alarm_ios_history_v1"
    private let streakKey = "photo_alarm_ios_streak_v1"
    private let lastSolvedKey = "photo_alarm_ios_last_solved_v1"

    init() {
        load()
    }

    private var refsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("ReferencePhotos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func referenceImageURL(for fileName: String) -> URL? {
        guard !fileName.isEmpty else { return nil }
        let url = refsDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func loadReferenceImage(fileName: String) -> UIImage? {
        guard let url = referenceImageURL(for: fileName) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    func saveReferenceImage(_ image: UIImage) -> String? {
        let fileName = "ref_\(UUID().uuidString).jpg"
        let url = refsDirectory.appendingPathComponent(fileName)
        guard let data = image.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    func deleteReferenceImage(fileName: String) {
        guard !fileName.isEmpty else { return }
        let url = refsDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    func load() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: alarmsKey),
           let decoded = try? JSONDecoder().decode([AlarmItem].self, from: data) {
            alarms = decoded.sorted { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        } else {
            alarms = [
                AlarmItem(
                    hour: 7,
                    minute: 0,
                    label: "استيقاظ الصباح",
                    enabled: false,
                    repeatDays: [1, 2, 3, 4, 5],
                    missionType: .quick,
                    quickId: "light",
                    volume: 0.9
                )
            ]
        }

        if let data = defaults.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            history = decoded
        }

        streak = defaults.integer(forKey: streakKey)
        lastSolvedDate = defaults.string(forKey: lastSolvedKey) ?? ""
    }

    func saveAlarms() {
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        if let data = try? JSONEncoder().encode(alarms) {
            UserDefaults.standard.set(data, forKey: alarmsKey)
        }
        AlarmNotificationManager.shared.rescheduleAll(alarms: alarms)
    }

    func upsert(_ item: AlarmItem) {
        if let idx = alarms.firstIndex(where: { $0.id == item.id }) {
            let oldFile = alarms[idx].refFileName
            if oldFile != item.refFileName {
                deleteReferenceImage(fileName: oldFile)
            }
            alarms[idx] = item
        } else {
            alarms.append(item)
        }
        saveAlarms()
    }

    func delete(_ item: AlarmItem) {
        deleteReferenceImage(fileName: item.refFileName)
        alarms.removeAll { $0.id == item.id }
        AlarmNotificationManager.shared.cancelAlarm(id: item.id)
        saveAlarms()
    }

    func toggle(_ item: AlarmItem) {
        guard let idx = alarms.firstIndex(where: { $0.id == item.id }) else { return }
        alarms[idx].enabled.toggle()
        saveAlarms()
    }

    func recordSolved(alarm: AlarmItem, durationSec: Int, score: Int, emergency: Bool) {
        let entry = HistoryEntry(
            label: alarm.label,
            mission: alarm.missionSummary,
            date: Date(),
            durationSec: max(1, durationSec),
            score: score,
            emergency: emergency
        )
        history.insert(entry, at: 0)
        if history.count > 60 {
            history = Array(history.prefix(60))
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        if !emergency && lastSolvedDate != today {
            let yesterday = fmt.string(from: Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
            streak = (lastSolvedDate == yesterday) ? streak + 1 : 1
            lastSolvedDate = today
        }

        if let idx = alarms.firstIndex(where: { $0.id == alarm.id }), alarms[idx].repeatDays.isEmpty {
            alarms[idx].enabled = false
            saveAlarms()
        }

        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func saveHistory() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: historyKey)
        }
        defaults.set(streak, forKey: streakKey)
        defaults.set(lastSolvedDate, forKey: lastSolvedKey)
    }

    func findAlarm(byIdString idStr: String) -> AlarmItem? {
        guard let uuid = UUID(uuidString: idStr) else { return nil }
        return alarms.first(where: { $0.id == uuid })
    }
}
