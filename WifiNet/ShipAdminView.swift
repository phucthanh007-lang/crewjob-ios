import SwiftUI

struct Ack: Decodable { let ok: Bool? }

struct ShipAdminView: View {
    @EnvironmentObject var session: Session
    @State private var me: ShipAdminMe?
    @State private var users: [Account] = []
    @State private var query = ""
    @State private var loading = false
    @State private var error: String?
    @State private var selected: Account?
    @State private var showLogout = false

    private var filtered: [Account] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return users }
        return users.filter { $0.username.lowercased().contains(q) || ($0.fullName ?? "").lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let me {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(me.ship?.name ?? "Tàu").font(.title3.bold())
                                Spacer()
                                let on = me.router?.status == "online"
                                Text(on ? "Router online" : "Router mất liên lạc").font(.caption.bold())
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background((on ? Color.green : Color.red).opacity(0.15))
                                    .foregroundColor(on ? .green : .red).clipShape(Capsule())
                            }
                            HStack {
                                Stat("\(me.totals.accounts)", "tài khoản")
                                Stat("\(users.filter { $0.online }.count)", "đang online")
                                Stat(Fmt.size(me.totals.used), "đã dùng")
                            }
                            Text("Cập nhật \(Fmt.ago(me.router?.lastSync))").font(.footnote).foregroundColor(.secondary)
                        }.padding(.vertical, 4)
                    }
                }
                if let error { Section { Text(error).font(.footnote).foregroundColor(.red) } }
                Section("Tài khoản trên tàu") {
                    ForEach(filtered) { u in
                        Button { selected = u } label: { UserRow(u: u) }.buttonStyle(.plain)
                    }
                    if filtered.isEmpty && !loading { Text("Không có tài khoản").foregroundColor(.secondary) }
                }
            }
            .searchable(text: $query, prompt: "Tìm tài khoản")
            .refreshable { await load(force: true) }
            .navigationTitle("Quản lý WiFi tàu")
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
            .sheet(item: $selected) { u in
                UserSheet(user: u, choices: me?.topupChoices ?? [5, 10, 20]) { await load(force: false) }
                    .environmentObject(session)
                    .presentationDetents([.medium, .large])
            }
        }
        .task { await load(force: false) }
    }

    private func load(force: Bool) async {
        loading = true; error = nil
        defer { loading = false }
        do {
            if force { _ = try? await (session.call("POST", "/api/shipadmin/refresh") as Ack) }
            me = try await session.call("GET", "/api/shipadmin/me")
            users = try await session.call("GET", "/api/shipadmin/users")
            #if DEBUG
            if Demo.openUser, selected == nil { selected = users.first }
            #endif
        } catch { self.error = error.localizedDescription }
    }
}

struct Stat: View {
    let big: String, small: String
    init(_ b: String, _ s: String) { big = b; small = s }
    var body: some View {
        VStack { Text(big).font(.headline); Text(small).font(.caption).foregroundColor(.secondary) }
            .frame(maxWidth: .infinity)
    }
}

struct UserRow: View {
    let u: Account
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if u.online { Circle().fill(Color.green).frame(width: 8, height: 8) }
                Text(u.username).font(.headline)
                Spacer()
                StatusChip(status: u.status)
            }
            if let n = u.fullName, !n.isEmpty { Text(n).font(.subheadline).foregroundColor(.secondary) }
            if u.unlimited {
                Text("Đã dùng \(Fmt.size(u.usedBytes)) · không giới hạn").font(.footnote).foregroundColor(.secondary)
            } else {
                ProgressView(value: u.fractionUsed)
                HStack {
                    Text("Đã dùng \(Fmt.size(u.usedBytes)) / \(Fmt.gb(u.limitBytes)) GB")
                    Spacer()
                    Text("Còn \(Fmt.gb(u.remainingBytes)) GB").bold()
                }.font(.footnote).foregroundColor(.secondary)
            }
        }.padding(.vertical, 2)
    }
}

struct UserSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    let user: Account
    let choices: [Int]
    let onChange: () async -> Void
    @State private var busy = false
    @State private var message: String?
    @State private var isError = false
    @State private var confirmTopup: Int?

    var body: some View {
        NavigationStack {
            List {
                Section { UserRow(u: user) }
                if let p = user.planName { Section { Row("Gói", p) } }
                if let e = user.expiresAt, !e.isEmpty { Section { Row("Hết hạn", Fmt.when(e)) } }
                Section("Cộng thêm dung lượng") {
                    HStack {
                        ForEach(choices, id: \.self) { gb in
                            Button("+\(gb) GB") { confirmTopup = gb }
                                .buttonStyle(.bordered).disabled(busy)
                        }
                    }
                }
                Section("Thao tác") {
                    Button("Ngắt kết nối thiết bị (đăng nhập lại)") { run("kick", "Đã ngắt kết nối") }
                    if user.status == "disabled" {
                        Button("Mở khóa tài khoản") { run("enable", "Đã mở khóa") }
                    } else {
                        Button("Khóa tài khoản", role: .destructive) { run("disable", "Đã khóa") }
                    }
                }.disabled(busy)
                if let message {
                    Section { Text(message).foregroundColor(isError ? .red : .green).font(.footnote) }
                }
            }
            .navigationTitle(user.username)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Xong") { dismiss() } } }
            .alert("Cộng thêm dung lượng?", isPresented: Binding(get: { confirmTopup != nil }, set: { if !$0 { confirmTopup = nil } })) {
                Button("Cộng \(confirmTopup ?? 0) GB") { if let g = confirmTopup { topup(g) } }
                Button("Hủy", role: .cancel) {}
            } message: { Text("Cộng \(confirmTopup ?? 0) GB cho tài khoản \(user.username).") }
        }
    }

    private func run(_ action: String, _ done: String) {
        busy = true; message = nil
        Task {
            defer { busy = false }
            do {
                let _: Ack = try await session.call("POST", "/api/shipadmin/users/\(user.id)/\(action)", body: [:])
                isError = false; message = done
                await onChange()
            } catch { isError = true; message = error.localizedDescription }
        }
    }

    private func topup(_ gb: Int) {
        busy = true; message = nil
        Task {
            defer { busy = false }
            do {
                let _: Account = try await session.call("POST", "/api/shipadmin/users/\(user.id)/topup", body: ["gb": gb])
                isError = false; message = "Đã cộng \(gb) GB"
                await onChange()
            } catch { isError = true; message = error.localizedDescription }
        }
    }
}
