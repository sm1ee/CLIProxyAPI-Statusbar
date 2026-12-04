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
        print("StatusBarLogicTests passed")
    }
}
