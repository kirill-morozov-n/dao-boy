import RingsCore
import SwiftUI

@main
struct TrackerApp: App {
    @StateObject private var model = AppModel.shared
    @StateObject private var training = TrainingModel.shared
    @StateObject private var meditation = MeditationTimer.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .appearance(model.settings.appearance)
                .preferredColorScheme(.dark)
                .task {
                    await model.launch()
                    #if DEBUG
                    if TestHooks.e2e != nil { E2ERunner.shared.start() }
                    #endif
                }
                .alert("Ошибка", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { clearErrors() } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(errorText ?? "")
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                meditation.syncLiveActivity()
                training.syncLiveActivity()
            }
            if phase == .active, model.settings.onboardingDone {
                Task {
                    await meditation.flushPending()
                    await training.reconcile()
                    await model.refresh()
                }
            }
            if phase == .background { model.scheduleAppRefresh() }
        }
        .backgroundTask(.appRefresh(AppConstants.backgroundRefreshTask)) {
            await AppModel.shared.refresh()
            await AppModel.shared.scheduleAppRefresh()
        }
    }
}

extension TrackerApp {
    private var errorText: String? { model.errorMessage ?? training.message ?? meditation.message }

    private func clearErrors() {
        model.errorMessage = nil
        training.message = nil
        meditation.message = nil
    }
}

/// The navigation path of the app, shared so that deep links and the in-app tests can drive it.
@MainActor
final class Navigator: ObservableObject {
    static let shared = Navigator()
    @Published var path: [PhoneRoute] = PhoneDebugLaunch.route.map { [$0] } ?? []

    /// `trackerrings://training`, `…/meditation`, `…/today`. Returns false for links that are not ours to route.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard url.scheme == AppConstants.urlScheme else { return false }
        switch url.host {
        case "training": path = [.training]
        // The Lock Screen activity of a running session opens the session itself.
        case "workout": path = TrainingModel.shared.active != nil ? [.training, .workout] : [.training]
        case "meditation": path = [.meditation]
        case "stretch": path = [.stretch]
        case "today": path = []
        default: return false // `whoop` belongs to the sign-in sheet
        }
        return true
    }
}

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var navigator = Navigator.shared

    var body: some View {
        if model.settings.onboardingDone {
            NavigationStack(path: $navigator.path) {
                DashboardView(model: model)
                    .navigationDestination(for: PhoneRoute.self) { route in
                        switch route {
                        case .strain: StrainDetailScreen(model: model)
                        case .energy: EnergyDetailScreen(model: model)
                        case .mind: MindDetailScreen(model: model)
                        case .settings: SettingsView(model: model)
                        case .training: TrainingHomeScreen(model: TrainingModel.shared)
                        case .workout: WorkoutScreen(model: TrainingModel.shared)
                        case .trainingHistory: TrainingHistoryScreen(model: TrainingModel.shared)
                        case .session(let id): SessionDetailScreen(model: TrainingModel.shared, id: id)
                        case .exercise(let id): ExerciseProgressScreen(model: TrainingModel.shared, exerciseId: id)
                        case .meditation: MeditationScreen(timer: MeditationTimer.shared, training: TrainingModel.shared)
                        case .stretch: StretchScreen(model: StretchModel.shared)
                        }
                    }
            }
            // Widgets and complications open `trackerrings://today`; `…/training` and `…/meditation` go straight there.
            .onOpenURL { navigator.open($0) }
        } else {
            OnboardingView(model: model)
        }
    }
}

/// DEBUG launch arguments for screenshots: `-RingsDemo -RingsRoute strain|energy|mind|settings`.
enum PhoneDebugLaunch {
    static var route: PhoneRoute? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-RingsRoute"), index + 1 < args.count else { return nil }
        switch args[index + 1] {
        case "strain": return .strain
        case "energy": return .energy
        case "mind": return .mind
        case "settings": return .settings
        case "training": return .training
        case "history": return .trainingHistory
        case "meditation": return .meditation
        case "stretch": return .stretch
        default: return nil
        }
        #else
        return nil
        #endif
    }
}
