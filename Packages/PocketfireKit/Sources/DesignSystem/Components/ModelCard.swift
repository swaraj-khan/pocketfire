import ModelHub
import SwiftUI

/// Download state of a model, as shown on cards and detail screens.
public enum ModelInstallState: Equatable, Sendable {
    case notInstalled
    case downloading(progress: Double)
    case installed
}

/// Card used in the Discover and Installed lists.
public struct ModelCard: View {
    let model: CatalogModel
    let fit: ModelFit
    let state: ModelInstallState

    public init(model: CatalogModel, fit: ModelFit, state: ModelInstallState) {
        self.model = model
        self.fit = fit
        self.state = state
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name)
                        .font(.pocketfireHeadline)
                        .foregroundStyle(Palette.textPrimary)
                    Text("\(model.publisher) · \(model.parameters) · \(model.quantization)")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                stateView
            }
            Text(model.summary)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { chips }
                VStack(alignment: .leading, spacing: 6) { chips }
            }
        }
        .pocketfireCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var chips: some View {
        FitBadge(fit: fit)
        ForEach(model.capabilities.filter { $0 != .text }, id: \.self) { CapabilityChip($0) }
        Text(model.formattedSize)
            .font(.pocketfireStat)
            .foregroundStyle(Palette.textSecondary)
    }

    @ViewBuilder private var stateView: some View {
        switch state {
        case .notInstalled:
            Image(systemName: "arrow.down.circle")
                .font(.title2)
                .foregroundStyle(Palette.ember)
                .accessibilityLabel("Not downloaded")
        case .downloading(let progress):
            ProgressRing(progress: progress)
                .frame(width: 26, height: 26)
                .accessibilityLabel("Downloading \(Int(progress * 100)) percent")
        case .installed:
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(Palette.success)
                .accessibilityLabel("Downloaded")
        }
    }
}

public struct ProgressRing: View {
    let progress: Double
    public init(progress: Double) { self.progress = progress }

    public var body: some View {
        ZStack {
            Circle().stroke(Palette.surfaceRaised, lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.02, progress))
                .stroke(Palette.ember, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
    }
}
