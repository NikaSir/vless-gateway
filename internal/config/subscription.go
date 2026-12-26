package config

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/url"
	"strconv"
	"strings"
)

// Import accepts a saved subscription only. It never fetches a network URL,
// imports provider routing, or changes the live configuration.
const MaxSubscriptionBytes = 1 << 20

// These fixed codes are safe for diagnostics: never include provider values.
var (
	errInvalidEndpoint        = errors.New("invalid_endpoint")
	errUnsupportedFingerprint = errors.New("unsupported_fingerprint")
	errUnsupportedTransport   = errors.New("unsupported_transport")
	errUnsupportedParameter   = errors.New("unsupported_parameter")
	errUnsupportedProfile     = errors.New("unsupported_profile")
)

func reasonCode(err error) string {
	switch err {
	case nil:
		return ""
	case errInvalidEndpoint, errUnsupportedFingerprint, errUnsupportedTransport, errUnsupportedParameter:
		return err.Error()
	default:
		return errUnsupportedProfile.Error()
	}
}

type SubscriptionEntry struct {
	Index      int    `json:"index"`
	Source     int    `json:"source,omitempty"`
	Compatible bool   `json:"compatible"`
	Reason     string `json:"reason,omitempty"`
	profile    Profile
}

func ParseSubscription(data []byte) ([]SubscriptionEntry, error) {
	if len(data) == 0 || len(data) > MaxSubscriptionBytes {
		return nil, errors.New("subscription size invalid")
	}
	raw := strings.TrimSpace(string(data))
	if !strings.HasPrefix(raw, "{") && !strings.HasPrefix(raw, "[") && !strings.Contains(raw, "://") {
		compact := strings.Join(strings.Fields(raw), "")
		for _, enc := range []*base64.Encoding{base64.StdEncoding, base64.RawStdEncoding, base64.URLEncoding, base64.RawURLEncoding} {
			if decoded, err := enc.DecodeString(compact); err == nil {
				raw = string(decoded)
				break
			}
		}
	}
	raw = strings.TrimSpace(raw)
	if strings.HasPrefix(raw, "{") || strings.HasPrefix(raw, "[") {
		return parseXrayProfiles([]byte(raw))
	}
	var entries []SubscriptionEntry
	for _, line := range strings.Split(raw, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if !strings.Contains(line, "://") || len(entries) >= 500 {
			return nil, errors.New("subscription list invalid")
		}
		p, err := parseVLESS(line)
		entries = append(entries, SubscriptionEntry{Index: len(entries) + 1, Compatible: err == nil, Reason: reasonCode(err), profile: p})
	}
	if len(entries) == 0 {
		return nil, errors.New("subscription list empty")
	}
	return entries, nil
}

func parseVLESS(line string) (Profile, error) {
	var p Profile
	bad := errUnsupportedProfile
	u, err := url.Parse(line)
	if err != nil || u.Scheme != "vless" || u.User == nil || u.Host == "" || (u.Path != "" && u.Path != "/") {
		return p, bad
	}
	if _, hasPassword := u.User.Password(); hasPassword {
		return p, bad
	}
	port, err := strconv.ParseUint(u.Port(), 10, 16)
	if err != nil || port == 0 {
		return p, errInvalidEndpoint
	}
	q, err := url.ParseQuery(u.RawQuery)
	if err != nil {
		return p, bad
	}
	for k, values := range q {
		if len(values) != 1 {
			return p, errUnsupportedParameter
		}
		switch k {
		case "security", "flow", "type", "sni", "pbk", "sid", "fp", "encryption", "headerType", "spx":
		default:
			return p, errUnsupportedParameter
		}
	}
	if q.Get("security") != "reality" || q.Get("flow") != "xtls-rprx-vision" {
		return p, bad
	}
	if v := q.Get("type"); v != "" && v != "tcp" && v != "raw" {
		return p, errUnsupportedTransport
	}
	if !validFingerprint(q.Get("fp")) {
		return p, errUnsupportedFingerprint
	}
	if v := q.Get("encryption"); v != "" && v != "none" {
		return p, bad
	}
	if v := q.Get("headerType"); v != "" && v != "none" {
		return p, bad
	}
	if v := q.Get("spx"); v != "" && v != "/" {
		return p, bad
	}
	p = Profile{Server: u.Hostname(), ServerPort: uint16(port), UUID: u.User.Username(), ServerName: q.Get("sni"), PublicKey: q.Get("pbk"), ShortID: q.Get("sid"), Fingerprint: q.Get("fp")}
	if err := validateProfile(p); err != nil {
		return Profile{}, err
	}
	return p, nil
}

