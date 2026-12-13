import Foundation
import Observation
import SwiftData

/// Un fichier de sauvegarde présent dans le dossier.
struct BackupFile: Identifiable, Equatable {
    let url: URL
    let name: String
    let date: Date
    /// Faux pour un fichier resté dans iCloud, pas encore téléchargé sur ce Mac.
    let isDownloaded: Bool
    var id: URL { url }
}

/// Sauvegardes chiffrées dans iCloud Drive (ou un dossier choisi), et restauration.
///
/// L'app est signée localement, sans compte développeur : pas de CloudKit ni de conteneur iCloud.
/// On écrit donc simplement dans « iCloud Drive/Vestora », que macOS synchronise comme tout dossier
/// d'iCloud Drive. Le chiffrement rend les archives illisibles pour qui n'a pas le mot de passe, y compris sur iCloud.
@MainActor
@Observable
final class BackupManager {
    private(set) var isWorking = false
    private(set) var lastBackupAt: Date?
    private(set) var lastError: String?
    private(set) var archives: [BackupFile] = []
    /// Un mot de passe a été enregistré dans le trousseau (on évite de lire le trousseau à chaque affichage).
    private(set) var hasPassword: Bool
    private(set) var customFolder: URL?

    var autoBackupEnabled: Bool {
        didSet {
            guard autoBackupEnabled != oldValue else { return }
            UserDefaults.standard.set(autoBackupEnabled, forKey: Self.autoKey)
        }
    }

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let preferences: AppPreferences
    @ObservationIgnored private var loop: Task<Void, Never>?

    private nonisolated static let autoKey = "backup.autoEnabled"
    private nonisolated static let lastKey = "backup.lastAt"
    private nonisolated static let fingerprintKey = "backup.lastFingerprint"
    private nonisolated static let passwordSetKey = "backup.passwordSet"
    private nonisolated static let folderKey = "backup.folder"

    init(container: ModelContainer, preferences: AppPreferences) {
        self.container = container
        self.preferences = preferences
        let defaults = UserDefaults.standard
        autoBackupEnabled = defaults.object(forKey: Self.autoKey) as? Bool ?? true
        lastBackupAt = defaults.object(forKey: Self.lastKey) as? Date
        hasPassword = defaults.bool(forKey: Self.passwordSetKey)
        customFolder = defaults.string(forKey: Self.folderKey).map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    // MARK: - Dossier

    static var iCloudDriveRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
    }

    var isICloudAvailable: Bool {
        FileManager.default.fileExists(atPath: Self.iCloudDriveRoot.path(percentEncoded: false))
    }

    var usesICloud: Bool { customFolder == nil }

    var folder: URL {
        customFolder ?? Self.iCloudDriveRoot.appending(path: "Vestora", directoryHint: .isDirectory)
    }

    var folderDisplayName: String {
        usesICloud ? "iCloud Drive › Vestora" : folder.path(percentEncoded: false)
    }

    /// `nil` : revenir à iCloud Drive.
    func setFolder(_ url: URL?) {
        customFolder = url
        if let url {
            UserDefaults.standard.set(url.path(percentEncoded: false), forKey: Self.folderKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.folderKey)
        }
        // Nouveau dossier : la prochaine sauvegarde automatique doit y écrire, même sans changement.
        UserDefaults.standard.removeObject(forKey: Self.fingerprintKey)
        refreshArchives()
    }

    func refreshArchives() {
        archives = listArchives()
    }

    private func listArchives() -> [BackupFile] {
        let folder = self.folder
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        else { return [] }
        return names.compactMap { fileName -> BackupFile? in
            guard let name = BackupNaming.archiveName(fromFileName: fileName),
                  let date = BackupNaming.date(fromFileName: fileName) else { return nil }
            return BackupFile(url: folder.appending(path: fileName), name: name, date: date,
                              isDownloaded: !fileName.hasPrefix("."))
        }
        .sorted { $0.date > $1.date }
    }

    // MARK: - Mot de passe

    /// Les archives déjà écrites gardent l'ancien mot de passe.
    @discardableResult
    func setPassword(_ password: String) -> Bool {
        guard !password.isEmpty, Keychain.save(password, account: Keychain.Account.backupPassword, trimming: false)
        else {
            lastError = "Impossible d'enregistrer le mot de passe dans le trousseau."
            return false
        }
        hasPassword = true
        lastError = nil
        UserDefaults.standard.set(true, forKey: Self.passwordSetKey)
        return true
    }

    // MARK: - Sauvegarde

