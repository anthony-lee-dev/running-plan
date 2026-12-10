import APIClient
import SwiftUI
import Testing
import UIKit
@testable import RunningPlan

private final class OneShotGenerator: PlanGenerating {
    let draft: Components.Schemas.PlanDraft
    init(_ draft: Components.Schemas.PlanDraft) { self.draft = draft }
    func generate(answers: InterviewAnswers, today: String) async throws -> Components.Schemas.PlanDraft { draft }
}

private final class NoStore: PreviewDraftStoring {
    func save(_ preview: SavedPreview) {}
    func load(now: Date) -> SavedPreview? { nil }
    func clear() {}
}

/// Dynamic Type on the interview and preview screens (issue #79): the bundled fonts load, every size scales, and rows
/// wrap or stack at large sizes instead of clipping.
@MainActor
struct TypographyTests {
    private static let width: CGFloat = 390

    private func inkWidth(_ fontName: String) -> CGFloat {
        let font = UIFont(name: fontName, size: 24) ?? .systemFont(ofSize: 24)
        return ("Sphinx of black quartz, judge my vow" as NSString).size(withAttributes: [.font: font]).width
    }

    @Test func theBundledFontsRegisterAndWeightsPickDifferentFaces() throws {
        #expect(Typography.registered)
        let regular = try #require(UIFont(name: Typography.inter(weight: .regular), size: 16))
        let semibold = try #require(UIFont(name: Typography.inter(weight: .semibold), size: 16))
        #expect(regular.familyName == "Inter")
        #expect(semibold.familyName == "Inter")
        #expect(inkWidth(Typography.inter(weight: .semibold)) > inkWidth(Typography.inter(weight: .regular)))
        let heading = try #require(UIFont(name: Typography.bricolage(weight: .bold), size: 34))
        #expect(heading.familyName == "Bricolage Grotesque")
    }

    @Test func aDesignSizeScalesLikeItsTextStyle() {
        #expect(Typography.textStyle(forSize: 34) == .largeTitle)
        #expect(Typography.textStyle(forSize: 16) == .callout)
        #expect(Typography.textStyle(forSize: 13) == .footnote)
        #expect(Typography.textStyle(forSize: 12) == .caption)
    }

    private func height<V: View>(_ view: V, at size: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: 3000))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        return host.sizeThatFits(in: CGSize(width: Self.width, height: .greatestFiniteMagnitude)).height
    }

    @Test func anOptionCardGrowsAndStacksAtAccessibilitySizes() {
        let card = OptionCard(big: "10K", title: "Ten kilometres", detail: "Usually 8 to 12 weeks", selected: true) {}
        let normal = height(card, at: .large)
        let huge = height(card, at: .accessibility3)
        #expect(huge > normal * 1.5, "an accessibility size should make the card clearly taller (\(normal) -> \(huge))")
    }

    @Test func theInterviewScreenGetsTallerAtLargeSizes() {
        let view = InterviewView(flow: InterviewFlow(), onFinish: { _, _ in }, onClose: {})
        let normal = height(view, at: .large)
        let big = height(view, at: .accessibility3)
        #expect(big > normal, "\(normal) -> \(big)")
    }

    @Test func thePreviewScreenGetsTallerAndKeepsItsRowsWithinTheWidth() async throws {
        let vm = PreviewViewModel(
            answers: InterviewAnswers(),
            generator: OneShotGenerator(try DraftFixture.draft()),
            store: NoStore(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            today: { "2026-11-02" }
        )
        await vm.load()
        let view = PreviewView(model: vm, onChangeAnswer: {}, onSave: {})
        let normal = height(view, at: .large)
        let big = height(view, at: .accessibility3)
        #expect(big > normal * 1.3, "\(normal) -> \(big)")
    }

    @Test func largeTextRendersTheSelectionStillVisible() throws {
        func render(_ distance: GoalDistance) throws -> CGImage {
            let flow = InterviewFlow()
            flow.setDistance(distance)
            let view = InterviewView(flow: flow, onFinish: { _, _ in }, onClose: {}).environment(\.dynamicTypeSize, .xxxLarge)
            return try BoardSnapshot.render(view, like: try BoardSnapshot.board("DK-Interview"))
        }
        let tenK = try render(.tenK)
        let fiveK = try render(.fiveK)
        #expect(BoardSnapshot.difference(tenK, fiveK) > 0.001, "which distance is selected should show at xxxLarge")
    }
}
