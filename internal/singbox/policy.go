package singbox

// PinnedAdsTag is part of the versioned policy, not the periodically refreshed
// RU/override generation. The install transaction backs it up and restores it.
const PinnedAdsTag = "category-ads"

func explicitProxyDomains() []string {
	return []string{
		"youtube.com", "googlevideo.com", "ytimg.com",
		"openai.com", "chatgpt.com", "github.com",
		"githubusercontent.com", "instagram.com", "cdninstagram.com",
	}
}

// Infrastructure rules (local ranges and VLESS endpoints) are inserted first
// by Render. User rules then follow BLOCK > explicit/user PROXY > DIRECT.
// Unknown domains are resolved before the IP-only RU rule; final uses the
// existing DE/NL/DIRECT selector. No changes to the failover controller.
func policyRouteRules() []Rule {
	return []Rule{
		{RuleSet: []string{PinnedAdsTag}, Action: "reject"},
		{DomainSuffix: explicitProxyDomains(), Action: "route", Outbound: "vless-active"},
		{RuleSet: []string{"force-vless"}, Action: "route", Outbound: "vless-active"},
		{RuleSet: []string{"force-direct"}, Action: "route", Outbound: "direct"},
		{RuleSet: []string{"geosite-ru"}, Action: "route", Outbound: "direct"},
		{Action: "resolve"},
		{RuleSet: []string{"geoip-ru"}, Action: "route", Outbound: "direct"},
	}
}

func policyDNSRules() []DNSRule {
	return []DNSRule{
		{RuleSet: []string{PinnedAdsTag}, Action: "reject"},
		{DomainSuffix: explicitProxyDomains(), Action: "route", Server: "dns-encrypted"},
		{RuleSet: []string{"force-vless"}, Action: "route", Server: "dns-encrypted"},
		{RuleSet: []string{"force-direct"}, Action: "route", Server: "dns-direct"},
		{RuleSet: []string{"geosite-ru"}, Action: "route", Server: "dns-direct"},
	}
}
