import Foundation
import Testing

/// Montants fictifs, mise en page des documents d'impots.gouv.fr.
@Suite("Revenus du foyer")
struct IncomeDeclarationTests {
    let rules2024 = TaxRules.defaults(for: 2024)

    let declarationText = """
    Déclaration des revenus 2024 (2042 / 2042 C / 2042 RICI)
    Nombre d’enfants non mariés de moins de 18 ans (nés du 1.1.2006 au 31.12.2024) ou
    handicapés quel que soit l’âge . . . . . . . . . . . F 2
    Traitements, salaires
    1AJ Salaires - Déclarant 1 : 80000
    1BJ Salaires - Déclarant 2 : 10000
    Salaires, gains d'actionnariat salarié
    1TT Gains de levée d'option à compter du 28/09/2012 - Déclarant 1 : 20000
    1TZ Gain d'acquisition d'actions gratuites à compter du 08/08/2015 : 150000
    1WZ Abattement de 50% sur actions attribuées à compter du 01/01/2018 : 150000
    2TS Autres revenus distribués et assimilés (12,8 % ou option) : 10000
    2TR Produits de placement à revenu fixe sans abattement : 2000
    2BH RCM déjà soumis aux prélèvements sociaux avec CSG déductible : 1000
    2CK Crédit d'impôt prélèvement forfaitaire déjà versé : 100
    3VG Plus-value sans application d'abattement : 50000
    7UD Dons aux personnes en difficulté : 200
    7GA Frais de garde - 1er enfant de moins de 6 ans : 4000
    7GB Frais de garde - 2ème enfant de moins de 6 ans : 2000
    8HV RAS sur salaires et pensions - Déclarant 1 : 9000
    Avance de 60 % de réductions et crédits d'impôt versée en début d'année sur votre compte bancaire :
    Déclarant 1 : 700 / Déclarant 2 : 650
    Informations connues de l'administration avant modifications éventuelles par le déclarant
    1AJ) Salaires - Déclarant 1
    12345678900000 - EMPLOYEUR : 80000 euros
    """

    @Test func lectureDeLaDeclaration() {
        let result = DeclarationImport.parse(declarationText)
        #expect(result.boxes.map(\.code) == ["1AJ", "1BJ", "2TS", "2TR", "2BH", "2CK", "7UD", "7GA", "7GB", "8HV"])
        #expect(result.skippedShareBoxes.map(\.code) == ["1TT", "1TZ", "1WZ", "3VG"])
        #expect(result.boxes.first?.amount == 80_000)
        #expect(result.advanceReceived == 1_350)
        #expect(result.children == 2)
    }

    @Test func ceQueDonnentLesCases() {
        let boxes = DeclarationImport.parse(declarationText).boxes
        let summary = DeclarationSummary.compute(boxes: boxes, rules: rules2024)
        #expect(summary.salary1Deduction == 8_000)
        #expect(summary.salary2Deduction == 1_000)
        #expect(summary.netTaxableIncome == 81_000)
        #expect(summary.flatIncome == 12_000)
        #expect(summary.socialBase == 11_000)
        #expect(summary.childcare == [4_000, 2_000])
        #expect(summary.withholding == 9_000)
        // Abattement minimum et plafond.
        #expect(DeclarationSummary.salaryDeduction(3_000, rules: rules2024) == 495)
        #expect(DeclarationSummary.salaryDeduction(300, rules: rules2024) == 300)
        #expect(DeclarationSummary.salaryDeduction(200_000, rules: rules2024) == 14_171)
    }

    @Test func avisEstimeAvecLesCases() {
        let summary = DeclarationSummary.compute(boxes: DeclarationImport.parse(declarationText).boxes, rules: rules2024)
        let household = Household(declaration: summary, parts: 3, isCouple: true, children: 2, advanceReceived: 1_350)
        // Vente : 320 000 € de gain d'acquisition, 50 000 € de plus-value.
        let sales = [SoldShares(quantity: 1_000, vestValueEUR: 320, salePriceEUR: 370)]
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2024)

        // La part au-delà de 300 000 € (20 000 €) profite de l'abattement de 10 % avec le salaire :
        // 10 % de 100 000 € = 10 000 €, dont 8 000 € déjà pris sur le salaire.
        #expect(result.salaryDeductionOnGain == 2_000)
        #expect(result.taxableAcquisitionGain == 168_000)

