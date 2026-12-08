import SwiftUI

struct MemberHomeView: View {
    @EnvironmentObject var session: Session
    @Environment(\.openURL) private var openURL
    @State private var me: MemberMe?
    @State private var loading = false
    @State private var error: String?
    @State private var showLogout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let me { content(me) }
                    else if loading { ProgressView().padding(.top, 80) }
                    if let error { Text(error).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center) }
                }
                .padding(16)
            }
            .refreshable { await load(refresh: true) }
            .navigationTitle("Wifi Net")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Link("Chính sách quyền riêng tư", destination: Config.privacyURL)
                        Link("Hỗ trợ", destination: Config.supportURL)
                        Button("Đăng xuất", role: .destructive) { showLogout = true }
                    } label: { Image(systemName: "person.crop.circle") }
                }
            }
            .confirmationDialog("Đăng xuất khỏi Wifi Net?", isPresented: $showLogout, titleVisibility: .visible) {
                Button("Đăng xuất", role: .destructive) { session.logout() }
                Button("Hủy", role: .cancel) {}
            }
        }
        .task { await load(refresh: false) }
    }

    @ViewBuilder
    private func content(_ d: MemberMe) -> some View {
        let a = d.account
        let low = !a.unlimited && (a.remainingBytes ?? 0) < 500_000_000
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tài khoản WiFi").font(.caption).foregroundColor(.secondary)
                    Text(a.username).font(.title3.bold())
                    if let n = a.fullName, !n.isEmpty { Text(n).font(.subheadline).foregroundColor(.secondary) }
                }
                Spacer()
                StatusChip(status: a.status)
            }
            if a.unlimited {
                VStack(spacing: 4) {
                    Text(Fmt.size(a.usedBytes)).font(.system(size: 40, weight: .bold, design: .rounded))
                    Text("đã dùng · không giới hạn dung lượng").font(.footnote).foregroundColor(.secondary)
                }.padding(.vertical, 10)
            } else {
                UsageRing(fraction: a.fractionUsed, low: low, remaining: a.remainingBytes ?? 0)
                    .frame(width: 190, height: 190).padding(.vertical, 6)
                HStack {
                    Text("Đã dùng ").foregroundColor(.secondary) + Text(Fmt.size(a.usedBytes)).bold()
                    Spacer()
                    Text("Tổng \(Fmt.gb(a.limitBytes)) GB").foregroundColor(.secondary)
                }.font(.subheadline)
            }
            if low && a.status != "disabled" {
                Notice("Sắp hết dung lượng. Liên hệ quản lý WiFi trên tàu để được cộng thêm.")
            }
            if a.status == "disabled" { Notice("Tài khoản đang bị khóa. Liên hệ quản lý WiFi trên tàu.") }
            if a.status == "expired" { Notice("Tài khoản đã hết hạn. Liên hệ quản lý WiFi trên tàu để gia hạn.") }
        }
        .padding(16).background(Color(.secondarySystemGroupedBackground)).cornerRadius(16)

        VStack(spacing: 10) {
            Row("Tàu", d.ship?.name ?? "-")
            if let p = a.planName { Row("Gói", p) }
            if let e = a.expiresAt, !e.isEmpty {
                Row(a.cycle == "monthly_renew" ? "Tự gia hạn" : "Hết hạn", Fmt.when(e))
            }
            Row("Kết nối", a.online ? "Đang kết nối" : "Không kết nối")
            Row("Cập nhật", Fmt.ago(d.router?.lastSync) + (d.router?.status != "online" ? " · router chưa liên lạc" : ""))
        }
        .padding(16).background(Color(.secondarySystemGroupedBackground)).cornerRadius(16)

        Button {
            let pw = d.password ?? Keychain.get("wifipw") ?? ""
            var c = URLComponents(string: Config.hotspotLogin)
            c?.queryItems = [URLQueryItem(name: "username", value: a.username), URLQueryItem(name: "password", value: pw)]
            if let u = c?.url { openURL(u) }
        } label: {
            Label("Đăng nhập WiFi tàu", systemImage: "wifi").frame(maxWidth: .infinity).padding(12)
        }
        .buttonStyle(.borderedProminent)

        Text("Hãy kết nối vào WiFi của tàu trước khi bấm. Số liệu lấy từ router trên tàu, có thể chậm vài phút. Kéo xuống để cập nhật.")
            .font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
    }

    private func load(refresh: Bool) async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let d: MemberMe = try await session.call("GET", "/api/wifi/me" + (refresh ? "?refresh=1" : ""))
            me = d
            Notifier.check(d.account)
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Thanh phan dung chung
struct UsageRing: View {
    let fraction: Double
    let low: Bool
    let remaining: Int64
    var body: some View {
        ZStack {
            Circle().stroke(Color(.systemGray5), lineWidth: 16)
            Circle().trim(from: 0, to: fraction)
                .stroke(low ? Color.orange : Color.accentColor,
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(Fmt.gb(remaining)).font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundColor(low ? .orange : .primary)
                Text("GB còn lại").font(.footnote).foregroundColor(.secondary)
            }
        }
    }
}

struct StatusChip: View {
    let status: String
    var body: some View {
        let good = status == "active" || status == "ready"
        let bad = status == "disabled" || status == "exhausted" || status == "expired" || status == "error"
        Text(Fmt.statusText(status)).font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((bad ? Color.red : good ? Color.green : Color.orange).opacity(0.15))
            .foregroundColor(bad ? .red : good ? .green : .orange)
            .clipShape(Capsule())
    }
}

struct Row: View {
    let k: String, v: String
    init(_ k: String, _ v: String) { self.k = k; self.v = v }
    var body: some View {
        HStack(alignment: .top) {
            Text(k).foregroundColor(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing)
        }.font(.subheadline)
    }
}

struct Notice: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.footnote).foregroundColor(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(Color.red.opacity(0.08)).cornerRadius(10)
    }
}
