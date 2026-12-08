import Foundation
import UserNotifications
import BackgroundTasks

/// Thong bao ngay tren may khi sap het dung luong hoac sap het han.
enum Notifier {
    static let taskID = "com.seaconnect.wifinet.ios.refresh"

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Moi canh bao chi nhac toi da 1 lan moi ngay.
    static func check(_ a: Account) {
        guard a.status != "disabled" else { return }
        if !a.unlimited, let rem = a.remainingBytes {
            if rem <= 0 {
                fire("data-out", "Đã hết dung lượng WiFi", "Liên hệ quản lý WiFi trên tàu để được cộng thêm.")
            } else if rem < 500_000_000 || Double(rem) / Double(max(1, a.limitBytes)) < 0.1 {
                fire("data-low", "Sắp hết dung lượng WiFi", "Còn khoảng \(Fmt.gb(rem)) GB. Hãy dùng tiết kiệm hoặc liên hệ quản lý WiFi trên tàu.")
            }
        }
        if let exp = Fmt.date(a.expiresAt) {
            let left = exp.timeIntervalSinceNow
            if left > 0 && left < 2 * 86400 {
                fire("expiry", "Tài khoản WiFi sắp hết hạn", "Hết hạn lúc \(Fmt.when(a.expiresAt)).")
            }
        }
    }

    private static func fire(_ key: String, _ title: String, _ body: String) {
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let k = "notified-" + key
        if UserDefaults.standard.double(forKey: k) == day { return }
        UserDefaults.standard.set(day, forKey: k)
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        let req = UNNotificationRequest(identifier: k, content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: Lam moi nen
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            handle(task)
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: taskID)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task {
            let token = Keychain.get("token"), role = Keychain.get("role")
            if let token, role == "wifi",
               let me: MemberMe = try? await API.request("GET", "/api/wifi/me", token: token) {
                check(me.account)
            }
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }
}
