//
//  Migration.swift
//  Petit Cal
//

import Foundation

/// Brings over the settings from ItsycalPlus, the app's name before 1.3.
/// macOS keeps them by bundle identifier, which changed with the name.
enum Migration {
    private static let oldIdentifier = "io.github.novizxc.ItsycalPlus"
    private static let doneKey = "MigratedFromItsycalPlus"

    static func run() {
        let defaults = UserDefaults.standard
        guard let identifier = Bundle.main.bundleIdentifier, !defaults.bool(forKey: doneKey) else { return }
        let settings = defaults.persistentDomain(forName: identifier) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: oldIdentifier) ?? [:] where settings[key] == nil {
            defaults.set(value, forKey: key)
        }
        // The user's own sound for every hour.
        let files = FileManager.default
        if let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let folder = support.appending(path: identifier, directoryHint: .isDirectory)
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            // Does nothing if there's no old sound or there's already a new one.
            try? files.copyItem(at: support.appending(path: "\(oldIdentifier)/beep.mp3"), to: folder.appending(path: "beep.mp3"))
        }
        defaults.set(true, forKey: doneKey)
    }
}
