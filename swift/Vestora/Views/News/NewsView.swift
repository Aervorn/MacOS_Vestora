import AppKit
import SwiftUI

/// Articles publics sur l'action suivie, en français et en anglais.
struct NewsView: View {
    @Environment(NewsStore.self) private var news

    private enum LanguageFilter: String, CaseIterable, Identifiable {
        case all, french, english
        var id: Self { self }
        var label: String {
            switch self {
            case .all: "Tout"
            case .french: "Français"
            case .english: "Anglais"
            }
        }
    }

    @AppStorage("news.hidePaywalled") private var hidePaywalled = true
    /// Ancienneté maximale des articles, en jours (0 : sans limite). Réglable dans les Réglages.
    @AppStorage(NewsView.maxAgeKey) private var maxAgeDays = NewsView.defaultMaxAge

    nonisolated static let maxAgeKey = "news.maxAgeDays"
    nonisolated static let defaultMaxAge = 30
    struct AgeChoice: Identifiable, Sendable {
        var days: Int
        var label: String
        var id: Int { days }
    }

    nonisolated static let maxAgeChoices: [AgeChoice] = [
        AgeChoice(days: 3, label: "3 jours"), AgeChoice(days: 7, label: "1 semaine"),
        AgeChoice(days: 14, label: "2 semaines"), AgeChoice(days: 30, label: "1 mois"),
        AgeChoice(days: 90, label: "3 mois"), AgeChoice(days: 180, label: "6 mois"),
        AgeChoice(days: 365, label: "1 an"), AgeChoice(days: 0, label: "Sans limite"),
    ]

    nonisolated static func maxAgeLabel(_ days: Int) -> String {
        maxAgeChoices.first { $0.days == days }?.label ?? "\(days) jours"
    }

    @State private var language: LanguageFilter = .all
    @State private var search = ""

    private var visible: [NewsItem] {
        let oldest = maxAgeDays > 0 ? Calendar.current.date(byAdding: .day, value: -maxAgeDays, to: .now) : nil
        return news.items.filter { item in
            if let oldest {
                // Article sans date : écarté quand une limite est fixée.
                guard let date = item.date, date >= oldest else { return false }
            }
            if hidePaywalled, Paywall.isPaywalled(item) { return false }
            switch language {
            case .all: break
            case .french: if item.language != .french { return false }
            case .english: if item.language != .english { return false }
            }
            guard !search.isEmpty else { return true }
            return item.title.localizedCaseInsensitiveContains(search)
                || item.source.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        ForEach(LanguageFilter.allCases) { filter in
                            Button {
                                language = filter
                            } label: {
                                Text(filter.label)
                                    .font(.callout.weight(filter == language ? .semibold : .regular))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .foregroundStyle(filter == language ? Color.white : Color.primary)
                                    .background(filter == language ? Color.accentColor : Color.secondary.opacity(0.12),
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Toggle("Masquer les sources payantes", isOn: $hidePaywalled)
                        .toggleStyle(.checkbox)
                    Spacer()
                    Text(maxAgeDays > 0 ? "Ancienneté maximale : \(NewsView.maxAgeLabel(maxAgeDays))" : "Toutes les dates")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Réglable dans les Réglages")
                    if let lastUpdate = news.lastUpdate {
                        Text("Mis à jour à \(Fmt.moment(lastUpdate))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !news.errors.isEmpty {
                    Label(news.errors.joined(separator: "\n"), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }

                if visible.isEmpty {
                    Text(news.isLoading ? "Lecture des actualités…" : "Aucun article.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                }

                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(visible) { item in
                        ArticleRow(item: item)
                    }
                }

                Text("Articles issus de flux publics (Yahoo Finance, Google Actualités, dont Zonebourse). Certaines sources limitent la lecture gratuite : un article peut demander un abonnement même s'il n'est pas filtré.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Actualités")
        .searchable(text: $search, prompt: "Rechercher un article")
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await news.refresh() }
                } label: {
                    Label("Actualiser", systemImage: "arrow.clockwise")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(news.isLoading)
            }
        }
        .task { await news.refreshIfNeeded() }
    }
}

private struct ArticleRow: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(item.link)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(item.language.rawValue)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((item.language == .french ? Color.blue : Color.purple).opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(item.language == .french ? Color.blue : Color.purple)
                    Text(item.source)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    if Paywall.isPaywalled(item) {
                        Label("payant", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    if let date = item.date {
                        Text(date.formatted(.relative(presentation: .named).locale(Fmt.locale)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(Fmt.moment(date, now: .distantPast))
                    }
                }
                Text(item.title)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                if !item.summary.isEmpty {
                    Text(item.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(hovering ? 1 : 0.7),
                        in: RoundedRectangle(cornerRadius: 12))
            // Bordure bleue discrète, plus marquée au survol
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.blue.opacity(hovering ? 0.7 : 0.4), lineWidth: hovering ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(item.link.absoluteString)
    }
}
