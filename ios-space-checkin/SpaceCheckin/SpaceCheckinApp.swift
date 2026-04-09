import SwiftUI
import UserNotifications

@main
struct SpaceCheckinApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var calendarMonitor = CalendarMonitor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(calendarMonitor)
                .task {
                    // Idempotent: iOS only prompts on the first call.
                    _ = try? await UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound, .badge])
                    calendarMonitor.requestAccessAndStart()
                }
        }
    }
}
