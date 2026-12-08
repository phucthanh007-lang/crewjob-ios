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
