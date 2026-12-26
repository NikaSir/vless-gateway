package singbox

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/NikaSir/vless-gateway/internal/clash"
	"github.com/NikaSir/vless-gateway/internal/config"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

func TestPinnedSingBoxAcceptsRenderedConfiguration(t *testing.T) {
	binary := os.Getenv("SING_BOX_BIN")
	if binary == "" {
		t.Skip("pinned binary required in CI")
	}
	root := t.TempDir()
	for _, name := range []string{"settings", "hardware", "auth", "secrets"} {
		b, e := os.ReadFile("../../config/examples/" + name + ".example.json")
		if e != nil {
			t.Fatal(e)
		}
		if os.WriteFile(filepath.Join(root, name+".json"), b, 0600) != nil {
			t.Fatal("fixture write")
		}
	}
	r, e := config.Load(root)
	if e != nil {
		t.Fatal(e)
	}
	r.Auth = config.Auth{APIToken: strings.Repeat("a", 40), ClashToken: strings.Repeat("b", 40)}
	for _, p := range []*config.Profile{&r.Secrets.Germany, &r.Secrets.Netherlands} {
		p.UUID = fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", 1, 2, 3, 4, 5)
		p.PublicKey = base64.RawURLEncoding.EncodeToString(bytes.Repeat([]byte{1}, 32))
		p.ShortID = "ab"
		p.ServerName = "example.com"
	}
	dir := filepath.Join(root, "rules", "current")
	_ = os.MkdirAll(dir, 0700)
	src := filepath.Join(root, "rules.json")
	_ = os.WriteFile(src, []byte(`{"version":3,"rules":[]}`), 0600)
	for _, name := range []string{"force-direct", "force-vless", "geosite-ru", "geoip-ru"} {
		cmd := exec.Command(binary, "rule-set", "compile", src, "-o", filepath.Join(dir, name+".srs"))
		if b, e := cmd.CombinedOutput(); e != nil {
			t.Fatalf("rule fixture compile: %s", b)
		}
	}
	policy := filepath.Join(root, "rules", "policy")
	if e = os.MkdirAll(policy, 0700); e != nil {
		t.Fatal(e)
	}
	cmd := exec.Command(binary, "rule-set", "compile", src, "-o", filepath.Join(policy, PinnedAdsTag+".srs"))
	if b, e := cmd.CombinedOutput(); e != nil {
		t.Fatalf("ads fixture compile: %s", b)
	}
	for _, mode := range []string{"legacy-ip", "domain-firefox"} {
		t.Run(mode, func(t *testing.T) {
			candidate := r
			if mode == "domain-firefox" {
				candidate.Secrets.Germany.Server = "de.example.com"
				candidate.Secrets.Germany.Fingerprint = "firefox"
				candidate.Secrets.Netherlands.Server = "nl.example.com"
				candidate.Secrets.Netherlands.Fingerprint = "firefox"
			}
			if err := config.ValidateSecrets(candidate.Secrets); err != nil {
				t.Fatal(err)
			}
			b, err := Render(candidate)
			if err != nil {
				t.Fatal(err)
			}
			p := filepath.Join(root, "config-"+mode+".json")
			if err := os.WriteFile(p, b, 0600); err != nil {
				t.Fatal(err)
			}
			if err := (ExternalChecker{binary}).Check(context.Background(), p); err != nil {
				cmd := exec.Command(binary, "check", "-c", p)
				out, _ := cmd.CombinedOutput()
				t.Fatalf("pinned checker rejected synthetic config: %s", out)
			}
		})
	}
}

