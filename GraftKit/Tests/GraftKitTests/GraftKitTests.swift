import XCTest
@testable import GraftKit

final class LocalDateTests: XCTestCase {
    func testRoundTripsThroughDayNumbers() {
        for iso in ["1970-01-01", "2000-02-29", "2025-12-04", "2026-03-01", "2099-12-31"] {
            let date = LocalDate(iso: iso)!
            XCTAssertEqual(LocalDate(daysSinceEpoch: date.daysSinceEpoch), date)
            XCTAssertEqual(date.iso, iso)
        }
        XCTAssertEqual(LocalDate(iso: "1970-01-01")!.daysSinceEpoch, 0)
    }

    func testRejectsDaysThatDoNotExist() {
        XCTAssertNil(LocalDate(iso: "2026-02-29"))
        XCTAssertNil(LocalDate(iso: "2026-13-01"))
        XCTAssertNil(LocalDate(iso: "4 Dec 2026"))
    }

    func testAYearAfterTheProcedure() {
        let op = LocalDate(iso: "2025-12-04")!
        XCTAssertEqual(op.adding(days: 365), LocalDate(iso: "2026-12-04"))
        XCTAssertEqual(LocalDate(iso: "2026-12-04")!.days(since: op), 365)
        XCTAssertEqual(op.dotted, "04.12.2025")
    }

    func testCodesAsISOString() throws {
        let data = try JSONEncoder().encode(["d": LocalDate(iso: "2026-01-02")!])
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"d":"2026-01-02"}"#)
    }
}

final class JourneyTests: XCTestCase {
    let engine = PhaseEngine(content: try! GuideContent.bundled())

    func testDayIsClampedToTheJourney() {
        let op = LocalDate(iso: "2026-11-01")!
        XCTAssertEqual(Journey.day(opDate: op, today: LocalDate(iso: "2026-10-30")!), 0)
        XCTAssertEqual(Journey.day(opDate: op, today: LocalDate(iso: "2026-11-24")!), 23)
        XCTAssertEqual(Journey.day(opDate: op, today: LocalDate(iso: "2028-01-01")!), 365)
    }

    func testPhasesCoverEveryDayWithoutGaps() {
        let phases = engine.content.phases
        XCTAssertEqual(phases.first?.fromDay, 0)
        XCTAssertEqual(phases.last?.toDay, 365)
        for (a, b) in zip(phases, phases.dropFirst()) {
            XCTAssertEqual(a.toDay + 1, b.fromDay, "gap between \(a.key) and \(b.key)")
        }
        XCTAssertEqual(engine.phase(forDay: 23).key, "shedding")
        XCTAssertEqual(engine.phase(forDay: 400).key, "final")
    }

    func testRedFlagsAreListedEveryDay() {
        for day in [0, 30, 200, 365] {
            XCTAssertEqual(engine.symptoms(forDay: day).flags.count, 6)
        }
        XCTAssertTrue(engine.symptoms(forDay: 20).normal.contains { $0.key == "shedding" })
    }

    func testGrowthCurveDipsThenRecovers() {
        XCTAssertLessThan(Journey.growth(atWeek: 5), Journey.growth(atWeek: 0))
        XCTAssertEqual(Journey.growth(atWeek: 51), 1)
        XCTAssertEqual(Journey.growth(atWeek: 80), 1)
    }

    func testClinicWordingReplacesTheDraft() {
        let edited = engine.content.applying([
            ContentOverride(contentKey: "phase.shedding.do", language: "en", body: "Clinic wording."),
            ContentOverride(contentKey: "symptom.fever.text", language: "tr", body: "Hemen ara."),
            ContentOverride(contentKey: "phase.unknown.do", language: "en", body: "ignored")
        ])
        let shedding = PhaseEngine(content: edited).phase(forDay: 23)
        XCTAssertEqual(shedding.cards.doThis.text("en-GB"), "Clinic wording.")
        XCTAssertEqual(edited.symptoms.first { $0.key == "fever" }?.explanation.text("tr"), "Hemen ara.")
        XCTAssertEqual(shedding.cards.doThis.text("de"), "Clinic wording.", "a language the clinic didn't write shows its English, not the draft")
        XCTAssertEqual(shedding.cards.doThis.text("tr"), "Clinic wording.")
        XCTAssertEqual(edited.symptoms.first { $0.key == "fever" }?.explanation.text("en"), "Hemen ara.", "with no English either, the clinic's other language wins over the draft")
        XCTAssertEqual(shedding.cards.avoid.text("de"), engine.content.phases.first { $0.key == "shedding" }?.cards.avoid.text("de"), "untouched cards keep the draft")
    }

