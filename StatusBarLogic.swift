import Foundation
import CoreFoundation

struct UsageOverview: Equatable {
    let totalRequests: Int
    let successCount: Int
    let failureCount: Int
    let canceledCount: Int
    let totalTokens: Int?
    let estimatedCost: Double?
    let pricedRequests: Int?
    let timeline: [UsagePoint]

    func tokenSeries(period: UsagePeriod, now: Date) -> [Double] {
        let calendar = Calendar.current
        let end = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let step: TimeInterval = period == .day ? 3600 : 43_200
        let slots = period.days * 86_400 / Int(step)
        let start = end.addingTimeInterval(-Double(slots - 1) * step)
        var result = Array(repeating: 0.0, count: slots)
        for point in timeline {
            let offset = point.date.timeIntervalSince(start)
            let index = offset <= 0 ? 0 : Int(offset / step)
            if result.indices.contains(index) { result[index] += Double(point.tokens) }
        }
        return result
    }

    init?(json: [String: Any]) {
        guard let total = json["totalRequests"] as? Int,
              let success = json["successCount"] as? Int,
              let failure = json["failureCount"] as? Int,
              let canceled = json["canceledCount"] as? Int,
              min(total, success, failure, canceled) >= 0,
              success <= total, failure <= total - success, canceled <= total - success - failure else { return nil }
        totalRequests = total
        successCount = success
        failureCount = failure
        canceledCount = canceled
        totalTokens = json["totalTokens"] as? Int
        pricedRequests = json["pricedRequests"] as? Int
        estimatedCost = json["estimatedCost"] as? Double
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd-HH-mm"
        timeline = (json["timeline"] as? [[String: Any]] ?? []).compactMap { point in
            guard let stamp = point["hour"] as? String, let date = formatter.date(from: stamp),
                  let tokens = point["tokens"] as? Int, tokens >= 0 else { return nil }
            return UsagePoint(date: date, tokens: tokens)
        }
    }

    var successRate: Double? {
        let finished = successCount + failureCount
        return finished == 0 ? nil : Double(successCount) / Double(finished) * 100
    }
}

enum CredentialState: String {
    case available
    case unavailable
    case unknown
}

enum ProviderKind: Hashable {
    case claude
    case codex
    case copilot
    case gemini
    case antigravity
    case xai
    case qwen
    case kimi
    case other(String)

    init(rawProvider: String) {
        let normalized = rawProvider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "claude", "anthropic":
            self = .claude
        case "codex", "openai", "chatgpt":
            self = .codex
        case "copilot", "github-copilot", "github_copilot":
            self = .copilot
        case "gemini", "gemini-cli", "gemini_cli", "google":
            self = .gemini
        case "antigravity":
            self = .antigravity
        case "xai", "grok":
            self = .xai
        case "qwen":
            self = .qwen
        case "kimi":
            self = .kimi
        default:
            self = .other(normalized.isEmpty ? "unknown" : normalized)
        }
    }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .copilot: return "Copilot"
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        case .xai: return "Grok"
        case .qwen: return "Qwen"
        case .kimi: return "Kimi"
        case .other(let raw): return raw.capitalized
        }
    }
}

