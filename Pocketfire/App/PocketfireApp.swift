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