    func testBundledGuideHasEveryPatientLanguage() throws {
        let content = try GuideContent.bundled()
        let languages: Set<String> = ["en", "tr", "de", "es", "fr", "ar"]
        let texts = content.phases.flatMap { [$0.name, $0.cards.doThis, $0.cards.avoid, $0.cards.normal] }
            + content.symptoms.flatMap { [$0.label, $0.explanation] }
        for text in texts {
            XCTAssertEqual(Set(text.values.keys), languages)
            XCTAssertFalse(text.values.values.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
    }
}

final class ScheduleTests: XCTestCase {
    func testTwentyFiveShotsMatchingThePanel() {
        let days = ShotSchedule.plannedDays()
        XCTAssertEqual(days.count, 25)
        XCTAssertEqual(Array(days.prefix(14)), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 14, 21, 28])
        XCTAssertEqual(ShotSchedule.monthDay(8), 244)
        XCTAssertEqual(days.last, 365)
    }

    func testStatusUsesTheTwoDayGrace() {
        let shot = PlannedShot(day: 14, due: LocalDate(iso: "2026-11-15")!)
        func status(_ today: String) -> ShotStatus {
            ShotSchedule.status(of: shot, takenOn: nil, today: LocalDate(iso: today)!)
        }
        XCTAssertEqual(status("2026-11-14"), .upcoming)
        XCTAssertEqual(status("2026-11-15"), .due)
        XCTAssertEqual(status("2026-11-17"), .due)
        XCTAssertEqual(status("2026-11-18"), .missed)
        XCTAssertEqual(ShotSchedule.status(of: shot, takenOn: LocalDate(iso: "2026-11-20"), today: LocalDate(iso: "2026-12-01")!), .taken)
    }

    func testReviewLinksReachEveryPatientFromMonthNine() {
        XCTAssertFalse(Milestones.showsReviewLinks(day: 270))
        XCTAssertTrue(Milestones.showsReviewLinks(day: 274))
        XCTAssertEqual(Milestones.ratingDue(day: 100, answered: []), 3)
        XCTAssertEqual(Milestones.ratingDue(day: 200, answered: [3]), 6)
        XCTAssertNil(Milestones.ratingDue(day: 200, answered: [3, 6]))
    }
}

final class BrandGuardTests: XCTestCase {
    func testKeepsADarkBrandColour() {
        let r = BrandGuard.accent(for: "#1F4E79")
        XCTAssertEqual(r.hex, "#1F4E79")
        XCTAssertNil(r.reason)
    }

    func testDarkensALightColourUntilWhiteTextReads() {
        let r = BrandGuard.accent(for: "#F2C94C")
        XCTAssertEqual(r.reason, .darkened)
        XCTAssertGreaterThanOrEqual(r.contrastWithWhite, 4.5)
    }

    func testFallsBackNearTheSafetyColours() {
        XCTAssertEqual(BrandGuard.accent(for: "#C62828").reason, .tooCloseToSafety)
        XCTAssertEqual(BrandGuard.accent(for: "#2E7D4F").hex, BrandGuard.fallbackAccent)
        XCTAssertEqual(BrandGuard.accent(for: "blue").reason, .invalid)
        XCTAssertEqual(BrandGuard.accent(for: nil).hex, BrandGuard.fallbackAccent)
    }
}

final class AlignmentTests: XCTestCase {
    let target = AlignmentCheck.defaultFace

    func testAMatchingFaceNeedsNothing() {
        XCTAssertEqual(AlignmentCheck.face(target, target: target), [])
    }

    func testFaceHints() {
        XCTAssertEqual(AlignmentCheck.face(nil, target: target), [.noFace])
        var far = target
        far.width = 0.30
        XCTAssertEqual(AlignmentCheck.face(far, target: target), [.closer])
        var tilted = target
        tilted.roll = 9
        tilted.centerX = 0.6
        XCTAssertEqual(AlignmentCheck.face(tilted, target: target), [.centre, .levelHead])
        var turned = target
        turned.yaw = 20
        XCTAssertEqual(AlignmentCheck.face(turned, target: target), [.lookStraight])
    }

    func testTiltAndLight() {
        let crown = AlignmentCheck.defaultAttitude(for: .crown)
        XCTAssertEqual(AlignmentCheck.tilt(Attitude(pitch: 3, roll: -2), target: crown), [])
        XCTAssertEqual(AlignmentCheck.tilt(Attitude(pitch: 12, roll: 0), target: crown), [.tilt])
        XCTAssertEqual(AlignmentCheck.tilt(nil, target: crown), [.tilt])
        XCTAssertEqual(AlignmentCheck.light(0.1), [.tooDark])
        XCTAssertEqual(AlignmentCheck.light(0.5), [])
        XCTAssertEqual(AlignmentCheck.light(0.95), [.tooBright])
    }