// Import individual Xray VLESS/REALITY outbounds only. Root routing, DNS,
// inbounds, balancers and provider execution are intentionally never copied.
func parseXrayProfiles(raw []byte) ([]SubscriptionEntry, error) {
	documents := []json.RawMessage{json.RawMessage(raw)}
	if strings.HasPrefix(strings.TrimSpace(string(raw)), "[") {
		if json.Unmarshal(raw, &documents) != nil {
			return nil, errors.New("invalid Xray profile list")
		}
	}
	var entries []SubscriptionEntry
	for _, doc := range documents {
		var d struct {
			Outbounds []json.RawMessage `json:"outbounds"`
		}
		if json.Unmarshal(doc, &d) != nil || len(d.Outbounds) == 0 {
			return nil, errors.New("unrecognized Xray profile structure")
		}
		for _, rawOutbound := range d.Outbounds {
			var h struct {
				Protocol string `json:"protocol"`
			}
			if json.Unmarshal(rawOutbound, &h) != nil {
				return nil, errors.New("invalid Xray outbound")
			}
			if h.Protocol != "vless" {
				continue
			}
			if len(entries) >= 500 {
				return nil, errors.New("subscription list too large")
			}
			p, err := parseXrayOutbound(rawOutbound)
			entries = append(entries, SubscriptionEntry{Index: len(entries) + 1, Compatible: err == nil, Reason: reasonCode(err), profile: p})
		}
	}
	if len(entries) == 0 {
		return nil, errors.New("no VLESS outbounds in Xray profiles")
	}
	return entries, nil
}

func parseXrayOutbound(raw []byte) (Profile, error) {
	var o struct {
		Protocol string `json:"protocol"`
		Tag      string `json:"tag"`
		Settings struct {
			VNext []struct {
				Address string `json:"address"`
				Port    uint16 `json:"port"`
				Users   []struct {
					ID         string `json:"id"`
					Encryption string `json:"encryption"`
					Flow       string `json:"flow"`
					Level      int    `json:"level"`
					Email      string `json:"email"`
				} `json:"users"`
			} `json:"vnext"`
		} `json:"settings"`
		Stream struct {
			Network  string `json:"network"`
			Security string `json:"security"`
			Reality  struct {
				Show        bool   `json:"show"`
				Fingerprint string `json:"fingerprint"`
				ServerName  string `json:"serverName"`
				PublicKey   string `json:"publicKey"`
				Password    string `json:"password"`
				ShortID     string `json:"shortId"`
				SpiderX     string `json:"spiderX"`
			} `json:"realitySettings"`
			TCP json.RawMessage `json:"tcpSettings"`
			Raw json.RawMessage `json:"rawSettings"`
		} `json:"streamSettings"`
		Mux json.RawMessage `json:"mux"`
	}
	bad := errUnsupportedProfile
	dec := json.NewDecoder(strings.NewReader(string(raw)))
	dec.DisallowUnknownFields()
	if dec.Decode(&o) != nil || o.Protocol != "vless" || len(o.Settings.VNext) != 1 {
		return Profile{}, bad
	}
	v := o.Settings.VNext[0]
	r := o.Stream.Reality
	if len(v.Users) != 1 || o.Stream.Security != "reality" || r.Show {
		return Profile{}, bad
	}
	if o.Stream.Network != "" && o.Stream.Network != "tcp" && o.Stream.Network != "raw" {
		return Profile{}, errUnsupportedTransport
	}
	if !validFingerprint(r.Fingerprint) {
		return Profile{}, errUnsupportedFingerprint
	}
	u := v.Users[0]
	if u.Flow != "xtls-rprx-vision" || (u.Encryption != "" && u.Encryption != "none") || u.Level != 0 || (r.SpiderX != "" && r.SpiderX != "/") {
		return Profile{}, bad
	}
	// The current renderer supplies plain TCP and no multiplexing. Refuse any
	// nonempty transport or enabled mux options instead of silently dropping them.
	for _, transport := range []json.RawMessage{o.Stream.TCP, o.Stream.Raw} {
		if len(transport) != 0 && string(transport) != "null" {
			var t struct {
				Header struct {
					Type string `json:"type"`
				} `json:"header"`
			}
			d := json.NewDecoder(strings.NewReader(string(transport)))
			d.DisallowUnknownFields()
			if d.Decode(&t) != nil || (t.Header.Type != "" && t.Header.Type != "none") {
				return Profile{}, bad
			}
		}
	}
	if len(o.Mux) != 0 && string(o.Mux) != "null" {
		var mux struct {
			Enabled     bool `json:"enabled"`
			Concurrency int  `json:"concurrency"`
		}
		d := json.NewDecoder(strings.NewReader(string(o.Mux)))
		d.DisallowUnknownFields()
		if d.Decode(&mux) != nil || mux.Enabled {
			return Profile{}, bad
		}
	}
	key := r.PublicKey
	if key == "" {
		key = r.Password
	} else if r.Password != "" && key != r.Password {
		return Profile{}, bad
	}
	p := Profile{Server: v.Address, ServerPort: v.Port, UUID: u.ID, ServerName: r.ServerName, PublicKey: key, ShortID: r.ShortID, Fingerprint: r.Fingerprint}
	if err := validateProfile(p); err != nil {
		return Profile{}, err
	}
	return p, nil
}

// Selection is explicit: the existing controller/API identifies the primary
// as Germany and the reserve as Netherlands. The operator must select those
// locations from the provider list; indices alone do not prove geography.
func SelectSubscription(entries []SubscriptionEntry, primary, reserve int) (Secrets, error) {
	if primary < 1 || reserve < 1 || primary > len(entries) || reserve > len(entries) || primary == reserve {
		return Secrets{}, errors.New("select two distinct compatible indices")
	}
	a, b := entries[primary-1], entries[reserve-1]
	if !a.Compatible || !b.Compatible {
		return Secrets{}, errors.New("selected profile unsupported")
	}
	s := Secrets{Germany: a.profile, Netherlands: b.profile}
	if err := ValidateSecrets(s); err != nil {
		return Secrets{}, err
	}
	return s, nil
}
