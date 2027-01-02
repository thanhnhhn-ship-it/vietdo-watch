import Foundation
import AppIntents

/// Phím tắt Siri & Nút Action trên Apple Watch Ultra cho ViệtĐồ 3D (iOS 17+ / watchOS 10+).
public enum VietDoQuickActionKey {
    public static let pendingActionDefaultsKey = "vietdo_pending_quick_action_v6"
}

@available(iOS 17.0, watchOS 10.0, *)
public struct OpenVietDo3DIntent: AppIntent {
    public static var title: LocalizedStringResource = "Mở Bản đồ 3D ViệtĐồ"
    public static var description = IntentDescription("Mở nhanh bản đồ 3D ViệtĐồ với cảnh báo tốc độ P.127 và biển báo QCVN 41.")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("open_3d", forKey: VietDoQuickActionKey.pendingActionDefaultsKey)
        return .result()
    }
}

@available(iOS 17.0, watchOS 10.0, *)
public struct NavigateHomeIntent: AppIntent {
    public static var title: LocalizedStringResource = "Dẫn đường về Nhà bằng ViệtĐồ"
    public static var description = IntentDescription("Tự động tính đường 3D về Nhà riêng trên iPhone hoặc Apple Watch.")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("go_home", forKey: VietDoQuickActionKey.pendingActionDefaultsKey)
        return .result()
    }
}

@available(iOS 17.0, watchOS 10.0, *)
public struct NavigateWorkIntent: AppIntent {
    public static var title: LocalizedStringResource = "Dẫn đường đến Cơ quan bằng ViệtĐồ"
    public static var description = IntentDescription("Tự động tính đường 3D đến Cơ quan trên iPhone hoặc Apple Watch.")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("go_work", forKey: VietDoQuickActionKey.pendingActionDefaultsKey)
        return .result()
    }
}

@available(iOS 17.0, watchOS 10.0, *)
public struct SaveParkedCarIntent: AppIntent {
    public static var title: LocalizedStringResource = "Ghim vị trí đỗ xe bằng ViệtĐồ"
    public static var description = IntentDescription("Lưu nhanh vị trí đỗ xe hiện tại để tìm lại dễ dàng.")
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("park_here", forKey: VietDoQuickActionKey.pendingActionDefaultsKey)
        return .result()
    }
}

@available(iOS 17.0, watchOS 10.0, *)
public struct VietDoShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenVietDo3DIntent(),
            phrases: [
                "Mở \(.applicationName)",
                "Bản đồ 3D \(.applicationName)"
            ],
            shortTitle: "Mở ViệtĐồ 3D",
            systemImageName: "map.fill"
        )
        AppShortcut(
            intent: NavigateHomeIntent(),
            phrases: [
                "Về nhà bằng \(.applicationName)",
                "Dẫn đường về nhà trên \(.applicationName)"
            ],
            shortTitle: "Về Nhà 3D",
            systemImageName: "house.fill"
        )
        AppShortcut(
            intent: NavigateWorkIntent(),
            phrases: [
                "Đến cơ quan bằng \(.applicationName)",
                "Đi làm với \(.applicationName)"
            ],
            shortTitle: "Đến Cơ quan",
            systemImageName: "building.2.fill"
        )
        AppShortcut(
            intent: SaveParkedCarIntent(),
            phrases: [
                "Ghim đỗ xe bằng \(.applicationName)",
                "Lưu chỗ đỗ xe trên \(.applicationName)"
            ],
            shortTitle: "Ghim Đỗ xe 🅿️",
            systemImageName: "parkingsign.circle.fill"
        )
    }
}
