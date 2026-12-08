import SwiftUI

struct LoginView: View {
    @EnvironmentObject var session: Session
    @State private var username = ""
    @State private var password = ""
    @State private var ships: [ShipInfo] = []
    @State private var shipCode = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "wifi")
                        .font(.system(size: 54, weight: .semibold))
                        .foregroundColor(.accentColor)
                        .padding(.top, 36)
                    Text("Wifi Net").font(.largeTitle.bold())
                    Text("Đăng nhập bằng tên đăng nhập và mật khẩu WiFi do quản lý WiFi trên tàu cấp.")
                        .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)

                    VStack(spacing: 12) {
                        TextField("Tên đăng nhập", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12).background(.thinMaterial).cornerRadius(10)
                        SecureField("Mật khẩu", text: $password)
                            .textContentType(.password)
                            .padding(12).background(.thinMaterial).cornerRadius(10)
                        if !ships.isEmpty {
                            Picker("Bạn đang ở tàu nào?", selection: $shipCode) {
                                ForEach(ships, id: \.code) { s in Text(s.name ?? s.code ?? "").tag(s.code ?? "") }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if let msg = error ?? session.notice {
                        Text(msg).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center)
                    }

                    Button(action: submit) {
                        HStack { if busy { ProgressView().tint(.white) }; Text("Đăng nhập").bold() }
                            .frame(maxWidth: .infinity).padding(14)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)

                    Text("Chưa có tài khoản? Hãy hỏi quản lý WiFi trên tàu của bạn.")
                        .font(.footnote).foregroundColor(.secondary)

                    HStack(spacing: 18) {
                        Link("Chính sách quyền riêng tư", destination: Config.privacyURL)
                        Link("Hỗ trợ", destination: Config.supportURL)
                    }.font(.footnote).padding(.top, 8)
                }
                .padding(.horizontal, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func submit() {
        error = nil; session.notice = nil; busy = true
        Task {
            defer { busy = false }
            do {
                let pick = ships.isEmpty ? nil : shipCode
                if let list = try await session.login(username: username.trimmingCharacters(in: .whitespaces),
                                                      password: password, shipCode: pick) {
                    ships = list; shipCode = list.first?.code ?? ""
                    error = "Tên đăng nhập này có ở nhiều tàu. Chọn tàu của bạn rồi đăng nhập lại."
                } else {
                    Notifier.requestPermission()
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