struct CredentialSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let provider: String
    let detail: String
    let state: CredentialState
    let authIndex: String?
    let accountID: String?
    let quotaPlugin: String?
    let disabled: Bool
    let requiresLogin: Bool
    let note: String?
    let priority: Int?
    let runtimeRequests: Int?
    let runtimeFailures: Int?
    let cooldownCount: Int
    let plan: String?

    var displayName: String { detail == provider ? name : detail }
    var inCooldown: Bool { cooldownCount > 0 && !disabled }
    var providerKind: ProviderKind { ProviderKind(rawProvider: provider) }

    init(json: [String: Any], position: Int) {
        let name = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = ((json["provider"] ?? json["type"]) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name?.isEmpty == false ? name! : "Credential \(position + 1)"
        self.provider = provider?.isEmpty == false ? provider! : "Unknown provider"
        let email = (json["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = email?.isEmpty == false ? email! : self.provider
        let rawIndex = json["auth_index"] ?? json["authIndex"]
        authIndex = (rawIndex as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (rawIndex as? Int).map(String.init)
        let rawPlugin = (json["quota_plugin_id"] ?? json["quotaPluginId"]) as? String
        quotaPlugin = json["supports_quota"] as? Bool == false ? nil : rawPlugin.flatMap {
            $0.range(of: #"^[A-Za-z0-9_-]{1,80}$"#, options: .regularExpression) == nil ? nil : $0
        }
        let metadata = json["metadata"] as? [String: Any]
        let idToken = json["id_token"] as? [String: Any]
        accountID = (json["chatgpt_account_id"] ?? metadata?["chatgpt_account_id"] ?? idToken?["chatgpt_account_id"]) as? String
        let rawPlan = (json["chatgpt_plan_type"] ?? json["plan_type"] ?? json["planType"] ?? json["plan"]
            ?? metadata?["chatgpt_plan_type"] ?? metadata?["plan_type"] ?? metadata?["plan"]
            ?? idToken?["chatgpt_plan_type"]) as? String
        plan = formatPlanName(rawPlan)
        self.id = authIndex ?? (json["id"] as? String) ?? "\(self.provider):\(self.name)"
        note = ((json["note"] ?? metadata?["note"]) as? String).flatMap { $0.isEmpty ? nil : $0 }
        priority = (json["priority"] as? Int) ?? (json["priority"] as? String).flatMap(Int.init)
        let success = json["success"] as? Int
        runtimeFailures = (json["failed"] ?? json["failure"]) as? Int
        runtimeRequests = zipCounts(success, runtimeFailures)
        cooldownCount = (json["cooldowns"] as? [Any])?.count ?? 0
        let status = ((json["status"] ?? json["state"]) as? String ?? "").lowercased()
        disabled = json["disabled"] as? Bool == true || status == "disabled"
        let reason = (json["status_message"] as? String ?? "").lowercased()
        requiresLogin = ["expired", "invalid"].contains(status) || ["invalid_grant", "token expired", "authentication_error"].contains(where: reason.contains)
        if disabled || json["unavailable"] as? Bool == true
            || ["unavailable", "expired", "error", "invalid", "disabled"].contains(status) {
            state = .unavailable
        } else if ["active", "available", "ready", "ok", "healthy"].contains(status) {
            state = .available
        } else {
            state = .unknown
        }
    }

    init(
        id: String, name: String, provider: String, detail: String, state: CredentialState,
        authIndex: String?, accountID: String?, quotaPlugin: String?, disabled: Bool,
        requiresLogin: Bool, note: String?, priority: Int?, runtimeRequests: Int?,
        runtimeFailures: Int?, cooldownCount: Int, plan: String? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.detail = detail
        self.state = state
        self.authIndex = authIndex
        self.accountID = accountID
        self.quotaPlugin = quotaPlugin
        self.disabled = disabled
        self.requiresLogin = requiresLogin
        self.note = note
        self.priority = priority
        self.runtimeRequests = runtimeRequests
        self.runtimeFailures = runtimeFailures
        self.cooldownCount = cooldownCount
        self.plan = plan
    }

    func updating(
        disabled: Bool? = nil,
        priority: Int?? = nil,
        note: String?? = nil,
        cooldownCount: Int? = nil
    ) -> CredentialSummary {
        let nextDisabled = disabled ?? self.disabled
        let nextState: CredentialState = {
            if let disabled {
                if disabled { return .unavailable }
                return requiresLogin ? .unavailable : .available
            }
            return state
        }()
        return CredentialSummary(
            id: id,
            name: name,
            provider: provider,
            detail: detail,
            state: nextState,
            authIndex: authIndex,
            accountID: accountID,
            quotaPlugin: quotaPlugin,
            disabled: nextDisabled,
            requiresLogin: requiresLogin,
            note: note ?? self.note,
            priority: priority ?? self.priority,
            runtimeRequests: runtimeRequests,
            runtimeFailures: runtimeFailures,
            cooldownCount: cooldownCount ?? self.cooldownCount,
            plan: plan
        )
    }
}

struct UsageEvent: Equatable {
    let date: Date
    let success: Bool?

    init?(json: [String: Any]) {
        guard let rawDate = (json["timestamp"] ?? json["created_at"] ?? json["createdAt"]) as? String,
              let date = ISO8601DateFormatter.fractional.date(from: rawDate) ?? ISO8601DateFormatter.standard.date(from: rawDate) else { return nil }
        self.date = date
        if let value = json["success"] as? Bool {
            success = value
        } else if let code = json["status_code"] as? Int ?? json["statusCode"] as? Int {
            success = (200..<400).contains(code)
        } else {
            success = nil
        }
    }
}

func hourlyRequestCounts(_ events: [UsageEvent], now: Date = Date(), hours: Int = 24) -> [Int] {
    guard hours > 0 else { return [] }
    let hour: TimeInterval = 3600
    let end = floor(now.timeIntervalSince1970 / hour) * hour + hour
    let start = end - Double(hours) * hour
    var counts = Array(repeating: 0, count: hours)
    for event in events {
        let stamp = event.date.timeIntervalSince1970
        guard stamp >= start && stamp < end else { continue }
        counts[Int((stamp - start) / hour)] += 1
    }
    return counts
}

func compactNumber(_ number: Int) -> String {
    if number >= 1_000_000 { return String(format: "%.1fM", Double(number) / 1_000_000) }
    if number >= 10_000 { return String(format: "%.1fK", Double(number) / 1_000) }
    return number.formatted()
}

private extension ISO8601DateFormatter {
    static let fractional: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }()
    static let standard = ISO8601DateFormatter()
}

struct UsagePoint: Equatable {
    let date: Date
    let tokens: Int
}

enum UsagePeriod: String, CaseIterable, Identifiable {
    case day = "Last 24 hours"
    case week = "Last 7 days"
    case month = "Last 30 days"

    var id: Self { self }
    var days: Int {
        switch self { case .day: return 1; case .week: return 7; case .month: return 30 }
    }
    var axisLabel: String { self == .day ? "24h ago" : "\(days)d ago" }

    func query(ending now: Date) -> [String: String] {
        let formatter = ISO8601DateFormatter()
        return ["start": formatter.string(from: now.addingTimeInterval(-Double(days) * 86_400)),
                "end": formatter.string(from: now)]
    }
}

struct AccountUsage: Equatable {
    let requests: Int
    let failures: Int
    let tokens: Int

    init?(json: [String: Any]) {
        guard let requests = json["requests"] as? Int, let failures = json["failures"] as? Int,
              let tokens = json["tokens"] as? Int, requests >= 0, failures >= 0, tokens >= 0 else { return nil }
        self.requests = requests
        self.failures = failures
        self.tokens = tokens
    }
}

private func zipCounts(_ first: Int?, _ second: Int?) -> Int? {
    guard let first, let second, first >= 0, second >= 0, first <= Int.max - second else { return nil }
    return first + second
}

struct QuotaWindow: Equatable {
    let label: String
    let remaining: Double?
    let reset: Date?
    let duration: TimeInterval?

    func pace(now: Date = Date()) -> (expected: Double, text: String)? {
        guard let reset, let duration, let remaining, duration > 0 else { return nil }
        let timeLeft = reset.timeIntervalSince(now)
        guard timeLeft > 0, timeLeft < duration else { return nil }
        let expected = timeLeft / duration * 100
        if remaining < expected - 5 {
            let depletion = remaining / (100 - remaining) * (duration - timeLeft)
            return (expected, "Runs out in \(shortDuration(depletion))")
        }
        if remaining > expected + 5 { return (expected, "\(Int((remaining - expected).rounded()))% in reserve") }
        return (expected, "On pace")
    }
}

func shortDuration(_ seconds: TimeInterval) -> String {
    let minutes = Int(max(0, min(seconds / 60, 1_000_000)))
    if minutes >= 1440 { return "\(minutes / 1440)d \(minutes % 1440 / 60)h" }
    if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
    return "\(minutes)m"
}

struct AccountQuota: Equatable {
    let windows: [QuotaWindow]
    let plan: String?
    let balance: String?
    let resetCredits: Int?
    let creditExpiry: Date?

    init(provider: String, json: [String: Any], now: Date = Date()) {
        var rows: [QuotaWindow] = []
        func remaining(_ value: Any?) -> Double? {
            guard let used = quotaNumber(value) else { return nil }
            return min(100, max(0, 100 - used))
        }
        if provider == "claude" || provider == "anthropic" {
            for (key, label, duration) in [
                ("five_hour", "5h", 18_000.0), ("seven_day", "Weekly", 604_800.0),
                ("seven_day_opus", "Opus", 604_800.0), ("seven_day_sonnet", "Sonnet", 604_800.0),
                ("seven_day_cowork", "Cowork", 604_800.0), ("seven_day_oauth_apps", "OAuth apps", 604_800.0),
                ("iguana_necktie", "Fable / Mythos", 604_800.0)
            ] {
                guard let row = json[key] as? [String: Any] else { continue }
                let left = remaining(row["utilization"])
                let reset = quotaDate(row["resets_at"] ?? row["resetsAt"])
                if left != nil || reset != nil {
                    rows.append(QuotaWindow(label: label, remaining: left, reset: reset, duration: duration))
                }
            }
            for entry in json["limits"] as? [[String: Any]] ?? [] {
                let kind = (entry["kind"] as? String ?? "").lowercased()
                let group = (entry["group"] as? String ?? "").lowercased()
                let scope = entry["scope"] as? [String: Any]
                let model = scope?["model"] as? [String: Any]
                let rawModelName = ((model?["display_name"] ?? model?["displayName"] ?? model?["id"]) as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let label: String?
                let duration: Double?
                if let rawModelName, !rawModelName.isEmpty {
                    label = rawModelName.lowercased() == "fable" ? "Fable / Mythos" : rawModelName
                    duration = (group == "weekly" || kind.contains("weekly")) ? 604_800.0
                        : (group == "session" || kind.contains("session")) ? 18_000.0 : nil
                } else if kind == "session" && !rows.contains(where: { $0.label == "5h" }) {
                    label = "5h"
                    duration = 18_000.0
                } else if kind == "weekly_all" && !rows.contains(where: { $0.label == "Weekly" }) {
                    label = "Weekly"
                    duration = 604_800.0
                } else {
                    label = nil
                    duration = nil
                }
                guard let label, !rows.contains(where: { $0.label.lowercased() == label.lowercased() }) else { continue }
                let left = remaining(entry["percent_precise"] ?? entry["percentPrecise"] ?? entry["percent"])
                let reset = quotaDate(entry["resets_at"] ?? entry["resetsAt"])
                if left != nil || reset != nil {
                    rows.append(QuotaWindow(label: label, remaining: left, reset: reset, duration: duration))
                }
            }
            if let extra = (json["extra_usage"] ?? json["extraUsage"]) as? [String: Any], extra["is_enabled"] as? Bool == true,
               let left = remaining(extra["utilization"]) {
                rows.append(QuotaWindow(label: "Extra usage", remaining: left, reset: nil, duration: nil))
            }
        } else if provider == "codex" || provider == "openai" {
            func addLimits(_ value: Any?, prefix: String = "") {
                guard let limit = value as? [String: Any] else { return }
                for (snake, camel, fallback) in [("primary_window", "primaryWindow", "Primary"), ("secondary_window", "secondaryWindow", "Secondary")] {
                    guard let row = (limit[snake] ?? limit[camel]) as? [String: Any] else { continue }
                    let duration = quotaNumber(row["limit_window_seconds"] ?? row["limitWindowSeconds"])
                    let label = duration == 18_000 ? "5h" : duration == 604_800 ? "Weekly" : fallback
                    let reset = quotaDate(row["reset_at"] ?? row["resetAt"])
                        ?? quotaNumber(row["reset_after_seconds"] ?? row["resetAfterSeconds"]).map { now.addingTimeInterval($0) }
                    let reached = limit["limit_reached"] as? Bool == true || limit["allowed"] as? Bool == false
                    let left = remaining(row["used_percent"] ?? row["usedPercent"]) ?? (reached && reset != nil ? 0 : nil)
                    rows.append(QuotaWindow(label: prefix + label, remaining: left, reset: reset, duration: duration))
                }
            }
            addLimits(json["rate_limit"] ?? json["rateLimit"])
            addLimits(json["code_review_rate_limit"] ?? json["codeReviewRateLimit"], prefix: "Review ")
            for entry in (json["additional_rate_limits"] ?? json["additionalRateLimits"]) as? [[String: Any]] ?? [] {
                let label = (entry["limit_name"] ?? entry["limitName"]) as? String ?? "Additional"
                addLimits(entry["rate_limit"] ?? entry["rateLimit"], prefix: label + " ")
            }
        } else if provider == "plugin" {
            for group in json["groups"] as? [[String: Any]] ?? [] {
                let title = (group["displayName"] ?? group["display_name"]) as? String
                for bucket in group["buckets"] as? [[String: Any]] ?? [] {
                    let window = bucket["window"] as? String
                    let left = quotaNumber(bucket["remainingFraction"] ?? bucket["remaining_fraction"]).map { min(100, max(0, $0 * 100)) }
                    let reset = quotaDate(bucket["resetTime"] ?? bucket["reset_time"])
                    let label = [title, window].compactMap { $0 }.joined(separator: " · ")
                    rows.append(QuotaWindow(label: label.isEmpty ? "Quota" : label, remaining: left, reset: reset, duration: nil))
                }
            }
        } else if provider == "copilot",
                  let snapshots = json["quota_snapshots"] as? [String: Any] {
            for (key, label) in [("premium_interactions", "Premium"), ("chat", "Chat"), ("completions", "Completions")] {
                guard let row = snapshots[key] as? [String: Any] else { continue }
                let left = row["unlimited"] as? Bool == true ? 100 : quotaNumber(row["percent_remaining"]).map { min(100, max(0, $0)) }
                rows.append(QuotaWindow(label: label, remaining: left, reset: quotaDate(json["quota_reset_date"]), duration: nil))
            }
        }
        windows = rows
        let subscription = json["subscription"] as? [String: Any]
        let claudeProfile = json["claude_profile"] as? [String: Any]
        let rawPlan = parseClaudeProfilePlan(claudeProfile)
            ?? (json["plan_type"] ?? json["planType"] ?? json["copilot_plan"]
                ?? subscription?["plan"] ?? subscription?["tierName"] ?? subscription?["tier_name"]) as? String
        plan = formatPlanName(rawPlan)
        let credits = json["credits"] as? [String: Any]
        balance = credits?["unlimited"] as? Bool == true ? "Unlimited"
            : quotaNumber(credits?["balance"]).map { "\($0.formatted()) credits" }
        let reset = (json["rate_limit_reset_credits"] ?? json["rateLimitResetCredits"]) as? [String: Any]
        resetCredits = (reset?["available_count"] ?? reset?["availableCount"]) as? Int
        let items = (reset?["credits"] ?? reset?["items"]) as? [[String: Any]] ?? []
        creditExpiry = items.filter { ($0["status"] as? String) == "available" }.compactMap { quotaDate($0["expires_at"] ?? $0["expiresAt"]) }.filter { $0 > now }.min()
    }
}

private func quotaNumber(_ value: Any?) -> Double? {
    let result: Double?
    if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
        result = number.doubleValue
    } else {
        result = (value as? String).flatMap(Double.init)
    }
    return result?.isFinite == true ? result : nil
}

private func quotaDate(_ value: Any?) -> Date? {
    if let raw = value as? String, let date = ISO8601DateFormatter.fractional.date(from: raw)
        ?? ISO8601DateFormatter.standard.date(from: raw) { return date }
    guard let number = quotaNumber(value), number > 0 else { return nil }
    return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
}

func formatPlanName(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    let lower = trimmed.lowercased().replacingOccurrences(of: "-", with: "_")
    if lower.contains("ultra") || lower.contains("max_20x") || lower.contains("max 20x") { return "Ultra" }
    if lower.contains("max_5x") || lower.contains("max 5x") { return "Max" }
    switch lower {
    case "max", "claude_max": return "Max"
    case "pro", "claude_pro": return "Pro"
    case "plus": return "Plus"
    case "team", "claude_team": return "Team"
    case "enterprise", "claude_enterprise": return "Enterprise"
    case "free": return "Free"
    case "business": return "Business"
    case "individual": return "Individual"
    default:
        return trimmed.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

func parseClaudeProfilePlan(_ profile: [String: Any]?) -> String? {
    guard let profile else { return nil }
    let account = profile["account"] as? [String: Any]
    let org = profile["organization"] as? [String: Any]
    func boolFlag(_ value: Any?) -> Bool? {
        if let flag = value as? Bool { return flag }
        if let str = value as? String {
            switch str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        }
        return nil
    }
    if let displayName = (org?["plan_display_name"] ?? org?["planDisplayName"]) as? String,
       let formatted = formatPlanName(displayName) {
        return formatted
    }
    if boolFlag(account?["has_claude_ultra"] ?? account?["hasClaudeUltra"]) == true {
        return "Ultra"
    }
    if let tier = (org?["rate_limit_tier"] ?? org?["rateLimitTier"]) as? String {
        let lower = tier.lowercased()
        if lower.contains("ultra") || lower.contains("20x") { return "Ultra" }
        if lower.contains("5x") { return "Max" }
    }
    let orgType = ((org?["organization_type"] ?? org?["organizationType"]) as? String ?? "").lowercased()
    if orgType.contains("ultra") { return "Ultra" }
    let hasMax = boolFlag(account?["has_claude_max"] ?? account?["hasClaudeMax"])
    let hasPro = boolFlag(account?["has_claude_pro"] ?? account?["hasClaudePro"])
    if hasMax == true { return "Max" }
    if hasPro == true { return "Pro" }
    let subStatus = ((org?["subscription_status"] ?? org?["subscriptionStatus"]) as? String ?? "").lowercased()
    if orgType == "claude_enterprise" && (subStatus.isEmpty || subStatus == "active") { return "Enterprise" }
    if orgType == "claude_team" && (subStatus.isEmpty || subStatus == "active") { return "Team" }
    if hasMax == false && hasPro == false { return "Free" }
    return nil
}

func resolvedPlan(credential: CredentialSummary, quota: AccountQuota?) -> String? {
    quota?.plan ?? credential.plan
}

/// Groups credentials by provider while preserving both first-seen provider order and per-provider account order.
func groupAccountsByProvider(_ accounts: [CredentialSummary]) -> [(provider: ProviderKind, accounts: [CredentialSummary])] {
    var order: [ProviderKind] = []
    var grouped: [ProviderKind: [CredentialSummary]] = [:]
    for account in accounts {
        let kind = account.providerKind
        if grouped[kind] == nil {
            order.append(kind)
            grouped[kind] = []
        }
        grouped[kind]?.append(account)
    }
    return order.compactMap { kind in
        grouped[kind].map { (kind, $0) }
    }
}

func formatQuotaPercent(_ value: Double) -> String {
    guard value.isFinite else { return "0%" }
    return "\(Int(min(max(value.rounded(), 0), 100)))%"
}

func isCountedForQuota(_ credential: CredentialSummary) -> Bool {
    !credential.disabled && !credential.requiresLogin
}

func accountEmailPrefix(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    if let at = value.firstIndex(of: "@") {
        let prefix = String(value[..<at])
        return prefix.isEmpty ? value : prefix
    }
    if value.hasSuffix(".json") {
        return String(value.dropLast(5))
    }
    return value
}

/// Truncates an account label so it fits cleanly above the status-bar meter bar, ending with `..`.
func accountMeterLabel(_ value: String?, maxWidth: CGFloat, width: (String) -> CGFloat) -> String? {
    guard let value, !value.isEmpty else { return nil }
    guard width(value) > maxWidth else { return value }
    let marker = ".."
    var kept = ""
    for character in value {
        let candidate = kept + String(character)
        guard width(candidate + marker) <= maxWidth else { break }
        kept = candidate
    }
    while kept.hasSuffix(".") {
        kept.removeLast()
    }
    return kept + marker
}

enum RoutingPriorityTone: Equatable {
    case neutral
    case burnFirst
    case preserve
}

struct RoutingPriorityPresentation: Equatable {
    let label: String
    let tone: RoutingPriorityTone
    let symbolName: String?
}

/// Cycles EasyCLIProxyAPI numeric priority across three quick presets: Normal (0) -> High (+1) -> Low (-1) -> Normal (0).
func nextRoutingPriority(after priority: Int?) -> Int {
    let current = priority ?? 0
    if current == 0 { return 1 }
    if current > 0 { return -1 }
    return 0
}

func routingPriorityPresentation(_ priority: Int?) -> RoutingPriorityPresentation {
    let value = priority ?? 0
    if value > 0 {
        return RoutingPriorityPresentation(label: value == 1 ? "Priority +1" : "Priority +\(value)", tone: .burnFirst, symbolName: "flame.fill")
    }
    if value < 0 {
        return RoutingPriorityPresentation(label: "Priority \(value)", tone: .preserve, symbolName: "shield")
    }
    return RoutingPriorityPresentation(label: "Normal", tone: .neutral, symbolName: nil)
}

// MARK: - App versions and self-update verification

func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
    func split(_ value: String) -> (core: [Int], pre: [String]) {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        text = String(text.split(separator: "+", maxSplits: 1).first ?? "")
        let parts = text.split(separator: "-", maxSplits: 1).map(String.init)
        let core = (parts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
        let pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
        return (core, pre)
    }
    let a = split(lhs), b = split(rhs)
    for index in 0..<max(a.core.count, b.core.count, 3) {
        let x = index < a.core.count ? a.core[index] : 0
        let y = index < b.core.count ? b.core[index] : 0
        if x != y {
            return x < y ? .orderedAscending : .orderedDescending
        }
    }
    switch (a.pre.isEmpty, b.pre.isEmpty) {
    case (true, true): return .orderedSame
    case (true, false): return .orderedDescending
    case (false, true): return .orderedAscending
    case (false, false):
        for index in 0..<max(a.pre.count, b.pre.count) {
            guard index < a.pre.count else { return .orderedAscending }
            guard index < b.pre.count else { return .orderedDescending }
            let x = a.pre[index], y = b.pre[index]
            if x == y { continue }
            if let xi = Int(x), let yi = Int(y) {
                return xi < yi ? .orderedAscending : .orderedDescending
            }
            return x < y ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }
}

func isNewerVersion(_ candidate: String, than current: String) -> Bool {
    compareVersions(candidate, current) == .orderedDescending
}

func isAppUpdateAsset(_ name: String) -> Bool {
    name.hasPrefix("CLIProxyAPIStatusBar-") && name.hasSuffix(".dmg")
}

func sha256FromDigest(_ digest: String?) -> String? {
    guard let digest, digest.lowercased().hasPrefix("sha256:") else { return nil }
    let hex = String(digest.dropFirst(7)).lowercased()
    return hex.count == 64 && hex.allSatisfy(\.isHexDigit) ? hex : nil
}

func canSelfUpdate(bundlePath: String) -> Bool {
    bundlePath.hasSuffix(".app") && !bundlePath.hasPrefix("/Volumes/") && !bundlePath.contains("/AppTranslocation/")
}
