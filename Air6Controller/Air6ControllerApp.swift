import SwiftUI

@main
struct Air6ControllerApp: App {
    @StateObject private var store: DeviceStore
    @StateObject private var viewModel: Air6ViewModel

    init() {
        let deviceStore = DeviceStore()
        _store = StateObject(wrappedValue: deviceStore)
        _viewModel = StateObject(
            wrappedValue: Air6ViewModel(
                device: deviceStore.currentDevice,
                password: deviceStore.currentPassword
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(viewModel)
                .tint(Color(red: 0.08, green: 0.49, blue: 0.96))
                .preferredColorScheme(colorScheme)
                .onOpenURL { url in
                    if url.scheme == "air6controller" {
                        Task {
                            await viewModel.refreshFastTelemetry()
                            viewModel.forceReloadWidgets()
                        }
                    }
                }
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
