import SwiftUI
import WebKit

struct LoginView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var isModal = false

    @State private var mode = 1
    @State private var username = ""
    @State private var password = ""
    @State private var mobile = ""
    @State private var code = ""
    @State private var message = ""
    @State private var loading = false
    @State private var sendingCode = false
    @State private var countdown = 0
    @State private var accounts: [LoginAccount] = []
    @State private var showRegister = false

    var body: some View {
        Form {
            if accounts.isEmpty {
                Picker("登录方式", selection: $mode) {
                    Text("账号").tag(0)
                    Text("手机").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    TextField("用户名 / 邮箱", text: $username)
                        .textInputAutocapitalization(.never)
                    SecureField("密码", text: $password)
                    Button(loading ? "登录中…" : "登录") {
                        Task { await loginAccount() }
                    }
                    .disabled(loading)
                } else {
                    TextField("手机号", text: $mobile)
                        .keyboardType(.phonePad)
                    HStack {
                        TextField("验证码", text: $code)
                            .keyboardType(.numberPad)
                        Button(countdown > 0 ? "\(countdown)s" : (sendingCode ? "发送中…" : "发送验证码")) {
                            Task { await sendCode() }
                        }
                        .disabled(sendingCode || countdown > 0 || mobile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Button(loading ? "登录中…" : "登录") {
                        Task { await loginPhone(userid: nil) }
                    }
                    .disabled(loading)
                }
            } else {
                Section {
                    Text("该手机绑定多个账号，请选择要登录的账号")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    ForEach(accounts) { account in
                        Button {
                            Task { await loginPhone(userid: account.userid) }
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(urlString: account.pic, cornerRadius: 22)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(account.nickname.isEmpty ? "未命名用户" : account.nickname)
                                        .foregroundColor(.primary)
                                    Text("Lv \(account.grade) · UID \(account.userid)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .disabled(loading)
                    }
                    Button("返回登录") {
                        accounts = []
                        message = ""
                    }
                }
            }

            if !message.isEmpty {
                Text(message).foregroundColor(.secondary)
            }

            Section {
                Text("新注册账号请先在官方客户端中登录一次")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button("还没有账号？") {
                    showRegister = true
                }
            }
        }
        .navigationTitle("登录")
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showRegister) {
            NavigationView {
                KugouRegisterPage()
                    .navigationTitle("注册酷狗账号")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { showRegister = false }
                        }
                    }
            }
        }
        .task {
            await APIClient.shared.registerDeviceIfNeeded()
        }
    }

    private func loginAccount() async {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            message = "请输入登录邮箱"
            return
        }
        guard !password.isEmpty else {
            message = "请输入密码"
            return
        }
        loading = true
        defer { loading = false }
        do {
            await APIClient.shared.registerDeviceIfNeeded()
            let result = try await APIClient.shared.getPayload("/login", query: [
                "username": name,
                "password": password
            ])
            try await applyLogin(result.json, cookies: result.cookies)
        } catch {
            message = error.localizedDescription
        }
    }

    private func sendCode() async {
        let phone = mobile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phone.range(of: #"^1\d{10}$"#, options: .regularExpression) != nil else {
            message = "手机号格式错误"
            return
        }
        sendingCode = true
        defer { sendingCode = false }
        do {
            await APIClient.shared.registerDeviceIfNeeded()
            let json = try await APIClient.shared.get("/captcha/sent", query: ["mobile": phone])
            if JSONValue.int(json["status"]) == 1 {
                message = "验证码已发送"
                startCountdown()
            } else {
                message = APIError.failureMessage(from: json, httpStatus: 200)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func loginPhone(userid: String?) async {
        let phone = mobile.trimmingCharacters(in: .whitespacesAndNewlines)
        let verifyCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phone.range(of: #"^1\d{10}$"#, options: .regularExpression) != nil else {
            message = "手机号格式错误"
            return
        }
        guard !verifyCode.isEmpty else {
            message = "请输入验证码"
            return
        }
        loading = true
        defer { loading = false }
        do {
            await APIClient.shared.registerDeviceIfNeeded()
            var query = ["mobile": phone, "code": verifyCode]
            if let userid, !userid.isEmpty {
                query["userid"] = userid
            }
            let result = try await APIClient.shared.getPayload("/login/cellphone", query: query)
            let pending = LoginAccount.list(from: result.json)
            if !pending.isEmpty, userid == nil {
                accounts = pending
                message = "该手机绑定多个账号，请选择要登录的账号"
                return
            }
            try await applyLogin(result.json, cookies: result.cookies)
        } catch APIError.multipleAccounts(let list) {
            accounts = list
            message = "该手机绑定多个账号，请选择要登录的账号"
        } catch {
            message = error.localizedDescription
        }
    }

    private func applyLogin(_ json: [String: Any], cookies: [String: String]) async throws {
        let data = JSONValue.dictionary(json["data"]).isEmpty ? json : JSONValue.dictionary(json["data"])
        let profile = UserProfile(
            userid: firstCredential(data, cookies: cookies, keys: ["userid", "userId"]),
            token: firstCredential(data, cookies: cookies, keys: ["token"]),
            t1: firstCredential(data, cookies: cookies, keys: ["t1"]),
            nickname: JSONValue.firstString(data, keys: ["nickname", "username"]),
            pic: CoverURL.make(JSONValue.firstString(data, keys: ["pic", "avatar"])),
            vipToken: firstCredential(data, cookies: cookies, keys: ["vip_token", "vipToken"]),
            vipType: firstCredential(data, cookies: cookies, keys: ["vip_type", "vipType"])
        )
        guard !profile.token.isEmpty else {
            throw APIError.server(APIError.failureMessage(from: json, httpStatus: 200))
        }
        app.session.saveUser(profile)
        message = "登录成功，正在领取 VIP"
        accounts = []
        await app.claimVIP(manual: false)
        if !app.vipMessage.isEmpty {
            message = app.vipMessage
        }
        app.finishLogin()
        if !isModal {
            dismiss()
        }
    }

    private func firstCredential(_ data: [String: Any], cookies: [String: String], keys: [String]) -> String {
        let fromBody = JSONValue.firstString(data, keys: keys)
        if !fromBody.isEmpty { return fromBody }
        for key in keys {
            let value = (cookies[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, value != "undefined", value != "null" { return value }
        }
        return ""
    }

    private func startCountdown() {
        countdown = 60
        Task {
            while countdown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                countdown -= 1
            }
        }
    }
}

private struct KugouRegisterPage: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        if let url = URL(string: "https://activity.kugou.com/getvips/v-4163b2d0/index.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
