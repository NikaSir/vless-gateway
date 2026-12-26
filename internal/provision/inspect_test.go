package provision

import (
	"errors"
	"net"
	"os"
	"syscall"
	"testing"
)

func TestProbeDNSPortDetectsTCPAndUDPConflicts(t *testing.T) {
	for _, network := range []string{"tcp4", "udp4"} {
		t.Run(network, func(t *testing.T) {
			var addr string
			var closeFn func() error
			var err error
			if network == "tcp4" {
				var l net.Listener
				l, err = net.Listen(network, "0.0.0.0:0")
				if err == nil {
					addr = l.Addr().String()
					closeFn = l.Close
				}
			} else {
				var l net.PacketConn
				l, err = net.ListenPacket(network, "0.0.0.0:0")
				if err == nil {
					addr = l.LocalAddr().String()
					closeFn = l.Close
				}
			}
			if err != nil {
				if os.Getenv("NIKAS_ALLOW_SOCKET_SKIP") == "1" && errors.Is(err, syscall.EPERM) {
					t.Skip("local sockets denied; CI must run unskipped")
				}
				t.Fatal(err)
			}
			_, port, err := net.SplitHostPort(addr)
			if err != nil {
				_ = closeFn()
				t.Fatal(err)
			}
			addr = net.JoinHostPort("127.0.0.1", port)
			busy, e := probeDNSPort(addr)
			_ = closeFn()
			if e != nil || !busy {
				t.Fatal("occupied socket not detected", e)
			}
			busy, e = probeDNSPort(addr)
			if e != nil || busy {
				t.Fatal("released socket still occupied", e)
			}
		})
	}
}
