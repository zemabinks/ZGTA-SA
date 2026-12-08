// SPDX-License-Identifier: AGPL-3.0-only
package raknet

import (
	"context"
	"errors"
	"net"
	"testing"
	"time"
)

// Use the normal client loop and a local server that grants transport admission.
// The server deliberately leaves the client's connection confirmation unacknowledged.
func TestAdmittedReliableTerminalReason(t *testing.T) {
	for _, test := range []struct {
		name        string
		closeSocket bool
		expected    error
	}{
		{"lost acknowledgements", false, ErrReliableAcknowledgement},
		{"unavailable local socket", true, ErrSocketRead},
	} {
		t.Run(test.name, func(t *testing.T) {
			server, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
			if err != nil {
				t.Fatal(err)
			}
			defer server.Close()
			ctx, cancel := context.WithTimeout(context.Background(), resendInterval*(maxResendAttempts+2)+4*time.Second)
			defer cancel()
			_ = server.SetReadDeadline(time.Now().Add(3 * time.Second))
			admitted := make(chan error, 1)
			go func() {
				buf := make([]byte, maxDatagramSize)
				_, peer, err := server.ReadFromUDP(buf)
				if err != nil {
					admitted <- err
					return
				}
				if _, err = server.WriteToUDP([]byte{packetOpenConnectionReply, 0}, peer); err != nil {
					admitted <- err
					return
				}
				n, peer, err := server.ReadFromUDP(buf)
				if err != nil {
					admitted <- err
					return
				}
				_, frames, err := DecodeDatagram(decodeTestDatagram(buf[:n], uint16(server.LocalAddr().(*net.UDPAddr).Port)))
				if err != nil || len(frames) != 1 || len(frames[0].Payload) == 0 || frames[0].Payload[0] != packetConnectionRequest {
					admitted <- ErrHandshake
					return
				}
				request := frames[0].MessageNumber
				accepted := Frame{MessageNumber: 1, Reliability: Reliable, Payload: []byte{PacketConnectionAccepted}, PayloadBits: 8}
				reply, err := EncodeDatagram([]Range{{Min: request, Max: request}}, []Frame{accepted})
				if err == nil {
					_, err = server.WriteToUDP(reply, peer)
				}
				admitted <- err
			}()
			conn, err := Dial(ctx, server.LocalAddr().String(), "")
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			if err = <-admitted; err != nil {
				t.Fatal(err)
			}
			first, err := conn.Read(ctx)
			if err != nil || len(first) != 1 || first[0] != PacketConnectionAccepted {
				t.Fatalf("missing transport admission: %v", err)
			}
			if test.closeSocket {
				// The independent reader now observes a closed socket immediately.
				// Keep the disconnect signal and application context untouched.
				if err = conn.udp.Close(); err != nil {
					t.Fatal(err)
				}
			}
			_, err = conn.Read(ctx)
			if err != test.expected || !errors.Is(err, ErrClosed) {
				t.Fatalf("read returned %v, want %v", err, test.expected)
			}
			err = conn.WriteChannel(ctx, []byte{packetInternalPing, 0, 0, 0, 0}, Reliable, 0)
			if err != test.expected || !errors.Is(err, ErrClosed) {
				t.Fatalf("write returned %v, want %v", err, test.expected)
			}
		})
	}
}

func TestWriteKeepsServerCloseCause(t *testing.T) {
	c := Conn{done: make(chan struct{}), disconnect: make(chan struct{})}
	c.setTerminalError(ErrServerClosed)
	close(c.done)
	_, readErr := c.Read(context.Background())
	writeErr := c.WriteChannel(context.Background(), []byte{packetInternalPing, 0, 0, 0, 0}, Reliable, 0)
	if !errors.Is(writeErr, ErrClosed) || !errors.Is(writeErr, ErrServerClosed) || readErr != ErrServerClosed || readErr.Error() != writeErr.Error() {
		t.Fatalf("read: %v, write: %v", readErr, writeErr)
	}
}

// An enqueue can finish before the connection closes, leaving its writer
// waiting on the result. Exercise that select independently of scheduling.
func TestQueuedWriteGetsTerminalReason(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	c := Conn{done: make(chan struct{}), disconnect: make(chan struct{}), send: make(chan outbound)}
	written := make(chan error, 1)
	go func() { written <- c.WriteChannel(ctx, []byte{packetInternalPing, 0, 0, 0, 0}, Reliable, 0) }()
	select {
	case <-c.send:
	case <-ctx.Done():
		t.Fatal("write did not enter the connection loop")
	}
	c.setTerminalError(ErrReliableAcknowledgement)
	close(c.done)
	if err := <-written; err != ErrReliableAcknowledgement || !errors.Is(err, ErrClosed) {
		t.Fatalf("queued write returned %v", err)
	}
}

func TestHandshakeFailureReachesReadAndWrite(t *testing.T) {
	rejection, err := EncodeDatagram(nil, []Frame{{Reliability: Reliable, Payload: []byte{packetInvalidPassword}, PayloadBits: 8}})
	if err != nil {
		t.Fatal(err)
	}
	full, err := EncodeDatagram(nil, []Frame{{Reliability: Reliable, Payload: []byte{packetNoFreeConnections}, PayloadBits: 8}})
	if err != nil {
		t.Fatal(err)
	}
	failed, err := EncodeDatagram(nil, []Frame{{Reliability: Reliable, Payload: []byte{packetConnectionAttemptFailed}, PayloadBits: 8}})
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name     string
		response []byte
		want     error
	}{
		{"password rejected", rejection, ErrInvalidPassword},
		{"full before admission", full, ErrServerFull},
		{"attempt rejected", failed, ErrAttemptFailed},
		{"incomplete response", []byte{0xff}, ErrHandshake},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
			if err != nil {
				t.Fatal(err)
			}
			defer server.Close()
			ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			defer cancel()
			deadline, _ := ctx.Deadline()
			server.SetDeadline(deadline)
			sent := make(chan error, 1)
			go func() {
				var request [128]byte
				for _, reply := range [][]byte{{packetOpenConnectionReply, 0}, tc.response} {
					_, peer, err := server.ReadFromUDP(request[:])
					if err == nil {
						_, err = server.WriteToUDP(reply, peer)
					}
					if err != nil {
						sent <- err
						return
					}
				}
				sent <- nil
			}()
			conn, err := Dial(ctx, server.LocalAddr().String(), "")
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			if err := <-sent; err != nil {
				t.Fatal(err)
			}
			_, readErr := conn.Read(ctx)
			writeErr := conn.Write(ctx, []byte{packetInternalPing}, Reliable)
			if !errors.Is(readErr, tc.want) || !errors.Is(writeErr, tc.want) || !errors.Is(writeErr, ErrClosed) {
				t.Fatalf("read %v, write %v, want %v", readErr, writeErr, tc.want)
			}
		})
	}
}
