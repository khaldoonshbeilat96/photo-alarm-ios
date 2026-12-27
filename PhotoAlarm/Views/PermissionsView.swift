import AVFoundation
import SwiftUI

struct PermissionsView: View {
    @EnvironmentObject private var notifier: AlarmNotificationManager
    @State private var cameraGranted = false

    var body: some View {
        NavigationStack {
            List {
                Section("صلاحيات الرنين فوق القفل") {
                    permissionRow(
                        title: "الإشعارات المحلية",
                        subtitle: "تسمح برنين المنبه والآيفون مقفل وبدون إنترنت.",
                        granted: notifier.authorizationStatus == .authorized,
                        actionTitle: "تفعيل"
                    ) {
                        notifier.requestPermission()
                    }

                    permissionRow(
                        title: "تنبيهات حساسة للوقت (Time Sensitive)",
                        subtitle: "تجعل المنبه يخترق وضع التركيز وعدم الإزعاج.",
                        granted: notifier.isTimeSensitiveEnabled,
                        actionTitle: "الإعدادات"
                    ) {
                        openSettings()
                    }

                    permissionRow(
                        title: "الكاميرا",
                        subtitle: "للالتقاط والتحقق من الغرض المطلوب أوفلاين.",
                        granted: cameraGranted,
                        actionTitle: "السماح"
                    ) {
                        AVCaptureDevice.requestAccess(for: .video) { ok in
                            Task { @MainActor in cameraGranted = ok }
                        }
                    }
                }

                Section("ملاحظات مهمة لمستخدمي آيفون") {
                    Text("• عند رنين المنبه، اضغط على الإشعار ليفتح شاشة الكاميرا فوراً مع صوت عالٍ يتجاوز زر الصامت.")
                        .font(.footnote)
                    Text("• للمنبهات غير المتكررة، يرسل التطبيق إشعارات متتابعة كل 30 ثانية (لمدة دقيقتين ونصف) حتى تستيقظ.")
                        .font(.footnote)
                    Text("• على iOS 26 والأحدث يمكن ترقية الجدولة لاحقاً إلى إطار AlarmKit الرسمي من Apple.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("الصلاحيات")
            .onAppear {
                notifier.refreshAuthorizationStatus()
                cameraGranted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            }
        }
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title3)
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("مفعّل").font(.caption.bold()).foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
