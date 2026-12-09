import Foundation
import Testing
@testable import ELRDDomain

@Suite("Sichtschutz (Schritt 157)")
struct PrivacyShieldPolicyTests {
    private let missionID = MissionID()

    private func patient(firstName: String = "", lastName: String = "", birthDate: Date? = nil) -> Patient {
        Patient(
            missionID: missionID,
            metadata: .new(by: Fixture.author, at: Fixture.start),
            number: 1,
            firstName: firstName,
            lastName: lastName,
            birthDate: birthDate
        )
    }

    @Test func appSwitcherFollowsSetting() {
        #expect(PrivacyShieldPolicy.coversAppSwitcher(enabled: true))
        #expect(!PrivacyShieldPolicy.coversAppSwitcher(enabled: false))
    }

    @Test func screenshotWarningOnlyWithPersonalData() {
        let anonymous = patient()
        let blank = patient(firstName: "  ", lastName: "\n")
        let named = patient(lastName: "Muster")
        let born = patient(birthDate: Fixture.start)

        #expect(!PrivacyShieldPolicy.warnsAfterScreenshot(enabled: true, missionAnonymized: false, patients: []))
        #expect(!PrivacyShieldPolicy.warnsAfterScreenshot(enabled: true, missionAnonymized: false, patients: [anonymous, blank]))
        #expect(PrivacyShieldPolicy.warnsAfterScreenshot(enabled: true, missionAnonymized: false, patients: [anonymous, named]))
        #expect(PrivacyShieldPolicy.warnsAfterScreenshot(enabled: true, missionAnonymized: false, patients: [born]))
        #expect(!PrivacyShieldPolicy.warnsAfterScreenshot(enabled: false, missionAnonymized: false, patients: [named]))
        #expect(!PrivacyShieldPolicy.warnsAfterScreenshot(enabled: true, missionAnonymized: true, patients: [named]))
    }

    @Test func settingDefaultsToOnAndSurvivesOldDocuments() throws {
        #expect(AppSettings().privacyShield)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.privacyShield)
        var off = AppSettings()
        off.privacyShield = false
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(off)).privacyShield == false)
    }
}
