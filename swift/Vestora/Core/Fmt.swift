import Foundation

/// Formats d'affichage, en français.
enum Fmt {
    static let locale = Locale(identifier: "fr_FR")

    // MARK: - Montants et quantités

    // `eur`, `usdAmount` et `qty` sont masqués en mode masqué (montants personnels, nombres d'actions).
    // `eurPublic`, `usd` et `number` ne le sont jamais : cours, taux, seuils et barèmes publics.

    /// Montant personnel en euros : « 12 345,67 € », ou « •••• € » en mode masqué.
    static func eur(_ value: Decimal) -> String {
        eur(value, masked: PrivacyMode.shared.isMasked)
    }

    static func eur(_ value: Decimal, masked: Bool) -> String {
        masked ? "\(PrivacyMode.mask) €" : eurPublic(value)
    }

    /// Valeur publique en euros (cours d'une action, seuil fiscal) : jamais masquée.
    static func eurPublic(_ value: Decimal) -> String {
        value.formatted(.currency(code: "EUR").locale(locale))
    }

    /// Cours en dollars : jamais masqué.
    static func usd(_ value: Decimal) -> String {
        value.formatted(.currency(code: "USD").locale(locale))
    }

    /// Montant personnel en dollars (frais, produit d'une vente) : masqué en mode masqué.
    static func usdAmount(_ value: Decimal) -> String {
        usdAmount(value, masked: PrivacyMode.shared.isMasked)
    }

    static func usdAmount(_ value: Decimal, masked: Bool) -> String {
        masked ? "\(PrivacyMode.mask) $" : usd(value)
    }

    /// Nombre d'actions : masqué en mode masqué.
    static func qty(_ value: Decimal) -> String {
        qty(value, masked: PrivacyMode.shared.isMasked)
    }

    static func qty(_ value: Decimal, masked: Bool) -> String {
        masked ? PrivacyMode.mask : number(value)
    }

    /// Nombre sans unité, jamais masqué (ratio d'un split, nombre de parts).
    static func number(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).locale(locale))
    }

    static func rate(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(4...6)).locale(locale))
    }

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }

    /// « 21:20 » aujourd'hui, « 3 nov. 21:20 » sinon.
    static func moment(_ date: Date, now: Date = .now) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) {
            return date.formatted(.dateTime.hour().minute().locale(locale))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale))
    }

    /// « 15 mars 2021 ».
    static func longDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(locale))
    }

    /// Part en pourcentage, sans décimale : « 35 % ».
    static func share(_ ratio: Decimal) -> String {
        ratio.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Taux en pourcentage, jusqu'à 2 décimales : « 17,2 % ».
    static func pct(_ ratio: Decimal) -> String {
        ratio.formatted(.percent.precision(.fractionLength(0...2)).locale(locale))
    }

    /// Écart relatif en pourcentage, signé : « +0,12 % ».
    static func percent(_ ratio: Decimal) -> String {
        // Arrondi au centième de pourcent d'abord, pour afficher « 0,00 % » et non « −0,00 % ».
        var input = ratio
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, 4, .plain)
        return rounded.formatted(
            .percent.precision(.fractionLength(2)).sign(strategy: .always(includingZero: false)).locale(locale)
        )
    }
}
