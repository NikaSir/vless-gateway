package singbox

import (
	"encoding/json"
	"github.com/NikaSir/vless-gateway/internal/config"
	"os"
	"path/filepath"
	"testing"
)

func TestRenderPolicyAndIsolation(t *testing.T) {
	r := config.Runtime{Root: "/etc/nikas-vless", Settings: config.Settings{DirectResolver: "192.168.1.1", EncryptedResolver: "8.8.8.8", EncryptedServerName: "dns.google", ClashURL: "http://127.0.0.1:9090"}, Hardware: config.Hardware{Ports: []config.Port{{Role: config.Downstream, Interface: "data-down"}}}}
	b, e := Render(r)
	if e != nil {
		t.Fatal(e)
	}
	var d Document
	if e = json.Unmarshal(b, &d); e != nil {
		t.Fatal(e)
	}
	if in := d.Inbounds[0]; in.InterfaceName != "nikas-tun0" || in.AutoRoute || in.AutoRedirect || len(in.IncludeInterface) != 0 || in.IPRoute2TableIndex != 0 || in.IPRoute2RuleIndex != 0 {
		t.Fatal("renderer must not enable autonomous host routing or firewall reload")
	}
	if d.Route.Final != "vless-active" || d.Outbounds[0].Default != "direct" {
		t.Fatal("unsafe default")
	}
	var tags []string
	for _, r := range d.Route.Rules {
		if len(r.RuleSet) > 0 {
			tags = append(tags, r.RuleSet[0])
		}
	}
	if len(tags) != 5 || tags[0] != PinnedAdsTag || tags[1] != "force-vless" || tags[2] != "force-direct" || tags[3] != "geosite-ru" || tags[4] != "geoip-ru" {
		t.Fatal("route precedence", tags)
	}
	if d.DNS.Servers[1].Detour != "vless-active" || d.DNS.Strategy != "ipv4_only" {
		t.Fatal("DNS bypasses active selector")
	}
	// JSON escaping must be structural, never executable substitution.
	r.Secrets.Germany.ServerName = "x\"\\\n"
	if _, e = Render(r); e != nil {
		t.Fatal(e)
	}
	if os.Getenv("SING_BOX_BIN") != "" {
		dir := t.TempDir()
		path := filepath.Join(dir, "config.json")
		_ = os.WriteFile(path, b, 0600)
	}
}

func TestColdStartSelectorCannotRestorePersistentChoice(t *testing.T) {
	b, e := Render(config.Runtime{})
	if e != nil {
		t.Fatal(e)
	}
	var d Document
	if e = json.Unmarshal(b, &d); e != nil {
		t.Fatal(e)
	}
	// sing-box 1.12.22 loads stored selector choice in preference to default when cache_file is enabled.
	if d.Outbounds[0].Default != "direct" || d.Experimental.CacheFile.Enabled {
		t.Fatal("cold start may restore a stale VLESS choice", string(b))
	}
}

func TestDomainEndpointUsesDirectBootstrapAndPreservesFingerprint(t *testing.T) {
	var r config.Runtime
	// JSON fixture exercises the persisted profile contract without depending on new Go fields.
	if err := json.Unmarshal([]byte(`{"Secrets":{"germany":{"server":"de.example.com","fingerprint":"firefox"},"netherlands":{"server":"192.0.2.2"}}}`), &r); err != nil {
		t.Fatal(err)
	}
	b, err := Render(r)
	if err != nil {
		t.Fatal(err)
	}
	var d map[string]any
	if err := json.Unmarshal(b, &d); err != nil {
		t.Fatal(err)
	}
	out := d["outbounds"].([]any)
	de := out[2].(map[string]any)
	nl := out[3].(map[string]any)
	if de["tls"].(map[string]any)["utls"].(map[string]any)["fingerprint"] != "firefox" || nl["tls"].(map[string]any)["utls"].(map[string]any)["fingerprint"] != "chrome" {
		t.Fatal("fingerprint changed")
	}
	resolver, ok := de["domain_resolver"].(map[string]any)
	if !ok || resolver["server"] != "dns-direct" || resolver["strategy"] != "ipv4_only" {
		t.Fatal("bootstrap must not depend on active selector")
	}
	if _, ok := nl["domain_resolver"]; ok {
		t.Fatal("literal IP should not need DNS")
	}
	rules := d["route"].(map[string]any)["rules"].([]any)
	for _, rr := range rules {
		v := rr.(map[string]any)
		if cidrs, ok := v["ip_cidr"].([]any); ok {
			for _, cidr := range cidrs {
				if cidr == "de.example.com/32" {
					t.Fatal("domain rendered as IP prefix")
				}
			}
		}
	}
}

func TestDirectDNSUsesNativeDialer(t *testing.T) {
	b, err := Render(config.Runtime{})
	if err != nil {
		t.Fatal(err)
	}
	var d Document
	if err := json.Unmarshal(b, &d); err != nil {
		t.Fatal(err)
	}
	if d.DNS.Servers[0].Tag != "dns-direct" || d.DNS.Servers[0].Detour != "" {
		t.Fatal("direct DNS must use its native dialer; an empty direct outbound detour prevents sing-box 1.12.22 startup")
	}
	if d.DNS.Servers[1].Detour != "vless-active" {
		t.Fatal("encrypted DNS no longer follows active selector")
	}
}

func TestLocalDNSPortDoesNotCollideWithMDNS(t *testing.T) {
	b, err := Render(config.Runtime{})
	if err != nil {
		t.Fatal(err)
	}
	var d Document
	if err = json.Unmarshal(b, &d); err != nil {
		t.Fatal(err)
	}
	if d.Inbounds[1].Listen != "127.0.0.1" || d.Inbounds[1].ListenPort != 15353 {
		t.Fatal("wrong local DNS listener")
	}
}
