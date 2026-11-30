import AppKit
import Observation

enum SettingsTab: Hashable { case general, models, shortcuts }

/// The config file's settings, read again whenever the file changes. A bad file keeps
/// the last good settings and shows what's wrong.
@MainActor
@Observable
final class SettingsStore {
    private(set) var config = Config()
    private(set) var error: String?
    /// The Settings window's open tab.
    var selectedTab = SettingsTab.general
    /// What's set on this Mac only.
    let machine: MachineSettings

    @ObservationIgnored let fileURL: URL
    @ObservationIgnored private var stamp: [FileAttributeKey: AnyHashable]?
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var watchedURL: URL?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    nonisolated static let defaultFileURL: URL = {
        if let path = ProcessInfo.processInfo.environment["CHATTER_CONFIG_PATH"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/chatter/config.json")
    }()

    init(fileURL: URL = SettingsStore.defaultFileURL, machine: MachineSettings = MachineSettings()) {
        self.fileURL = fileURL
        self.machine = machine
        reloadIfChanged(force: true)
        watchDirectory()
        // Editors that save in place don't change the folder; catch those on return.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfChanged() }
        }
    }

    /// Creates the file if needed and opens it in the default editor.
    func open() {
        do {
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("{\n}\n".utf8).write(to: fileURL)
            }
            NSWorkspace.shared.open(fileURL)
        } catch {
            self.error = "The settings file couldn't be created at \(fileURL.path). \(error.localizedDescription)"
        }
    }

    func dismissError() { error = nil }

    /// The models you can use on this Mac.
    var models: [ModelEntry] { machine.models(in: config) }

    /// The accounts, with this Mac's base URLs.
    var accounts: [Account] { machine.accounts(in: config) }

    /// Changes the file's JSON and applies it. The change must leave a valid file: the same
    /// checks as loading run first, and a mistake is thrown without writing anything.
    /// A `nil` value removes the key, which restores its default.
    func change(_ edit: (inout [String: Any]) -> Void) throws(ConfigError) {
        var values: [String: Any] = [:]
        if let data = FileManager.default.contents(atPath: fileURL.path),
           !String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ConfigError(message: "The settings file isn't valid JSON. Fix it with Open Settings File first.")
            }
            values = object
        }
        edit(&values)
        do {
            let data = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            _ = try Config.parse(data)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (data + Data("\n".utf8)).write(to: fileURL, options: .atomic)
        } catch let error as ConfigError {
            throw error
        } catch {
            throw ConfigError(message: "The settings file couldn't be saved. \(error.localizedDescription)")
        }
        reloadIfChanged(force: true)
    }

    /// Changes the settings and saves them. Only the settings `edit` changes are written, so
    /// the rest of the file stays as you wrote it.
    func update(_ edit: (inout Config) -> Void) throws(ConfigError) {
        // Edits start from what's in the file now, even if the watcher hasn't caught up yet.
        reloadIfChanged(force: true)
        if let error { throw ConfigError(message: "\(error) Fix it with Open Settings File first.") }
        var updated = config
        edit(&updated)
        let changed = Config.settings.filter { !Self.isSame($0.write(config), $0.write(updated)) }
        guard !changed.isEmpty else { return }
        try change { values in
            for setting in changed { values[setting.key] = setting.write(updated) }
        }
    }

    private static func isSame(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (a?, b?): (a as AnyObject).isEqual(b)
        default: false
        }
    }

    func reloadIfChanged(force: Bool = false) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let current = attributes.map { [FileAttributeKey.modificationDate: $0[.modificationDate] as? AnyHashable, .size: $0[.size] as? AnyHashable].compactMapValues { $0 } }
        guard force || current != stamp else { return }
        stamp = current
        guard let data = FileManager.default.contents(atPath: fileURL.path) else {
            config = Config()
            error = nil
            return
        }
        do throws(ConfigError) {
            let loaded = try Config.parse(data)
            if loaded != config { config = loaded }
            error = nil
        } catch {
            self.error = "\(fileURL.lastPathComponent): \(error.message)"
        }
    }

    /// Saving a file usually replaces it, which changes its folder. Until the folder exists,
    /// this watches its parent, so a folder created later is noticed too.
    private func watchDirectory() {
        let directory = fileURL.deletingLastPathComponent()
        let exists = FileManager.default.fileExists(atPath: directory.path)
        let watched = exists ? directory : directory.deletingLastPathComponent()
        guard watchedURL != watched else { return }
        watcher?.cancel()
        watcher = nil
        watchedURL = nil
        let descriptor = Darwin.open(watched.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.watchDirectory()
                self?.reloadIfChanged()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
        watchedURL = watched
    }
}
