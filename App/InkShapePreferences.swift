import SwiftUI

@MainActor final class InkShapePreferences: ObservableObject {
    static let shared = InkShapePreferences()
    static let key = "tayya.shapeAssist.enabled"
    private let defaults: UserDefaults
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.key) } }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.key)
    }
}
