package provision

import (
	"context"
	"encoding/json"
	"errors"
	"github.com/NikaSir/vless-gateway/internal/config"
	"net"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
	"syscall"
)

func Inspect(ctx context.Context) (Inventory, error) {
	var i Inventory
	i.Arch = runtime.GOARCH
	get := func(name string, args ...string) ([]byte, error) {
		cmd := exec.CommandContext(ctx, name, args...)
		b, e := cmd.Output()
		if e != nil {
			return nil, errors.New("preflight dependency unavailable")
		}
		if len(b) > 8<<20 {
			return nil, errors.New("preflight response too large")
		}
		return b, nil
	}
	b, e := get("ubus", "call", "system", "board")
	if e != nil {
		return i, e
	}
	var board struct {
		Board   string `json:"board_name"`
		Model   string `json:"model"`
		Release struct {
			Distribution string `json:"distribution"`
			Version      string `json:"version"`
		} `json:"release"`
	}
	if json.Unmarshal(b, &board) != nil {
		return i, errors.New("invalid board inventory")
	}
	i.Board = board.Board
	i.Model = board.Model
	i.Distribution = board.Release.Distribution
	i.Version = board.Release.Version
	b, e = get("sing-box", "version")
	if e != nil {
		return i, e
	}
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(line, "sing-box version ") {
			i.SingBoxVersion = strings.TrimPrefix(line, "sing-box version ")
		}
		if strings.Contains(line, "with_clash_api") {
			i.ClashSupport = true
		}
	}
	b, e = get("ip", "-j", "link", "show")
	if e != nil {
		return i, e
	}
	if json.Unmarshal(b, &i.Links) != nil {
		return i, errors.New("invalid link inventory")
	}
	// The operating MAC can be cloned by br-lan. On the observed LTS
	// use the actual hardware address, not the bridge's effective address.
	if i.Board == "friendlyelec,nanopi-r5s" && i.Model == "FriendlyElec NanoPi R5S LTS" {
		for n := range i.Links {
			switch i.Links[n].Interface {
			case "eth0", "eth1", "eth2":
			default:
				continue
			}
			raw, err := get("ethtool", "-P", i.Links[n].Interface)
			if err != nil {
				return i, errors.New("permanent port MAC unavailable")
			}
			mac, err := parsePermanentMAC(raw)
			if err != nil {
				return i, err
			}
			i.Links[n].PermanentMAC = mac
		}
	}
	b, e = get("ip", "-j", "-4", "route", "show", "table", "all")
	if e != nil {
		return i, e
	}
	if json.Unmarshal(b, &i.Routes) != nil {
		return i, errors.New("invalid route inventory")
	}
	b, e = get("ip", "-j", "-4", "rule", "show")
	if e != nil {
		return i, e
	}
	var rules []struct {
		Priority int `json:"priority"`
	}
	if json.Unmarshal(b, &rules) != nil {
		return i, errors.New("invalid rule inventory")
	}
	for _, r := range rules {
		i.RulePriorities = append(i.RulePriorities, r.Priority)
	}
	b, e = get("nft", "-j", "list", "tables")
	if e != nil {
		return i, e
	}
	var nft struct {
		NFTables []struct {
			Table *struct {
				Family string `json:"family"`
				Name   string `json:"name"`
			} `json:"table"`
		} `json:"nftables"`
	}
	if json.Unmarshal(b, &nft) != nil {
		return i, errors.New("invalid firewall inventory")
	}
	for _, v := range nft.NFTables {
		if v.Table != nil {
			i.NFTTables = append(i.NFTTables, v.Table.Family+" "+v.Table.Name)
		}
	}
	i.DNSPortBusy, e = probeDNSPort(net.JoinHostPort("127.0.0.1", strconv.Itoa(config.LocalDNSPort)))
	if e != nil {
		return i, e
	}
	return i, nil
}

// Probe the exact TCP and UDP bind that sing-box needs. The sockets are closed
// immediately; no server or service is started and no existing service is killed.
func probeDNSPort(address string) (bool, error) {
	u, e := net.ListenPacket("udp4", address)
	if errors.Is(e, syscall.EADDRINUSE) {
		return true, nil
	}
	if e != nil {
		return false, errors.New("local DNS port probe failed")
	}
	defer u.Close()
	t, e := net.Listen("tcp4", address)
	if errors.Is(e, syscall.EADDRINUSE) {
		return true, nil
	}
	if e != nil {
		return false, errors.New("local DNS port probe failed")
	}
	defer t.Close()
	return false, nil
}

// parsePermanentMAC refuses placeholder and multicast addresses.
func parsePermanentMAC(raw []byte) (string, error) {
	const prefix = "Permanent address:"
	value := strings.TrimSpace(string(raw))
	if !strings.HasPrefix(value, prefix) {
		return "", errors.New("invalid permanent port MAC")
	}
	mac, err := net.ParseMAC(strings.TrimSpace(strings.TrimPrefix(value, prefix)))
	if err != nil || len(mac) != 6 || mac[0]&1 != 0 {
		return "", errors.New("invalid permanent port MAC")
	}
	nonzero := false
	for _, b := range mac {
		if b != 0 {
			nonzero = true
		}
	}
	if !nonzero {
		return "", errors.New("invalid permanent port MAC")
	}
	return mac.String(), nil
}
