import Foundation
import SwiftUI

@MainActor
final class Session: ObservableObject {
    static let shared = Session()
    @Published private(set) var token: String?
    @Published private(set) var role: String?
    @Published var notice: String?

    private init() {
        token = Keychain.get("token")
        role = Keychain.get("role")
        #if DEBUG
        if let r = Demo.role {
            token = r == "none" ? nil : "demo"
            role = r == "none" ? nil : r
        }
        #endif
    }

    var isLoggedIn: Bool { token != nil && role != nil }

    /// Tra ve danh sach tau neu mot ten dang nhap trung o nhieu tau.
    func login(username: String, password: String, shipCode: String?) async throws -> [ShipInfo]? {
        var body: [String: Any] = ["username": username, "password": password]
        if let shipCode { body["ship_code"] = shipCode }
        let r: LoginResult = try await API.request("POST", "/api/app/login", body: body)
        if r.needShip == true { return r.ships ?? [] }
        guard let t = r.token, let role = r.role else { throw APIError.server("Đăng nhập không thành công") }
        Keychain.set(t, for: "token"); Keychain.set(role, for: "role")
        // luu de nut "Dang nhap WiFi tau" dung duoc ngay
        if role == "wifi" { Keychain.set(password, for: "wifipw") }
        token = t; self.role = role
        return nil
    }

    func logout(message: String? = nil) {
        Keychain.set(nil, for: "token"); Keychain.set(nil, for: "role"); Keychain.set(nil, for: "wifipw")
        token = nil; role = nil; notice = message
    }

    func call<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> T {
        do { return try await API.request(method, path, body: body, token: token) }
        catch APIError.unauthorized(let m) { logout(message: m); throw APIError.unauthorized(m) }
    }
}
