package app

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestSingleTrialProfile(t *testing.T) {
	dir := t.TempDir()
	input := filepath.Join(dir, "source.json")
	output := filepath.Join(dir, "trial.json")
	valid := fmt.Sprintf(`{"inbounds":[{"type":"socks","listen":"127.0.0.1","listen_port":1080}],"outbounds":[{"type":"vless","tag":"vpn","server":"example.invalid","server_port":443,"uuid":%q,"tls":{"enabled":true,"server_name":"example.invalid"}}]}`, fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", 0, 0, 0x4000, 0x8000, 0))
	if err := os.WriteFile(input, []byte(valid), 0600); err != nil {
		t.Fatal(err)
	}
	run := func(uid int) error {
		return RunCLI(context.Background(), []string{"single-trial-profile", input, output}, io.Discard, uid)
	}
	if err := run(1); err == nil {
		t.Fatal("non-root allowed")
	}
	if err := run(0); err != nil {
		t.Fatalf("valid profile rejected: %v", err)
	}
	st, err := os.Stat(output)
	if err != nil || st.Mode().Perm() != 0600 {
		t.Fatal("output not private")
	}
	var parsed struct {
		Inbounds  []map[string]any `json:"inbounds"`
		Outbounds []map[string]any `json:"outbounds"`
		Route     map[string]any   `json:"route"`
	}
	b, err := os.ReadFile(output)
	if err != nil || json.Unmarshal(b, &parsed) != nil {
		t.Fatal("invalid output")
	}
	if len(parsed.Inbounds) != 1 || parsed.Inbounds[0]["type"] != "tun" || parsed.Inbounds[0]["interface_name"] != "nikas-tun014" || parsed.Inbounds[0]["auto_route"] != false || parsed.Inbounds[0]["auto_redirect"] != false || len(parsed.Outbounds) != 1 || parsed.Outbounds[0]["type"] != "vless" || parsed.Route["final"] != "vpn" {
		t.Fatal("unsafe or unexpected trial configuration")
	}
	if binary := os.Getenv("SING_BOX_BIN"); binary != "" {
		if out, err := exec.Command(binary, "check", "-c", output).CombinedOutput(); err != nil {
			t.Fatalf("pinned checker rejected synthetic trial: %s", out)
		}
	}
	if err := run(0); err == nil {
		t.Fatal("existing output overwritten")
	}
	os.Remove(output)
	for _, bad := range []string{
		`{"inbounds":[{"type":"tun"}],"outbounds":[{"type":"vless","tag":"vpn"}]}`,
		`{"inbounds":[{"type":"socks","listen":"0.0.0.0","listen_port":1080}],"outbounds":[{"type":"vless","tag":"vpn"}]}`,
		`{"inbounds":[{"type":"socks","listen":"127.0.0.1","listen_port":1080}],"outbounds":[{"type":"vless","tag":"vpn","detour":"other"}]}`,
		`{"inbounds":[{"type":"socks","listen":"127.0.0.1","listen_port":1080}],"outbounds":[{"type":"direct","tag":"vpn"}]}`,
	} {
		if err := os.WriteFile(input, []byte(bad), 0600); err != nil {
			t.Fatal(err)
		}
		if err := run(0); err == nil {
			t.Fatal("invalid input accepted")
		}
	}
	if err := os.WriteFile(input, []byte(valid), 0644); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(input, 0644); err != nil {
		t.Fatal(err)
	}
	if err := run(0); err == nil {
		t.Fatal("insecure input accepted")
	}
}