// Run only the selector/cache subsystem: no TUN, VLESS endpoint or external traffic.
// Seed an old persisted choice to prove the generated cold-start settings ignore it.
func TestPinnedSelectorColdStartIgnoresPersistedChoice(t *testing.T) {
	binary := os.Getenv("SING_BOX_BIN")
	if binary == "" {
		t.Skip("pinned binary required in CI")
	}
	for _, choice := range []string{"vless-de", "vless-nl"} {
		t.Run(choice, func(t *testing.T) {
			listener, e := net.Listen("tcp", "127.0.0.1:0")
			if e != nil {
				if os.Getenv("NIKAS_ALLOW_SOCKET_SKIP") == "1" && errors.Is(e, syscall.EPERM) {
					t.Skip("local TCP socket creation denied; CI must run unskipped")
				}
				t.Fatal(e)
			}
			addr := listener.Addr().String()
			listener.Close()
			root := t.TempDir()
			b, e := Render(config.Runtime{Root: root})
			if e != nil {
				t.Fatal(e)
			}
			var generated Document
			if e = json.Unmarshal(b, &generated); e != nil {
				t.Fatal(e)
			}
			cachePath := filepath.Join(root, "sing-box.db")
			doc := map[string]any{"log": map[string]any{"disabled": true}, "outbounds": []Outbound{generated.Outbounds[0], {Type: "direct", Tag: "direct"}, {Type: "direct", Tag: "vless-de"}, {Type: "direct", Tag: "vless-nl"}}, "route": map[string]any{"final": "vless-active"}, "experimental": Experimental{ClashAPI: ClashAPI{addr, "test-secret"}, CacheFile: CacheFile{true, cachePath}}}
			path := filepath.Join(root, "selector.json")
			client, e := clash.New("http://"+addr, "test-secret", &http.Client{Timeout: 100 * time.Millisecond})
			if e != nil {
				t.Fatal(e)
			}
			start := func() *exec.Cmd {
				t.Helper()
				b, e := json.Marshal(doc)
				if e != nil {
					t.Fatal(e)
				}
				if e = os.WriteFile(path, b, 0600); e != nil {
					t.Fatal(e)
				}
				cmd := exec.Command(binary, "run", "-c", path)
				var log bytes.Buffer
				cmd.Stderr = &log
				if e = cmd.Start(); e != nil {
					t.Fatal(e)
				}
				t.Cleanup(func() {
					if cmd.ProcessState == nil {
						cmd.Process.Kill()
						cmd.Wait()
					}
				})
				for range 100 {
					if version, e := client.Version(context.Background()); e == nil {
						if version != "sing-box 1.12.22" {
							t.Fatalf("unexpected pinned runtime %q", version)
						}
						return cmd
					}
					time.Sleep(20 * time.Millisecond)
				}
				cmd.Process.Kill()
				cmd.Wait()
				if os.Getenv("NIKAS_ALLOW_SOCKET_SKIP") == "1" && strings.Contains(log.String(), "start service: operation not permitted") {
					t.Skip("local sing-box service startup denied; CI must run unskipped")
				}
				t.Fatalf("selector API did not start: %s", log.String())
				return nil
			}
			stop := func(cmd *exec.Cmd) {
				t.Helper()
				if e := cmd.Process.Signal(os.Interrupt); e != nil {
					t.Fatal(e)
				}
				if e := cmd.Wait(); e != nil {
					t.Fatal(e)
				}
			}
			cmd := start()
			if e = client.Select(context.Background(), "vless-active", choice); e != nil {
				t.Fatal(e)
			}
			stop(cmd)
			// Verify the fixture really persisted a choice with the pinned selector implementation.
			cmd = start()
			got, e := client.Selected(context.Background(), "vless-active")
			if e != nil || got != choice {
				t.Fatalf("seeded cache not restored: %s %v", got, e)
			}
			stop(cmd)
			experimental := generated.Experimental
			experimental.ClashAPI = ClashAPI{addr, "test-secret"}
			experimental.CacheFile.Path = cachePath
			doc["experimental"] = experimental
			cmd = start()
			got, e = client.Selected(context.Background(), "vless-active")
			if e != nil || got != "direct" {
				t.Fatalf("cold start selected %s, want direct: %v", got, e)
			}
			stop(cmd)
		})
	}
}

