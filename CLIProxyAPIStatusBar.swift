import SwiftUI
import AppKit
import Security
import ServiceManagement
import OSLog

private let proxyLog = Logger(subsystem: "io.smlee.cliproxyapi.statusbar", category: "refresh")

private let defaultDashboardURL = "http://127.0.0.1:9317"

struct OAuthLogin {
    let provider: String
    let url: URL
    let state: String
    let userCode: String?
    let revision: Int?
    let dashboard: String
}

struct ProxySnapshot {
    let fetchedAt: Date
    let usage: UsageOverview?
    let credentials: [CredentialSummary]
    let modelCount: Int?
    let period: UsagePeriod
    let usageError: String?
    let accountUsage: [String: AccountUsage]
    let serverVersion: String?
    let coreStatus: String
}

enum ProxyError: LocalizedError {
    case invalidURL
    case loginRequired
    case server(Int, String)
    case invalidResponse(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "서버 주소가 올바르지 않습니다."
        case .loginRequired: return "대시보드 비밀번호로 로그인해 주세요."
        case let .server(code, detail): return "서버 응답 \(code): \(detail)"
        case let .invalidResponse(detail): return "응답을 읽을 수 없습니다: \(detail)"
        }
    }
}

private enum PasswordStore {
    static let service = "local.cli-proxy-api.statusbar"

    static func exists(for url: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: url,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    static func read(for url: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: url,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ password: String, for url: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: url
        ]
        let data = Data(password.utf8)
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw ProxyError.server(Int(updated), "비밀번호 저장 실패") }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw ProxyError.server(Int(status), "비밀번호 저장 실패") }
    }

    static func delete(for url: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: url
        ]
        SecItemDelete(query as CFDictionary)
    }
}

final class ProxyClient: @unchecked Sendable {
    private let session: URLSession
    private let baseURL: URL
    private let lock = NSLock()
    private var authenticated = false
    private var cachedVersion: String?
    private var cachedConnection: (revision: Int, remote: Bool)?

    init(baseURL: String, configuration: URLSessionConfiguration = .default) throws {
        guard let url = URL(string: baseURL), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { throw ProxyError.invalidURL }
        self.baseURL = url
        configuration.timeoutIntervalForRequest = 24
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        self.session = URLSession(configuration: configuration)
    }

    func invalidate() {
        session.finishTasksAndInvalidate()
    }

    func resetAuthCache() {
        lock.withLock {
            authenticated = false
            cachedConnection = nil
        }
    }

    var isAuthenticated: Bool {
        lock.withLock { authenticated }
    }

    func authenticate(forceLogin: Bool = false, password: () async -> String?) async throws -> String? {
        if !forceLogin {
            let cached: (Bool, String?) = lock.withLock { (authenticated, cachedVersion) }
            if cached.0 { return cached.1 }
        }
        let status = try await send(path: "/api/auth/status", method: "GET")
        guard let auth = status as? [String: Any] else { throw ProxyError.invalidResponse("인증 상태") }
        let version = auth["version"] as? String
        if auth["authRequired"] as? Bool == false || (!forceLogin && auth["authenticated"] as? Bool == true) {
            lock.withLock {
                authenticated = true
                cachedVersion = version
            }
            return version
        }
        guard let password = await password(), !password.isEmpty else { throw ProxyError.loginRequired }
        let response = try await send(path: "/api/auth/login", method: "POST", body: ["password": password, "remember": true])
        guard (response as? [String: Any])?["ok"] as? Bool == true else { throw ProxyError.loginRequired }
        lock.withLock {
            authenticated = true
            cachedVersion = version
        }
        return version
    }

    private func connection(forceRefresh: Bool = false) async throws -> (revision: Int, remote: Bool) {
        if !forceRefresh, let cached = lock.withLock({ cachedConnection }) {
            return cached
        }
        let state = try await object("get_cpa_connection")
        guard let revision = state["revision"] as? Int else { throw ProxyError.invalidResponse("CPA connection") }
        let value = (revision, state["remoteActive"] as? Bool == true)
        lock.withLock { cachedConnection = value }
        return value
    }

