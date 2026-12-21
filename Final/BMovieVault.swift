//
//  BMovieVault.swift
//  Final
//
//  MY B-MOVIE VAULT：本機作品收藏（不需要帳號或雲端）。
//
//  檔案生命週期：
//  - 所有收藏檔案放在 Application Support/BMovieVault/，與 tmp（匯出暫存）與 Caches 完全分開，
//    系統清除快取或 VideoAudioExporter 清理舊匯出檔時都不會誤刪收藏。
//  - 收藏時「複製」匯出影片，不搬移暫存檔，回放頁仍可繼續使用原檔。
//  - 紀錄只保存檔名（相對路徑），App 更新導致沙盒路徑改變也不會失效。
//  - 新增採全有或全無：任何檔案寫入或索引存檔失敗都會回滾，不會留下無效紀錄。
//  - 刪除時先更新索引，再刪除對應檔案；啟動時會移除影片遺失的紀錄與沒有紀錄引用的孤兒檔。
//

import Foundation
import Observation
import UIKit

// MARK: - 資料模型

nonisolated struct VaultEntry: Codable, Identifiable, Hashable, Sendable {
    /// 唯一識別碼（同時是檔名前綴）
    let id: UUID
    /// 電影片名
    var title: String
    /// 海報標語
    var tagline: String
    /// 使用的迷因風格（MemeStyle.rawValue）
    let styleRawValue: String
    /// 創作日期
    let createdAt: Date
    /// 影片檔名（位於片庫資料夾）
    let videoFileName: String
    /// 電影海報檔名
    let posterFileName: String
    /// 片庫列表縮圖檔名
    let thumbnailFileName: String

    var allFileNames: [String] { [videoFileName, posterFileName, thumbnailFileName] }
}

extension VaultEntry {
    var style: MemeStyle? { MemeStyle(rawValue: styleRawValue) }
}

/// 索引檔格式（含版本號，方便日後遷移）。
nonisolated private struct VaultIndex: Codable, Sendable {
    var version = 1
    var entries: [VaultEntry]
}

enum VaultError: LocalizedError {
    case sourceVideoMissing
    case posterEncodingFailed
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .sourceVideoMissing: "匯出的影片檔已經不見了，請回到回放頁重新匯出一次。"
        case .posterEncodingFailed: "海報圖片轉檔失敗。"
        case .storageUnavailable: "無法存取 App 的儲存空間。"
        }
    }
}

// MARK: - 檔案操作（背景執行）

