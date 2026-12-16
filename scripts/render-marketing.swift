import AppKit
import SwiftUI

// Pocketfire brand colors (match DesignSystem/Theme.swift).
extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}
let ember = Color(hex: 0xF2683C), emberDeep = Color(hex: 0xC2451E), amber = Color(hex: 0xF5B25C)
let flameGradient = LinearGradient(colors: [amber, ember, emberDeep], startPoint: .top, endPoint: .bottom)
nonisolated(unsafe) let shots = CommandLine.arguments[1]

func image(_ name: String) -> Image { Image(nsImage: NSImage(contentsOfFile: "\(shots)/\(name).png")!) }

struct Phone: View {
    let name: String
    var width: CGFloat = 250
    var body: some View {
        image(name).resizable().aspectRatio(1206.0 / 2622.0, contentMode: .fit)
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: width * 0.14, style: .continuous))
            .padding(7)
            .background(RoundedRectangle(cornerRadius: width * 0.14 + 7, style: .continuous).fill(Color(hex: 0x0B0A09)))
            .overlay(RoundedRectangle(cornerRadius: width * 0.14 + 7, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 18)
    }
}

struct Chip: View {
    let symbol: String, text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 19, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(hex: 0xF5F1EA))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Capsule().fill(.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
    }
}

struct Banner: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1C1512), Color(hex: 0x120E0C)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [ember.opacity(0.42), .clear], center: .init(x: 0.78, y: 0.62), startRadius: 10, endRadius: 520)
            RadialGradient(colors: [amber.opacity(0.16), .clear], center: .init(x: 0.12, y: 0.1), startRadius: 0, endRadius: 420)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 18) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 70, weight: .bold))
                            .foregroundStyle(flameGradient)
                            .shadow(color: ember.opacity(0.7), radius: 22)
                        Text("Pocketfire")
                            .font(.system(size: 84, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: 0xFFF8F0))
                    }
                    Text("A campfire in your pocket.")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [amber, ember], startPoint: .leading, endPoint: .trailing))
                    Text("Private AI that runs entirely on your iPhone.\nNo cloud. No account. Works in airplane mode.")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(Color(hex: 0xCFC6BB))
                        .lineSpacing(6)
                    HStack(spacing: 12) {
                        Chip(symbol: "lock.fill", text: "100% on-device")
                        Chip(symbol: "airplane", text: "Offline")
                        Chip(symbol: "chevron.left.forwardslash.chevron.right", text: "Open source")
                    }
                    .padding(.top, 6)
                }
                .padding(.leading, 78)
                Spacer(minLength: 0)
                ZStack {
                    Phone(name: "models-dark", width: 220)
                        .rotationEffect(.degrees(-7)).offset(x: -150, y: 40).opacity(0.9)
                    Phone(name: "chat-light", width: 250)
                        .rotationEffect(.degrees(4)).offset(x: 40, y: -6)
                }
                .frame(width: 520)
                .padding(.trailing, 40)
            }
        }
        .frame(width: 1280, height: 640)
        .clipped()
    }
}

struct Screens: View {
    let mode: String
    var body: some View {
        HStack(spacing: 34) {
            ForEach(["onboarding", "chat", "models", "library"], id: \.self) { Phone(name: "\($0)-\(mode)", width: 270) }
        }
        .padding(.horizontal, 50).padding(.vertical, 56)
        .frame(width: 1400)
    }
}

@MainActor func render<V: View>(_ view: V, to path: String, scale: CGFloat = 2) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let cg = renderer.cgImage else { fatalError("render failed: \(path)") }
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote", path, cg.width, "x", cg.height)
}

@main struct Main {
    @MainActor static func main() {
    let out = CommandLine.arguments[2]
    render(Banner(), to: "\(out)/banner.png")
    render(Banner(), to: "\(out)/social-preview.png", scale: 1)
    render(Screens(mode: "light"), to: "\(out)/screens-light.png", scale: 1)
    render(Screens(mode: "dark"), to: "\(out)/screens-dark.png", scale: 1)
}
}
