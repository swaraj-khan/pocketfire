import DesignSystem
import SwiftUI

@main
struct PocketfireApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preferences.appearanceKey) private var appearance: AppearancePreference = .system

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .tint(Palette.ember)
                .preferredColorScheme(appearance.colorScheme)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { appModel.saveNow() }
            if phase == .background { appModel.lock.appDidEnterBackground() }
        }
    }
}

/// Shows onboarding on first launch, then the main tabs.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage("hasOnboarded") private var hasOnboarded = false

    var body: some View {
        Group {
            #if DEBUG
            if let screen = DemoMode.screen {
                demoScreen(screen)
            } else {
                content
            }
            #else
            content
            #endif
        }
        .modifier(LockCoordinator())
        .sheet(item: Binding(
            get: { appModel.translateRequest },
            set: { appModel.translateRequest = $0 }
        )) { request in
            TranslateSheet(text: request.text)
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { appModel.alertMessage != nil },
                set: { if !$0 { appModel.alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appModel.alertMessage ?? "")
        }
    }

    #if DEBUG
    @ViewBuilder
    private func demoScreen(_ screen: String) -> some View {
        switch screen {
        case "onboarding":
            OnboardingView()
        case "chat":
            if let conversation = DemoMode.featuredConversation(in: appModel) {
                NavigationStack { ChatView(conversation: conversation) }
            }
        default:
            MainTabView()
        }
    }
    #endif

    private var content: some View {
        Group {
            if hasOnboarded {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.5), value: hasOnboarded)
    }
}

/// Shows the lock screen in its own window above everything, including sheets and pickers, while the
/// app is locked. With the lock on, it also covers the app whenever it isn't active, so chats don't
/// appear in the app switcher.
private struct LockCoordinator: ViewModifier {
    @Environment(AppModel.self) private var appModel
    @Environment(\.scenePhase) private var scenePhase

    private var shouldCover: Bool {
        appModel.lock.isLocked || (appModel.lock.isEnabled && scenePhase != .active)
    }

    func body(content: Content) -> some View {
        content
            .onAppear { LockWindow.shared.install(appModel: appModel) }
            .onChange(of: shouldCover, initial: true) { _, cover in
                LockWindow.shared.setVisible(cover)
            }
            // Ask right away when the app comes back, instead of making people tap first.
            .task(id: scenePhase) {
                if scenePhase == .active { await appModel.lock.unlockAppAutomatically() }
            }
    }
}

/// A window at alert level that hosts `LockScreen`. Hidden whenever the app is unlocked.
@MainActor
private final class LockWindow {
    static let shared = LockWindow()
    private var window: UIWindow?
    private var pendingVisible = false

    func install(appModel: AppModel) {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: LockScreen().environment(appModel).tint(Palette.ember))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = !pendingVisible
        self.window = window
    }

    func setVisible(_ visible: Bool) {
        pendingVisible = visible
        window?.isHidden = !visible
    }
}

private struct LockScreen: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage(Preferences.appearanceKey) private var appearance: AppearancePreference = .system

    private var lock: AppLock { appModel.lock }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Palette.emberGradient)
                    .accessibilityHidden(true)
                Text("Pocketfire is locked")
                    .font(.title2.bold())
                    .foregroundStyle(Palette.textPrimary)
                if lock.isLocked {
                    Button("Unlock with \(lock.methodName)") {
                        Task { await lock.unlockApp() }
                    }
                    .buttonStyle(.ember)
                    .frame(maxWidth: 280)
                }
            }
            .padding(Metrics.padding)
        }
        .preferredColorScheme(appearance.colorScheme)
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel
        TabView(selection: $appModel.selectedTab) {
            Tab("Chats", systemImage: "bubble.left.and.bubble.right", value: AppTab.chats) {
                ChatsListView()
            }
            Tab("Models", systemImage: "cpu", value: AppTab.models) {
                ModelsView()
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                LibraryView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
    }
}

#Preview("Main tabs") {
    MainTabView()
        .environment(AppModel.preview())
        .tint(Palette.ember)
}

#Preview("Root") {
    RootView()
        .environment(AppModel.preview(withModel: false))
        .tint(Palette.ember)
}
