import RingsCore
import SwiftUI

@main
struct TrackerWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @StateObject private var model = WatchModel.shared
    @StateObject private var recorder = WorkoutRecorder.shared
    @State private var path: [WatchRoute] = DebugLaunch.route.map { [$0] } ?? []
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchSync.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                RingsHomeView(model: model)
                    .navigationDestination(for: WatchRoute.self) { route in
                        switch route {
                        case .strain: StrainDetailView(model: model)
                        case .energy: EnergyDetailView(model: model)
                        case .mind: MindfulnessView(model: model)
                        case .workout: WatchWorkoutView(recorder: recorder)
                        case .meditation: WatchMeditationView(model: model)
                        }
                    }
            }
            .appearance(model.snapshot.appearance)
            // A session started on the iPhone opens its screen here by itself.
            .onReceive(recorder.$state.map { $0?.phase == .active ? $0?.sessionId : nil }.removeDuplicates()) { id in
                if id != nil, !path.contains(.workout) { path = [.workout] }
            }
            .task {
                await model.start()
                if DebugLaunch.startBreathing { model.startSession() }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                WatchSync.shared.requestSnapshot()
                Task { await model.refresh() }
            }
            if phase == .background { model.scheduleBackgroundRefresh() }
        }
        .backgroundTask(.appRefresh) { _ in
            await model.refresh()
            await model.scheduleBackgroundRefresh()
        }
    }
}

/// DEBUG launch arguments for screenshots: `-RingsDemo -RingsRoute strain|energy|mind|breath`.
enum DebugLaunch {
    private static var routeArgument: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-RingsRoute"), index + 1 < args.count else { return nil }
        return args[index + 1]
        #else
        return nil
        #endif
    }

    static var route: WatchRoute? {
        switch routeArgument {
        case "strain": return .strain
        case "energy": return .energy
        case "mind", "breath": return .mind
        case "workout": return .workout
        case "meditation": return .meditation
        default: return nil
        }
    }

    static var startBreathing: Bool { routeArgument == "breath" }
}
