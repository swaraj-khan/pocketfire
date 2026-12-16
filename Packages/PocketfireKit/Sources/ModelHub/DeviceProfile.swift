import Foundation

/// How well a model is expected to run on this device.
public enum ModelFit: Sendable, Equatable {
    case runsWell
    case tight
    case tooLarge

    public var label: String {
        switch self {
        case .runsWell: "Runs well"
        case .tight: "Tight fit"
        case .tooLarge: "Too large for this device"
        }
    }
}

/// Memory facts about the device, used to estimate whether a model fits.
public struct DeviceProfile: Sendable, Equatable {
    public let physicalMemoryBytes: UInt64

    public init(physicalMemoryBytes: UInt64) {
        self.physicalMemoryBytes = physicalMemoryBytes
    }

    public static var current: DeviceProfile {
        DeviceProfile(physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
    }

    /// Bytes an app can realistically use with the increased-memory-limit entitlement.
    /// About 4 GB on a 6 GB iPhone and 5.5 GB on an 8 GB iPhone; less on smaller devices.
    /// At runtime the engine also checks `os_proc_available_memory()` before loading.
    public var memoryBudgetBytes: UInt64 {
        let gb = Double(physicalMemoryBytes) / 1_073_741_824
        let fraction = gb < 5.5 ? 0.5 : 0.68
        return UInt64(Double(physicalMemoryBytes) * fraction)
    }

    /// Weights plus KV cache, activations and runtime overhead.
    public static func estimatedRuntimeBytes(forWeights weights: Int64) -> UInt64 {
        UInt64(Double(weights) * 1.2) + 300_000_000
    }

    public func fit(for model: CatalogModel) -> ModelFit {
        let needed = Self.estimatedRuntimeBytes(forWeights: model.sizeBytes)
        let budget = memoryBudgetBytes
        if needed <= UInt64(Double(budget) * 0.75) { return .runsWell }
        if needed <= budget { return .tight }
        return .tooLarge
    }

    public var formattedMemory: String {
        ByteCountFormatter.string(fromByteCount: Int64(physicalMemoryBytes), countStyle: .memory)
    }
}
