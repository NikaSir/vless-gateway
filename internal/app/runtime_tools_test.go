package app

import (
	"context"
	"github.com/NikaSir/vless-gateway/internal/clash"
	"github.com/NikaSir/vless-gateway/internal/singbox"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"
)

func TestReloaderAcceptsPinnedUpstreamVersion(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"version":"sing-box 1.12.22","meta":true}`))
	}))
	defer server.Close()
	client, err := clash.New(server.URL, "test-token", server.Client())
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	if err := (&Reloader{client: client}).Healthy(ctx); err != nil {
		t.Fatal(err)
	}
}

func TestStagedRulePathsRetainReleasePolicy(t *testing.T) {
	root := t.TempDir()
	stage := filepath.Join(root, "rules", "generations", "candidate")
	d := singbox.Document{Route: singbox.Route{RuleSet: []singbox.RuleSet{
		{Tag: "geosite-ru", Path: "/old"},
		{Tag: singbox.PinnedAdsTag, Path: "/old"},
	}}}
	stageRulePaths(&d, root, stage)
	if d.Route.RuleSet[0].Path != filepath.Join(stage, "geosite-ru.srs") {
		t.Fatal("RU staging path incorrect")
	}
	if d.Route.RuleSet[1].Path != filepath.Join(root, "rules", "policy", singbox.PinnedAdsTag+".srs") {
		t.Fatal("pinned policy replaced by periodic refresh")
	}
}