// Run the generated direct DNS server without TUN or a provider connection.
// A real local UDP DNS exchange is required; 'sing-box check' alone misses
// start-time errors such as detour to an empty direct outbound.
func TestPinnedDirectDNSStartsAndAnswers(t *testing.T) {
	binary := os.Getenv("SING_BOX_BIN")
	if binary == "" {
		t.Skip("pinned binary required in CI")
	}
	listen := func() *net.UDPConn {
		c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if err != nil {
			if os.Getenv("NIKAS_ALLOW_SOCKET_SKIP") == "1" && errors.Is(err, syscall.EPERM) {
				t.Skip("local UDP socket creation denied; CI must run unskipped")
			}
			t.Fatal(err)
		}
		return c
	}
	upstream := listen()
	defer upstream.Close()
	inbound := listen()
	port := inbound.LocalAddr().(*net.UDPAddr).Port
	inbound.Close()
	// One deterministic local DNS A response, no external traffic.
	go func() {
		buf := make([]byte, 512)
		for {
			n, peer, err := upstream.ReadFromUDP(buf)
			if err != nil {
				return
			}
			if n < 17 {
				continue
			}
			end := 12
			for end < n && buf[end] != 0 {
				end += int(buf[end]) + 1
			}
			if end+5 > n {
				continue
			}
			reply := append([]byte{}, buf[:end+5]...)
			reply[2], reply[3] = 0x81, 0x80
			reply[6], reply[7] = 0, 1
			reply[8], reply[9], reply[10], reply[11] = 0, 0, 0, 0
			reply = append(reply, 0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 192, 0, 2, 10)
			_, _ = upstream.WriteToUDP(reply, peer)
		}
	}()
	b, err := Render(config.Runtime{Settings: config.Settings{DirectResolver: "127.0.0.1", EncryptedResolver: "192.0.2.1", EncryptedServerName: "example.test"}})
	if err != nil {
		t.Fatal(err)
	}
	var generated Document
	if err = json.Unmarshal(b, &generated); err != nil {
		t.Fatal(err)
	}
	dns := generated.DNS
	dns.Servers[0].Server = "127.0.0.1"
	dns.Servers[0].ServerPort = upstream.LocalAddr().(*net.UDPAddr).Port
	dns.Rules = nil
	dns.Final = "dns-direct"
	doc := map[string]any{"dns": dns, "inbounds": []Inbound{{Type: "direct", Tag: "dns-in", Listen: "127.0.0.1", ListenPort: port}}, "outbounds": []Outbound{generated.Outbounds[0], generated.Outbounds[1], {Type: "direct", Tag: "vless-de"}, {Type: "direct", Tag: "vless-nl"}}, "route": map[string]any{"rules": []Rule{{Inbound: []string{"dns-in"}, Action: "hijack-dns"}}, "final": "vless-active"}}
	payload, err := json.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "dns.json")
	if err = os.WriteFile(path, payload, 0600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(binary, "run", "-c", path)
	var log bytes.Buffer
	cmd.Stderr = &log
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	waited := false
	defer func() {
		if !waited {
			_ = cmd.Process.Kill()
			<-done
		}
	}()
	query := []byte{0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 4, 't', 'e', 's', 't', 0, 0, 1, 0, 1}
	conn, err := net.DialUDP("udp4", nil, &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	for range 30 {
		_ = conn.SetDeadline(time.Now().Add(100 * time.Millisecond))
		_, _ = conn.Write(query)
		reply := make([]byte, 512)
		n, err := conn.Read(reply)
		if err == nil && n >= 16 && bytes.Equal(reply[:2], query[:2]) && reply[3]&15 == 0 && bytes.Equal(reply[n-4:n], []byte{192, 0, 2, 10}) {
			return
		}
		time.Sleep(30 * time.Millisecond)
	}
	_ = cmd.Process.Kill()
	// Wait before reading the process log; the deferred cleanup must not wait twice.
	<-done
	waited = true
	if os.Getenv("NIKAS_ALLOW_SOCKET_SKIP") == "1" && strings.Contains(log.String(), "operation not permitted") {
		t.Skip("local sing-box startup denied; CI must run unskipped")
	}
	t.Fatalf("direct DNS did not answer: %s", log.String())
}