    private static func parseCredentials(from response: [String: Any]) throws -> [CredentialSummary] {
        guard let files = response["files"] as? [[String: Any]] else {
            throw ProxyError.invalidResponse("인증 파일")
        }
        return files.filter { file in
            let name = (file["name"] as? String ?? "").lowercased()
            let source = (file["source"] as? String ?? "").lowercased()
            let kinds = ["account_type", "auth_kind", "authKind"].compactMap { file[$0] as? String }
            return name.hasSuffix(".json") && (source.isEmpty || source == "file")
                && file["runtime_only"] as? Bool != true && file["runtimeOnly"] as? Bool != true
                && !kinds.contains { $0.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") == "apikey" }
        }.enumerated().map { CredentialSummary(json: $0.element, position: $0.offset) }
    }

    func fetchCredentials() async throws -> [CredentialSummary] {
        let target = try await connection()
        let managementRevision = target.remote ? target.revision : nil
        let credentialResponse = try await management("/credentials", revision: managementRevision)
        return try Self.parseCredentials(from: credentialResponse)
    }

    func quota(for credential: CredentialSummary) async throws -> AccountQuota? {
        let target = try await connection()
        return try await quota(for: credential, revision: target.remote ? target.revision : nil)
    }

    private func object(_ name: String, args: [String: Any] = [:]) async throws -> [String: Any] {
        guard let value = try await rpc(name, args: args) as? [String: Any] else {
            throw ProxyError.invalidResponse(name)
        }
        return value
    }

    private func management(_ path: String, revision: Int?, method: String = "GET",
                            body: [String: Any]? = nil, timeoutMs: Int? = nil) async throws -> [String: Any] {
        var request: [String: Any] = ["method": method, "path": path]
        request["targetRevision"] = revision
        request["body"] = body
        if let timeoutMs {
            request["timeoutMs"] = timeoutMs
        } else if path == "/requests/api-call" {
            request["timeoutMs"] = 10_000
        }
        return try await object("management_request", args: ["request": request])
    }

    func snapshot(period: UsagePeriod, serverVersion: String?) async throws -> ProxySnapshot {
        let target = try await connection(forceRefresh: true)
        let managementRevision = target.remote ? target.revision : nil
        let end = Date()
        let args: [String: Any] = ["targetRevision": target.revision, "query": period.query(ending: end)]
        async let overviewResult = readUsage(args: args)
        async let upstreamResult = try? object("get_usage_analysis", args: args)
        async let credentialResult = management("/credentials", revision: managementRevision)
        async let modelsResult = try? rpc("get_core_models", args: managementRevision.map { ["targetRevision": $0] } ?? [:])
        async let coreResult = try? object("get_core_status")
        let credentialResponse = try await credentialResult
        let credentials = try Self.parseCredentials(from: credentialResponse)

        let categories = await upstreamResult?["upstreams"] as? [[String: Any]]
        var accountUsage: [String: AccountUsage] = [:]
        for category in categories ?? [] {
            guard let key = category["key"] as? String, key.hasPrefix("auth:") else { continue }
            accountUsage[String(key.dropFirst(5))] = AccountUsage(json: category)
        }
        let modelResponse = await modelsResult
        let modelCount: Int?
        if let values = modelResponse as? [Any] { modelCount = values.count }
        else if let object = modelResponse as? [String: Any], let values = (object["models"] ?? object["data"]) as? [Any] { modelCount = values.count }
        else { modelCount = nil }
        let coreResponse = await coreResult
        let coreStatus = (target.remote || coreResponse?["running"] as? Bool == true) ? "Running" : "Core status unknown"
        let overview = await overviewResult
        return ProxySnapshot(fetchedAt: end, usage: overview.0, credentials: credentials, modelCount: modelCount,
                             period: period, usageError: overview.1, accountUsage: accountUsage,
                             serverVersion: serverVersion, coreStatus: coreStatus)
    }

    private func readUsage(args: [String: Any]) async -> (UsageOverview?, String?) {
        do {
            let payload = try await object("get_usage_overview", args: args)
            guard let summary = UsageOverview(json: payload) else { throw ProxyError.invalidResponse("사용량 요약") }
            return (summary, nil)
        } catch { return (nil, error.localizedDescription) }
    }

    func quota(for credential: CredentialSummary, revision: Int?) async throws -> AccountQuota? {
        guard !credential.disabled, let index = credential.authIndex else { return nil }
        if let plugin = credential.quotaPlugin {
            let json = try await management("/plugins/\(plugin)/quota", revision: revision,
                method: "POST", body: ["auth_index": index])
            let quota = AccountQuota(provider: "plugin", json: json)
            return quota.windows.isEmpty ? nil : quota
        }
        let providerLower = credential.provider.lowercased()
        let url: String
        var header = ["Authorization": "Bearer $TOKEN$", "Accept": "application/json"]
        switch providerLower {
        case "claude", "anthropic":
            url = "https://api.anthropic.com/api/oauth/usage?cedar_ember=1"
            header["anthropic-beta"] = "oauth-2025-04-20"
            header["User-Agent"] = "claude-cli/2.1.321 (external, cli)"
        case "codex", "openai":
            url = "https://chatgpt.com/backend-api/wham/usage"
            header["ChatGPT-Account-Id"] = credential.accountID
            header["User-Agent"] = "codex-tui"
        case "copilot":
            url = "https://api.github.com/copilot_internal/user"
            header["User-Agent"] = "copilot/1.0.114"
        default: return nil
        }
        let requestHeaders = header
        var codexCreditHeaders = header
        codexCreditHeaders["OpenAI-Beta"] = "codex-1"
        codexCreditHeaders["Originator"] = "Codex Desktop"
        let finalCodexCreditHeaders = codexCreditHeaders
        async let usageTask = providerPayload(index: index, url: url, header: requestHeaders, revision: revision)
        async let claudeProfileTask: [String: Any]? = ["claude", "anthropic"].contains(providerLower)
            ? (try? await providerPayload(index: index, url: "https://api.anthropic.com/api/oauth/profile", header: requestHeaders, revision: revision))
            : nil
        async let codexCreditsTask: [String: Any]? = ["codex", "openai"].contains(providerLower)
            ? (try? await providerPayload(index: index, url: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits", header: finalCodexCreditHeaders, revision: revision))
            : nil
        var quotaJSON = try await usageTask
        if let profile = await claudeProfileTask {
            quotaJSON["claude_profile"] = profile
        }
        if let credits = await codexCreditsTask,
           credits["available_count"] != nil || credits["availableCount"] != nil || credits["credits"] != nil || credits["items"] != nil {
            quotaJSON["rate_limit_reset_credits"] = credits
        }
        let quota = AccountQuota(provider: providerLower, json: quotaJSON)
        guard !quota.windows.isEmpty else { throw ProxyError.invalidResponse("quota windows") }
        return quota
    }

    func consumeQuotaReset(for credential: CredentialSummary, option: QuotaResetOption, requestID: String) async throws -> String {
        guard !credential.disabled, let index = credential.authIndex else {
            throw ProxyError.invalidResponse("Account is disabled or missing auth index")
        }
        let target = try await connection()
        let revision = target.remote ? target.revision : nil

        switch option.kind {
        case .claudeGrant(let grantID, let cachedOrgID, _, _):
            let claudeHeaders = [
                "Authorization": "Bearer $TOKEN$",
                "Accept": "application/json",
                "Content-Type": "application/json",
                "anthropic-beta": "oauth-2025-04-20",
                "User-Agent": "claude-cli/2.1.321 (external, cli)",
            ]
            let orgID: String
            if let cachedOrgID, !cachedOrgID.isEmpty {
                orgID = cachedOrgID.lowercased()
            } else {
                let profile = try await providerPayload(
                    index: index,
                    url: "https://api.anthropic.com/api/oauth/profile",
                    header: claudeHeaders,
                    revision: revision
                )
                guard let uuid = ((profile["organization"] as? [String: Any])?["uuid"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !uuid.isEmpty else {
                    throw ProxyError.invalidResponse("Missing Claude organization UUID")
                }
                orgID = uuid.lowercased()
            }
            let bodyData = try JSONSerialization.data(withJSONObject: [
                "program": "cedar_ember",
                "grant_id": grantID,
                "request_id": requestID,
            ])
            guard let bodyString = String(data: bodyData, encoding: .utf8) else {
                throw ProxyError.invalidResponse("Invalid reset payload")
            }
            let result = try await providerPost(
                index: index,
                url: "https://api.anthropic.com/api/organizations/\(orgID)/reset_rate_limits",
                header: claudeHeaders,
                data: bodyString,
                revision: revision,
                timeoutMs: 25_000
            )
            if result.statusCode == 429 { throw ProxyError.server(429, "Rate limited by Anthropic — try again shortly.") }
            if result.statusCode == 401 || result.statusCode == 403 { throw ProxyError.server(result.statusCode, "Authentication rejected by Anthropic.") }
            guard (200..<300).contains(result.statusCode) else {
                throw ProxyError.server(result.statusCode, "Reset request failed (HTTP \(result.statusCode))")
            }
            let code = (result.json?["result"] as? String ?? "").lowercased()
            switch code {
            case "reset":
                return "\(option.shortTitle) applied (\(option.detailText))."
            case "already_used":
                return "This reset grant was already redeemed."
            case "not_limited":
                throw ProxyError.invalidResponse("This reset grant requires the account to be at its limit.")
            case "cooldown":
                throw ProxyError.invalidResponse("Reset is currently in cooldown.")
            case "ineligible":
                throw ProxyError.invalidResponse("This account is not eligible for this reset grant.")
            case "unavailable":
                throw ProxyError.invalidResponse("This reset grant is no longer available.")
            default:
                throw ProxyError.invalidResponse("Unexpected reset response: \(code.isEmpty ? "empty" : code)")
            }

        case .codexCredit(let cachedCreditID):
            var headers = [
                "Authorization": "Bearer $TOKEN$",
                "Accept": "application/json",
                "Content-Type": "application/json",
                "User-Agent": "codex-tui",
                "OpenAI-Beta": "codex-1",
                "Originator": "Codex Desktop",
            ]
            if let accountID = credential.accountID, !accountID.isEmpty {
                headers["ChatGPT-Account-Id"] = accountID
            }
            var creditID = cachedCreditID
            if let latest = try? await providerPayload(
                index: index,
                url: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits",
                header: headers,
                revision: revision
            ), let parsed = parseCodexResetOption(latest), case .codexCredit(let freshID) = parsed.kind, freshID != nil {
                creditID = freshID
            }
            var bodyObject: [String: Any] = ["redeem_request_id": requestID]
            if let creditID, !creditID.isEmpty {
                bodyObject["credit_id"] = creditID
            }
            let bodyData = try JSONSerialization.data(withJSONObject: bodyObject)
            guard let bodyString = String(data: bodyData, encoding: .utf8) else {
                throw ProxyError.invalidResponse("Invalid reset payload")
            }
            let result = try await providerPost(
                index: index,
                url: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits/consume",
                header: headers,
                data: bodyString,
                revision: revision,
                timeoutMs: 25_000
            )
            guard (200..<300).contains(result.statusCode) else {
                throw ProxyError.server(result.statusCode, "Codex reset credit failed (HTTP \(result.statusCode))")
            }
            if let windowsReset = (result.json?["windows_reset"] ?? result.json?["windowsReset"]) as? Int {
                return windowsReset == 1 ? "Reset 1 quota window." : "Reset \(windowsReset) quota windows."
            }
            return "Codex reset credit redeemed."
        }
    }

    private func providerPost(index: String, url: String, header: [String: String], data: String,
                              revision: Int?, timeoutMs: Int) async throws -> (statusCode: Int, json: [String: Any]?) {
        let payload = try await management("/requests/api-call", revision: revision, method: "POST",
            body: ["authIndex": index, "method": "POST", "url": url, "header": header, "data": data],
            timeoutMs: timeoutMs)
        let code = (payload["status_code"] ?? payload["statusCode"]) as? Int ?? 0
        let raw = payload["body"] ?? payload["bodyText"]
        let json: [String: Any]?
        if let body = raw as? String { json = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] }
        else { json = raw as? [String: Any] }
        return (code, json)
    }

    private func providerPayload(index: String, url: String, header: [String: String], revision: Int?) async throws -> [String: Any] {
        let payload = try await management("/requests/api-call", revision: revision, method: "POST",
            body: ["authIndex": index, "method": "GET", "url": url, "header": header])
        let code = (payload["status_code"] ?? payload["statusCode"]) as? Int ?? 0
        guard (200..<300).contains(code) else { throw ProxyError.server(code, "Quota unavailable") }
        let raw = payload["body"] ?? payload["bodyText"]
        let json: [String: Any]?
        if let body = raw as? String { json = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] }
        else { json = raw as? [String: Any] }
        guard let json else { throw ProxyError.invalidResponse("quota") }
        return json
    }

    func quotas(for credentials: [CredentialSummary]) async throws -> [(String, Result<AccountQuota?, Error>)] {
        let target = try await connection()
        let revision = target.remote ? target.revision : nil
        var outcomes: [(String, Result<AccountQuota?, Error>)] = []
        for offset in stride(from: 0, to: credentials.count, by: 4) {
            let batch = Array(credentials.dropFirst(offset).prefix(4))
            let results = await withTaskGroup(of: (String, Result<AccountQuota?, Error>).self) { group in
                for credential in batch {
                    group.addTask {
                        do { return (credential.id, .success(try await self.quota(for: credential, revision: revision))) }
                        catch { return (credential.id, .failure(error)) }
                    }
                }
                var results: [(String, Result<AccountQuota?, Error>)] = []
                for await result in group { results.append(result) }
                return results
            }
            outcomes += results
        }
        return outcomes
    }

    func modifyCredential(_ credential: CredentialSummary, path: String, fields: [String: Any]) async throws {
        let target = try await connection()
        var body = fields
        body["name"] = credential.name
        if path == "/credentials/status", let authIndex = credential.authIndex {
            body["auth_index"] = authIndex
        }
        _ = try await management(path, revision: target.remote ? target.revision : nil, method: "PATCH", body: body)
    }

    func refreshCredential(_ credential: CredentialSummary) async throws {
        let target = try await connection()
        var body: [String: Any] = ["name": credential.name]
        if let authIndex = credential.authIndex {
            body["auth_index"] = authIndex
        }
        let result = try await management("/credentials/refresh", revision: target.remote ? target.revision : nil,
                                          method: "POST", body: body, timeoutMs: 60_000)
        guard result["ok"] as? Bool == true else {
            throw ProxyError.invalidResponse("Credential refresh failed")
        }
    }

    func resetCooldown(_ credential: CredentialSummary) async throws {
        guard let authIndex = credential.authIndex else {
            throw ProxyError.invalidResponse("Missing auth index")
        }
        let target = try await connection()
        let result = try await management("/routing/cooldown/reset", revision: target.remote ? target.revision : nil,
                                          method: "POST", body: ["auth_index": authIndex])
        guard result["status"] as? String == "ok" else {
            throw ProxyError.invalidResponse("Cooldown reset failed")
        }
    }

    func startOAuth(provider: String) async throws -> OAuthLogin {
        let target = try await connection()
        let revision = target.remote ? target.revision : nil
        var arguments: [String: Any] = ["provider": provider, "browser": "none"]
        arguments["targetRevision"] = revision
        let json = try await object("start_oauth_login", args: arguments)
        guard let address = json["url"] as? String, let url = URL(string: address),
              url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil,
              let state = json["state"] as? String, !state.isEmpty else {
            throw ProxyError.invalidResponse("OAuth")
        }
        return OAuthLogin(provider: provider, url: url, state: state, userCode: json["userCode"] as? String,
                          revision: revision, dashboard: baseURL.absoluteString)
    }

    func finishOAuth(_ login: OAuthLogin, callback: String) async throws {
        if !callback.isEmpty {
            guard let components = URLComponents(string: callback),
                  ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
                  components.host != nil, components.user == nil, components.password == nil,
                  components.queryItems?.contains(where: { $0.name == "state" && $0.value == login.state }) == true,
                  components.queryItems?.contains(where: { $0.name == "code" && !($0.value ?? "").isEmpty }) == true else {
                throw ProxyError.invalidResponse("OAuth callback")
            }
            var args: [String: Any] = ["provider": login.provider, "redirectUrl": callback]
            args["targetRevision"] = login.revision
            _ = try await rpc("submit_oauth_callback", args: args)
        }
        var args: [String: Any] = ["state": login.state]
        args["targetRevision"] = login.revision
        for _ in 0..<15 {
            let result = try await object("get_oauth_status", args: args)
            switch result["status"] as? String {
            case "ok", "success": return
            case "wait", "pending": try await Task.sleep(for: .seconds(2))
            default: throw ProxyError.invalidResponse("OAuth sign-in status")
            }
        }
        throw ProxyError.invalidResponse("Waiting for OAuth callback")
    }

    func versionInfo(preview: Bool) async throws -> (current: String?, latest: String?, newer: Bool) {
        let json = try await object("check_app_version_display", args: ["series": preview ? "preview" : "stable"])
        return (json["currentVersion"] as? String, (json["latestSeriesVersion"] ?? json["latestVersion"]) as? String, json["comparisonNewer"] as? Bool == true)
    }

    private func rpc(_ name: String, args: [String: Any] = [:]) async throws -> Any {
        let result = try await send(path: "/api/rpc/\(name)", method: "POST", body: args)
        guard let wrapper = result as? [String: Any] else { throw ProxyError.invalidResponse(name) }
        guard wrapper["ok"] as? Bool == true else {
            let message = (wrapper["error"] as? String) ?? "RPC \(name) failed"
            throw ProxyError.invalidResponse(message)
        }
        return wrapper["data"] ?? NSNull()
    }

    private func send(path: String, method: String, body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else { throw ProxyError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("webui", forHTTPHeaderField: "X-ECPA-Client")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProxyError.invalidResponse(path) }
        let parsed = try? JSONSerialization.jsonObject(with: data)
        guard (200..<300).contains(http.statusCode) else {
            let detail = (parsed as? [String: Any])?["error"] as? String ?? String(data: data.prefix(300), encoding: .utf8) ?? "Unknown error"
            if http.statusCode == 401 {
                resetAuthCache()
                throw ProxyError.loginRequired
            }
            throw ProxyError.server(http.statusCode, detail)
        }
        return parsed ?? NSNull()
    }
}

enum UsageChartStyle: String, CaseIterable, Identifiable {
    case bars = "Bars", line = "Line", area = "Area"
    var id: Self { self }
}

enum AccountSort: String, CaseIterable, Identifiable {
    case lowest = "Usage (worst first)", highest = "Usage (best first)", reset = "Soonest reset"
    case name = "Name", server = "Server order"
    var id: Self { self }

    var shortTitle: String {
        switch self {
        case .lowest: return "Worst"
        case .highest: return "Best"
        case .reset: return "Reset"
        case .name: return "Name"
        case .server: return "Server"
        }
    }

    var next: AccountSort {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

enum AccountMutationKind: Equatable {
    case status
    case priority
    case cooldown
    case refresh
    case note
    case reauth
    case resetCredit
}

enum ProxyTheme: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: Self { self }
}

enum MeterStyle: String, CaseIterable, Identifiable {
    case combined = "Combined", percent = "Combined + percent", accounts = "Per account", named = "Per account + name"
    var id: Self { self }
}

enum MeterColors: String, CaseIterable, Identifiable {
    case warnings = "Warnings Only", full = "Full Color", usage = "Usage Only", mono = "Monochrome"
    var id: Self { self }
}

struct ProxyPreferences: Codable, Equatable {
    var themeRaw = ProxyTheme.system.rawValue
    var brightness = 1.0
    var chartRaw = UsageChartStyle.area.rawValue
    var sortRaw = AccountSort.lowest.rawValue
    var periodRaw = UsagePeriod.week.rawValue
    var meterRaw = MeterStyle.combined.rawValue
    var colorsRaw = MeterColors.full.rawValue
    var showUsage = true
    var showMeter = true
    var showSparkline = false
    var showFiveHours = true
    var showWeekly = true
    var showFable = true
    var attentionOnly = false
    var shortcut = false
    var alerts = true
    var checkUpdates = true
    var previews = false
    var theme: ProxyTheme { ProxyTheme(rawValue: themeRaw) ?? .system }
    var chart: UsageChartStyle { UsageChartStyle(rawValue: chartRaw) ?? .area }
    var sort: AccountSort { AccountSort(rawValue: sortRaw) ?? .lowest }
    var period: UsagePeriod { UsagePeriod(rawValue: periodRaw) ?? .week }
    var meter: MeterStyle { MeterStyle(rawValue: meterRaw) ?? .combined }
    var colors: MeterColors { MeterColors(rawValue: colorsRaw) ?? .full }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeRaw = try c.decodeIfPresent(String.self, forKey: .themeRaw) ?? ProxyTheme.system.rawValue
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 1.0
        chartRaw = try c.decodeIfPresent(String.self, forKey: .chartRaw) ?? UsageChartStyle.area.rawValue
        sortRaw = try c.decodeIfPresent(String.self, forKey: .sortRaw) ?? AccountSort.lowest.rawValue
        periodRaw = try c.decodeIfPresent(String.self, forKey: .periodRaw) ?? UsagePeriod.week.rawValue
        meterRaw = try c.decodeIfPresent(String.self, forKey: .meterRaw) ?? MeterStyle.combined.rawValue
        colorsRaw = try c.decodeIfPresent(String.self, forKey: .colorsRaw) ?? MeterColors.full.rawValue
        showUsage = try c.decodeIfPresent(Bool.self, forKey: .showUsage) ?? true
        showMeter = try c.decodeIfPresent(Bool.self, forKey: .showMeter) ?? true
        showSparkline = try c.decodeIfPresent(Bool.self, forKey: .showSparkline) ?? false
        showFiveHours = try c.decodeIfPresent(Bool.self, forKey: .showFiveHours) ?? true
        showWeekly = try c.decodeIfPresent(Bool.self, forKey: .showWeekly) ?? true
        showFable = try c.decodeIfPresent(Bool.self, forKey: .showFable) ?? true
        attentionOnly = try c.decodeIfPresent(Bool.self, forKey: .attentionOnly) ?? false
        shortcut = try c.decodeIfPresent(Bool.self, forKey: .shortcut) ?? false
        alerts = try c.decodeIfPresent(Bool.self, forKey: .alerts) ?? true
        checkUpdates = try c.decodeIfPresent(Bool.self, forKey: .checkUpdates) ?? true
        previews = try c.decodeIfPresent(Bool.self, forKey: .previews) ?? false
    }
}

@MainActor
final class ProxyStore: ObservableObject {
    @Published private(set) var snapshot: ProxySnapshot?
    @Published private(set) var quotas: [String: AccountQuota] = [:]
    @Published private(set) var quotaErrors: Set<String> = []
    @Published private(set) var mutatingAccounts: [String: AccountMutationKind] = [:]
    @Published private(set) var error: String?
    @Published private(set) var refreshing = false
    @Published private(set) var settingsStatus: String?
    @Published private(set) var updateStatus: String?
    @Published var showingSettings = false
    @Published var dashboardURL: String
    @Published var passwordInput = ""
    @Published private(set) var savedPasswordExists = false
    @Published var preferences: ProxyPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(preferences) {
                UserDefaults.standard.set(data, forKey: "cliProxyStatusbar.preferences")
            }
        }
    }
    private(set) var activeURL: String
    private var cachedClient: (url: String, client: ProxyClient)?
    private var sessionPassword: String?
    private var lastQuotaRefresh: Date?
    private var quotaRefreshTask: Task<Void, Never>?
    private var lastUpdateCheck: Date?
    private var generation = 0
    private var refreshPending = false
    private var autoLoginAttempted = false

    init() {
        let url = UserDefaults.standard.string(forKey: "cliProxyStatusbar.dashboardURL") ?? defaultDashboardURL
        activeURL = url
        dashboardURL = url
        let stored = UserDefaults.standard.data(forKey: "cliProxyStatusbar.preferences")
        preferences = stored.flatMap { try? JSONDecoder().decode(ProxyPreferences.self, from: $0) } ?? ProxyPreferences()
        checkSavedPassword(url)
    }

    private func sharedClient() throws -> ProxyClient {
        if let cachedClient, cachedClient.url == activeURL {
            return cachedClient.client
        }
        cachedClient?.client.invalidate()
        let created = try ProxyClient(baseURL: activeURL)
        cachedClient = (activeURL, created)
        return created
    }

    private func withAuthenticatedClient<T>(_ work: (ProxyClient) async throws -> T) async throws -> T {
        let client = try sharedClient()
        if !client.isAuthenticated {
            _ = try await client.authenticate { await self.storedPassword() }
        }
        do {
            return try await work(client)
        } catch ProxyError.loginRequired {
            client.resetAuthCache()
            _ = try await client.authenticate(forceLogin: true) { await self.storedPassword() }
            return try await work(client)
        }
    }

    private func replaceCredentials(_ credentials: [CredentialSummary]) {
        guard let current = snapshot else { return }
        snapshot = ProxySnapshot(
            fetchedAt: Date(),
            usage: current.usage,
            credentials: credentials,
            modelCount: current.modelCount,
            period: current.period,
            usageError: current.usageError,
            accountUsage: current.accountUsage,
            serverVersion: current.serverVersion,
            coreStatus: current.coreStatus
        )
        let activeIDs = Set(credentials.filter { !$0.disabled }.map(\.id))
        quotas = quotas.filter { activeIDs.contains($0.key) }
        quotaErrors.formIntersection(activeIDs)
    }

    private func updateCredentialLocally(_ id: String, transform: (CredentialSummary) -> CredentialSummary) {
        guard let current = snapshot else { return }
        let updated = current.credentials.map { $0.id == id ? transform($0) : $0 }
        replaceCredentials(updated)
    }

    private func reconcileCredentialsInBackground(refreshQuotaFor credentialID: String? = nil) {
        let ticket = generation
        Task { [weak self] in
            guard let self else { return }
            guard let credentials = try? await self.withAuthenticatedClient({ try await $0.fetchCredentials() }),
                  self.generation == ticket else { return }
            self.replaceCredentials(credentials)
            if let credentialID,
               let account = credentials.first(where: { $0.id == credentialID && !$0.disabled }) {
                if let quota = try? await self.withAuthenticatedClient({ try await $0.quota(for: account) }),
                   self.generation == ticket {
                    self.quotas[credentialID] = quota
                    self.quotaErrors.remove(credentialID)
                }
            }
        }
    }

    private func checkSavedPassword(_ url: String) {
        Task { [weak self] in
            let exists = await Task.detached(priority: .utility) { PasswordStore.exists(for: url) }.value
            if self?.activeURL == url { self?.savedPasswordExists = exists }
        }
    }

    var dashboardLink: URL? { URL(string: activeURL) }

    private func storedPassword() async -> String? {
        if let sessionPassword { return sessionPassword }
        guard !autoLoginAttempted else { return nil }
        autoLoginAttempted = true
        let url = activeURL
        let (stream, continuation) = AsyncStream<String?>.makeStream()
        Task.detached(priority: .utility) {
            continuation.yield(PasswordStore.read(for: url))
            continuation.finish()
        }
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            continuation.finish()
        }
        defer { timeout.cancel() }
        var iterator = stream.makeAsyncIterator()
        return await iterator.next() ?? nil
    }

