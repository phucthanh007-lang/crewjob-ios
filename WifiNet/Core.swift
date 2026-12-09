import Foundation
import Security

// MARK: - Cau hinh
enum Config {
    static let baseURL = URL(string: "https://103-183-120-209.sslip.io")!
    static let hotspotLogin = "http://wifi.login/login"
    static let privacyURL = URL(string: "https://103-183-120-209.sslip.io/privacy/")!
    static let supportURL = URL(string: "https://103-183-120-209.sslip.io/support/")!
}

// MARK: - Mo hinh du lieu (khop /api/wifi/me va /api/shipadmin/*)
struct Account: Decodable, Identifiable, Equatable {
    let id: Int
    let username: String
    let fullName: String?
    let status: String
    let limitBytes: Int64
    let usedBytes: Int64
    let unlimited: Bool
    let planName: String?
    let cycle: String?
    let expiresAt: String?
    let remainingBytes: Int64?
    let online: Bool
    let lastUsedAt: String?
    let password: String?

    enum CodingKeys: String, CodingKey {
        case id, username, status, unlimited, cycle, online, password
        case fullName = "full_name"
        case limitBytes = "limit_bytes"
        case usedBytes = "used_bytes"
        case planName = "package"
        case expiresAt = "expires_at"
        case remainingBytes = "remaining_bytes"
        case lastUsedAt = "last_used_at"
    }

    var fractionUsed: Double {
        guard !unlimited, limitBytes > 0 else { return 0 }
        return min(1, Double(usedBytes) / Double(limitBytes))
    }
}

struct ShipInfo: Decodable, Equatable {
    let code: String?
    let name: String?
}

struct RouterInfo: Decodable, Equatable {
    let status: String?
    let lastSync: String?
    enum CodingKeys: String, CodingKey { case status; case lastSync = "last_sync" }
}

struct MemberMe: Decodable {
    let account: Account
    let ship: ShipInfo?
    let router: RouterInfo?
    let password: String?
}

struct Totals: Decodable {
    let accounts: Int
    let used: Int64
    let limitTotal: Int64
    enum CodingKeys: String, CodingKey { case accounts, used; case limitTotal = "limit_total" }
}

struct AdminName: Decodable { let username: String; let name: String? }

struct ShipAdminMe: Decodable {
    let admin: AdminName
    let ship: ShipInfo?
    let router: RouterInfo?
    let totals: Totals
    let topupChoices: [Int]
    enum CodingKeys: String, CodingKey {
        case admin, ship, router, totals
        case topupChoices = "topup_choices"
    }
}

struct LoginResult: Decodable {
    let token: String?
    let role: String?
    let needShip: Bool?
    let ships: [ShipInfo]?
    enum CodingKeys: String, CodingKey { case token, role, ships; case needShip = "need_ship" }
}

// MARK: - Loi
enum APIError: LocalizedError {
    case unauthorized(String)
    case server(String)
    var errorDescription: String? {
        switch self {
        case .unauthorized(let m), .server(let m): return m
        }
    }
}

// MARK: - Keychain
enum Keychain {
    private static let service = "com.seaconnect.wifinet.ios"
    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - API
enum API {
    static func request<T: Decodable>(_ method: String, _ path: String,
                                      body: [String: Any]? = nil, token: String? = nil) async throws -> T {
        #if DEBUG
        if Demo.role != nil, let d = Demo.json(for: path) { return try JSONDecoder().decode(T.self, from: d) }
        #endif
        var req = URLRequest(url: Config.baseURL.appendingPathComponent(path))
        if path.contains("?"), let u = URL(string: Config.baseURL.absoluteString + path) { req.url = u }
        req.httpMethod = method
        req.timeoutInterval = 20
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw APIError.server("Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code >= 400 {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            if code == 401 && !path.contains("login") { throw APIError.unauthorized(msg ?? "Vui lòng đăng nhập lại") }
            throw APIError.server(msg ?? "Có lỗi, thử lại sau")
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw APIError.server("Dữ liệu máy chủ trả về không hợp lệ") }
    }
}

// MARK: - Dinh dang
enum Fmt {
    static func gb(_ bytes: Int64?) -> String {
        let v = Double(bytes ?? 0) / 1e9
        return v.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "vi_VN")))
    }
    /// Duoi 1 GB hien MB cho de doc
    static func size(_ bytes: Int64) -> String {
        if bytes > 0 && bytes < 1_000_000_000 {
            let v = Double(bytes) / 1e6
            return v.formatted(.number.precision(.fractionLength(v < 10 ? 1 : 0)).locale(Locale(identifier: "vi_VN"))) + " MB"
        }
        return gb(bytes) + " GB"
    }
    private static let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    static func date(_ s: String?) -> Date? { s.flatMap { utc.date(from: $0) } }
    static func when(_ s: String?) -> String {
        guard let d = date(s) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: d)
    }
    static func ago(_ s: String?) -> String {
        guard let d = date(s) else { return "chưa có" }
        let sec = Date().timeIntervalSince(d)
        if sec < 90 { return "vừa xong" }
        if sec < 3600 { return "\(Int(sec / 60)) phút trước" }
        if sec < 86400 { return "\(Int(sec / 3600)) giờ trước" }
        return "\(Int(sec / 86400)) ngày trước"
    }
    static func statusText(_ s: String) -> String {
        switch s {
        case "queued": return "Đang chuẩn bị"
        case "ready": return "Chưa dùng"
        case "active": return "Đang dùng"
        case "exhausted": return "Hết data"
        case "disabled": return "Đã khóa"
        case "expired": return "Hết hạn"
        case "error": return "Lỗi"
        default: return s
        }
    }
}

