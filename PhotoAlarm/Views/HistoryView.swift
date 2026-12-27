import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: AlarmStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        statItem(value: "\(store.streak)", label: "أيام متتالية")
                        Divider()
                        statItem(value: "\(store.history.count)", label: "منبهات مطفأة")
                        Divider()
                        statItem(value: avgDuration, label: "متوسط الحل")
                    }
                    .padding(.vertical, 6)
                }

                Section("سجل الاستيقاظ") {
                    if store.history.isEmpty {
                        ContentUnavailableView(
                            "لا توجد سجلات",
                            systemImage: "clock.badge.checkmark",
                            description: Text("ستظهر هنا المنبهات التي أطفأتها بالكاميرا.")
                        )
                    } else {
                        ForEach(store.history) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label).font(.subheadline.weight(.semibold))
                                    Text("\(formatDate(item.date)) • \(item.mission)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(item.emergency ? "طارئ" : "\(item.score)%")
                                        .font(.caption.bold())
                                        .foregroundStyle(item.emergency ? .orange : .green)
                                    Text(formatDuration(item.durationSec))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("السجل")
            .toolbar {
                if !store.history.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("مسح") { store.clearHistory() }
                    }
                }
            }
        }
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var avgDuration: String {
        guard !store.history.isEmpty else { return "—" }
        let total = store.history.reduce(0) { $0 + $1.durationSec }
        return formatDuration(total / store.history.count)
    }

    private func formatDuration(_ sec: Int) -> String {
        String(format: "%02d:%02d", sec / 60, sec % 60)
    }

    private func formatDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ar")
        fmt.dateFormat = "d MMM HH:mm"
        return fmt.string(from: date)
    }
}