nonisolated private enum VaultFiles {
    static let indexFileName = "vault.json"

    static func directory() throws -> URL {
        let fileManager = FileManager.default
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw VaultError.storageUnavailable
        }
        let directory = support.appendingPathComponent("BMovieVault", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    /// 只接受單純檔名，避免 "../" 之類的路徑跳出片庫資料夾。
    static func url(for fileName: String, in directory: URL) -> URL? {
        guard !fileName.isEmpty,
              !fileName.contains("/"),
              !fileName.hasPrefix(".") else { return nil }
        return directory.appendingPathComponent(fileName, isDirectory: false)
    }

    static func readIndex(in directory: URL) -> [VaultEntry] {
        let url = directory.appendingPathComponent(indexFileName)
        guard let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try JSONDecoder().decode(VaultIndex.self, from: data).entries
        } catch {
            // 索引損毀時保留原檔備份，不刪除任何影片，避免誤刪收藏。
            let backup = directory.appendingPathComponent("vault-corrupted-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            print("片庫索引讀取失敗，已備份：\(error.localizedDescription)")
            return []
        }
    }

    static func writeIndex(_ entries: [VaultEntry], in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(VaultIndex(entries: entries))
        // atomic：先寫暫存檔再替換，存到一半當機也不會毀掉索引
        try data.write(to: directory.appendingPathComponent(indexFileName), options: [.atomic])
    }

    /// 寫入一筆收藏的三個檔案；任一步失敗會清掉這次已寫入的檔案後再拋出錯誤。
    static func writeFiles(
        for entry: VaultEntry,
        sourceVideo: URL,
        posterData: Data,
        thumbnailData: Data,
        in directory: URL
    ) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sourceVideo.path) else {
            throw VaultError.sourceVideoMissing
        }
        guard let videoURL = url(for: entry.videoFileName, in: directory),
              let posterURL = url(for: entry.posterFileName, in: directory),
              let thumbURL = url(for: entry.thumbnailFileName, in: directory) else {
            throw VaultError.storageUnavailable
        }

        var written: [URL] = []
        do {
            try fileManager.copyItem(at: sourceVideo, to: videoURL)
            written.append(videoURL)
            try posterData.write(to: posterURL, options: [.atomic])
            written.append(posterURL)
            try thumbnailData.write(to: thumbURL, options: [.atomic])
            written.append(thumbURL)
        } catch {
            for url in written {
                try? fileManager.removeItem(at: url)
            }
            throw error
        }
    }

    static func removeFiles(_ fileNames: [String], in directory: URL) {
        for name in fileNames {
            guard let url = url(for: name, in: directory) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 刪除片庫資料夾中沒有任何紀錄引用的檔案（例如新增到一半被中斷留下的檔案）。
    /// 只處理片庫自己命名格式的檔案（UUID 開頭），索引與索引備份都不會被刪。
    static func removeOrphans(referenced: Set<String>, in directory: URL) {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files {
            let name = file.lastPathComponent
            guard !referenced.contains(name),
                  UUID(uuidString: String(name.prefix(36))) != nil else { continue }
            try? fileManager.removeItem(at: file)
        }
    }
}

// MARK: - 片庫

@MainActor
@Observable
final class VaultStore {
    /// 依創作日期由新到舊
    private(set) var entries: [VaultEntry] = []
    private(set) var hasLoaded = false

    private var directory: URL?
    @ObservationIgnored private let thumbnailCache = NSCache<NSString, UIImage>()

    /// 讀取索引並做一次自我修復。
    func load() async {
        guard !hasLoaded else { return }
        let result: (URL, [VaultEntry])? = await Task.detached(priority: .utility) {
            guard let directory = try? VaultFiles.directory() else { return nil }
            let stored = VaultFiles.readIndex(in: directory)
            // 影片檔遺失的紀錄視為無效：移除紀錄並清掉殘留的海報與縮圖
            let valid = stored.filter { entry in
                guard let url = VaultFiles.url(for: entry.videoFileName, in: directory) else { return false }
                return FileManager.default.fileExists(atPath: url.path)
            }
            if valid.count != stored.count {
                let invalid = stored.filter { !valid.contains($0) }
                invalid.forEach { VaultFiles.removeFiles($0.allFileNames, in: directory) }
                try? VaultFiles.writeIndex(valid, in: directory)
            }
            VaultFiles.removeOrphans(referenced: Set(valid.flatMap(\.allFileNames)), in: directory)
            return (directory, valid)
        }.value

        if let (directory, loaded) = result {
            self.directory = directory
            entries = loaded.sorted { $0.createdAt > $1.createdAt }
        }
        hasLoaded = true
    }

    /// 新增收藏。只有影片、海報、縮圖與索引全部成功寫入才會出現在片庫。
    @discardableResult
    func add(title: String, tagline: String, style: MemeStyle, videoURL: URL, poster: UIImage) async throws -> VaultEntry {
        await load()
        let directory = try resolvedDirectory()

        guard let posterData = poster.pngData() else { throw VaultError.posterEncodingFailed }
        let thumbnail = MoviePosterRenderer.thumbnail(from: poster)
        guard let thumbnailData = thumbnail.jpegData(compressionQuality: 0.85) else { throw VaultError.posterEncodingFailed }

        let id = UUID()
        let videoExtension = videoURL.pathExtension.isEmpty ? "mp4" : videoURL.pathExtension.lowercased()
        let entry = VaultEntry(
            id: id,
            title: title,
            tagline: tagline,
            styleRawValue: style.rawValue,
            createdAt: Date(),
            videoFileName: "\(id.uuidString).\(videoExtension)",
            posterFileName: "\(id.uuidString)-poster.png",
            thumbnailFileName: "\(id.uuidString)-thumb.jpg"
        )

        // 檔案複製在背景執行，避免大影片卡住畫面
        try await Task.detached(priority: .userInitiated) {
            try VaultFiles.writeFiles(
                for: entry,
                sourceVideo: videoURL,
                posterData: posterData,
                thumbnailData: thumbnailData,
                in: directory
            )
        }.value

        let updated = [entry] + entries
        do {
            try VaultFiles.writeIndex(updated, in: directory)
        } catch {
            // 索引存不進去：回滾檔案，不留下孤兒
            VaultFiles.removeFiles(entry.allFileNames, in: directory)
            throw error
        }
        entries = updated
        return entry
    }

    /// 刪除收藏：先更新索引，成功後才刪除對應檔案。
    func delete(_ entry: VaultEntry) throws {
        let directory = try resolvedDirectory()
        let remaining = entries.filter { $0.id != entry.id }
        try VaultFiles.writeIndex(remaining, in: directory)
        entries = remaining
        thumbnailCache.removeObject(forKey: entry.thumbnailFileName as NSString)
        VaultFiles.removeFiles(entry.allFileNames, in: directory)
    }

    // MARK: 檔案位置

    func videoURL(for entry: VaultEntry) -> URL? {
        fileURL(entry.videoFileName)
    }

    func posterURL(for entry: VaultEntry) -> URL? {
        fileURL(entry.posterFileName)
    }

    func thumbnail(for entry: VaultEntry) -> UIImage? {
        let key = entry.thumbnailFileName as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let image = fileURL(entry.thumbnailFileName).flatMap({ UIImage(contentsOfFile: $0.path) }) else { return nil }
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    func poster(for entry: VaultEntry) -> UIImage? {
        fileURL(entry.posterFileName).flatMap { UIImage(contentsOfFile: $0.path) }
    }

    private func fileURL(_ name: String) -> URL? {
        guard let directory else { return nil }
        return VaultFiles.url(for: name, in: directory)
    }

    private func resolvedDirectory() throws -> URL {
        if let directory { return directory }
        let resolved = try VaultFiles.directory()
        directory = resolved
        return resolved
    }
}
