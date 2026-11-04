import Foundation
import Testing

@Suite("Import des cours de vesting")
struct VestPriceImporterTests {
    @Test func lectureAvecEnTeteEtSource() {
        let text = """
        Date de vesting;Cours ($);Source
        15/03/2025;123,45;Relevé de l'ancien broker
        15/06/2021;41,234;Relevé de l'ancien broker (412,34 $ avant split)

        15/06/2025;156,78;Relevé du broker
        """
        let result = VestPriceImporter.parse(text)
        #expect(result.warnings.isEmpty)
        #expect(result.prices.map(\.date) == [day(2021, 6, 15), day(2025, 3, 15), day(2025, 6, 15)])
        #expect(result.prices.map(\.priceUSD) == [dec("41.234"), dec("123.45"), dec("156.78")])
    }

    @Test func coursIllisible() {
        let result = VestPriceImporter.parse("15/03/2025;n/a\n15/06/2025;156,78\n")
        #expect(result.prices.count == 1)
        #expect(result.warnings.count == 1)
    }

    @Test func dateEnDoubleAvecCoursDifferents() {
        let result = VestPriceImporter.parse("15/03/2025;123,45\n15/03/2025;125\n")
        #expect(result.prices == [VestPrice(date: day(2025, 3, 15), priceUSD: 125)])
        #expect(result.warnings.count == 1)
    }
}
