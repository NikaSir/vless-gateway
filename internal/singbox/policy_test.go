package singbox

import (
	"encoding/json"
	"github.com/NikaSir/vless-gateway/internal/config"
	"path/filepath"
	"reflect"
	"testing"
)

func TestV11PolicyOrderAndPinnedAds(t *testing.T) {
	root := t.TempDir()
	payload, err := Render(config.Runtime{Root: root})
	if err != nil {
		t.Fatal(err)
	}
	var d Document
	if err = json.Unmarshal(payload, &d); err != nil {
		t.Fatal(err)
	}
	r := d.Route.Rules
	// Render inserts DNS, sniff, private networks and explicit local CIDRs.
	if len(r) != 11 || r[0].Action != "hijack-dns" || r[1].Action != "sniff" || !r[2].IPIsPrivate || len(r[3].IPCIDR) != 6 {
		t.Fatal("infrastructure exceptions changed")
	}
	if r[4].Action != "reject" || r[4].RuleSet[0] != PinnedAdsTag || r[5].Outbound != "vless-active" || !reflect.DeepEqual(r[5].DomainSuffix, explicitProxyDomains()) || len(r[5].DomainSuffix) != 9 {
		t.Fatal("BLOCK or explicit PROXY precedence changed")
	}
	if r[6].RuleSet[0] != "force-vless" || r[7].RuleSet[0] != "force-direct" || r[8].RuleSet[0] != "geosite-ru" || r[9].Action != "resolve" || r[10].RuleSet[0] != "geoip-ru" || d.Route.Final != "vless-active" {
		t.Fatal("user routing order changed")
	}
	if d.DNS.Rules[0].Action != "reject" || d.DNS.Rules[0].Server != "" || !reflect.DeepEqual(d.DNS.Rules[1].DomainSuffix, r[5].DomainSuffix) || d.DNS.Rules[1].Server != "dns-encrypted" || d.DNS.Rules[2].RuleSet[0] != "force-vless" || d.DNS.Rules[3].RuleSet[0] != "force-direct" {
		t.Fatal("DNS disagrees with route policy")
	}
	for _, rs := range d.Route.RuleSet {
		dir := "current"
		if rs.Tag == PinnedAdsTag {
			dir = "policy"
		}
		if rs.Path != filepath.Join(root, "rules", dir, rs.Tag+".srs") {
			t.Fatal("rule path is not generation isolated")
		}
	}
}
