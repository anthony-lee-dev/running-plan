import SwiftUI

/// DK-Preview: the suggested plan before there is an account.
struct PreviewView: View {
    let model: PreviewViewModel
    let onChangeAnswer: () -> Void
    /// Nil shows the button disabled.
    let onSave: (() -> Void)?
    /// Leaves the preview; the draft stays on the device for 24 hours.
    var onClose: () -> Void = {}
    /// Save shows a spinner in place of its label and cannot be tapped again.
    var saving = false
    /// A save failure, shown under the button.
    var saveError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch model.state {
                case .loading:
                    header(subtitle: "Making your plan…")
                    startCard
                    ProgressView().tint(Palette.accentText.color).frame(maxWidth: .infinity).padding(.top, 40).accessibilityLabel("Making your plan")
                case .failed(let message):
                    header(subtitle: nil)
                    failure(message)
                case .loaded(let preview):
                    header(subtitle: preview.headline + ". It starts gently, and you can change anything.")
                    chart(preview)
                    weekOne(preview)
                    startCard
                    notices(preview)
                    footer
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 34)
        }
        .background(Palette.bg.color.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("screen.preview")
    }

    // MARK: Pieces

    private func header(subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PREVIEW · NOT SAVED YET")
                .font(.inter(12, .semibold))
                .tracking(0.96)
                .foregroundStyle(Palette.accentText.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                // An overlay, so the board's layout (which has no close control) keeps its spacing.
                .overlay(alignment: .trailing) {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .scaledSymbol(18, .semibold)
                            .frame(minWidth: Metrics.minTouchTarget, minHeight: Metrics.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(Palette.ink.color)
                    .accessibilityLabel("Close")
                    // Closing mid-save would lose the "saved" hand-off for a plan the server already has.
                    .disabled(saving)
                    .padding(.trailing, -12)
                }
            Text("Your suggested plan")
                .font(.bricolage(34))
                .tracking(-0.02 * 34)
                .foregroundStyle(Palette.ink.color)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.inter(16)).foregroundStyle(Palette.muted.color)
            }
        }
        .padding(.top, 8)
    }

    /// The start-date picker: today by default, an earlier day (a back-dated plan shows its past sessions as missed,
    /// so a run already done can be matched to one), or a later one up to 12 months ahead (a plan that starts then).
    private var startCard: some View {
        let zone = TimeZone.current
        let chosen = model.effectiveStart
        let latest = model.latestStart
        let aligned = model.current?.draft.startDate
        return card(spacing: 8) {
            Self.pair(leading: {
                Text("Starts on").font(.inter(16, .semibold)).foregroundStyle(Palette.ink.color)
            }, trailing: {
                DatePicker(
                    "Starts on",
                    selection: Binding(
                        get: { LocalDay.noon(of: chosen, in: zone) },
                        set: { newValue in
                            let day = LocalDay.string(from: newValue, in: zone)
                            Task { await model.setStartDate(day) }
                        }
                    ),
                    in: ...LocalDay.noon(of: latest, in: zone),
                    displayedComponents: .date
                )
                .labelsHidden()
                .colorScheme(.dark)
                .accessibilityIdentifier("preview.startDate")
            })
            Text("Today by default. Pick an earlier day if you've already started (sessions before today show as missed) or a later day to start then.")
                .font(.inter(13)).foregroundStyle(Palette.muted.color)
            if let aligned, aligned != chosen {
                Text("Your goal date moves the start to \(LocalDay.heading(aligned)), so the plan ends on it.")
                    .font(.inter(13)).foregroundStyle(Palette.amberText.color)
                    .accessibilityIdentifier("preview.startAligned")
            }
        }
    }

    private func failure(_ message: String) -> some View {
        card {
            Text(message).font(.inter(16)).foregroundStyle(Palette.ink.color).accessibilityIdentifier("preview.error")
            Button("Try again") { Task { await model.retry() } }
                .font(.inter(15, .semibold))
                .foregroundStyle(Palette.accentText.color)
                .frame(minHeight: Metrics.minTouchTarget)
            Button("Change an answer", action: onChangeAnswer)
                .font(.inter(15, .semibold))
                .foregroundStyle(Palette.muted.color)
                .frame(minHeight: Metrics.minTouchTarget)
        }
    }

    private func chart(_ preview: PlanPreview) -> some View {
        card(spacing: 14) {
            Self.pair(leading: {
                Text("Weekly distance").font(.inter(16, .semibold)).foregroundStyle(Palette.ink.color)
            }, trailing: {
                Text("km per week").font(.inter(13)).foregroundStyle(Palette.muted.color)
            })
            WeeklyBars(bars: preview.bars)
                .frame(height: 130)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(preview.chartDescription)
            FlowLayout(spacing: 14) {
                ForEach([PlanPreview.Phase.base, .build, .peak, .taper], id: \.self) { phase in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(WeeklyBars.color(phase)).frame(width: 12, height: 12)
                        Text(phase.title).font(.inter(12)).foregroundStyle(Palette.muted.color)
                    }
                }
            }
            .accessibilityHidden(true)
            if !preview.chartNote.isEmpty {
                Text(preview.chartNote).font(.inter(14)).foregroundStyle(Palette.muted.color)
            }
        }
    }

    private func weekOne(_ preview: PlanPreview) -> some View {
        card(spacing: 12) {
            Self.pair(leading: {
                Text(preview.weekTitle).font(.inter(16, .semibold)).foregroundStyle(Palette.ink.color)
            }, trailing: {
                Text(preview.weekPhase).font(.inter(13)).foregroundStyle(Palette.muted.color)
            })
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(preview.days) { day in
                    GridRow {
                        Text(day.weekday).font(.inter(15, .semibold)).foregroundStyle(Palette.muted.color).frame(minWidth: 44, alignment: .leading)
                        Text(day.text).font(.inter(15)).foregroundStyle(day.isRest ? Palette.muted.color : Palette.ink.color)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let sample = preview.sample {
                Divider().overlay(Palette.line.color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sample.title).font(.inter(15, .semibold)).foregroundStyle(Palette.ink.color)
                    Text(sample.detail).font(.inter(14)).monospacedDigit().foregroundStyle(Palette.muted.color)
                    Text(sample.why).font(.inter(14)).foregroundStyle(Palette.muted.color)
                }
            }
        }
    }

    @ViewBuilder private func notices(_ preview: PlanPreview) -> some View {
        if !preview.warnings.isEmpty {
            notice(title: "Heads up", lines: preview.warnings.map(\.message), showChange: false)
        }
        notice(title: "What we assumed", lines: preview.assumptions, showChange: true)
    }

    private func notice(title: String, lines: [String], showChange: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.inter(15, .semibold)).foregroundStyle(Palette.amberTitle.color).accessibilityAddTraits(.isHeader)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.inter(14)).foregroundStyle(Palette.amberText.color)
            }
            if showChange {
                Button("Change an answer", action: onChangeAnswer)
                    .font(.inter(14, .semibold))
                    .foregroundStyle(Palette.amberLink.color)
                    .frame(minHeight: Metrics.minTouchTarget, alignment: .leading)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.amberSoft.color, in: RoundedRectangle(cornerRadius: 20))
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button(action: { onSave?() }) {
                ZStack {
                    Text("Save your plan").opacity(saving ? 0 : 1)
                    if saving { ProgressView().tint(.white).accessibilityLabel("Saving your plan") }
                }
                .font(.inter(17, .semibold))
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Palette.accent.color, in: RoundedRectangle(cornerRadius: 18))
                .foregroundStyle(.white)
            }
            .disabled(onSave == nil || saving)
            .opacity(onSave == nil ? 0.4 : 1)
            .accessibilityIdentifier("preview.save")
            if let saveError {
                Text(saveError).font(.inter(15)).foregroundStyle(Palette.amberText.color).accessibilityIdentifier("preview.saveError")
            }
            Text("Sign in with your email to keep it. Unsaved previews are deleted after 24 hours.")
                .font(.inter(13))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.muted.color)
        }
        .padding(.top, 6)
    }

    /// A title and a value on one line, stacked when the line is too narrow (large Dynamic Type sizes).
    private static func pair<Leading: View, Trailing: View>(
        @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let (first, second) = (leading(), trailing())
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { first; Spacer(); second }
            VStack(alignment: .leading, spacing: 6) { first; second }
        }
    }

    private func card<Content: View>(spacing: CGFloat = 10, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card.color, in: RoundedRectangle(cornerRadius: 24))
    }
}

/// One bar per week, in the colour of its phase, as tall as its distance.
struct WeeklyBars: View {
    let bars: [PlanPreview.WeekBar]

    static func color(_ phase: PlanPreview.Phase) -> Color {
        switch phase {
        case .base: Palette.phaseBase.color
        case .build: Palette.phaseBuild.color
        case .peak: Palette.phasePeak.color
        case .taper: Palette.phaseTaper.color
        }
    }

    var body: some View {
        let tallest = max(bars.map(\.kilometres).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(bars) { bar in
                UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 6)
                    .fill(Self.color(bar.phase))
                    .frame(height: max(4, 119 * bar.kilometres / tallest))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// Lays children out left to right and wraps to a new line when a row is full (the phase legend at large text sizes).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (subview, point) in zip(subviews, result.points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: widest, height: y + rowHeight), points)
    }
}
