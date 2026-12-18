import DesignSystem
import Darwin
import SwiftUI

/// Shown while a reply is generating: a reminder that nothing goes over the network, and how much
/// memory Pocketfire is using right now, updated every second.
struct GenerationStatusBar: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 10) {
                Label("On device · no network used", systemImage: "wifi.slash")
                if let used = MemoryUsage.footprint() {
                    Label(ByteCountFormatter.string(fromByteCount: used, countStyle: .memory), systemImage: "memorychip")
                        .monospacedDigit()
                        .accessibilityLabel("Memory used: \(ByteCountFormatter.string(fromByteCount: used, countStyle: .memory))")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Palette.surfaceRaised, in: .capsule)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The app's memory use as iOS counts it toward its limit (the "physical footprint").
enum MemoryUsage {
    static func footprint() -> Int64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int64(info.phys_footprint)
    }
}
