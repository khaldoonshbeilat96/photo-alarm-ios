import SwiftUI

struct RingingView: View {
    @EnvironmentObject private var store: AlarmStore
    @EnvironmentObject private var notifier: AlarmNotificationManager

    let alarm: AlarmItem
    let onFinished: (Int, Int, Bool) -> Void

    @State private var startedAt = Date()
    @State private var now = Date()
    @State private var showCamera = false
    @State private var isVerifying = false
    @State private var lastResult: VerificationResult? = nil
    @State private var pulse = false
    @State private var holdProgress: Double = 0
    @State private var holdTimer: Timer? = nil

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 10)

            // Pulsing Alarm Header
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.14))
                        .frame(width: 82, height: 82)
                        .scaleEffect(pulse ? 1.12 : 0.96)
                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.red)
                }

                Text(alarm.label)
                    .font(.headline)
                    .foregroundStyle(.red)

                Text(currentClockString)
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .monospacedDigit()

                Text("مدة الرنين: \(elapsedString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Mission Card
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("المطلوب لإطفاء المنبه")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(missionTitle)
                            .font(.title3.bold())
                        Text(missionSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if alarm.missionType == .ref, let img = store.loadReferenceImage(fileName: alarm.refFileName) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }

                if let res = lastResult {
                    verificationFeedback(res)
                }

                Button {
                    showCamera = true
                } label: {
                    HStack {
                        if isVerifying {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "camera.fill")
                        }
                        Text(isVerifying ? "جاري التحقق..." : "افتح الكاميرا وأطفئ المنبه")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 15/255, green: 118/255, blue: 110/255))
                .disabled(isVerifying)
            }
            .padding(18)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))

            Spacer()

            // Bottom Safety Controls
            VStack(spacing: 10) {
                Button("كتم الصوت مؤقتاً لمدة 10 ثوانٍ") {
                    notifier.muteTemporarily(seconds: 10)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.red.opacity(0.2))
                            .frame(width: geo.size.width * holdProgress)
                        Text("اضغط مطوّلاً 3 ثوانٍ للإيقاف الطارئ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 3.0, pressing: { pressing in
                        if pressing { startHold() } else { stopHold() }
                    }, perform: {
                        stopHold()
                        onFinished(elapsedSeconds, 0, true)
                    })
                }
                .frame(height: 44)
            }
        }
        .padding(20)
        .onAppear { pulse = true }
        .onDisappear { stopHold() }
        .onReceive(ticker) { now = $0 }
        .sheet(isPresented: $showCamera) {
            ImagePicker(sourceType: .camera) { image in
                verifyCaptured(image)
            }
            .ignoresSafeArea()
        }
    }

    private func verificationFeedback(_ res: VerificationResult) -> some View {
        let color: Color = res.kind == .pass ? .green : (res.kind == .blocked ? .red : .orange)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(res.passed ? "تم التحقق بنجاح!" : "لم تتطابق الصورة بعد")
                    .font(.subheadline.bold())
                    .foregroundStyle(color)
                Spacer()
                Text("\(res.score)%")
                    .font(.subheadline.bold())
                    .monospacedDigit()
            }
            ProgressView(value: Double(min(100, res.score)), total: 100)
                .tint(color)
            Text(res.reason)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func verifyCaptured(_ image: UIImage) {
        isVerifying = true
        let alarmCopy = alarm
        let refImg = store.loadReferenceImage(fileName: alarm.refFileName)

        Task.detached(priority: .userInitiated) {
            let result: VerificationResult
            if alarmCopy.missionType == .ref, let ref = refImg {
                result = VisionVerifier.verifyReference(reference: ref, candidate: image, threshold: alarmCopy.threshold)
            } else {
                result = VisionVerifier.verifyQuick(missionId: alarmCopy.quickId, candidate: image)
            }

            await MainActor.run {
                lastResult = result
                isVerifying = false
                if result.passed {
                    onFinished(elapsedSeconds, result.score, false)
                }
            }
        }
    }

    private func startHold() {
        stopHold()
        let start = Date()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            let p = min(1.0, Date().timeIntervalSince(start) / 3.0)
            holdProgress = p
        }
    }

    private func stopHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        holdProgress = 0
    }

    private var elapsedSeconds: Int {
        max(1, Int(now.timeIntervalSince(startedAt)))
    }

    private var elapsedString: String {
        String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }

    private var currentClockString: String {
        let cal = Calendar.current
        let h = cal.component(.hour, from: now)
        let m = cal.component(.minute, from: now)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%02d:%02d", h12, m)
    }

    private var missionTitle: String {
        if alarm.missionType == .ref {
            return "صوّر: \(alarm.refName.isEmpty ? "الغرض المرجعي" : alarm.refName)"
        }
        return "صوّر: \(QuickMission.byId(alarm.quickId).name)"
    }

    private var missionSubtitle: String {
        if alarm.missionType == .ref {
            return "نسبة التطابق المطلوبة: \(alarm.threshold)% أو أعلى."
        }
        return QuickMission.byId(alarm.quickId).description
    }
}