    func testShutterFiresOnceAfterAHold() {
        var shutter = AutoShutter(hold: 0.8)
        XCTAssertFalse(shutter.update(aligned: true, at: 0))
        XCTAssertFalse(shutter.update(aligned: false, at: 0.5), "losing alignment restarts the hold")
        XCTAssertFalse(shutter.update(aligned: true, at: 1.0))
        XCTAssertEqual(shutter.progress(at: 1.4), 0.5, accuracy: 0.001)
        XCTAssertTrue(shutter.update(aligned: true, at: 1.8))
        XCTAssertFalse(shutter.update(aligned: true, at: 2.5), "fires only once")
        shutter.reset()
        XCTAssertEqual(shutter.progress(at: 3), 0)
    }

    func testCrownOnlyWhenTheProcedureCoversIt() {
        XCTAssertEqual(PhotoPlan.angles(zones: ["hairline"]), [.front, .donor])
        XCTAssertEqual(PhotoPlan.angles(zones: ["hairline", "crown"]), [.front, .crown, .donor])
    }
}

final class ConsentTests: XCTestCase {
    func testEveryConsentHasEveryPatientLanguage() throws {
        let catalog = try ConsentCatalog.bundled()
        XCTAssertEqual(Set(catalog.texts.map(\.kind)), Set(ConsentKind.allCases))
        let languages: Set<String> = ["en", "tr", "de", "es", "fr", "ar"]
        for text in catalog.texts {
            XCTAssertEqual(Set(text.title.values.keys), languages)
            XCTAssertEqual(Set(text.body.values.keys), languages)
            for language in languages {
                let shown = try XCTUnwrap(catalog.rendered(text.kind, language: language, clinic: "Demo Klinik"))
                XCTAssertTrue(shown.title.contains("Demo Klinik") || shown.body.contains("Demo Klinik"), "\(text.kind) [\(language)] names the clinic")
                XCTAssertFalse((shown.title + shown.body).contains("{clinic}"))
            }
        }
        XCTAssertNotNil(LocalDate(iso: catalog.version), "version doubles as the database's version format")
    }

    func testRenderingNamesTheClinicAndFingerprintsTheText() throws {
        let catalog = try ConsentCatalog.bundled()
        let shown = try XCTUnwrap(catalog.rendered(.a, language: "tr", clinic: "Demo Klinik"))
        XCTAssertTrue(shown.title.contains("Demo Klinik"))
        XCTAssertFalse(shown.body.contains("{clinic}"))
        let print = ConsentCatalog.fingerprint(title: shown.title, body: shown.body)
        XCTAssertEqual(print.count, 64)
        XCTAssertNotEqual(print, ConsentCatalog.fingerprint(title: shown.title, body: shown.body + " "))
        XCTAssertEqual(ConsentCatalog.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

final class TimelapseTests: XCTestCase {
    func testHoldThenCrossFadeThenEnd() {
        let s = TimelapseSchedule(count: 3, targetSeconds: 3)
        XCTAssertEqual(s.hold, 0.6, accuracy: 1e-9)
        XCTAssertEqual(s.fade, 0.4, accuracy: 1e-9)
        XCTAssertEqual(s.frame(at: 0.3), .init(index: 0, next: nil, mix: 0))
        let mid = s.frame(at: 0.8)
        XCTAssertEqual(mid.index, 0)
        XCTAssertEqual(mid.next, 1)
        XCTAssertEqual(mid.mix, 0.5, accuracy: 1e-9)
        XCTAssertEqual(s.labelIndex(at: 0.75), 0)
        XCTAssertEqual(s.labelIndex(at: 0.85), 1)
        XCTAssertEqual(s.frame(at: s.duration - 0.01).index, 2)
        XCTAssertEqual(s.duration, 2 * 1.0 + 0.6 + 1.5, accuracy: 1e-9)
    }

    func testPaceStaysWatchable() {
        let year = TimelapseSchedule(count: 25)
        XCTAssertEqual(year.step, 0.6, accuracy: 1e-9)
        XCTAssertEqual(TimelapseSchedule(count: 2).step, 1.5, accuracy: 1e-9)
        XCTAssertEqual(TimelapseSchedule(count: 1).frame(at: 5), .init(index: 0, next: nil, mix: 0))
    }

    func testLabels() {
        XCTAssertTrue(TimelapseLabel.usesDays(10))
        XCTAssertFalse(TimelapseLabel.usesDays(28))
        XCTAssertEqual(TimelapseLabel.month(forDay: 244), 8)
        XCTAssertEqual(TimelapseLabel.month(forDay: 365), 12)
        XCTAssertEqual(TimelapseFormat.portrait.height, 1920)
        XCTAssertEqual(TimelapseFormat.square.height, 1080)
    }
}
