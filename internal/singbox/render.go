package singbox

import (
	"encoding/json"
	"github.com/NikaSir/vless-gateway/internal/config"
	"net/netip"
	"net/url"
	"path/filepath"
)

func Render(r config.Runtime) ([]byte, error) {
	s := r.Settings
	root := r.Root
	if root == "" {
		root = "/etc/nikas-vless"
	}
	u, _ := url.Parse(s.ClashURL)
	addr := "127.0.0.1:9090"
	if u != nil && u.Host != "" {
		addr = u.Host
	}
	// New UDP DNS servers use the direct dialer by default; detouring to an
	// empty direct outbound fails at runtime in sing-box 1.12.22.
	d := Document{Log: map[string]any{"level": "error", "timestamp": true},
		Inbounds:     []Inbound{{Type: "tun", Tag: "tun-in", InterfaceName: "nikas-tun0", Address: []string{"172.31.255.1/30"}, AutoRoute: true, AutoRedirect: true, IncludeInterface: []string{r.Hardware.Interface(config.Downstream)}, IPRoute2TableIndex: 20220, IPRoute2RuleIndex: 9020, FallbackIndex: 32760, InputMark: "0x2023", OutputMark: "0x2024", MTU: 1500, Stack: "system"}, {Type: "direct", Tag: "dns-in", Listen: "127.0.0.1", ListenPort: config.LocalDNSPort}},
		Outbounds:    []Outbound{{Type: "selector", Tag: "vless-active", Outbounds: []string{"vless-de", "vless-nl", "direct"}, Default: "direct"}, {Type: "direct", Tag: "direct"}},
		DNS:          DNS{Servers: []DNSServer{{Type: "udp", Tag: "dns-direct", Server: s.DirectResolver}, {Type: "tls", Tag: "dns-encrypted", Server: s.EncryptedResolver, ServerPort: 853, Detour: "vless-active", TLS: &TLS{Enabled: true, ServerName: s.EncryptedServerName}}}, Rules: policyDNSRules(), Final: "dns-encrypted", Strategy: "ipv4_only", ReverseMapping: true},
		Experimental: Experimental{ClashAPI: ClashAPI{addr, r.Auth.ClashToken}, CacheFile: CacheFile{Enabled: false}},
		Route:        Route{AutoDetectInterface: true, Final: "vless-active"}}
	endpoints := []string{}
	for i, p := range []config.Profile{r.Secrets.Germany, r.Secrets.Netherlands} {
		tag := "vless-de"
		if i == 1 {
			tag = "vless-nl"
		}
		fp := p.Fingerprint
		if fp == "" {
			fp = "chrome"
		}
		outbound := Outbound{Type: "vless", Tag: tag, Server: p.Server, ServerPort: p.ServerPort, UUID: p.UUID, Flow: "xtls-rprx-vision", TLS: &TLS{Enabled: true, ServerName: p.ServerName, UTLS: &UTLS{true, fp}, Reality: &Reality{true, p.PublicKey, p.ShortID}}}
		if ip, err := netip.ParseAddr(p.Server); err == nil && ip.Is4() {
			endpoints = append(endpoints, p.Server+"/32")
		} else if p.Server != "" {
			// Resolve only the VPN endpoint on the existing direct resolver.
			// The encrypted resolver uses the active selector and would loop.
			// Do not exempt arbitrary client domains from the user policy.
			outbound.DomainResolver = &DomainResolver{Server: "dns-direct", Strategy: "ipv4_only"}
		}
		d.Outbounds = append(d.Outbounds, outbound)
	}
	d.Route.Rules = []Rule{{Inbound: []string{"dns-in"}, Action: "hijack-dns"}, {Action: "sniff"}, {IPIsPrivate: true, Action: "route", Outbound: "direct"}, {IPCIDR: []string{"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32"}, Action: "route", Outbound: "direct"}}
	if len(endpoints) > 0 {
		d.Route.Rules = append(d.Route.Rules, Rule{IPCIDR: endpoints, Action: "route", Outbound: "direct"})
	}
	d.Route.Rules = append(d.Route.Rules, policyRouteRules()...)
	for _, tag := range []string{"force-direct", "force-vless", "geosite-ru", "geoip-ru", PinnedAdsTag} {
		dir := "current"
		if tag == PinnedAdsTag {
			dir = "policy"
		}
		d.Route.RuleSet = append(d.Route.RuleSet, RuleSet{Type: "local", Tag: tag, Format: "binary", Path: filepath.Join(root, "rules", dir, tag+".srs")})
	}
	return json.MarshalIndent(d, "", "  ")
}
