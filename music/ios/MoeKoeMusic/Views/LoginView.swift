import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var app: AppModel
    @State private var mode = 0
    @State private var username = ""
    @State private var password = ""
    @State private var mobile = ""
    @State private var code = ""
    @State private var message = ""
    @State private var loading = false

    var body: some View {
        Form {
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
                    Button("发送验证码") {
                        Task { await sendCode() }
                    }
                }
                Button(loading ? "登录中…" : "登录") {
                    Task { await loginPhone() }
                }
                .disabled(loading)
            }

            if !message.isEmpty {
                Text(message).foregroundColor(.secondary)
            }
        }
        .navigationTitle("登录")
    }

    private func loginAccount() async {
        loading = true
        defer { loading = false }
        do {
            let json = try await APIClient.shared.get("/login", query: [
                "username": username,
                "password": password
            ])
            try applyLogin(json)
        } catch {
            message = error.localizedDescription
        }
    }

    private func sendCode() async {
        do {
            let json = try await APIClient.shared.get("/captcha/sent", query: ["mobile": mobile])
            message = JSONValue.int(json["status"]) == 1 ? "验证码已发送" : "验证码发送失败"
        } catch {
            message = error.localizedDescription
        }
    }

    private func loginPhone() async {
        loading = true
        defer { loading = false }
        do {
            let json = try await APIClient.shared.get("/login/cellphone", query: [
                "mobile": mobile,
                "code": code
            ])
            try applyLogin(json)
        } catch {
            message = error.localizedDescription
        }
    }

    private func applyLogin(_ json: [String: Any]) throws {
        let data = JSONValue.dictionary(json["data"])
        let profile = UserProfile(
            userid: JSONValue.firstString(data, keys: ["userid", "userId"]),
            token: JSONValue.firstString(data, keys: ["token"]),
            t1: JSONValue.firstString(data, keys: ["t1"]),
            nickname: JSONValue.firstString(data, keys: ["nickname", "username"]),
            pic: CoverURL.make(JSONValue.firstString(data, keys: ["pic", "avatar"]))
        )
        guard !profile.token.isEmpty else {
            throw APIError.server(JSONValue.string(json["data"]).isEmpty ? "登录失败" : JSONValue.string(json["error"]))
        }
        app.session.saveUser(profile)
        message = "登录成功"
    }
}
