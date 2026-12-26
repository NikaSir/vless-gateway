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
	raw := strings.Join([]string{ok, strings.ReplaceAll(ok, "type=tcp", "type=ws"), strings.ReplaceAll(ok, "192.0.2.1", "[2001:db8::1]"), strings.ReplaceAll(ok, "#private-label", "&invalid=1#private-label"), strings.ReplaceAll(ok, "fp=chrome", "fp=unsupported")}, "\n")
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

func TestDomainFirefoxImportAndSafeRejectionReasons(t *testing.T) {
	de := strings.ReplaceAll(subscriptionFixture("de.example.com"), "fp=chrome", "fp=firefox")
	nl := strings.ReplaceAll(subscriptionFixture("nl.example.com"), "fp=chrome", "fp=firefox")
	invalid := []string{strings.ReplaceAll(de, "type=tcp", "type=grpc"), strings.ReplaceAll(de, "fp=firefox", "fp=not-supported"), strings.ReplaceAll(de, "de.example.com", "invalid_host"), strings.ReplaceAll(de, "#private-label", "&unknown=private-value#private-label")}
	entries, err := ParseSubscription([]byte(strings.Join(append([]string{de, nl}, invalid...), "\n")))
	if err != nil || len(entries) != 6 || !entries[0].Compatible || !entries[1].Compatible {
		t.Fatal("domain/Firefox profiles rejected")
	}
	pair, err := SelectSubscription(entries, 1, 2)
	if err != nil {
		t.Fatal(err)
	}
	payload, _ := json.Marshal(pair)
	if !strings.Contains(string(payload), `"fingerprint":"firefox"`) || pair.Germany.Server != "de.example.com" {
		t.Fatal("provider parameters not preserved")
	}
	out, _ := json.Marshal(entries)
	for _, reason := range []string{"unsupported_transport", "unsupported_fingerprint", "invalid_endpoint", "unsupported_parameter"} {
		if !strings.Contains(string(out), reason) {
			t.Fatalf("missing reason %s", reason)
		}
	}
	for _, forbidden := range []string{"de.example.com", "nl.example.com", "private-label", "private-value", pair.Germany.UUID, pair.Germany.PublicKey} {
		if strings.Contains(string(out), forbidden) {
			t.Fatal("private value leaked")
		}
	}
}

func TestXrayDomainFirefox(t *testing.T) {
	doc := xrayFixture("de.example.com")
	o := doc["outbounds"].([]any)[1].(map[string]any)
	o["streamSettings"].(map[string]any)["realitySettings"].(map[string]any)["fingerprint"] = "firefox"
	raw, _ := json.Marshal(doc)
	entries, err := ParseSubscription(raw)
	if err != nil || len(entries) != 1 || !entries[0].Compatible {
		t.Fatal("domain Firefox Xray profile rejected")
	}
	p, _ := json.Marshal(entries[0].profile)
	if !strings.Contains(string(p), `"fingerprint":"firefox"`) {
		t.Fatal("fingerprint replaced")
	}
}

func TestDomainEndpointValidationAndCaseInsensitiveSelection(t *testing.T) {
	for _, host := range []string{"localhost", "bad_name.example.com", "-bad.example.com", "bad-.example.com", "999.999.999.999", "2001:db8::1", "example..com"} {
		if validEndpoint(host) {
			t.Fatalf("invalid endpoint accepted: %s", host)
		}
	}
	for _, host := range []string{"de.example.com", "DE.Example.com.", "192.0.2.1"} {
		if !validEndpoint(host) {
			t.Fatalf("valid endpoint rejected: %s", host)
		}
	}
	entries, err := ParseSubscription([]byte(subscriptionFixture("de.example.com") + "\n" + subscriptionFixture("DE.Example.com.")))
	if err != nil || len(entries) != 2 || !entries[0].Compatible || !entries[1].Compatible {
		t.Fatal("valid DNS names rejected")
	}
	if _, err := SelectSubscription(entries, 1, 2); err == nil {
		t.Fatal("same hostname with different case/trailing dot selected")
	}
}
