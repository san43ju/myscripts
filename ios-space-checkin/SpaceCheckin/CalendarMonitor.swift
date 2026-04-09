import Foundation
import EventKit
import UserNotifications
import Combine

enum NotificationConstants {
    static let categoryID = "SPACE_CHECKIN"
    static let idPrefix = "spacecheckin-"
    static let eventIDKey = "eventID"

    static func requestID(for eventID: String) -> String {
        idPrefix + eventID
    }
}

final class CalendarMonitor: ObservableObject {
    @Published var upcoming: [EKEvent] = []
    @Published var authorizationStatus: EKAuthorizationStatus = .notDetermined
    @Published var lastRefresh: Date?

    private let store = EKEventStore()
    private var refreshTimer: Timer?
    private var isObservingStore = false
    private var lastSignature: [EventSignature] = []

    var isAuthorized: Bool {
        if #available(iOS 17.0, *) {
            return authorizationStatus == .fullAccess
        } else {
            return authorizationStatus == .authorized
        }
    }

    deinit {
        refreshTimer?.invalidate()
        if isObservingStore {
            NotificationCenter.default.removeObserver(self)
        }
    }

    func requestAccessAndStart() {
        let handle: (Bool, Error?) -> Void = { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authorizationStatus = EKEventStore.authorizationStatus(for: .event)
                if let error = error { print("EventKit error: \(error)") }
                if self.isAuthorized { self.startRefreshing() }
            }
        }
        if #available(iOS 17.0, *) {
            store.requestFullAccessToEvents(completion: handle)
        } else {
            // store.requestAccess(to:) is deprecated on iOS 17+ but is the
            // only API available pre-17.
            store.requestAccess(to: .event, completion: handle)
        }
    }

    private func startRefreshing() {
        if !isObservingStore {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(storeChanged),
                name: .EKEventStoreChanged,
                object: store
            )
            isObservingStore = true
        }
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(
            withTimeInterval: 5 * 60, repeats: true
        ) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    @objc private func storeChanged() { refresh() }

    func refresh() {
        let settings = AppSettings.shared
        let now = Date()
        let predicate = store.predicateForEvents(
            withStart: now,
            end: now.addingTimeInterval(24 * 60 * 60),
            calendars: nil
        )
        let filter = settings.meetingKeywordFilter
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let events = store.events(matching: predicate)
            .filter { event in
                guard !event.isAllDay, event.eventIdentifier != nil else { return false }
                if filter.isEmpty { return true }
                let title = (event.title ?? "").lowercased()
                let notes = (event.notes ?? "").lowercased()
                return title.contains(filter) || notes.contains(filter)
            }
            .sorted { $0.startDate < $1.startDate }

        let signature = events.map { EventSignature(event: $0) }
        let leadMinutes = settings.leadTimeMinutes
        DispatchQueue.main.async {
            self.lastRefresh = Date()
            // Skip the @Published reassignment + notification reschedule when
            // nothing actually changed since the last poll.
            if signature == self.lastSignature { return }
            self.lastSignature = signature
            self.upcoming = events
            self.scheduleNotifications(for: events, leadMinutes: leadMinutes)
        }
    }

    private func scheduleNotifications(for events: [EKEvent], leadMinutes: Int) {
        let center = UNUserNotificationCenter.current()
        let ids = events.compactMap { $0.eventIdentifier.map(NotificationConstants.requestID(for:)) }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        let leadSeconds = TimeInterval(max(0, leadMinutes) * 60)

        for event in events {
            guard let eventID = event.eventIdentifier else { continue }
            let fireDate = event.startDate.addingTimeInterval(-leadSeconds)
            guard fireDate > Date() else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Space check-in"
            content.body = "Tap to check in to \"\(event.title ?? "your meeting")\""
            content.sound = .default
            content.userInfo = [NotificationConstants.eventIDKey: eventID]
            content.categoryIdentifier = NotificationConstants.categoryID

            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: fireDate
            )
            let request = UNNotificationRequest(
                identifier: NotificationConstants.requestID(for: eventID),
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            )
            center.add(request) { error in
                if let error = error {
                    print("Notification schedule error: \(error)")
                }
            }
        }
    }
}

private struct EventSignature: Equatable {
    let id: String
    let start: Date
    let title: String
    let lastModified: Date?

    init(event: EKEvent) {
        self.id = event.eventIdentifier ?? ""
        self.start = event.startDate
        self.title = event.title ?? ""
        self.lastModified = event.lastModifiedDate
    }
}

