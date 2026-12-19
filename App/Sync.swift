import Foundation
import SwiftUI
import HanziKit

/// Keeps the same notebook on every device signed in to the same iCloud
/// account. Each device writes only its own copy, so two devices never edit
/// one file. A device reads every copy and merges marks by id, which is
/// idempotent: nothing is removed and repeating a sync changes nothing.
@Observable @MainActor final class NotebookSync {
    enum Status: Equatable {
        case off, unavailable, syncing, synced(Date), failed
    }

    nonisolated static let container = "iCloud.town.vapor.hanzi"
    private(set) var status = Status.off
    private(set) var devices = 0
    @ObservationIgnored private var lastWritten: Data?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "sync.icloud") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "sync.icloud")
            status = newValue ? status : .off
        }
    }

    private static var device: String {
        if let id = UserDefaults.standard.string(forKey: "sync.device") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "sync.device")
        return id
    }

    /// Sync shortly after a change, coalescing a burst of ratings.
    func soon(_ model: ReaderModel) {
        pending?.cancel()
        pending = Task { [weak self, weak model] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, let model else { return }
            await self.sync(model)
        }
    }

    func sync(_ model: ReaderModel) async {
        guard enabled, !ReaderModel.rehearsal, model.progressIntact, !running else {
            if !enabled { status = .off }
            return
        }
        running = true
        defer { running = false }
        status = .syncing
        let name = model.directory.lastPathComponent
        let device = Self.device
        guard let folder = await Self.folder(for: name) else {
            status = .unavailable
            return
        }
        do {
            let copies = try await Self.read(folder, except: device)
            devices = copies.count + 1
            var merged = model.notebook
            for copy in copies {
                // Skip one unreadable copy instead of stopping every device.
                if let next = try? merged.merging(copy) { merged = next }
            }
            if merged.marks.count > model.notebook.marks.count { try model.adopt(merged) }
            let data = try model.notebook.backup()
            if data != lastWritten {
                try await Self.write(data, to: folder.appendingPathComponent(device + ".json"))
                lastWritten = data
            }
            status = .synced(.now)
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

    /// Read every other device's copy that is already downloaded. Ask iCloud
    /// to download the rest; the next sync picks them up.
    private nonisolated static func read(_ folder: URL, except device: String) async throws -> [Data] {
        try await Task.detached {
            let manager = FileManager.default
            let keys: [URLResourceKey] = [.ubiquitousItemDownloadingStatusKey]
            var copies = [Data]()
            for entry in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) {
                var url = entry
                var name = entry.lastPathComponent
                if name.hasPrefix("."), name.hasSuffix(".icloud") {
                    name = String(name.dropFirst().dropLast(7))
                    url = folder.appendingPathComponent(name)
                }
                guard name.hasSuffix(".json"), name != device + ".json" else { continue }
                let status = try? url.resourceValues(forKeys: Set(keys)).ubiquitousItemDownloadingStatus
                guard status == nil || status == .current, manager.fileExists(atPath: url.path) else {
                    try? manager.startDownloadingUbiquitousItem(at: url)
                    continue
                }
                var failure: NSError?
                var data: Data?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { readable in
                    data = try? Data(contentsOf: readable, options: .mappedIfSafe)
                }
                if let data, data.count < 24 * 1024 * 1024 { copies.append(data) }
            }
            return copies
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
        case .unavailable:
            "Sign in to iCloud with iCloud Drive turned on for Hanzi to share this notebook with your iPhone and iPad."
        case .syncing:
            "Syncing…"
        case .synced(let date):
            "Shared with every device on your iCloud account" + (devices > 1 ? " (\(devices) so far)" : "") +
                ". Last synced " + date.formatted(date: .omitted, time: .shortened) + "."
        case .failed:
            "Couldn’t reach iCloud this time. Your notebook on this device is safe and will sync later."
        }
    }
}