        let notice = TaxEngine.notice(for: result, household: household, rules: rules2024)
        #expect(notice.taxableIncome == 249_000)
        #expect(notice.reductionsUsed == 150)                 // 75 % de 200 €
        #expect(notice.flatTax == 7_936)                      // 12,8 % de 50 000 + 12 000
        #expect(notice.credits == 2_850)                      // garde : 50 % de 3 500 + 2 000, et 2CK (100)
        #expect(notice.withholdingPaid == 9_000)
        #expect(notice.advances == 1_350)
        // Prélèvements sociaux : 17,2 % sur 300 000 + 50 000 + 11 000, 9,7 % + 10 % sur 20 000.
        #expect(abs(notice.socialCharges - (Decimal(361_000) * dec("0.172") + 20_000 * dec("0.197"))) < dec("0.01"))
        // RFR : revenu imposable + abattement de 50 % + revenus à 12,8 %.
        // Comparaison avec tolérance, comme les prélèvements sociaux : avec le SDK macOS 27, `==` a renvoyé
        // faux entre deux Decimal affichés tous deux 461 000 (représentations internes différentes).
        #expect(abs(notice.referenceIncome - 461_000) < dec("0.01"))
    }

    @Test func lissageDeLaCEHR() {
        var household = Household(netTaxableIncome: 0, parts: 2, isCouple: true)
        // Sans historique : 3 % de 300 000 €.
        #expect(TaxEngine.cehr(rfr: 800_000, household: household, rules: rules2024) == 9_000)
        // Revenus habituels de 150 000 € : base lissée 150 000 + 650 000 / 2 = 475 000 € < 500 000 €.
        household.priorReferenceIncomes = [140_000, 160_000]
        #expect(TaxEngine.cehr(rfr: 800_000, household: household, rules: rules2024) == 0)
    }

    @Test func lectureDeLAvis() {
        let text = """
        Impôt et prélèvements sociaux sur les revenus de 2024
        Revenu imposable...............................................                 249000
        Impôt sur les revenus soumis au barème 14                                *        58000
        Total des réductions d'impôt 20..........................              -       150
        Impôt proportionnel................................................     +        7936
        Total de l'impôt sur le revenu net...........................                 62186
        Total des prélèvements sociaux nets................                          66032
        TOTAL DE VOTRE IMPOSITION NETTE RESTANT A PAYER                               120000
        Revenu fiscal de référence 25..............................                 461000
        """
        let reference = NoticeImport.parse(text)
        #expect(reference.taxableIncome == 249_000)
        #expect(reference.progressiveTax == 58_000)
        #expect(reference.reductions == 150)
        #expect(reference.flatTax == 7_936)
        #expect(reference.netIncomeTax == 62_186)
        #expect(reference.socialCharges == 66_032)
        #expect(reference.totalDue == 120_000)
        #expect(reference.referenceIncome == 461_000)
    }
}

@Suite("Barème officiel")
struct OfficialBaremeTests {
    @Test func lectureDeLaPageServicePublic() {
        let html = """
        <p>Le barème est fixé par la loi de finances pour 2026.</p>
        <table><caption><span>Tableau - Barème progressif applicable aux revenus de 2025</span></caption>
        <tbody><tr><td><p>Jusqu'à <span class="sp-prix">11&nbsp;600&nbsp;€</span></p></td><td><span>0&nbsp;%</span></td></tr>
        <tr><td><p>De <span>11&nbsp;601&nbsp;€</span> à&nbsp; <span>29&nbsp;579&nbsp;€</span></p></td><td><span>11&nbsp;%</span></td></tr>
        <tr><td><p>De&nbsp;<span>29&nbsp;580&nbsp;€</span> à &nbsp;<span>84&nbsp;577&nbsp;€</span></p></td><td><span>30&nbsp;%</span></td></tr>
        <tr><td><p>De&nbsp;<span>84&nbsp;578&nbsp;€</span> à <span>181&nbsp;917&nbsp;€</span></p></td><td><span>41&nbsp;%</span></td></tr>
        <tr><td><p>Plus de <span>181&nbsp;917&nbsp;€</span></p></td><td><span>45&nbsp;%</span></td></tr></tbody></table>
        """
        let result = OfficialBareme.parse(html: html)
        #expect(result?.year == 2025)
        #expect(result?.brackets == TaxRules.defaults(for: 2025).brackets)
    }
}