    func refresh(includeQuotas: Bool = false) async {
        if includeQuotas { lastQuotaRefresh = nil }
        guard !refreshing else {
            if includeQuotas { refreshPending = true }
            return
        }
        refreshing = true
        let ticket = generation
        defer {
            refreshing = false
            if refreshPending {
                refreshPending = false
                Task { await refresh() }
            }
        }
        do {
            let client = try sharedClient()
            let version = try await client.authenticate { await self.storedPassword() }
            let period = preferences.period
            let result: ProxySnapshot
            do {
                result = try await client.snapshot(period: period, serverVersion: version)
            } catch ProxyError.loginRequired {
                client.resetAuthCache()
                let retriedVersion = try await client.authenticate(forceLogin: true) { await self.storedPassword() }
                result = try await client.snapshot(period: period, serverVersion: retriedVersion)
            }
            guard ticket == generation else { return }
            if preferences.period != period {
                refreshPending = true
                return
            }
            snapshot = result
            error = nil
            proxyLog.info("Refresh: \(result.credentials.count) credential(s), usage available: \(result.usage != nil), requests: \(result.usage?.totalRequests ?? -1), tokens: \(result.usage?.totalTokens ?? -1), period: \(result.period.days)d")
            if result.usageError != nil { proxyLog.error("Dashboard usage overview unavailable") }
            let ids = Set(result.credentials.filter { !$0.disabled }.map(\.id))
            quotas = quotas.filter { ids.contains($0.key) }
            quotaErrors.formIntersection(ids)
            if quotaRefreshTask == nil, lastQuotaRefresh.map({ Date().timeIntervalSince($0) >= 300 }) ?? true {
                lastQuotaRefresh = Date()
                quotaRefreshTask = Task { [weak self] in
                    guard let self else { return }
                    defer { if self.generation == ticket { self.quotaRefreshTask = nil } }
                    guard let outcomes = try? await client.quotas(for: result.credentials), self.generation == ticket else { return }
                    var latest = self.quotas
                    var errors = self.quotaErrors
                    for (id, outcome) in outcomes where self.snapshot?.credentials.contains(where: { $0.id == id && !$0.disabled }) == true {
                        switch outcome {
                        case .success(let quota): latest[id] = quota; errors.remove(id)
                        case .failure: errors.insert(id)
                        }
                    }
                    self.quotas = latest
                    self.quotaErrors = errors
                    proxyLog.info("Quota: \(latest.count) account(s), \(errors.count) error(s)")
                }
            }
            if preferences.checkUpdates && (lastUpdateCheck.map { Date().timeIntervalSince($0) >= 3600 } ?? true) {
                Task { await checkForUpdates() }
            }
        } catch {
            if ticket == generation { self.error = error.localizedDescription }
        }
    }

