import SwiftUI
import LocalAuthentication

@main
struct VunguyenCloudApp: App {
    var body: some Scene {
        WindowGroup {
            RootContainerView()
        }
    }
}

struct RootContainerView: View {
    @AppStorage("vc_server_url") private var serverUrl = "https://nas.vustudio.ap.vn"
    @AppStorage("vc_lan_url") private var lanUrl = "http://192.168.1.14:8080"
    @AppStorage("vc_prefer_lan") private var preferLan = true
    @AppStorage("vc_faceid_lock") private var faceIdLock = false
    @AppStorage("vc_wifi_only_sync") private var wifiOnlySync = true
    @AppStorage("vc_auth_token") private var authToken = ""
    @AppStorage("vc_username") private var username = ""

    @StateObject private var audioEngine = NativeAudioEngine.shared
    @StateObject private var photoSync = PhotoSyncManager()

    @State private var activeUrl = "https://nas.vustudio.ap.vn"
    @State private var isUnlocked = true
    @State private var showToolsSheet = false

    var body: some View {
        ZStack {
            NasWebView(urlString: activeUrl, audioEngine: audioEngine) { token, user, base in
                authToken = token
                username = user
                if !base.isEmpty { activeUrl = base }
            }
            .ignoresSafeArea(.container, edges: .bottom)

            // Floating compact Native Tools pill (Auto Camera Roll Sync & Face ID Settings)
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        showToolsSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: photoSync.isSyncing ? "arrow.triangle.2.circlepath.circle.fill" : "icloud.and.arrow.up.fill")
                            Text(photoSync.isSyncing ? "\(Int(photoSync.progress * 100))%" : "iOS")
                                .font(.caption2.bold())
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.15), lineWidth: 1))
                        .shadow(radius: 6)
                    }
                    .padding(.trailing, 14)
                    .padding(.bottom, 86)
                }
            }

            if faceIdLock && !isUnlocked {
                VStack(spacing: 16) {
                    Image(systemName: "faceid")
                        .font(.system(size: 56))
                        .foregroundStyle(.blue)
                    Text("VunguyenCloud đang khóa")
                        .font(.title3.bold())
                    Button("Mở khóa bằng Face ID") {
                        authenticateFaceId()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.ultraThickMaterial)
            }
        }
        .sheet(isPresented: $showToolsSheet) {
            NativeToolsSheet(
                photoSync: photoSync,
                audioEngine: audioEngine,
                serverUrl: $serverUrl,
                lanUrl: $lanUrl,
                preferLan: $preferLan,
                faceIdLock: $faceIdLock,
                wifiOnlySync: $wifiOnlySync,
                authToken: authToken,
                username: username,
                activeUrl: activeUrl,
                onReconnect: { Task { await resolveBestServer() } }
            )
        }
        .task {
            if faceIdLock {
                isUnlocked = false
                authenticateFaceId()
            }
            await resolveBestServer()
        }
    }

    private func authenticateFaceId() {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) {
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Mở khóa ứng dụng VunguyenCloud") { ok, _ in
                Task { @MainActor in isUnlocked = ok }
            }
        } else {
            isUnlocked = true
        }
    }

    private func resolveBestServer() async {
        if preferLan, await probeHealth(lanUrl, timeout: 0.9) {
            activeUrl = lanUrl
            return
        }
        activeUrl = serverUrl
    }

    private func probeHealth(_ base: String, timeout: TimeInterval) async -> Bool {
        guard let url = URL(string: "\(base.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/health") else { return false }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let txt = String(data: data, encoding: .utf8) else { return false }
        return txt.contains("VunguyenCloud") || txt.contains("Z2 NAS")
    }
}

struct NativeToolsSheet: View {
    @ObservedObject var photoSync: PhotoSyncManager
    @ObservedObject var audioEngine: NativeAudioEngine
    @Binding var serverUrl: String
    @Binding var lanUrl: String
    @Binding var preferLan: Bool
    @Binding var faceIdLock: Bool
    @Binding var wifiOnlySync: Bool
    let authToken: String
    let username: String
    let activeUrl: String
    let onReconnect: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("☁️ Tự động Sao lưu Kho Ảnh iPhone (Camera Roll)") {
                    Text(photoSync.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if photoSync.isSyncing {
                        ProgressView(value: photoSync.progress)
                        Text("Đã tải mới: \(photoSync.uploadedCount) · Bỏ qua trùng: \(photoSync.skippedCount) / \(photoSync.totalCandidates)")
                            .font(.caption)
                    }
                    Toggle("📶 Chỉ sao lưu khi có Wi-Fi", isOn: $wifiOnlySync)
                    if photoSync.isSyncing {
                        Button("⏹ Dừng sao lưu", role: .destructive) { photoSync.cancel() }
                    } else {
                        Button("🚀 Bắt đầu Sao lưu Ảnh iPhone ngay") {
                            Task { await photoSync.startAutoBackup(baseUrl: activeUrl, token: authToken, wifiOnly: wifiOnlySync) }
                        }
                        .disabled(authToken.isEmpty)
                    }
                }

                Section("🎵 Âm thanh nền Native iOS") {
                    HStack {
                        Text("Trạng thái")
                        Spacer()
                        Text(audioEngine.isPlaying ? "Đang phát tắt màn hình ✅" : "Sẵn sàng (AVAudioSession)")
                            .foregroundStyle(.green)
                            .font(.footnote.bold())
                    }
                    if !audioEngine.currentTitle.isEmpty {
                        Text("Bài đang phát: \(audioEngine.currentTitle)")
                            .font(.footnote)
                    }
                }

                Section("🔐 Bảo mật & Kết nối Máy chủ") {
                    Toggle("Khóa ứng dụng bằng Face ID", isOn: $faceIdLock)
                    Toggle("Ưu tiên mạng LAN Gigabit khi ở nhà", isOn: $preferLan)
                    TextField("Tên miền HTTPS", text: $serverUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Địa chỉ LAN nội bộ", text: $lanUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("🔄 Kết nối lại máy chủ") {
                        onReconnect()
                        dismiss()
                    }
                }

                Section("Tài khoản đồng bộ") {
                    Text(username.isEmpty ? "Chưa đăng nhập" : "Đang đăng nhập: @\(username)")
                        .font(.footnote)
                }
            }
            .navigationTitle("VunguyenCloud iOS")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
