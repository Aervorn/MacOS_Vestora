import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Archive de sauvegarde Vestora (`.vestora`).
    static var vestoraBackup: UTType {
        UTType(filenameExtension: BackupArchive.fileExtension, conformingTo: .data) ?? .data
    }
}

private extension Date {
    var fullMoment: String {
        formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Fmt.locale))
    }
}

/// Carte « Sauvegarde » des Réglages.
struct BackupCard: View {
    @Environment(BackupManager.self) private var backup
    @Environment(AppPreferences.self) private var preferences
    @State private var editingPassword = false
    @State private var restoring: RestoreTarget?

    private struct RestoreTarget: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        PanelCard("Sauvegarde", systemImage: "lock.icloud") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Emplacement") {
                    Text(backup.folderDisplayName)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                HStack {
                    Button {
                        try? FileManager.default.createDirectory(at: backup.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(backup.folder)
                    } label: {
                        Label("Afficher dans le Finder", systemImage: "folder").labelStyle(.titleAndIcon)
                    }
                    Button("Changer…", action: chooseFolder)
                    if !backup.usesICloud {
                        Button("Revenir à iCloud Drive") { backup.setFolder(nil) }
                    }
                }
                if backup.usesICloud, !backup.isICloudAvailable {
                    Label("iCloud Drive n'est pas activé sur ce Mac.", systemImage: "exclamationmark.icloud")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }

                Divider()

                LabeledContent("Mot de passe") {
                    HStack {
                        Text(backup.hasPassword ? "dans le trousseau" : "non défini")
                            .foregroundStyle(backup.hasPassword ? Color.secondary : Color.orange)
                        Button(backup.hasPassword ? "Modifier…" : "Choisir…") { editingPassword = true }
                    }
                }
                Toggle("Sauvegarde automatique quotidienne", isOn: Binding(
                    get: { backup.autoBackupEnabled },
                    set: { backup.autoBackupEnabled = $0 }
                ))
                .disabled(!backup.hasPassword)
                LabeledContent("Dernière sauvegarde") {
                    Text(backup.lastBackupAt.map { Fmt.moment($0) } ?? "aucune")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Archives dans le dossier") {
                    Text("\(backup.archives.count)").foregroundStyle(.secondary)
                }

                if preferences.demoMode {
                    Label("Indisponible en mode démonstration.", systemImage: "theatermasks")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                HStack {
                    Button {
                        Task { await backup.backupNow() }
                    } label: {
                        Label("Sauvegarder maintenant", systemImage: "arrow.up.doc").labelStyle(.titleAndIcon)
                    }
                    .disabled(!backup.hasPassword || backup.isWorking || preferences.demoMode)
                    Button(action: chooseArchive) {
                        Label("Restaurer…", systemImage: "clock.arrow.circlepath").labelStyle(.titleAndIcon)
                    }
                    .disabled(backup.isWorking || preferences.demoMode)
                    if backup.isWorking {
                        ProgressView().controlSize(.small)
                    }
                }
                if let error = backup.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Archives chiffrées (AES-256) avec ton mot de passe : illisibles sans lui, y compris sur iCloud. Une sauvegarde par jour au plus, seulement si les données ont changé ; les 30 plus récentes sont gardées. Les réglages sont inclus, pas la clé Twelve Data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { backup.refreshArchives() }
        .sheet(isPresented: $editingPassword) {
            BackupPasswordSheet()
        }
        .sheet(item: $restoring) { target in
            RestoreBackupSheet(url: target.url)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choisir"
        panel.message = "Dossier des sauvegardes Vestora"
        panel.directoryURL = backup.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        backup.setFolder(url)
    }

    private func chooseArchive() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.vestoraBackup]
        panel.prompt = "Ouvrir"
        panel.message = "Sauvegarde à restaurer"
        panel.directoryURL = backup.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        restoring = RestoreTarget(url: url)
    }
}

/// Choix ou changement du mot de passe des sauvegardes.
struct BackupPasswordSheet: View {
    @Environment(BackupManager.self) private var backup
    @State private var password = ""
    @State private var confirmation = ""

    private static let minimumLength = 8
    private var isValid: Bool { password.count >= Self.minimumLength && password == confirmation }

