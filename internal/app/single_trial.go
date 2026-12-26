package app

import (
	"encoding/json"
	"errors"
	"os"
)

// renderSingleTrial copies only one explicitly checked VLESS outbound, not
// imported listeners, DNS, policy or experimental settings. It never logs secrets.
func renderSingleTrial(source, output string) error {
	info, err := os.Lstat(source)
	if err != nil || !info.Mode().IsRegular() || info.Mode().Perm() != 0600 || info.Size() > 1<<20 {
		return errors.New("private regular source profile required")
	}
	b, err := os.ReadFile(source)
	if err != nil {
		return errors.New("cannot read source profile")
	}
	var doc struct {
		Inbounds  []map[string]any `json:"inbounds"`
		Outbounds []map[string]any `json:"outbounds"`
	}
	if json.Unmarshal(b, &doc) != nil || len(doc.Inbounds) != 1 || len(doc.Outbounds) != 1 {
		return errors.New("one loopback SOCKS inbound and one VLESS outbound required")
	}
	in, out := doc.Inbounds[0], doc.Outbounds[0]
	if in["type"] != "socks" || in["listen"] != "127.0.0.1" || in["listen_port"] != float64(1080) || out["type"] != "vless" || out["tag"] != "vpn" {
		return errors.New("unexpected source profile")
	}
	for _, key := range []string{"detour", "routing_mark", "bind_interface", "inet4_bind_address", "inet6_bind_address", "netns"} {
		if _, ok := out[key]; ok {
			return errors.New("unsupported outbound routing override")
		}
	}
	candidate := map[string]any{
		"log": map[string]any{"level": "warn"},
		"inbounds": []map[string]any{{
			"type": "tun", "tag": "single-trial", "interface_name": "nikas-tun014",
			"address": []string{"198.18.255.1/30"}, "stack": "system", "auto_route": false, "auto_redirect": false,
		}},
		"outbounds": []map[string]any{out},
		"route":     map[string]any{"final": "vpn"},
	}
	data, err := json.Marshal(candidate)
	if err != nil {
		return errors.New("cannot render trial")
	}
	f, err := os.OpenFile(output, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return errors.New("cannot create new private output")
	}
	defer f.Close()
	if _, err = f.Write(data); err != nil {
		return errors.New("write failed")
	}
	return f.Sync()
}
