import SwiftUI
import WatchKit

@main
struct CyberdeckCompanionApp: App {
    @State private var settings: AppSettings
    @State private var repo: StatusRepository
    @Environment(\.scenePhase) private var scenePhase

    static let refreshTaskID = "pi-refresh"

    init() {
        let settings = AppSettings()
        #if DEBUG
        // Simulator convenience: `SIMCTL_CHILD_CDC_HOST=… SIMCTL_CHILD_CDC_TOKEN=… xcrun simctl launch …`
        // Debug builds only; release builds ignore the environment.
        let env = ProcessInfo.processInfo.environment
        if let host = env["CDC_HOST"] { settings.host = host }
        if let port = env["CDC_PORT"].flatMap(Int.init) { settings.port = port }
        if let token = env["CDC_TOKEN"] { settings.setToken(token) }
        if let demo = env["CDC_DEMO"] { settings.demoMode = demo == "1" }
        if let mode = env["CDC_MODE"].flatMap(StartMode.init(rawValue:)) { settings.startMode = mode }
        #endif
        _settings = State(initialValue: settings)
        _repo = State(initialValue: StatusRepository(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(repo)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                // Cached data is already on screen; now fetch fresh data.
                repo.resume()
            case .inactive:
                // Wrist down: stop polling, keep everything on screen.
                repo.pause()
            case .background:
                repo.pause()
                Self.scheduleBackgroundRefresh()
            @unknown default:
                repo.pause()
            }
        }
        .backgroundTask(.appRefresh(Self.refreshTaskID)) { _ in
            // One fetch to keep the complication honest, then book the next.
            // watchOS decides when this actually runs, within its budget.
            await repo.backgroundRefresh()
            await Self.scheduleBackgroundRefresh()
        }
    }

    @MainActor
    static func scheduleBackgroundRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date(timeIntervalSinceNow: 30 * 60),
            userInfo: refreshTaskID as NSString
        ) { _ in }
    }
}

/// Two full-screen modes, AI and SYSTEM, paged with the Digital Crown.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(StatusRepository.self) private var repo
    @State private var mode: StartMode?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            TabView(selection: Binding(get: { mode ?? settings.startMode }, set: { mode = $0 })) {
                // No page titles: the page dots show the mode, and the room goes to Berry.
                AIModeView()
                    .tag(StartMode.ai)
                    .accessibilityLabel("AI mode")
                SystemOverviewView()
                    .tag(StartMode.system)
                    .accessibilityLabel("System mode")
            }
            .tabViewStyle(.verticalPage)
            .containerBackground(for: .tabView) {
                // A faint berry glow behind AI mode, plain black behind System.
                if (mode ?? settings.startMode) == .ai {
                    RadialGradient(colors: [Deck.berryDeep.opacity(0.35), .black], center: .center, startRadius: 10, endRadius: 140)
                } else {
                    Color.black
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ConnectionDot()
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

/// Green: live. Violet: demo. Amber: connecting. Red: failing.
struct ConnectionDot: View {
    @Environment(StatusRepository.self) private var repo

    var body: some View {
        let (color, label, symbol): (Color, String, String) = switch repo.link {
        case .online: (Deck.normal, "Connected", "dot.radiowaves.left.and.right")
        case .demo: (Deck.voice, "Demo mode", "play.circle")
        case .connecting, .idle: (Deck.elevated, "Connecting", "antenna.radiowaves.left.and.right")
        case .failing: (Deck.high, "Disconnected", "wifi.slash")
        }
        Image(systemName: symbol)
            .foregroundStyle(color)
            .symbolEffect(.pulse, isActive: repo.link == .connecting)
            .accessibilityLabel(label)
    }
}
