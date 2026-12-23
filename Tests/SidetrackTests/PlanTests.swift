import XCTest
@testable import Sidetrack

final class PlanTests: XCTestCase {
    func testPlansAreOrdered() {
        XCTAssertLessThan(Plan.free, Plan.pro)
    }

    func testAIReadsArePro() {
        XCTAssertEqual(Feature.aiReads.plan, .pro)
    }

    func testOnboardingCopyIsInTheCatalog() {
        for id in ["general.onboarding", "general.tutorial", "onboarding.promise", "onboarding.trail", "onboarding.work", "onboarding.jump",
                   "onboarding.back", "onboarding.learns", "onboarding.screen", "onboarding.accessibility", "onboarding.microphone",
                   "onboarding.shortcut", "onboarding.ready"] {
            XCTAssertNotNil(Help.entry(id), id)
        }
        XCTAssertEqual(Help.tiers.count, 4)
    }

    @MainActor
    func testEveryTutorialStepHasCopy() {
        for step in Tutorial.Step.allCases {
            XCTAssertNotNil(Help.entry(step.help), step.help)
        }
    }

    @MainActor
    func testTutorialSampleHasSomethingToJumpBetween() {
        let s = Tutorial.sample()
        let current = s.tasks.first { $0.id == s.currentID }
        XCTAssertEqual(current?.name, Tutorial.pricing)
        XCTAssertEqual(current?.status, .active)
        XCTAssertEqual(s.tasks.filter { $0.status == .parked }.count, 2)
        XCTAssertNil(s.tasks.first { $0.link != nil }, "sample tasks must never write to the real to-do app")
    }
}
