import Foundation

@main
struct StatusBarLogicTests {
    static func main() {
        let valid = UsageOverview(json: ["totalRequests": 10, "successCount": 8, "failureCount": 1, "canceledCount": 1])!
        assert(abs(valid.successRate! - 88.8888889) < 0.0001)
        assert(UsageOverview(json: ["totalRequests": 2, "successCount": 3, "failureCount": 0, "canceledCount": 0]) == nil)
        assert(UsageOverview(json: ["totalRequests": 0, "successCount": 0, "failureCount": 0, "canceledCount": 0])?.successRate == nil)

        let disabled = CredentialSummary(json: ["name": "test", "provider": "claude", "disabled": true, "status": "active"], position: 0)
        assert(disabled.state == .unavailable)
        let unavailable = CredentialSummary(json: ["name": "test", "provider": "claude", "unavailable": true, "status": "active"], position: 0)
        assert(unavailable.state == .unavailable)
        let unknown = CredentialSummary(json: ["name": "test", "provider": "claude"], position: 0)
        assert(unknown.state == .unknown)

        let now = Date(timeIntervalSince1970: 3_600 * 100 + 1_800)
        let events = [
            UsageEvent(json: ["timestamp": "1970-01-05T03:10:00Z", "success": true])!,
            UsageEvent(json: ["timestamp": "1970-01-05T04:10:00Z", "success": false])!
        ]
        assert(hourlyRequestCounts(events, now: now, hours: 2) == [1, 1])
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HH-mm"
        let aggregated = UsageOverview(json: [
            "totalRequests": 400, "successCount": 395, "failureCount": 4, "canceledCount": 1,
            "totalTokens": 1_000_000, "estimatedCost": 1.23, "pricedRequests": 380,
            "timeline": [
                ["hour": stamp.string(from: now.addingTimeInterval(-3600)), "tokens": 500_000],
                ["hour": stamp.string(from: now), "tokens": 500_000]
            ]
        ])!
        assert(aggregated.totalTokens == 1_000_000)
        assert(aggregated.estimatedCost == 1.23 && aggregated.pricedRequests == 380)
        assert(aggregated.tokenSeries(period: .day, now: now).suffix(2) == [500_000, 500_000])
        assert(aggregated.tokenSeries(period: .month, now: now).count == 60)
        assert(aggregated.tokenSeries(period: .month, now: now).reduce(0, +) == 1_000_000)
        let claude = AccountQuota(provider: "claude", json: [
            "five_hour": ["utilization": 95.0, "resets_at": "2026-12-04T12:15:00Z"],
            "seven_day": ["utilization": 20]
        ])
        assert(claude.windows.map(\.remaining) == [5, 80])
        assert(claude.windows.first?.reset != nil)
        let codex = AccountQuota(provider: "codex", json: [
            "rate_limit": ["primary_window": ["limit_window_seconds": 18000, "used_percent": 40,
                                               "reset_after_seconds": 7000]],
            "credits": ["balance": "1250.75"]
        ], now: now)
        assert(codex.windows.first?.remaining == 60)
        assert(codex.windows.first?.reset == now.addingTimeInterval(7000))
        assert(codex.balance?.hasSuffix(" credits") == true)
        let plugin = AccountQuota(provider: "plugin", json: [
            "groups": [["display_name": "Main", "buckets": [["window": "Weekly", "remaining_fraction": 0.6]]]]
        ])
        assert(plugin.windows.first?.remaining == 60)
        assert(compactNumber(10_500) == "10.5K")

        let cooling = CredentialSummary(json: [
            "name": "claude-a.json",
            "provider": "claude",
            "email": "alice.smith@example.com",
            "status": "active",
            "cooldowns": [["scope": "credential", "remaining_seconds": 30]]
        ], position: 0)
        assert(cooling.cooldownCount == 1 && cooling.inCooldown)
        assert(isCountedForQuota(cooling))
        assert(!isCountedForQuota(disabled))

        assert(formatQuotaPercent(52.4) == "52%")
        assert(formatQuotaPercent(-5) == "0%")
        assert(formatQuotaPercent(120) == "100%")
        assert(accountEmailPrefix("bob.jones100@example.com") == "bob.jones100")
        assert(accountEmailPrefix("claude-a.json") == "claude-a")
        assert(accountMeterLabel("carol.li", maxWidth: 42, width: { CGFloat($0.count) * 5 }) == "carol.li")
        assert(accountMeterLabel("bob.jones100", maxWidth: 42, width: { CGFloat($0.count) * 5 }) == "bob.jo..")
        assert(accountMeterLabel("alice.smith", maxWidth: 40, width: { CGFloat($0.count) * 5 }) == "alice..")

        assert(nextRoutingPriority(after: nil) == 1)
        assert(nextRoutingPriority(after: 0) == 1)
        assert(nextRoutingPriority(after: 1) == -1)
        assert(nextRoutingPriority(after: 5) == -1)
        assert(nextRoutingPriority(after: -1) == 0)
        assert(routingPriorityPresentation(nil) == RoutingPriorityPresentation(label: "Normal", tone: .neutral, symbolName: nil))
        assert(routingPriorityPresentation(1).tone == .burnFirst)
        assert(routingPriorityPresentation(-2) == RoutingPriorityPresentation(label: "Priority -2", tone: .preserve, symbolName: "shield"))

        let paused = cooling.updating(disabled: true, priority: 1, cooldownCount: 0)
        assert(paused.disabled && paused.state == .unavailable && paused.priority == 1 && !paused.inCooldown)
        let resumed = paused.updating(disabled: false)
        assert(!resumed.disabled && resumed.state == .available)

        assert(ProviderKind(rawProvider: "anthropic") == .claude)
        assert(ProviderKind(rawProvider: "openai") == .codex)
        assert(ProviderKind(rawProvider: "copilot") == .copilot)
        assert(ProviderKind(rawProvider: "gemini-cli") == .gemini)
        assert(parseClaudeProfilePlan([
            "account": ["has_claude_max": true],
            "organization": ["rate_limit_tier": "default_claude_max_20x", "plan_display_name": "Ultra"]
        ]) == "Ultra")
        assert(parseClaudeProfilePlan([
            "account": ["has_claude_ultra": true]
        ]) == "Ultra")
        assert(parseClaudeProfilePlan([
            "account": ["has_claude_max": true],
            "organization": ["rate_limit_tier": "default_claude_max_5x"]
        ]) == "Max")
        assert(parseClaudeProfilePlan(["account": ["has_claude_pro": true]]) == "Pro")
        assert(parseClaudeProfilePlan([
            "account": ["has_claude_max": false, "has_claude_pro": false],
            "organization": ["organization_type": "claude_team", "subscription_status": "active"]
        ]) == "Team")
        assert(parseClaudeProfilePlan(["account": ["has_claude_max": false, "has_claude_pro": false]]) == "Free")

        // Claude Ultra scoped Fable/Mythos weekly limit parsing (no 5h window)
        let ultraQuota = AccountQuota(provider: "claude", json: [
            "five_hour": NSNull(),
            "seven_day": ["utilization": 83.0, "resets_at": "2026-12-11T14:59:59Z"],
            "limits": [
                ["kind": "weekly_all", "group": "weekly", "percent": 83, "percent_precise": 82.6, "resets_at": "2026-12-11T14:59:59Z"],
                [
                    "kind": "weekly_scoped",
                    "group": "weekly",
                    "percent": 100,
                    "percent_precise": 100.0,
                    "resets_at": "2026-12-11T14:59:59Z",
                    "scope": ["model": ["id": NSNull(), "display_name": "Fable"]],
                ],
            ],
            "claude_profile": [
                "account": ["has_claude_max": true],
                "organization": ["rate_limit_tier": "default_claude_max_20x", "plan_display_name": "Ultra"],
            ],
        ])
        assert(ultraQuota.plan == "Ultra")
        assert(ultraQuota.windows.count == 2)
        assert(ultraQuota.windows[0].label == "Weekly" && ultraQuota.windows[0].remaining == 17.0)
        assert(ultraQuota.windows[1].label == "Fable / Mythos" && ultraQuota.windows[1].remaining == 0.0)

        // Claude Max 3-bucket parsing (5h + Weekly + Fable/Mythos)
        let maxQuota = AccountQuota(provider: "claude", json: [
            "five_hour": ["utilization": 25.0, "resets_at": "2026-12-06T12:00:00Z"],
            "seven_day": ["utilization": 40.0, "resets_at": "2026-12-11T14:59:59Z"],
            "limits": [
                ["kind": "session", "group": "session", "percent": 25, "resets_at": "2026-12-06T12:00:00Z"],
                ["kind": "weekly_all", "group": "weekly", "percent": 40, "resets_at": "2026-12-11T14:59:59Z"],
                [
                    "kind": "weekly_scoped",
                    "group": "weekly",
                    "percent": 60,
                    "resets_at": "2026-12-11T14:59:59Z",
                    "scope": ["model": ["display_name": "Fable"]],
                ],
            ],
        ])
        assert(maxQuota.windows.count == 3)
        assert(maxQuota.windows[0].label == "5h" && maxQuota.windows[0].remaining == 75.0)
        assert(maxQuota.windows[1].label == "Weekly" && maxQuota.windows[1].remaining == 60.0)
        assert(maxQuota.windows[2].label == "Fable / Mythos" && maxQuota.windows[2].remaining == 40.0)

        // Claude cedar_ember reset grants (Full + Fable, grouped & filtered)
        let testNow = ISO8601DateFormatter().date(from: "2026-12-06T00:00:00Z")!
        let claudeWithResets = AccountQuota(provider: "claude", json: [
            "seven_day": ["utilization": 83.0, "resets_at": "2026-12-11T14:59:59Z"],
            "claude_profile": [
                "account": ["has_claude_max": true],
                "organization": ["uuid": "11111111-2222-3333-4444-555555555555", "plan_display_name": "Ultra"],
            ],
            "cedar_ember": [
                "eligible": true,
                "at_limit": false,
                "next_grant_id": "full-reset-2611",
                "grants": [
                    [
                        "id": "full-reset-2611",
                        "label": "One full limit reset",
                        "resets_total": 1, "resets_left": 1,
                        "ends_at": "2026-12-10T22:00:00Z",
                        "clears": ["seven_day", "seven_day_overage_included"],
                        "paused": false, "usable_now": true, "use_requires_limit": false,
                    ],
                    [
                        "id": "launch-2610-fable",
                        "label": "One Fable reset",
                        "resets_total": 1, "resets_left": 1,
                        "ends_at": "2027-03-09T07:59:00Z",
                        "clears": ["seven_day_overage_included"],
                        "paused": false, "usable_now": true, "use_requires_limit": false,
                    ],
                    [
                        "id": "launch-2610-fable-6mo",
                        "label": "One more Fable reset",
                        "resets_total": 1, "resets_left": 1,
                        "ends_at": "2027-04-09T07:59:00Z",
                        "clears": ["seven_day_overage_included"],
                        "paused": false, "usable_now": true, "use_requires_limit": false,
                    ],
                    [
                        "id": "used-grant",
                        "resets_total": 1, "resets_left": 0,
                        "clears": ["seven_day"],
                        "paused": false, "usable_now": false, "use_requires_limit": false,
                    ],
                ],
            ],
        ], now: testNow)
        assert(claudeWithResets.resetOptions.count == 2)
        assert(claudeWithResets.resetOptions[0].buttonTitle == "1 full")
        assert(claudeWithResets.resetOptions[1].buttonTitle == "2 fable")
        assert(claudeWithResets.resetCredits == 3)
        if case .claudeGrant(let gid, let org, _, _) = claudeWithResets.resetOptions[0].kind {
            assert(gid == "full-reset-2611" && org == "11111111-2222-3333-4444-555555555555")
        } else { assertionFailure("Expected claudeGrant") }

        // Codex rate-limit reset credits (picks earliest-expiring credit_id)
        let codexWithResets = AccountQuota(provider: "codex", json: [
            "rate_limit": ["primary_window": ["limit_window_seconds": 18000, "used_percent": 90.0]],
            "rate_limit_reset_credits": [
                "available_count": 2,
                "credits": [
                    ["id": "cred_later", "status": "available", "expires_at": "2027-02-01T00:00:00Z"],
                    ["id": "cred_soonest", "status": "available", "expires_at": "2026-12-20T00:00:00Z"],
                    ["id": "cred_expired", "status": "available", "expires_at": "2026-11-01T00:00:00Z"],
                ],
            ],
        ], now: testNow)
        assert(codexWithResets.resetOptions.count == 1)
        assert(codexWithResets.resetOptions[0].buttonTitle == "2 resets")
        if case .codexCredit(let cid) = codexWithResets.resetOptions[0].kind {
            assert(cid == "cred_soonest")
        } else { assertionFailure("Expected codexCredit") }

        // Menu-bar split-bar selection for Ultra (Weekly + Fable / Mythos -> W / F) & Pro (5h + W)
        let ultraBar = selectMenuBarWindows(from: ultraQuota.windows, showFiveHours: true, showWeekly: true, showFable: true)
        assert(ultraBar.count == 2 && ultraBar[0].tag == "W" && ultraBar[0].remaining == 17.0)
        assert(ultraBar[1].tag == "F" && ultraBar[1].remaining == 0.0)
        let ultraBarNoFable = selectMenuBarWindows(from: ultraQuota.windows, showFiveHours: true, showWeekly: true, showFable: false)
        assert(ultraBarNoFable.count == 1 && ultraBarNoFable[0].tag == "W" && ultraBarNoFable[0].remaining == 17.0)
        let maxBar = selectMenuBarWindows(from: maxQuota.windows, showFiveHours: true, showWeekly: true, showFable: true)
        assert(maxBar.count == 2 && maxBar[0].tag == "5h" && maxBar[1].tag == "W")
        let codexCred = CredentialSummary(json: [
            "name": "codex.json", "provider": "codex", "email": "bob@example.com", "chatgpt_plan_type": "plus"
        ], position: 0)
        assert(codexCred.plan == "Plus")

        let groups = groupAccountsByProvider([cooling, codexCred, disabled])
        assert(groups.count == 2)
        assert(groups[0].provider == .claude && groups[0].accounts.count == 2)
        assert(groups[1].provider == .codex && groups[1].accounts.count == 1)

        assert(isNewerVersion("v0.2.0", than: "0.1.0"))
        assert(!isNewerVersion("v0.2.0", than: "0.2.0"))
        assert(isNewerVersion("0.2.0", than: "0.2.0-beta.1"))
        assert(isAppUpdateAsset("CLIProxyAPIStatusBar-0.2.0.dmg"))
        assert(!isAppUpdateAsset("SHA256SUMS"))
        let validHash = String(repeating: "a", count: 64)
        assert(sha256FromDigest("sha256:\(validHash)") == validHash)
        assert(sha256FromDigest("sha256:short") == nil)
        assert(canSelfUpdate(bundlePath: "/Applications/CLIProxyAPIStatusBar.app"))
        assert(!canSelfUpdate(bundlePath: "/Volumes/CLI Proxy API Status/CLIProxyAPIStatusBar.app"))

        print("StatusBarLogicTests passed")
    }
}