    var body: some View {
        FormSheet(
            title: backup.hasPassword ? "Nouveau mot de passe des sauvegardes" : "Mot de passe des sauvegardes",
            canSave: isValid,
            sensitive: false,
            onSave: save
        ) {
            SecureField("Mot de passe", text: $password, prompt: Text("au moins \(Self.minimumLength) caractères"))
            SecureField("Confirmation", text: $confirmation)
            if !confirmation.isEmpty, password != confirmation {
                Text("Les deux saisies diffèrent.").foregroundStyle(.red).font(.callout)
            }
            Section {
                Text("Note-le dans ton gestionnaire de mots de passe : sans lui, aucune sauvegarde ne peut être restaurée, même par toi sur un autre Mac. Il est aussi rangé dans le trousseau de ce Mac pour les sauvegardes automatiques.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if backup.hasPassword {
                    Text("Les archives déjà enregistrées restent protégées par l'ancien mot de passe. Une nouvelle sauvegarde est faite tout de suite avec le nouveau.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func save() {
        guard backup.setPassword(password) else { return }
        Task { await backup.backupNow() }
    }
}

/// Aperçu puis restauration d'une archive.
struct RestoreBackupSheet: View {
    let url: URL

    @Environment(BackupManager.self) private var backup
    @Environment(\.dismiss) private var dismiss
    @State private var payload: BackupPayload?
    @State private var archivePassword = ""
    @State private var passwordInput = ""
    @State private var needsPassword = false
    @State private var loading = true
    @State private var restoring = false
    @State private var error: String?
    @State private var includeSettings = true
    @State private var keepPassword = true
    /// Lu à l'ouverture : la restauration peut enregistrer un mot de passe.
    @State private var hadPassword = true

    var body: some View {
        VStack(spacing: 0) {
            Text("Restaurer une sauvegarde")
                .font(.headline)
                .padding(.top, 16)
            Form {
                Section {
                    LabeledContent("Fichier", value: url.lastPathComponent)
                }
                if loading {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Déchiffrement…").foregroundStyle(.secondary)
                    }
                } else if let payload {
                    contentSection(payload)
                } else if needsPassword {
                    Section {
                        SecureField("Mot de passe de la sauvegarde", text: $passwordInput)
                            .onSubmit { Task { await load(password: passwordInput) } }
                    }
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if restoring {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(restoring)
                if let payload {
                    Button("Remplacer mes données", role: .destructive) {
                        Task { await restore(payload) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(restoring)
                } else if needsPassword {
                    Button("Ouvrir") {
                        Task { await load(password: passwordInput) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(passwordInput.isEmpty || loading)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 500, minHeight: 380)
        .task {
            hadPassword = backup.hasPassword
            await load(password: nil)
        }
    }

    @ViewBuilder
    private func contentSection(_ payload: BackupPayload) -> some View {
        let summary = payload.summary
        Section("Contenu") {
            LabeledContent("Créée le", value: payload.createdAt.fullMoment)
            if !payload.appVersion.isEmpty {
                LabeledContent("Version de Vestora", value: payload.appVersion)
            }
            LabeledContent("Attributions", value: "\(summary.grants)")
            LabeledContent("Lots", value: "\(summary.lots)")
            LabeledContent("Ventes", value: "\(summary.sales)")
            LabeledContent("Années fiscales",
                           value: summary.taxYears.isEmpty ? "aucune" : summary.taxYears.map(String.init).joined(separator: ", "))
        }
        Section {
            Toggle("Restaurer aussi les réglages", isOn: $includeSettings)
                .disabled(summary.settings == 0)
            if !hadPassword {
                Toggle("Utiliser ce mot de passe pour les prochaines sauvegardes", isOn: $keepPassword)
            }
            Text("Toutes les données actuelles seront remplacées. Elles sont d'abord enregistrées dans une sauvegarde « avant restauration », dans le dossier des sauvegardes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load(password: String?) async {
        loading = true
        defer { loading = false }
        do {
            let opened = try await backup.openArchive(at: url, password: password)
            payload = opened.payload
            archivePassword = opened.password
            error = nil
        } catch BackupError.wrongPasswordOrDamaged where password == nil, BackupError.emptyPassword where password == nil {
            // Le mot de passe du trousseau ne convient pas (ou il n'y en a pas) : on le demande.
            needsPassword = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func restore(_ payload: BackupPayload) async {
        restoring = true
        defer { restoring = false }
        do {
            try await backup.restore(payload, includeSettings: includeSettings, archivePassword: archivePassword,
                                     keepArchivePassword: !hadPassword && keepPassword)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
