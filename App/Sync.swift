import Foundation
import SwiftUI
import HanziKit

/// Keeps the same notebook on every device signed in to the same iCloud
/// account. Each device writes only its own copy, so two devices never edit
/// one file. A device reads every copy and merges marks by id, which is
/// idempotent: nothing is removed and repeating a sync changes nothing.
@Observable @MainActor final class NotebookSync {
    enum Status: Equatable {
        case off, local, unavailable, syncing, result(SyncResult, Date), failed
    }

    nonisolated static let container = "iCloud.town.vapor.hanzi"
    private(set) var status = Status.off
    private(set) var devices = 0
    var waitingForTransfer: Bool {
        switch status {
        case .result(.uploading, _), .result(.downloading, _): true
        default: false
        }
    }
    @ObservationIgnored private var lastWritten = [String: Data]()
    @ObservationIgnored private var again = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "sync.icloud") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "sync.icloud")
            if !newValue {
                pending?.cancel()
                lastWritten.removeAll()
                status = .off
            }
        }
    }

    /// A per-install id that is not part of device backups, so a phone
    /// restored from another keeps a copy of its own.
    private static func device(in root: URL) -> String {
        var file = root.appendingPathComponent("sync-device")
        if let text = try? String(contentsOf: file, encoding: .utf8), UUID(uuidString: text) != nil { return text }
        let id = UUID().uuidString
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? id.write(to: file, atomically: true, encoding: .utf8)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
        return id
    }

    /// Sync shortly after a change, coalescing a burst of ratings.
    func soon(_ model: ReaderModel) {
        guard enabled, !ReaderModel.rehearsal else { return }
        if running { again = true } else { status = .local }
        pending?.cancel()
        pending = Task { [weak self, weak model] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, let model else { return }
            await self.sync(model)
        }
    }

    func sync(_ model: ReaderModel) async {
        guard enabled, !ReaderModel.rehearsal, model.progressIntact else {
            if !enabled { status = .off }
            return
        }
        // A change during a running sync is picked up right after it.
        guard !running else { again = true; return }
        running = true
        defer {
            running = false
            if !enabled { status = .off }
        }
        repeat {
            again = false
            await pass(model)
        } while again && enabled && model.progressIntact
    }

    private func pass(_ model: ReaderModel) async {
        status = .syncing
        // A profile switch while iCloud is busy must not mix two notebooks.
        let directory = model.directory
        let name = directory.lastPathComponent
        let device = Self.device(in: model.root)
        guard let folder = await Self.folder(for: name) else {
            status = .unavailable
            return
        }
        do {
            guard enabled else { return }
            let snapshot = try await Self.read(folder, except: device)
            guard enabled, model.directory == directory, model.progressIntact else { again = true; return }
            devices = snapshot.copies.count + 1
            var merged = model.notebook
            var unreadable = snapshot.unreadable
            for copy in snapshot.copies {
                // Skip one unreadable copy instead of stopping every device.
                guard let adds = try? merged.adds(copy) else { unreadable = true; continue }
                guard adds else { continue }
                if let next = try? merged.merging(copy) { merged = next } else { unreadable = true }
            }
            if merged.marks.count > model.notebook.marks.count { try model.adopt(merged) }
            let data = try model.notebook.backup()
            let url = folder.appendingPathComponent(device + ".json")
            if data != lastWritten[name] || !snapshot.hasCurrentDevice {
                try await Self.write(data, to: url)
                lastWritten[name] = data
            }
            let uploaded = try await Self.uploaded(url)
            guard enabled, model.directory == directory, model.progressIntact else { again = true; return }
            status = .result(SyncResult(unreadable: unreadable, downloads: snapshot.pending,
                                        uploaded: uploaded), .now)
        } catch {
            status = .failed
        }
    }

    private nonisolated static func folder(for notebook: String) async -> URL? {
        await Task.detached {
            guard let base = FileManager.default.url(forUbiquityContainerIdentifier: container) else { return nil }
            let folder = base.appendingPathComponent("Documents/Notebooks/" + notebook, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }.value
    }

    private struct Snapshot: Sendable {
        var copies = [Data]()
        var pending = 0
        var unreadable = false
        var hasCurrentDevice = false
    }

    private nonisolated static func uploaded(_ url: URL) async throws -> Bool {
        try await Task.detached {
            let values = try url.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey,
                                                          .ubiquitousItemUploadingErrorKey])
            if let error = values.ubiquitousItemUploadingError { throw error }
            return values.ubiquitousItemIsUploaded == true
        }.value
    }

    /// Read every other device's copy that is already downloaded. Ask iCloud
    /// to download the rest; the next sync picks them up.
    private nonisolated static func read(_ folder: URL, except device: String) async throws -> Snapshot {
        try await Task.detached {
            let manager = FileManager.default
            let keys: [URLResourceKey] = [.ubiquitousItemDownloadingStatusKey]
            var result = Snapshot()
            for entry in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) {
                var url = entry
                var name = entry.lastPathComponent
                if name.hasPrefix("."), name.hasSuffix(".icloud") {
                    name = String(name.dropFirst().dropLast(7))
                    url = folder.appendingPathComponent(name)
                }
                guard name.hasSuffix(".json") else { continue }
                if name == device + ".json" {
                    result.hasCurrentDevice = true
                    continue
                }
                let status = try? url.resourceValues(forKeys: Set(keys)).ubiquitousItemDownloadingStatus
                guard status == nil || status == .current, manager.fileExists(atPath: url.path) else {
                    result.pending += 1
                    do { try manager.startDownloadingUbiquitousItem(at: url) }
                    catch { result.unreadable = true }
                    continue
                }
                var failure: NSError?
                var data: Data?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { readable in
                    data = try? Data(contentsOf: readable, options: .mappedIfSafe)
                }
                if failure == nil, let data, data.count < 24 * 1024 * 1024 { result.copies.append(data) }
                else { result.unreadable = true }
            }
            return result
        }.value
    }

    private nonisolated static func write(_ data: Data, to url: URL) async throws {
        try await Task.detached {
            var failure: NSError?
            var problem: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { writable in
                do { try data.write(to: writable, options: .atomic) } catch { problem = error }
            }
            if let error = failure ?? problem { throw error }
        }.value
    }
}

