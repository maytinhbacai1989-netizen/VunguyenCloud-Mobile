import Foundation
import Photos
import Network
import UIKit

@MainActor
final class PhotoSyncManager: ObservableObject {
    @Published var isSyncing = false
    @Published var statusText = "Sẵn sàng tự động sao lưu Kho Ảnh iPhone lên VunguyenCloud"
    @Published var progress: Double = 0
    @Published var uploadedCount = 0
    @Published var skippedCount = 0
    @Published var totalCandidates = 0
    @Published var isWifiConnected = true

    private let monitor = NWPathMonitor()
    private var cancelled = false
    private let chunkBytes = 8 * 1024 * 1024 // 8 MB chunks for 4K video over HTTPS

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.isWifiConnected = path.usesInterfaceType(.wifi)
            }
        }
        monitor.start(queue: DispatchQueue(label: "vn.vustudio.netmon"))
    }

    func cancel() {
        cancelled = true
        statusText = "Đang dừng sao lưu..."
    }

    func startAutoBackup(baseUrl: String, token: String, wifiOnly: Bool) async {
        guard !isSyncing else { return }
        guard !token.isEmpty else {
            statusText = "⚠️ Vui lòng đăng nhập VunguyenCloud ở tab NAS trước."
            return
        }
        if wifiOnly && !isWifiConnected {
            statusText = "📶 Đang dùng 4G/5G — Đã tạm hoãn để tiết kiệm dung lượng (chỉ chạy khi có Wi-Fi)."
            return
        }

        let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard auth == .authorized || auth == .limited else {
            statusText = "❌ Chưa cấp quyền đọc Kho Ảnh. Vào Cài đặt iPhone → VunguyenCloud → Ảnh."
            return
        }

        isSyncing = true
        cancelled = false
        uploadedCount = 0
        skippedCount = 0
        progress = 0
        statusText = "Đang quét ảnh & video trên iPhone..."

        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let fetchResult = PHAsset.fetchAssets(with: opts)
        var assets: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image || asset.mediaType == .video {
                assets.append(asset)
            }
        }

        totalCandidates = assets.count
        if assets.isEmpty {
            statusText = "Không tìm thấy ảnh/video nào trên iPhone."
            isSyncing = false
            return
        }

        let cleanBase = baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        for (idx, asset) in assets.enumerated() {
            if cancelled { break }
            if wifiOnly && !isWifiConnected {
                statusText = "📶 Mất Wi-Fi — Đã tạm dừng an toàn (đã lưu \(uploadedCount) tệp mới)."
                break
            }

            let resources = PHAssetResource.assetResources(for: asset)
            guard let res = resources.first(where: { $0.type == .photo || $0.type == .video || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo }) ?? resources.first else {
                continue
            }

            let fname = res.originalFilename
            let fsize = (res.value(forKey: "fileSize") as? Int64) ?? 0
            let modMs = Int64((asset.creationDate?.timeIntervalSince1970 ?? Date().timeIntervalSince1970) * 1000)

            // Ask server if this exact asset already exists on Drive D:\
            if await checkAlreadySynced(baseUrl: cleanBase, token: token, name: fname, size: fsize, lastModMs: modMs) {
                skippedCount += 1
                progress = Double(idx + 1) / Double(assets.count)
                continue
            }

            statusText = "⬆ Đang sao lưu (\(idx + 1)/\(assets.count)): \(fname)"
            if let tempUrl = await exportResourceToTemp(res) {
                let ok = await uploadChunked(fileUrl: tempUrl, filename: fname, lastModMs: modMs, baseUrl: cleanBase, token: token)
                try? FileManager.default.removeItem(at: tempUrl)
                if ok { uploadedCount += 1 }
            }
            progress = Double(idx + 1) / Double(assets.count)
        }

        if !cancelled {
            statusText = "✅ Hoàn tất! Đã tải mới \(uploadedCount) tệp · Bỏ qua \(skippedCount) tệp đã có sẵn trên NAS."
        }
        isSyncing = false
    }

    private func checkAlreadySynced(baseUrl: String, token: String, name: String, size: Int64, lastModMs: Int64) async -> Bool {
        guard let url = URL(string: "\(baseUrl)/api/photos/sync-check") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "files": [["name": name, "size": size, "last_modified_ms": lastModMs]]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let missing = json["missing_indices"] as? [Int] else {
            return false
        }
        return missing.isEmpty
    }

    private func exportResourceToTemp(_ resource: PHAssetResource) async -> URL? {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vc_\(UUID().uuidString)_\(resource.originalFilename)")
        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = true
        return await withCheckedContinuation { cont in
            PHAssetResourceManager.default().writeData(for: resource, toFile: tmp, options: opts) { err in
                if err == nil { cont.resume(returning: tmp) }
                else { cont.resume(returning: nil) }
            }
        }
    }

    private func uploadChunked(fileUrl: URL, filename: String, lastModMs: Int64, baseUrl: String, token: String) async -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: fileUrl),
              let attrs = try? FileManager.default.attributesOfItem(atPath: fileUrl.path),
              let totalSize = attrs[.size] as? Int64, totalSize > 0 else {
            return false
        }
        defer { try? fh.close() }

        let totalChunks = max(1, Int(ceil(Double(totalSize) / Double(chunkBytes))))
        let uploadId = "ios_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6))"
        guard let endpoint = URL(string: "\(baseUrl)/api/photos/upload-chunk") else { return false }

        for cIdx in 0..<totalChunks {
            if cancelled { return false }
            let chunkData = fh.readData(ofLength: chunkBytes)
            let boundary = "Boundary-\(UUID().uuidString)"
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

            var body = Data()
            func addField(_ name: String, _ value: String) {
                body.append("--\(boundary)\r\n".data(using: .utf8)!)
                body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
                body.append("\(value)\r\n".data(using: .utf8)!)
            }
            addField("upload_id", uploadId)
            addField("filename", filename)
            addField("chunk_index", "\(cIdx)")
            addField("total_chunks", "\(totalChunks)")
            addField("total_size", "\(totalSize)")
            addField("last_modified_ms", "\(lastModMs)")
            addField("device_name", UIDevice.current.name)

            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"chunk\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
            body.append(chunkData)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

            guard let (_, resp) = try? await URLSession.shared.upload(for: req, from: body),
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return false
            }
        }
        return true
    }
}
