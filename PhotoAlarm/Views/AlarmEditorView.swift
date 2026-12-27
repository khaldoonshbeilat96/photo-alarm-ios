import SwiftUI

struct AlarmEditorView: View {
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.dismiss) private var dismiss

    let existing: AlarmItem?

    @State private var selectedTime: Date
    @State private var label: String
    @State private var repeatDays: Set<Int>
    @State private var missionType: MissionType
    @State private var quickId: String
    @State private var refName: String
    @State private var refFileName: String
    @State private var refPreview: UIImage?
    @State private var threshold: Double
    @State private var volume: Double

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var showMissingRefAlert = false

    init(existing: AlarmItem?) {
        self.existing = existing
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: Date())
        comps.hour = existing?.hour ?? 7
        comps.minute = existing?.minute ?? 0
        _selectedTime = State(initialValue: cal.date(from: comps) ?? Date())
        _label = State(initialValue: existing?.label ?? "")
        _repeatDays = State(initialValue: Set(existing?.repeatDays ?? [1, 2, 3, 4, 5]))
        _missionType = State(initialValue: existing?.missionType ?? .quick)
        _quickId = State(initialValue: existing?.quickId ?? "light")
        _refName = State(initialValue: existing?.refName ?? "")
        _refFileName = State(initialValue: existing?.refFileName ?? "")
        _refPreview = State(initialValue: nil)
        _threshold = State(initialValue: Double(existing?.threshold ?? 65))
        _volume = State(initialValue: Double(existing?.volume ?? 0.9))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("وقت المنبه", selection: $selectedTime, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }

                Section("التفاصيل") {
                    TextField("اسم المنبه (مثال: استيقاظ الفجر)", text: $label)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("أيام التكرار (فارغ = مرة واحدة)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(AlarmItem.dayNames, id: \.weekday) { day in
                                let on = repeatDays.contains(day.weekday)
                                Button {
                                    if on { repeatDays.remove(day.weekday) } else { repeatDays.insert(day.weekday) }
                                } label: {
                                    Text(day.title)
                                        .font(.caption2.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(on ? Color(red: 15/255, green: 118/255, blue: 110/255) : Color.secondary.opacity(0.15))
                                        .foregroundStyle(on ? .white : .primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("مهمة الإطفاء بالكاميرا (أوفلاين)") {
                    Picker("نوع المهمة", selection: $missionType) {
                        Text("تطابق مرجعي").tag(MissionType.ref)
                        Text("مهمة سريعة").tag(MissionType.quick)
                    }
                    .pickerStyle(.segmented)

                    if missionType == .ref {
                        TextField("اسم الغرض (مثال: مغسلة الحمام)", text: $refName)

                        if let img = refPreview {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 160)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        HStack(spacing: 10) {
                            Button {
                                showCamera = true
                            } label: {
                                Label("صوّر الغرض", systemImage: "camera.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                showLibrary = true
                            } label: {
                                Label("من الصور", systemImage: "photo.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }

                        VStack(alignment: .leading) {
                            Text("دقة التطابق المطلوبة: \(Int(threshold))%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Slider(value: $threshold, in: 50...85, step: 5)
                        }
                    } else {
                        ForEach(QuickMission.all) { mission in
                            Button {
                                quickId = mission.id
                            } label: {
                                HStack {
                                    Circle()
                                        .fill(mission.color)
                                        .frame(width: 14, height: 14)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(mission.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(mission.description)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if quickId == mission.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color(red: 15/255, green: 118/255, blue: 110/255))
                                    }
                                }
                            }
                        }
                    }
                }

                Section("مستوى الصوت") {
                    HStack {
                        Image(systemName: "speaker.fill")
                        Slider(value: $volume, in: 0.2...1.0, step: 0.1)
                        Text("\(Int((volume * 100).rounded()))%")
                            .font(.caption.bold())
                            .monospacedDigit()
                    }
                }

                if let existing {
                    Section {
                        Button(role: .destructive) {
                            store.delete(existing)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("حذف المنبه")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "منبه جديد" : "تعديل المنبه")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { saveAlarm() }
                }
            }
            .onAppear {
                if !refFileName.isEmpty && refPreview == nil {
                    refPreview = store.loadReferenceImage(fileName: refFileName)
                }
            }
            .sheet(isPresented: $showCamera) {
                ImagePicker(sourceType: .camera) { img in
                    if let saved = store.saveReferenceImage(img) {
                        refFileName = saved
                        refPreview = img
                    }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showLibrary) {
                ImagePicker(sourceType: .photoLibrary) { img in
                    if let saved = store.saveReferenceImage(img) {
                        refFileName = saved
                        refPreview = img
                    }
                }
                .ignoresSafeArea()
            }
            .alert("اختر صورة مرجعية", isPresented: $showMissingRefAlert) {
                Button("حسناً") {}
            } message: {
                Text("يرجى التقاط أو اختيار صورة الغرض المرجعي أولاً.")
            }
        }
    }

    private func saveAlarm() {
        if missionType == .ref && refFileName.isEmpty {
            showMissingRefAlert = true
            return
        }
        let cal = Calendar.current
        let item = AlarmItem(
            id: existing?.id ?? UUID(),
            hour: cal.component(.hour, from: selectedTime),
            minute: cal.component(.minute, from: selectedTime),
            label: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "منبه بالكاميرا" : label.trimmingCharacters(in: .whitespacesAndNewlines),
            enabled: true,
            repeatDays: Array(repeatDays).sorted(),
            missionType: missionType,
            quickId: quickId,
            refName: refName.trimmingCharacters(in: .whitespacesAndNewlines),
            refFileName: missionType == .ref ? refFileName : "",
            threshold: Int(threshold),
            volume: Float(volume)
        )
        store.upsert(item)
        dismiss()
    }
}
