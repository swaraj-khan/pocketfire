import ModelHub
import SwiftUI

/// "Runs well / Tight fit / Too large" pill shown on model cards.
public struct FitBadge: View {
    let fit: ModelFit
    public init(fit: ModelFit) { self.fit = fit }

    public var body: some View {
        Label(fit.label, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: .capsule)
            .accessibilityLabel("Device fit: \(fit.label)")
    }

    private var icon: String {
        switch fit {
        case .runsWell: "checkmark.circle.fill"
        case .tight: "exclamationmark.triangle.fill"
        case .tooLarge: "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch fit {
        case .runsWell: Palette.success
        case .tight: Palette.warning
        case .tooLarge: Palette.danger
        }
    }
}

public struct CapabilityChip: View {
    let capability: ModelCapability
    public init(_ capability: ModelCapability) { self.capability = capability }

    public var body: some View {
        Label(capability.displayName, systemImage: icon)
            .font(.caption)
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.surfaceRaised, in: .capsule)
    }

    private var icon: String {
        switch capability {
        case .text: "text.bubble"
        case .vision: "eye"
        case .reasoning: "brain"
        case .embedding: "magnifyingglass"
        }
    }
}

/// A toggleable capsule used to filter lists. Filled ember when on.
public struct FilterChip: View {
    let title: LocalizedStringKey
    let systemImage: String
    @Binding var isOn: Bool

    public init(_ title: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>) {
        self.title = title
        self.systemImage = systemImage
        _isOn = isOn
    }

    public var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isOn ? .white : Palette.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isOn ? Palette.emberDeep : Palette.surfaceRaised, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}