    func reloadPeriod() {
        if refreshing { refreshPending = true }
        else { Task { await refresh() } }
    }

    func connect() async {
        let normalized = dashboardURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        do {
            let client = try ProxyClient(baseURL: normalized)
            if !passwordInput.isEmpty {
                let password = passwordInput
                _ = try await client.authenticate(forceLogin: true) { password }
                sessionPassword = password
                passwordInput = ""
                Task { [weak self] in
                    do {
                        try await Task.detached(priority: .utility) {
                            try PasswordStore.save(password, for: normalized)
                        }.value
                        if self?.activeURL == normalized { self?.savedPasswordExists = true }
                    } catch {
                        if self?.activeURL == normalized { self?.settingsStatus = error.localizedDescription }
                    }
                }
            } else if normalized != activeURL {
                sessionPassword = nil
            }
            if normalized != activeURL {
                cachedClient?.client.invalidate()
                cachedClient = nil
                activeURL = normalized
                snapshot = nil
                quotas = [:]
                quotaErrors = []
                quotaRefreshTask?.cancel()
                quotaRefreshTask = nil
                lastQuotaRefresh = nil
                lastUpdateCheck = nil
                updateStatus = nil
                savedPasswordExists = false
                checkSavedPassword(normalized)
            }
            cachedClient = (normalized, client)
            generation += 1
            quotaRefreshTask?.cancel()
            quotaRefreshTask = nil
            lastQuotaRefresh = nil
            autoLoginAttempted = false
            dashboardURL = normalized
            UserDefaults.standard.set(normalized, forKey: "cliProxyStatusbar.dashboardURL")
            showingSettings = false
            error = nil
            settingsStatus = nil
            reloadPeriod()
        } catch { settingsStatus = error.localizedDescription }
    }