struct SyncSection: View {
    @Environment(ReaderModel.self) private var model
    @State private var enabled = true

    var body: some View {
        let sync = model.sync
        VStack(alignment: .leading, spacing: 10) {
            Label("iCloud", systemImage: "icloud").font(.book(21))
            Text(model.profile == nil ? "Guest notebook" : "Signed-in notebook")
                .font(.subheadline.weight(.medium))
            Text("Use the same iCloud account and the same notebook on both devices.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
            Toggle("Keep this notebook in sync", isOn: $enabled).tint(.jade)
                .accessibilityIdentifier("sync.toggle")
            Text(description(sync.status, devices: sync.devices)).font(.footnote).foregroundStyle(Color.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            if enabled {
                Button {
                    Task { await sync.sync(model) }
                } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath").frame(minHeight: 44) }
                    .disabled(sync.status == .syncing)
                    .foregroundStyle(Color.jade)
            }
        }
        .onAppear { enabled = sync.enabled }
        .onChange(of: enabled) { _, on in
            sync.enabled = on
            if on { Task { await sync.sync(model) } }
        }
    }

    private func description(_ status: NotebookSync.Status, devices: Int) -> String {
        switch status {
        case .off:
            "Readings, bookmarks and review dates stay on this device. Export a copy below to move them."
        case .local:
            "Saved on this device. Waiting for iCloud."
        case .unavailable:
            "Sign in to iCloud with iCloud Drive turned on for Hanzi to share this notebook with your iPhone and iPad."
        case .syncing:
            "Syncing…"
        case .result(.incomplete, _):
            "Saved on this device. One or more iCloud copies couldn’t be read. Try syncing again."
        case .result(.downloading(let count), _):
            "Saved on this device. Waiting to download \(count) more \(count == 1 ? "copy" : "copies") from iCloud."
        case .result(.uploading, _):
            "Saved on this device. Upload to iCloud pending."
        case .result(.upToDate, let date):
            "iCloud upload confirmed. " + (devices > 1 ? "\(devices) device copies found. " : "") +
                "Last read at " + date.formatted(date: .omitted, time: .shortened) + "."
        case .failed:
            "Couldn’t finish syncing with iCloud this time. Your notebook on this device is safe and will sync later."
        }
    }
}
