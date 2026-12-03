import Foundation

/// Shared non-sensitive settings & optional local AI history storage backed by App Group UserDefaults.
public final class AppGroupStorage: @unchecked Sendable {
    public static let shared = AppGroupStorage()

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(suiteName: String = AstraConstants.appGroupID) {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    public init(userDefaults: UserDefaults) {
        self.defaults = userDefaults
    }

    /// False when this install was signed without the App Group entitlement. In that case the
    /// app and the keyboard extension each get a private copy of settings, so changes made in the
    /// app never reach the keyboard. The app surfaces this so the user can reinstall correctly.
    public static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AstraConstants.appGroupID) != nil
    }

    // MARK: - Settings

    public func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: AstraConstants.settingsKey),
              let decoded = try? decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    public func saveSettings(_ settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: AstraConstants.settingsKey)
    }

    // MARK: - Onboarding

    public var isOnboardingCompleted: Bool {
        get { defaults.bool(forKey: AstraConstants.onboardingCompletedKey) }
        set { defaults.set(newValue, forKey: AstraConstants.onboardingCompletedKey) }
    }

    // MARK: - Opt-in AI History (Never stores raw keystrokes)

    public func loadHistory() -> [AIHistoryItem] {
        guard let data = defaults.data(forKey: AstraConstants.historyKey),
              let items = try? decoder.decode([AIHistoryItem].self, from: data) else {
            return []
        }
        return items
    }

    public func appendHistoryItem(_ item: AIHistoryItem, maxItems: Int) {
        let maxItems = max(1, maxItems)
        var current = loadHistory()
        current.insert(item, at: 0)
        if current.count > maxItems {
            current = Array(current.prefix(maxItems))
        }
        if let data = try? encoder.encode(current) {
            defaults.set(data, forKey: AstraConstants.historyKey)
        }
    }

    public func clearHistory() {
        defaults.removeObject(forKey: AstraConstants.historyKey)
    }
}
