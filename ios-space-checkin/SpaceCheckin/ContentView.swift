import SwiftUI
import EventKit

struct ContentView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var calendarMonitor: CalendarMonitor
    @StateObject private var webController = SpaceWebController()

    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            spaceTab
                .tabItem { Label("Space", systemImage: "globe") }
                .tag(0)

            meetingsTab
                .tabItem { Label("Meetings", systemImage: "calendar") }
                .tag(1)

            settingsTab
                .tabItem { Label("Settings", systemImage: "gear") }
                .tag(2)
        }
    }

    private var spaceTab: some View {
        NavigationView {
            VStack(spacing: 0) {
                SpaceWebView(controller: webController, settings: settings)

                HStack {
                    Text(webController.status)
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button {
                        webController.checkIn(
                            selector: settings.checkinSelector,
                            keywords: settings.keywordList
                        )
                    } label: {
                        Label("Check In", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
            .navigationTitle("Space")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var meetingsTab: some View {
        NavigationView {
            Group {
                if !calendarMonitor.isAuthorized {
                    VStack(spacing: 12) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.system(size: 48))
                        Text("Calendar access is required to monitor meetings.")
                            .multilineTextAlignment(.center)
                        Button("Grant Access") {
                            calendarMonitor.requestAccessAndStart()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else if calendarMonitor.upcoming.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 48))
                        Text("No upcoming meetings in the next 24 hours.")
                            .foregroundColor(.secondary)
                    }
                } else {
                    List(calendarMonitor.upcoming, id: \.eventIdentifier) { event in
                        meetingRow(event)
                    }
                }
            }
            .navigationTitle("Upcoming")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        calendarMonitor.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func meetingRow(_ event: EKEvent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.title ?? "(no title)")
                .font(.headline)
            Text(event.startDate, style: .time)
                .font(.subheadline)
                .foregroundColor(.secondary)
            if let location = event.location, !location.isEmpty {
                Text(location)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack {
                Spacer()
                Button("Check in now") {
                    selectedTab = 0
                    webController.checkIn(
                        selector: settings.checkinSelector,
                        keywords: settings.keywordList
                    )
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private var settingsTab: some View {
        NavigationView {
            Form {
                Section(header: Text("Appspace URL"),
                        footer: Text("e.g. https://app16.cloud.appspace.com/console/#!/browse/reservations — replace app16 with your tenant's cloud shard.")) {
                    TextField("Appspace reservations URL", text: $settings.spaceURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section(header: Text("Check-in button"),
                        footer: Text("If a CSS selector is set, it is tried first. Otherwise the app scans buttons for any of the keywords below.")) {
                    TextField("CSS selector (optional)", text: $settings.checkinSelector)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Keywords (comma separated)", text: $settings.checkinKeywords)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Auto check-in when button appears", isOn: $settings.autoCheckinEnabled)
                }

                Section(header: Text("Calendar trigger"),
                        footer: Text("Only meetings whose title or notes contain this keyword fire automation. Leave blank to use every event.")) {
                    TextField("Meeting keyword filter", text: $settings.meetingKeywordFilter)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Stepper(value: $settings.leadTimeMinutes, in: 0...30) {
                        Text("Lead time: \(settings.leadTimeMinutes) min")
                    }
                }

                Section {
                    Button("Refresh meetings now") {
                        calendarMonitor.refresh()
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppSettings.shared)
        .environmentObject(CalendarMonitor())
}
