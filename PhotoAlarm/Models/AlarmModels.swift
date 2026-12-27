import Foundation
import SwiftUI

enum MissionType: String, Codable, CaseIterable {
    case ref
    case quick
}

struct QuickMission: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
    let colorHex: UInt

    var color: Color {
        Color(
            red: Double((colorHex >> 16) & 0xFF) / 255.0,
            green: Double((colorHex >> 8) & 0xFF) / 255.0,
            blue: Double(colorHex & 0xFF) / 255.0
        )
    }

    static let all: [QuickMission] = [
        QuickMission(id: "light", name: "إضاءة / ضوء الشمس", description: "افتح الستارة أو شغّل الضوء وصوّر مكاناً ساطعاً.", colorHex: 0xF59E0B),
        QuickMission(id: "green", name: "شيء أخضر / نبتة", description: "صوّر نبتة منزلية أو ورقة شجر أو غرضاً أخضر واضحاً.", colorHex: 0x22C55E),
        QuickMission(id: "blue", name: "غرض أزرق", description: "صوّر كوباً أو كتاباً أو ملابس باللون الأزرق.", colorHex: 0x3B82F6),
        QuickMission(id: "red", name: "غرض أحمر", description: "صوّر جسماً أحمر واضحاً في الغرفة.", colorHex: 0xEF4444),
        QuickMission(id: "yellow", name: "أصفر / برتقالي", description: "صوّر غرضاً أصفر أو برتقالياً واضحاً.", colorHex: 0xEAB308),
        QuickMission(id: "white", name: "سطح أبيض (مغسلة/حائط)", description: "صوّر مغسلة الحمام أو سطحاً أبيض مضاءً بتفاصيل.", colorHex: 0xD6D3D1)
    ]

    static func byId(_ id: String) -> QuickMission {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

struct AlarmItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var hour: Int = 7
    var minute: Int = 0
    var label: String = "استيقاظ الصباح"
    var enabled: Bool = true
    /// 1 = Sunday, 2 = Monday, ..., 7 = Saturday (matches Apple Calendar.component(.weekday))
    var repeatDays: [Int] = [1, 2, 3, 4, 5]
    var missionType: MissionType = .quick
    var quickId: String = "light"
    var refName: String = ""
    var refFileName: String = ""
    var threshold: Int = 65
    var volume: Float = 0.9

    static let dayNames: [(weekday: Int, title: String)] = [
        (1, "أحد"), (2, "اثن"), (3, "ثلا"), (4, "أرب"), (5, "خمي"), (6, "جمع"), (7, "سبت")
    ]

    var formatted12h: String {
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%02d:%02d", h12, minute)
    }

    var amPmLabel: String {
        hour >= 12 ? "م" : "ص"
    }

    var repeatSummary: String {
        if repeatDays.isEmpty { return "مرة واحدة" }
        if repeatDays.count == 7 { return "كل يوم" }
        let names = Self.dayNames.filter { repeatDays.contains($0.weekday) }.map(\.title)
        return names.joined(separator: "، ")
    }

    var missionSummary: String {
        if missionType == .ref {
            let name = refName.isEmpty ? "غرض محفوظ" : refName
            return "تطابق مرجعي: \(name) (\(threshold)%)"
        }
        return "مهمة: \(QuickMission.byId(quickId).name)"
    }

    func nextTriggerDate(from now: Date = Date()) -> Date {
        let cal = Calendar.current
        if repeatDays.isEmpty {
            var comps = cal.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            let cand = cal.date(from: comps) ?? now
            return cand > now ? cand : (cal.date(byAdding: .day, value: 1, to: cand) ?? now.addingTimeInterval(86400))
        }

        for add in 0...7 {
            guard let dayDate = cal.date(byAdding: .day, value: add, to: now) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: dayDate)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let cand = cal.date(from: comps) else { continue }
            let wd = cal.component(.weekday, from: cand)
            if repeatDays.contains(wd) && cand > now {
                return cand
            }
        }
        return now.addingTimeInterval(86400)
    }
}

struct HistoryEntry: Identifiable, Codable {
    var id: UUID = UUID()
    let label: String
    let mission: String
    let date: Date
    let durationSec: Int
    let score: Int
    let emergency: Bool
}

enum VerificationKind {
    case pass
    case fail
    case blocked
}

struct VerificationResult {
    let passed: Bool
    let score: Int
    let kind: VerificationKind
    let reason: String
    let colorScore: Int?
    let spatialScore: Int?
    let structureScore: Int?
    let coverageScore: Int?
    let luminance: Int
}
