import Foundation
import Combine

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let spaceURL = "spaceURL"
        static let checkinSelector = "checkinSelector"
        static let autoCheckinEnabled = "autoCheckinEnabled"
        static let checkinKeywords = "checkinKeywords"
        static let meetingKeywordFilter = "meetingKeywordFilter"
        static let leadTimeMinutes = "leadTimeMinutes"
    }

    @Published var spaceURL: String {
        didSet { defaults.set(spaceURL, forKey: Key.spaceURL) }
    }

    /// Optional CSS selector override. Empty string falls back to keyword matching.
    @Published var checkinSelector: String {
        didSet { defaults.set(checkinSelector, forKey: Key.checkinSelector) }
    }

    @Published var autoCheckinEnabled: Bool {
        didSet { defaults.set(autoCheckinEnabled, forKey: Key.autoCheckinEnabled) }
    }

    @Published var checkinKeywords: String {
        didSet {
            defaults.set(checkinKeywords, forKey: Key.checkinKeywords)
            keywordList = Self.parseKeywords(checkinKeywords)
        }
    }

    /// Only events whose title or notes contain this keyword fire automation.
    @Published var meetingKeywordFilter: String {
        didSet { defaults.set(meetingKeywordFilter, forKey: Key.meetingKeywordFilter) }
    }

    @Published var leadTimeMinutes: Int {
        didSet { defaults.set(leadTimeMinutes, forKey: Key.leadTimeMinutes) }
    }

    /// Cached parse of `checkinKeywords` so SwiftUI re-renders don't re-split on every body call.
    @Published private(set) var keywordList: [String]

    private init() {
        let defaultKeywords = "check in,check-in,checkin,confirm,i'm here"
        self.spaceURL = defaults.string(forKey: Key.spaceURL)
            ?? "https://app16.cloud.appspace.com/console/#!/browse/reservations"
        self.checkinSelector = defaults.string(forKey: Key.checkinSelector) ?? ""
        self.autoCheckinEnabled = defaults.object(forKey: Key.autoCheckinEnabled) as? Bool ?? true
        let storedKeywords = defaults.string(forKey: Key.checkinKeywords) ?? defaultKeywords
        self.checkinKeywords = storedKeywords
        self.keywordList = Self.parseKeywords(storedKeywords)
        self.meetingKeywordFilter = defaults.string(forKey: Key.meetingKeywordFilter) ?? ""
        self.leadTimeMinutes = defaults.object(forKey: Key.leadTimeMinutes) as? Int ?? 1
    }

    private static func parseKeywords(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }
}
