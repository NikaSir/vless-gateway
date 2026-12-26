package app

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"github.com/NikaSir/vless-gateway/internal/config"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSubscriptionCLIStagesOnlyExplicitSelection(t *testing.T) {
	root := t.TempDir()
	stage := filepath.Join(root, "stage")
	if err := os.Mkdir(stage, 0700); err != nil {
		t.Fatal(err)
	}
	id := fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", 1, 2, 3, 4, 5)
	key := base64.RawURLEncoding.EncodeToString(bytes.Repeat([]byte{1}, 32))
	var inputs []string
	for i, host := range []string{"de.example.com", "192.0.2.2"} {
		p := filepath.Join(root, fmt.Sprintf("list%d.txt", i))
		u := url.URL{Scheme: "vless", User: url.User(id), Host: host + ":443", RawQuery: "security=reality&flow=xtls-rprx-vision&type=tcp&fp=firefox&sni=example.com&pbk=" + key + "&sid=ab"}
		data := u.String()
		if err := os.WriteFile(p, []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
		inputs = append(inputs, "--input", p)
	}
	args := append([]string{"import-list"}, inputs...)
	var out bytes.Buffer
	if err := RunCLI(context.Background(), args, &out, 1000); err == nil {
		t.Fatal("nonroot import permitted")
	}
	if err := RunCLI(context.Background(), args, &out, 0); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(out.String(), id) || strings.Contains(out.String(), key) || strings.Contains(out.String(), "192.0.2") || strings.Contains(out.String(), "de.example.com") {
		t.Fatal("subscription data exposed")
	}
	path := filepath.Join(stage, "secrets.json")
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatal("inspection wrote secrets")
	}
	args = append(args, "--primary", "1", "--reserve", "2", "--output-dir", stage)
	if err := RunCLI(context.Background(), args, &out, 0); err != nil {
		t.Fatal(err)
	}
	original, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var s config.Secrets
	if json.Unmarshal(original, &s) != nil || s.Germany.Server != "de.example.com" || s.Netherlands.Server != "192.0.2.2" || s.Germany.Fingerprint != "firefox" {
		t.Fatal("staged pair incorrect")
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("private permissions missing")
	}
	if err := RunCLI(context.Background(), args, &out, 0); err == nil {
		t.Fatal("existing staging file overwritten")
	}
	after, err := os.ReadFile(path)
	if err != nil || !bytes.Equal(original, after) {
		t.Fatal("existing output changed")
	}
	live := append([]string{"--config-root", stage}, args...)
	if err := RunCLI(context.Background(), live, &out, 0); err == nil {
		t.Fatal("live config output accepted")
	}
}