// MARK: - Che do du lieu mau (chi co trong ban Debug, dung de chup anh man hinh)
#if DEBUG
enum Demo {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var role: String? {
        guard let i = args.firstIndex(of: "-demoRole"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static var openUser: Bool { args.contains("-demoOpenUser") }

    private static func ts(_ seconds: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date().addingTimeInterval(seconds))
    }
    private static let gb: Int64 = 1_000_000_000
    private static let ship: [String: Any] = ["code": "SEASTAR01", "name": "SEA STAR 01"]
    private static var router: [String: Any] { ["status": "online", "last_sync": ts(-90)] }

    private static func acc(_ id: Int, _ user: String, _ name: String, _ status: String,
                            limit: Int64, used: Int64, online: Bool, days: Double) -> [String: Any] {
        let d: [String: Any] = ["id": id, "username": user, "full_name": name, "status": status,
         "limit_bytes": limit * gb / 10, "used_bytes": used * gb / 10, "unlimited": false,
         "package": "Gói \(limit / 10) GB", "cycle": "fixed", "expires_at": ts(days * 86400),
         "remaining_bytes": max(0, (limit - used) * gb / 10), "online": online,
         "last_used_at": ts(online ? -60 : -7200)]
        return d
    }

    private static var users: [[String: Any]] {
        [acc(1, "TV2201", "Nguyễn Văn Hùng", "active", limit: 200, used: 74, online: true, days: 18),
         acc(2, "TV2202", "Trần Minh Đức", "active", limit: 100, used: 63, online: true, days: 12),
         acc(3, "TV2203", "Lê Quang Huy", "exhausted", limit: 50, used: 50, online: false, days: 9),
         acc(4, "TV2204", "Phạm Thanh Tùng", "active", limit: 200, used: 31, online: false, days: 25),
         acc(5, "TV2205", "Hoàng Văn Nam", "ready", limit: 100, used: 0, online: false, days: 30),
         acc(6, "TV2206", "Vũ Đình Long", "active", limit: 100, used: 88, online: true, days: 6),
         acc(7, "TV2207", "Đỗ Mạnh Cường", "disabled", limit: 50, used: 12, online: false, days: 14)]
    }

    static func json(for path: String) -> Data? {
        let obj: Any
        if path.hasPrefix("/api/wifi/me") {
            obj = ["account": users[0], "ship": ship, "router": router] as [String: Any]
        } else if path.hasPrefix("/api/shipadmin/me") {
            obj = ["admin": ["username": "master", "name": "Thuyền trưởng"] as [String: Any], "ship": ship, "router": router,
                   "totals": ["accounts": users.count, "used": Int64(318) * gb / 10, "limit_total": Int64(800) * gb / 10] as [String: Any],
                   "topup_choices": [5, 10, 20]] as [String: Any]
        } else if path.hasPrefix("/api/shipadmin/users") && path.hasSuffix("/topup") {
            obj = users[0]
        } else if path.hasPrefix("/api/shipadmin/users") && !path.dropFirst("/api/shipadmin/users".count).contains("/") {
            obj = users
        } else {
            obj = ["ok": true] as [String: Any]
        }
        return try? JSONSerialization.data(withJSONObject: obj)
    }
}
#endif
