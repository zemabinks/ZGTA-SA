// SPDX-License-Identifier: AGPL-3.0-only
package raknet

import (
	"context"
	"errors"
	"net"
	"testing"
	"time"
)

// Original RakNet accepts one-byte offline rejection IDs and the two-byte
// router-padded form. A ban before admission must reach the same native error
// path as a connected ban, rather than becoming an unrelated dial timeout.
func TestOfflineConnectionRejections(t *testing.T) {
	for _, tc := range []struct {
		name string
		id   byte
		want error
	}{
		{"banned", packetConnectionBanned, ErrBanned},
		{"full", packetNoFreeConnections, ErrServerFull},
		{"failed", packetConnectionAttemptFailed, ErrAttemptFailed},
	} {
		for _, padded := range []bool{false, true} {
			name := tc.name + "/single-byte"
			if padded {
				name = tc.name + "/router-padded"
			}
			t.Run(name, func(t *testing.T) {
				server, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
				if err != nil {
					t.Fatal(err)
				}
				defer server.Close()
				ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
				defer cancel()
				deadline, _ := ctx.Deadline()
				server.SetDeadline(deadline)
				replied := make(chan error, 1)
				go func() {
					var request [128]byte
					n, peer, err := server.ReadFromUDP(request[:])
					if err == nil {
						plain := decodeTestDatagram(request[:n], uint16(server.LocalAddr().(*net.UDPAddr).Port))
						if len(plain) != offlinePacketSize || plain[0] != packetOpenConnectionRequest {
							err = ErrInvalidFrame
						} else {
							response := []byte{tc.id}
							if padded {
								response = append(response, 0)
							}
							_, err = server.WriteToUDP(response, peer)
						}
					}
					replied <- err
				}()
				conn, err := Dial(ctx, server.LocalAddr().String(), "")
				if conn != nil {
					conn.Close()
					t.Fatal("Rejected peer acquired a live connection")
				}
				if serverErr := <-replied; serverErr != nil {
					t.Fatal(serverErr)
				}
				if !errors.Is(err, tc.want) {
					t.Fatalf("got %v, want the actual server rejection %v", err, tc.want)
				}
			})
		}
	}
}

func TestOfflineMalformedRepliesDoNotAdmitOrReject(t *testing.T) {
	for _, invalid := range [][]byte{
		{packetOpenConnectionReply},
		{packetConnectionBanned, 0, 0},
		{packetNoFreeConnections, 0, 0},
		{packetConnectionAttemptFailed, 0, 0},
	} {
		t.Run(string([]byte{'A' + invalid[0] - packetOpenConnectionReply}), func(t *testing.T) {
			server, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
			if err != nil {
				t.Fatal(err)
			}
			defer server.Close()
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
			defer cancel()
			deadline, _ := ctx.Deadline()
			server.SetDeadline(deadline)
			replied := make(chan error, 1)
			go func() {
				var request [128]byte
				for _, response := range [][]byte{invalid, {packetConnectionAttemptFailed, 0}} {
					n, peer, err := server.ReadFromUDP(request[:])
					if err == nil {
						plain := decodeTestDatagram(request[:n], uint16(server.LocalAddr().(*net.UDPAddr).Port))
						if len(plain) != offlinePacketSize || plain[0] != packetOpenConnectionRequest {
							err = ErrInvalidFrame
						} else {
							_, err = server.WriteToUDP(response, peer)
						}
					}
					if err != nil {
						replied <- err
						return
					}
				}
				replied <- nil
			}()
			conn, err := Dial(ctx, server.LocalAddr().String(), "")
			if conn != nil {
				conn.Close()
				t.Fatal("Malformed reply admitted a transport")
			}
			if serverErr := <-replied; serverErr != nil {
				t.Fatal(serverErr)
			}
			if !errors.Is(err, ErrAttemptFailed) {
				t.Fatalf("Malformed reply replaced the subsequent valid rejection: %v", err)
			}
		})
	}
}
