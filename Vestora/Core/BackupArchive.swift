import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Erreurs de lecture ou d'écriture d'une archive.
enum BackupError: LocalizedError, Equatable {
    case notAnArchive
    case newerFormat
    case wrongPasswordOrDamaged
    case unreadableContent
    case keyDerivationFailed
    case emptyPassword

    var errorDescription: String? {
        switch self {
        case .notAnArchive:
            "Ce fichier n'est pas une sauvegarde Vestora."
        case .newerFormat:
            "Cette sauvegarde vient d'une version plus récente de Vestora."
        case .wrongPasswordOrDamaged:
            "Mot de passe incorrect, ou fichier endommagé."
        case .unreadableContent:
            "Le contenu de la sauvegarde est illisible."
        case .keyDerivationFailed:
            "Impossible de préparer la clé de chiffrement."
        case .emptyPassword:
            "Le mot de passe est vide."
        }
    }
}

/// Fichier de sauvegarde chiffré.
///
/// Structure : en-tête en clair (`VESTORA`, version, algorithme de dérivation, nombre d'itérations, sel),
/// puis le contenu JSON compressé (LZFSE) et chiffré en AES-256-GCM.
/// La clé est dérivée du mot de passe par PBKDF2-HMAC-SHA256. L'en-tête est authentifié avec le contenu :
/// toute modification du fichier, comme un mauvais mot de passe, fait échouer l'ouverture.
enum BackupArchive {
    static let fileExtension = "vestora"
    /// Recommandation OWASP pour PBKDF2-HMAC-SHA256.
    static let defaultIterations: UInt32 = 600_000

    private static let magic = Data("VESTORA".utf8)
    private static let containerVersion: UInt8 = 1
    private static let kdfPBKDF2SHA256: UInt8 = 1
    private static let saltLength = 16
    private static let headerLength = 7 + 1 + 1 + 4 + 16
    /// Bornes du nombre d'itérations lu dans un fichier (un fichier forgé ne doit pas bloquer l'app).
    private static let iterationRange: ClosedRange<UInt32> = 1_000...10_000_000

    /// Le fichier commence-t-il par l'en-tête d'une sauvegarde Vestora ?
    static func isArchive(_ data: Data) -> Bool {
        data.count > headerLength && data.prefix(magic.count) == magic
    }

    static func seal(_ payload: BackupPayload, password: String,
                     iterations: UInt32 = defaultIterations) throws -> Data {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        let json = try JSONEncoder().encode(payload)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data

        var salt = Data(count: saltLength)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!) }
        guard status == errSecSuccess else { throw BackupError.keyDerivationFailed }

        var header = magic
        header.append(containerVersion)
        header.append(kdfPBKDF2SHA256)
        withUnsafeBytes(of: iterations.bigEndian) { header.append(contentsOf: $0) }
        header.append(salt)

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let sealed = try AES.GCM.seal(compressed, using: key, authenticating: header)
        guard let combined = sealed.combined else { throw BackupError.unreadableContent }
        return header + combined
    }

    static func open(_ data: Data, password: String) throws -> BackupPayload {
        guard !password.isEmpty else { throw BackupError.emptyPassword }
        guard isArchive(data) else { throw BackupError.notAnArchive }
        let bytes = [UInt8](data)
        var index = magic.count
        let version = bytes[index]; index += 1
        let kdf = bytes[index]; index += 1
        guard version == containerVersion, kdf == kdfPBKDF2SHA256 else { throw BackupError.newerFormat }
        let iterations = bytes[index..<index + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        index += 4
        guard iterationRange.contains(iterations) else { throw BackupError.notAnArchive }
        let salt = Data(bytes[index..<index + saltLength])
        index += saltLength
        let header = Data(bytes[0..<index])

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let compressed: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(bytes[index...]))
            compressed = try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw BackupError.wrongPasswordOrDamaged
        }

        let payload: BackupPayload
        do {
            let json = try (compressed as NSData).decompressed(using: .lzfse) as Data
            payload = try JSONDecoder().decode(BackupPayload.self, from: json)
        } catch {
            throw BackupError.unreadableContent
        }
        guard payload.formatVersion <= BackupPayload.currentVersion else { throw BackupError.newerFormat }
        return payload
    }

    /// PBKDF2-HMAC-SHA256, clé de 256 bits. Le mot de passe est normalisé (NFC) :
    /// un « é » tapé sur un autre clavier donne la même clé.
    static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let passwordBytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = passwordBytes.withUnsafeBufferPointer { passwordPointer in
            salt.withUnsafeBytes { saltPointer in
                passwordPointer.withMemoryRebound(to: CChar.self) { passwordChars in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordChars.baseAddress, passwordBytes.count,
                        saltPointer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        &derived, derived.count
                    )
                }
            }
        }
        guard Int(status) == kCCSuccess else { throw BackupError.keyDerivationFailed }
        return SymmetricKey(data: derived)
    }
}

/// Noms des fichiers de sauvegarde : « Vestora 2026-11-04 15-30-12.vestora »,
/// éventuellement suivis d'une mention (« avant restauration »).
enum BackupNaming {
    static let prefix = "Vestora "

    private static func formatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }

    static func fileName(for date: Date, note: String? = nil, timeZone: TimeZone = .current) -> String {
        var name = prefix + formatter(timeZone: timeZone).string(from: date)
        if let note, !note.isEmpty { name += " " + note }
        return name + "." + BackupArchive.fileExtension
    }

    /// Date lue dans le nom, ou `nil` si ce n'est pas un fichier de sauvegarde Vestora.
    /// Accepte aussi le nom d'un fichier resté dans iCloud (« .Vestora ….vestora.icloud »).
    static func date(fromFileName fileName: String, timeZone: TimeZone = .current) -> Date? {
        let name = archiveName(fromFileName: fileName)
        guard let name, name.hasPrefix(prefix) else { return nil }
        let stamp = name.dropFirst(prefix.count).prefix(19)
        guard stamp.count == 19 else { return nil }
        return formatter(timeZone: timeZone).date(from: String(stamp))
    }

    /// Nom réel d'une archive, y compris pour un fichier non téléchargé d'iCloud Drive.
    static func archiveName(fromFileName fileName: String) -> String? {
        let suffix = "." + BackupArchive.fileExtension
        if fileName.hasSuffix(suffix), !fileName.hasPrefix(".") { return fileName }
        let cloudSuffix = suffix + ".icloud"
        if fileName.hasPrefix("."), fileName.hasSuffix(cloudSuffix) {
            return String(fileName.dropFirst().dropLast(".icloud".count))
        }
        return nil
    }
}

/// Rotation : on garde les sauvegardes les plus récentes.
enum BackupRotation {
    static let keepCount = 30

    /// Fichiers à supprimer, du plus ancien au plus récent.
    static func filesToDelete<ID>(_ files: [(id: ID, date: Date)], keep: Int = keepCount) -> [ID] {
        guard files.count > keep else { return [] }
        let newestFirst = files.sorted { $0.date > $1.date }
        return newestFirst.dropFirst(keep).reversed().map(\.id)
    }
}
