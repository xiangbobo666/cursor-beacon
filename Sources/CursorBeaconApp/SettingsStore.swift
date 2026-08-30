import Foundation

enum SettingsStore {
    private static let hudVisibleKey = "hudVisible"
    private static let notifyOnRedKey = "notifyOnRed"
    private static let soundOnGreenKey = "soundOnGreen"
    private static let hudXKey = "hudX"
    private static let hudYKey = "hudY"

    static var hudVisible: Bool {
        get { UserDefaults.standard.object(forKey: hudVisibleKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: hudVisibleKey) }
    }

    static var notifyOnRed: Bool {
        get { UserDefaults.standard.object(forKey: notifyOnRedKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: notifyOnRedKey) }
    }

    static var soundOnGreen: Bool {
        get { UserDefaults.standard.object(forKey: soundOnGreenKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: soundOnGreenKey) }
    }

    static var hudOrigin: CGPoint? {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: hudXKey) != nil else { return nil }
            return CGPoint(x: defaults.double(forKey: hudXKey), y: defaults.double(forKey: hudYKey))
        }
        set {
            guard let newValue else { return }
            UserDefaults.standard.set(newValue.x, forKey: hudXKey)
            UserDefaults.standard.set(newValue.y, forKey: hudYKey)
        }
    }
}
