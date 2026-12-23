package config

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/url"
	"strings"
	"testing"
)

func subscriptionFixture(host string) string {
	id := fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", 1, 2, 3, 4, 5)
	key := base64.RawURLEncoding.EncodeToString(bytes.Repeat([]byte{1}, 32))
	u := url.URL{Scheme: "vless", User: url.User(id), Host: host + ":443", RawQuery: "security=reality&flow=xtls-rprx-vision&type=tcp&encryption=none&fp=chrome&sni=example.com&pbk=" + key + "&sid=ab", Fragment: "private-label"}
	return u.String()
}

func TestImportListPlainAndEncoded(t *testing.T) {
	raw := []byte(subscriptionFixture("192.0.2.1") + "\n" + subscriptionFixture("192.0.2.2") + "\n")
	for _, input := range [][]byte{raw, []byte(base64.StdEncoding.EncodeToString(raw)), []byte(base64.RawURLEncoding.EncodeToString(raw))} {
		entries, err := ParseSubscription(input)
		if err != nil || len(entries) != 2 || !entries[0].Compatible || !entries[1].Compatible {
			t.Fatal("valid synthetic list rejected")
		}
		s, err := SelectSubscription(entries, 1, 2)
		if err != nil || s.Germany.Server != "192.0.2.1" || s.Netherlands.Server != "192.0.2.2" {
			t.Fatal("selection mismatch")
		}
		redacted, _ := json.Marshal(entries)
		for _, forbidden := range []string{"private-label", "vless", "192.0.2", s.Germany.UUID, s.Germany.PublicKey} {
			if strings.Contains(string(redacted), forbidden) {
				t.Fatal("secret or endpoint leaked")
			}
		}
	}
}

func TestImportListRejectsUnsupportedAndAmbiguousEntries(t *testing.T) {
	ok := subscriptionFixture("192.0.2.1")
	raw := strings.Join([]string{ok, strings.ReplaceAll(ok, "type=tcp", "type=ws"), strings.ReplaceAll(ok, "192.0.2.1", "example.com"), strings.ReplaceAll(ok, "#private-label", "&invalid=1#private-label"), strings.ReplaceAll(ok, "fp=chrome", "fp=firefox")}, "\n")
	entries, err := ParseSubscription([]byte(raw))
	if err != nil || len(entries) != 5 || !entries[0].Compatible {
		t.Fatal("list inspection failed")
	}
	for i := 1; i < len(entries); i++ {
		if entries[i].Compatible {
			t.Fatalf("unsupported profile %d accepted", i+1)
		}
	}
	if _, err := SelectSubscription(entries, 1, 1); err == nil {
		t.Fatal("duplicate selection accepted")
	}
	if _, err := SelectSubscription(entries, 1, 3); err == nil {
		t.Fatal("unsupported selection accepted")
	}
	entries, err = ParseSubscription([]byte(ok + "\n" + ok))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := SelectSubscription(entries, 1, 2); err == nil {
		t.Fatal("same physical endpoint accepted")
	}
}

func xrayFixture(host string) map[string]any {
	id := fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", 1, 2, 3, 4, 5)
	key := base64.RawURLEncoding.EncodeToString(bytes.Repeat([]byte{1}, 32))
	return map[string]any{
		"outbounds": []any{
			map[string]any{"protocol": "freedom", "tag": "direct"},
			map[string]any{
				"protocol": "vless", "tag": "private-tag",
				"settings":       map[string]any{"vnext": []any{map[string]any{"address": host, "port": 443, "users": []any{map[string]any{"id": id, "encryption": "none", "flow": "xtls-rprx-vision"}}}}},
				"streamSettings": map[string]any{"network": "tcp", "security": "reality", "realitySettings": map[string]any{"serverName": "example.com", "fingerprint": "chrome", "publicKey": key, "shortId": "ab"}},
				"mux":            map[string]any{"enabled": false},
			},
		},
		"routing": map[string]any{"rules": []any{map[string]any{"outboundTag": "provider-routing-not-imported"}}},
	}
}

func TestImportXrayProfilesExtractsEndpointsNotRouting(t *testing.T) {
	raw, _ := json.Marshal([]any{xrayFixture("192.0.2.1"), xrayFixture("192.0.2.2")})
	entries, err := ParseSubscription(raw)
	if err != nil || len(entries) != 2 || !entries[0].Compatible || !entries[1].Compatible {
		t.Fatal("valid Xray fixture rejected")
	}
	s, err := SelectSubscription(entries, 1, 2)
	if err != nil {
		t.Fatal(err)
	}
	payload, _ := json.Marshal(s)
	if strings.Contains(string(payload), "provider-routing") || strings.Contains(string(payload), "private-tag") {
		t.Fatal("provider routing or labels imported")
	}
	invalid := xrayFixture("192.0.2.3")
	outbounds := invalid["outbounds"].([]any)
	outbounds[1].(map[string]any)["proxySettings"] = map[string]any{"tag": "chain"}
	b, _ := json.Marshal(invalid)
	entries, err = ParseSubscription(b)
	if err != nil || len(entries) != 1 || entries[0].Compatible {
		t.Fatal("unsupported chained connection accepted")
	}
}