    /// Une vérification au lancement (après 30 s), puis toutes les heures.
    func start() {
        refreshArchives()
        loop?.cancel()
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            while !Task.isCancelled {
                await self?.backupIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Sauvegarde automatique : au plus une par jour, et seulement si les données ont changé.
    func backupIfDue() async {
        guard autoBackupEnabled, hasPassword, !isWorking else { return }
        if let lastBackupAt, Calendar.current.isDateInToday(lastBackupAt) { return }
        guard let payload = try? BackupSnapshot.make(from: container.mainContext) else { return }
        guard payload.fingerprint != UserDefaults.standard.string(forKey: Self.fingerprintKey) else { return }
        await write(payload, note: nil, password: nil)
    }

    /// Sauvegarde immédiate, même si rien n'a changé.
    @discardableResult
    func backupNow() async -> Bool {
        guard !isWorking else { return false }
        do {
            let payload = try BackupSnapshot.make(from: container.mainContext)
            return await write(payload, note: nil, password: nil)
        } catch {
            lastError = "Lecture des données impossible : \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func write(_ payload: BackupPayload, note: String?, password override: String?) async -> Bool {
        guard let password = override ?? Keychain.read(Keychain.Account.backupPassword) else {
            hasPassword = false
            UserDefaults.standard.set(false, forKey: Self.passwordSetKey)
            lastError = "Choisis d'abord un mot de passe de sauvegarde."
            return false
        }
        if usesICloud, !isICloudAvailable {
            lastError = "iCloud Drive n'est pas activé sur ce Mac. Active-le dans Réglages Système, ou choisis un autre dossier."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        let folder = self.folder
        do {
            try await Task.detached(priority: .utility) {
                let data = try BackupArchive.seal(payload, password: password)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appending(path: BackupNaming.fileName(for: payload.createdAt, note: note))
                try data.write(to: url, options: .atomic)
            }.value
        } catch {
            lastError = "Sauvegarde impossible : \(error.localizedDescription)"
            return false
        }
        lastBackupAt = payload.createdAt
        lastError = nil
        let defaults = UserDefaults.standard
        defaults.set(payload.createdAt, forKey: Self.lastKey)
        defaults.set(payload.fingerprint, forKey: Self.fingerprintKey)
        rotate()
        refreshArchives()
        return true
    }

    /// Garde les 30 sauvegardes les plus récentes ; les autres vont à la corbeille.
    /// Seuls les fichiers nommés par Vestora sont concernés.
    private func rotate() {
        let files = listArchives()
        for url in BackupRotation.filesToDelete(files.map { (id: $0.url, date: $0.date) }) {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Restauration

    /// Lit une archive. Sans mot de passe fourni, essaie celui du trousseau.
    /// Rend aussi le mot de passe qui a ouvert l'archive.
    func openArchive(at url: URL, password: String?) async throws -> (payload: BackupPayload, password: String) {
        let stored = password == nil ? Keychain.read(Keychain.Account.backupPassword) : nil
        guard let password = password ?? stored, !password.isEmpty else { throw BackupError.emptyPassword }
        let payload = try await Task.detached(priority: .userInitiated) {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            // Un fichier iCloud non téléchargé l'est à la lecture.
            let data = try Data(contentsOf: url)
            return try BackupArchive.open(data, password: password)
        }.value
        return (payload, password)
    }

    enum RestoreError: LocalizedError {
        case busy
        case safetyBackupFailed(String?)

        var errorDescription: String? {
            switch self {
            case .busy:
                "Une sauvegarde est en cours, réessaie dans un instant."
            case .safetyBackupFailed(let reason):
                "Restauration annulée : la copie de sécurité des données actuelles a échoué."
                    + (reason.map { " \($0)" } ?? "")
            }
        }
    }

    /// Remplace toutes les données par celles de l'archive, après une copie de sécurité des données actuelles
    /// (« avant restauration »), chiffrée avec le mot de passe enregistré ou, à défaut, celui de l'archive.
    func restore(_ payload: BackupPayload, includeSettings: Bool, archivePassword: String,
                 keepArchivePassword: Bool) async throws {
        guard !isWorking else { throw RestoreError.busy }
        let context = container.mainContext
        let current = try BackupSnapshot.make(from: context)
        let hasData = !current.grants.isEmpty || !current.sales.isEmpty || !current.taxProfiles.isEmpty
        if hasData {
            let safetyPassword = Keychain.read(Keychain.Account.backupPassword) ?? archivePassword
            guard await write(current, note: "avant restauration", password: safetyPassword) else {
                throw RestoreError.safetyBackupFailed(lastError)
            }
        }

        try BackupSnapshot.replaceAll(in: context, with: payload)
        if includeSettings {
            BackupSnapshot.applySettings(payload.settings)
            preferences.reload()
            NotificationCenter.default.post(name: TrackedStock.didRestoreNotification, object: nil)
        }
        if keepArchivePassword {
            setPassword(archivePassword)
        }
        // Les données restaurées sont déjà dans une archive : pas de sauvegarde automatique inutile.
        if let restored = try? BackupSnapshot.make(from: context) {
            UserDefaults.standard.set(restored.fingerprint, forKey: Self.fingerprintKey)
        }
        lastError = nil
    }
}