    func forgetLogin() {
        let url = activeURL
        Task.detached(priority: .utility) { PasswordStore.delete(for: url) }
        if let dashboardLink {
            let storage = HTTPCookieStorage.shared
            storage.cookies(for: dashboardLink)?.filter { $0.name == "ecpa_session" }.forEach(storage.deleteCookie)
        }
        cachedClient?.client.resetAuthCache()
        sessionPassword = nil
        autoLoginAttempted = true
        savedPasswordExists = false
        settingsStatus = "Saved login removed."
    }

    func setMutating(_ kind: AccountMutationKind?, for accountID: String) {
        if let kind {
            mutatingAccounts[accountID] = kind
        } else {
            mutatingAccounts.removeValue(forKey: accountID)
        }
    }

    func modifyCredential(_ credential: CredentialSummary, kind: AccountMutationKind = .status,
                          path: String, fields: [String: Any]) async throws {
        guard mutatingAccounts[credential.id] == nil else { return }
        mutatingAccounts[credential.id] = kind
        defer { mutatingAccounts.removeValue(forKey: credential.id) }
        try await withAuthenticatedClient { client in
            try await client.modifyCredential(credential, path: path, fields: fields)
        }
        updateCredentialLocally(credential.id) { current in
            current.updating(
                disabled: fields["disabled"] as? Bool,
                priority: fields.keys.contains("priority") ? (fields["priority"] as? Int) : nil,
                note: fields.keys.contains("note") ? ((fields["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }) : nil
            )
        }
        let resumed = (fields["disabled"] as? Bool) == false
        reconcileCredentialsInBackground(refreshQuotaFor: resumed ? credential.id : nil)
    }

    func refreshCredential(_ credential: CredentialSummary) async throws {
        guard mutatingAccounts[credential.id] == nil else { return }
        mutatingAccounts[credential.id] = .refresh
        defer { mutatingAccounts.removeValue(forKey: credential.id) }
        try await withAuthenticatedClient { client in
            try await client.refreshCredential(credential)
        }
        reconcileCredentialsInBackground(refreshQuotaFor: credential.id)
    }

    func resetCooldown(_ credential: CredentialSummary) async throws {
        guard mutatingAccounts[credential.id] == nil else { return }
        mutatingAccounts[credential.id] = .cooldown
        defer { mutatingAccounts.removeValue(forKey: credential.id) }
        try await withAuthenticatedClient { client in
            try await client.resetCooldown(credential)
        }
        updateCredentialLocally(credential.id) { $0.updating(cooldownCount: 0) }
        reconcileCredentialsInBackground()
    }

    func consumeQuotaReset(_ credential: CredentialSummary, option: QuotaResetOption, requestID: String) async throws -> String {
        guard mutatingAccounts[credential.id] == nil else {
            throw ProxyError.invalidResponse("Another action is already in progress for this account.")
        }
        mutatingAccounts[credential.id] = .resetCredit
        defer { mutatingAccounts.removeValue(forKey: credential.id) }
        let message = try await withAuthenticatedClient { client in
            let summary = try await client.consumeQuotaReset(for: credential, option: option, requestID: requestID)
            // Clear any cached proxy cooldown immediately so the freshly reset account can serve traffic right away.
            if credential.authIndex != nil {
                try? await client.resetCooldown(credential)
            }
            return summary
        }
        updateCredentialLocally(credential.id) { $0.updating(cooldownCount: 0) }
        reconcileCredentialsInBackground(refreshQuotaFor: credential.id)
        return message
    }

    func startOAuth(_ credential: CredentialSummary) async throws -> OAuthLogin {
        let provider = ["anthropic": "claude", "openai": "codex"][credential.provider.lowercased()] ?? credential.provider.lowercased()
        return try await withAuthenticatedClient { client in
            try await client.startOAuth(provider: provider)
        }
    }

    func finishOAuth(_ login: OAuthLogin, callback: String) async throws {
        guard login.dashboard == activeURL else { throw ProxyError.invalidResponse("Dashboard changed") }
        try await withAuthenticatedClient { client in
            try await client.finishOAuth(login, callback: callback)
        }
    }

    func checkForUpdates() async {
        let ticket = generation
        lastUpdateCheck = Date()
        updateStatus = "Checking…"
        do {
            let client = try sharedClient()
            let version = try await client.versionInfo(preview: preferences.previews)
            guard generation == ticket else { return }
            let current = version.current ?? snapshot?.serverVersion ?? "—"
            if let latest = version.latest, version.newer {
                updateStatus = "v\(current) → v\(latest)"
            } else {
                updateStatus = "v\(current) · Up to date"
            }
        } catch {
            if generation == ticket { updateStatus = "Update check unavailable" }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: ProxyStore
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("General")
            row("Server URL:") {
                TextField("Dashboard URL", text: $store.dashboardURL).frame(width: 250)
                Button("Apply") { Task { await store.connect() } }
            }
            row("") {
                Toggle("Launch at login", isOn: $loginEnabled)
                    .onChange(of: loginEnabled) { enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            loginError = SMAppService.mainApp.status == .requiresApproval ? "Approve in System Settings → Login Items." : nil
                        } catch { loginError = error.localizedDescription }
                    }
            }
            if let loginError { row("") { Text(loginError).font(.caption).foregroundStyle(.secondary) } }
            row("Shortcut:") { Toggle("Open menu with ⌥⌘P", isOn: $store.preferences.shortcut) }
            row("Notifications:") { Toggle("Quota and account alerts", isOn: $store.preferences.alerts) }
            row("Updates:") {
                Toggle("Check server automatically", isOn: $store.preferences.checkUpdates)
                Toggle("Betas", isOn: $store.preferences.previews)
                Button("Check") { Task { await store.checkForUpdates() } }
            }
            if let status = store.updateStatus { row("") { Text(status).foregroundStyle(.secondary) } }
            section("Appearance")
            row("Theme:") { picker(ProxyTheme.allCases, $store.preferences.themeRaw) }
            row("Brightness:") {
                Slider(value: $store.preferences.brightness, in: 0.3...2).frame(width: 180)
                Button("Reset") { store.preferences.brightness = 1 }
            }
            section("Status Bar")
            row("Style:") {
                Toggle("Usage", isOn: $store.preferences.showMeter)
                Toggle("Chart", isOn: $store.preferences.showSparkline)
            }
            row("Usage:") { picker(MeterStyle.allCases, $store.preferences.meterRaw) }
            row("Colors:") { picker(MeterColors.allCases, $store.preferences.colorsRaw) }
            row("Windows:") {
                Toggle("5h", isOn: $store.preferences.showFiveHours)
                Toggle("Weekly", isOn: $store.preferences.showWeekly)
                Toggle("Fable / Mythos", isOn: $store.preferences.showFable)
            }
            row("Chart:") { picker(UsageChartStyle.allCases, $store.preferences.chartRaw) }
            row("Sort:") { picker(AccountSort.allCases, $store.preferences.sortRaw) }
            section("Menu")
            row("") {
                Toggle("Show usage summary", isOn: $store.preferences.showUsage)
                Toggle("Needs attention only", isOn: $store.preferences.attentionOnly)
            }
            row("Usage period:") { picker(UsagePeriod.allCases, $store.preferences.periodRaw) }
            section("Login")
            row("Password:") {
                SecureField(store.savedPasswordExists ? "Saved login in Keychain" : "Enter password", text: $store.passwordInput)
                    .frame(width: 250)
                Button("Save") { Task { await store.connect() } }
            }
            if store.savedPasswordExists { row("") { Button("Forget Saved Login") { store.forgetLogin() } } }
            if let message = store.settingsStatus { row("") { Text(message).foregroundStyle(.secondary) } }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .bold))
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 9) {
            Text(title).frame(width: 100, alignment: .trailing)
            content()
            Spacer(minLength: 0)
        }
    }

    private func picker<Value: RawRepresentable & Hashable>(_ values: [Value], _ selection: Binding<String>) -> some View where Value.RawValue == String {
        Picker("", selection: selection) {
            ForEach(values, id: \.self) { value in Text(value.rawValue).tag(value.rawValue) }
        }.labelsHidden().fixedSize()
    }
}
