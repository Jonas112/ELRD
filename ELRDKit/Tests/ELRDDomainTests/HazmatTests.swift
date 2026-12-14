import Foundation
import Testing
@testable import ELRDDomain

@Suite("Gefahrgut (Schritt 168)")
struct HazmatTests {
    private let core = HazmatCatalog.combined(custom: [], replacesCore: false)

    @Test func parsesHazardNumbers() throws {
        #expect(HazardNumber("33")?.description == "33")
        #expect(HazardNumber(" x 423 ")?.description == "X423")
        #expect(HazardNumber("x423")?.reactsWithWater == true)
        #expect(HazardNumber("1") == nil)
        #expect(HazardNumber("12") == nil, "erste Ziffer 2–9")
        #expect(HazardNumber("3333") == nil)
        #expect(HazardNumber("3a") == nil)
    }

    @Test func decodesDigits() throws {
        let toxicGas = try #require(HazardNumber("268"))
        #expect(toxicGas.hazards == [.gas, .toxic, .corrosive])
        #expect(toxicGas.isToxicGas)
        #expect(toxicGas.meaning == "giftiges Gas, ätzend")
        let petrol = try #require(HazardNumber("33"))
        #expect(petrol.isIntensified)
        #expect(petrol.meaning.contains("leicht entzündbar"))
        // Ohne Sonderfall aus den Ziffern zusammengesetzt.
        let generic = try #require(HazardNumber("368"))
        #expect(generic.meaning == "entzündbar (Flüssigkeit, Dampf oder Gas); außerdem giftig oder ansteckungsgefährlich, ätzend")
        #expect(try #require(HazardNumber("X886")).meaning.hasPrefix("reagiert gefährlich mit Wasser; "))
        #expect(try #require(HazardNumber("90")).hazards == [.miscellaneous], "9 an erster Stelle = Klasse 9")
        #expect(try #require(HazardNumber("539")).isViolentReaction)
    }

    @Test func coreListIsConsistent() {
        let numbers = HazmatCoreList.substances.map(\.unNumber)
        #expect(Set(numbers).count == numbers.count, "keine doppelten UN-Nummern")
        for substance in HazmatCoreList.substances {
            #expect((1...3600).contains(substance.unNumber))
            for number in substance.hazardNumbers {
                #expect(HazardNumber(number) != nil, "\(substance.unText): \(number)")
            }
        }
        #expect(core.substance(un: 1203)?.name == "Benzin (Ottokraftstoff)")
        #expect(core.search("diesel").first?.unNumber == 1202)
        #expect(core.search("120").map(\.unNumber).starts(with: [1202, 1203]))
    }

    @Test func distancesAreStaged() {
        let settings = HazmatSettings()
        let diesel = HazmatAssessment(unNumber: 1202, hazardNumber: HazardNumber("30"), catalog: core, settings: settings)
        #expect(diesel.escalations.isEmpty)
        #expect(diesel.dangerZoneMeters == 50 && diesel.cordonMeters == 100)

        let chlorine = HazmatAssessment(unNumber: 1017, hazardNumber: nil, catalog: core, settings: settings)
        #expect(chlorine.hazardNumber?.description == "265", "eindeutige Nummer aus der Liste")
        #expect(chlorine.escalations == [.toxicGas])
        #expect(chlorine.dangerZoneMeters == 100 && chlorine.cordonMeters == 200)

        let propane = HazmatAssessment(unNumber: 1978, hazardNumber: HazardNumber("23"), catalog: core, settings: settings)
        #expect(propane.escalations == [.flammableGas])

        let unknown = HazmatAssessment(unNumber: nil, hazardNumber: nil, catalog: core, settings: settings)
        #expect(unknown.escalations == [.unknown])
        #expect(unknown.title == "Gefahrgut, Stoff unbekannt")

        let explosive = HazmatAssessment(unNumber: 81, hazardNumber: nil, catalog: core, settings: settings)
        #expect(explosive.escalations == [.explosive])
        #expect(explosive.title == "UN 0081 – Explosivstoff")

        let notListed = HazmatAssessment(unNumber: 2999, hazardNumber: HazardNumber("80"), catalog: core, settings: settings)
        #expect(notListed.escalations.isEmpty, "Gefahrnummer bekannt, Stoff nicht")
        #expect(notListed.title == "UN 2999 – Stoff nicht in der Liste")

        var custom = settings
        custom.escalatedCordonMeters = 500
        #expect(HazmatAssessment(unNumber: 1017, hazardNumber: nil, catalog: core, settings: custom).cordonMeters == 500)
    }

    @Test func textsNameDistancesAndWater() throws {
        let sodium = HazmatAssessment(unNumber: 1428, hazardNumber: HazardNumber("X423"), catalog: core, settings: HazmatSettings())
        #expect(sodium.journalText.hasPrefix("Gefahrgut: UN 1428 – Natrium\nGefahrnummer X423: reagiert gefährlich mit Wasser; "))
        #expect(sodium.journalText.contains("Gefahrenbereich 50 m, Absperrbereich 100 m"))
        #expect(sodium.advice.contains { $0.hasPrefix("„X“") })
        #expect(sodium.hazardLine == "Gefahrgut UN 1428 – Natrium (Gefahrnummer X423)")
    }

    @Test func parsesCSV() {
        let csv = """
        UN;Name;Gefahrnummer;Klasse;Hinweis
        1203;Super E5;33;3;Tankstelle Nord
        "1017";"Chlor (Schwimmbad)";265;2
        abc;kaputt
        UN 1830,Schwefelsäure 96 %,80/88,8
        """
        let result = HazmatCatalog.parseCSV(csv)
        #expect(result.substances.map(\.unNumber) == [1203, 1017, 1830])
        #expect(result.substances[0].note == "Tankstelle Nord")
        #expect(result.substances[2].hazardNumbers == ["80", "88"])
        #expect(result.skippedLines == [4])
        let catalog = HazmatCatalog.combined(custom: result.substances, replacesCore: false)
        #expect(catalog.substance(un: 1203)?.name == "Super E5", "eigene Einträge haben Vorrang")
        #expect(catalog.substance(un: 1202) != nil)
        #expect(HazmatCatalog.combined(custom: result.substances, replacesCore: true).substances.count == 3)
    }

    @Test func settingsDecodeWithDefaults() throws {
        let partial = try JSONDecoder().decode(HazmatSettings.self, from: Data(#"{"cordonMeters": 150}"#.utf8))
        #expect(partial.cordonMeters == 150)
        #expect(partial.dangerZoneMeters == 50)
        #expect(partial.escalatedCordonMeters == 200)
        #expect(HazmatSubstance.parseUN("un 1203") == 1203)
        #expect(HazmatSubstance.parseUN("12034") == nil)
    }
}

@Suite("Warntafel lesen (Schritt 168)")
struct HazardPlateReadingTests {
    @Test func readsBothNumbers() {
        let plate = HazardPlateReading.parse(["33", "1203"])
        #expect(plate.hazard?.description == "33")
        #expect(plate.un == 1203)
        let water = HazardPlateReading.parse(["X 423\n1428"])
        #expect(water.hazard?.description == "X423")
        #expect(water.un == 1428)
    }

    @Test func ignoresNoise() {
        let reading = HazardPlateReading.parse(["Spedition 24h", "ABC-12", "UN1830", "80"])
        #expect(reading.un == 1830)
        #expect(reading.hazard?.description == "80", "„24H“ und „12“ sind keine Gefahrnummern")
        #expect(HazardPlateReading.parse(["Hallo"]).un == nil)
    }
}
