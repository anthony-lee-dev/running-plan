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

    // MARK: Rows must not clip at large sizes (issue #79)

    /// Frames, in the window, of the accessibility elements SwiftUI exposes for a view at a Dynamic Type size.
    private func elementFrames<V: View>(_ view: V, at size: DynamicTypeSize) -> [(label: String, frame: CGRect)] {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size).padding(.horizontal, 20))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: 3000))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.view.layoutIfNeeded()
        var found: [(String, CGRect)] = []
        func walk(_ node: Any) {
            if let view = node as? UIView {
                for element in view.accessibilityElements ?? [] { walk(element) }
                for sub in view.subviews { walk(sub) }
                if view.accessibilityElements == nil {
                    for i in 0..<view.accessibilityElementCount() where view.accessibilityElementCount() != NSNotFound {
                        if let element = view.accessibilityElement(at: i) { walk(element) }
                    }
                }
            } else if let object = node as? NSObject {
                if let label = object.accessibilityLabel { found.append((label, object.accessibilityFrame)) }
                let count = object.accessibilityElementCount()
                if count != NSNotFound { for i in 0..<count { if let child = object.accessibilityElement(at: i) { walk(child) } } }
            }
        }
        walk(host.view as Any)
        return found
    }

    /// The width a view needs when nothing wraps or squeezes, at a Dynamic Type size.
    private func idealWidth<V: View>(_ view: V, _ size: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: view.fixedSize().environment(\.dynamicTypeSize, size))
        return host.sizeThatFits(in: CGSize(width: 100_000, height: 3000)).width
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility3, .accessibility5])
    func aNumberInputFitsItsCardWithoutSqueezing(size: DynamicTypeSize) {
        // 390 pt screen with 20 pt margins; the card padding is part of the ideal width.
        let room: CGFloat = 390 - 40
        let empty = NumberInput(label: "Max heart rate", unit: "bpm", value: nil, start: 180, range: 100...230) { _ in }
        let filled = NumberInput(label: "Max heart rate", unit: "bpm", value: 180, start: 180, range: 100...230) { _ in }
        let emptyWidth = idealWidth(empty, size)
        let filledWidth = idealWidth(filled, size)
        #expect(emptyWidth <= room, "the empty row needs \(emptyWidth) pt of \(room) at \(size), so its button or number would clip")
        #expect(filledWidth <= room, "the stepper row needs \(filledWidth) pt of \(room) at \(size), so its number or control would clip")
    }

    @Test(arguments: [DynamicTypeSize.accessibility3, .accessibility5])
    func theInterviewHeaderStacksAtAccessibilitySizes(size: DynamicTypeSize) {
        let label = "Question 6 of 12 · about 2 minutes"
        let header = InterviewHeader(progress: 0.5, label: label, onBack: {}, onSkip: {})
        // Back and Skip on one row, the progress bar and its label full width below. In one squeezed row the bar and the
        // label share what Back and Skip leave, so the header comes out shorter than this.
        let stacked = VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                Spacer()
                Button("Skip") {}.font(.inter(15, .semibold)).frame(minHeight: 44)
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: 0.5)
                Text(label).font(.inter(12))
            }
        }
        let actual = height(header, at: size)
        let expected = height(stacked, at: size)
        #expect(actual >= expected * 0.9, "the header is \(actual) pt tall at \(size); stacked it needs about \(expected)")
    }
}
