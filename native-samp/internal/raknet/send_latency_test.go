// SPDX-License-Identifier: AGPL-3.0-only
package raknet

import (
	"context"
	"net"
	"testing"
	"time"
)

// Movement and aim share the bridge writer. A quiet server must not make each
// outgoing frame wait for the next socket read deadline or retry timer tick.
func TestOutgoingBurstDoesNotWaitForInboundPoll(t *testing.T) {
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	udp, err := net.DialUDP("udp", nil, server.LocalAddr().(*net.UDPAddr))
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	conn := &Conn{udp: udp, ctx: ctx, cancel: cancel,
		disconnect: make(chan struct{}), send: make(chan outbound, outboundQueueSize),
		recv: make(chan []byte, inboundQueueSize), done: make(chan struct{}),
		remotePort: uint16(server.LocalAddr().(*net.UDPAddr).Port), remoteIPv4: [4]byte{127, 0, 0, 1}}
	go conn.run("")
	defer conn.Close()
	// This transport-only peer acknowledges admission, then receives without
	// sending regular traffic. It checks every application frame in order.
	peerResult := make(chan error, 1)
	go func() {
		buffer := make([]byte, maxDatagramSize)
		_ = server.SetReadDeadline(time.Now().Add(4 * time.Second))
		count := 0
		for {
			n, addr, readErr := server.ReadFromUDP(buffer)
			if readErr != nil {
				peerResult <- readErr
				return
			}
			_, frames, decodeErr := DecodeDatagram(decodeTestDatagram(buffer[:n], conn.remotePort))
			if decodeErr != nil {
				peerResult <- decodeErr
				return
			}
			for _, frame := range frames {
				switch frame.Payload[0] {
				case packetConnectionRequest:
					accepted := Frame{MessageNumber: 0, Reliability: Reliable, Payload: []byte{PacketConnectionAccepted}, PayloadBits: 8}
					response, _ := EncodeDatagram([]Range{{frame.MessageNumber, frame.MessageNumber}}, []Frame{accepted})
					_, _ = server.WriteToUDP(response, addr)
				case 200:
					if len(frame.Payload) != 2 || int(frame.Payload[1]) != count {
						peerResult <- ErrInvalidFrame
						return
					}
					count++
					if count == 32 {
						peerResult <- nil
						return
					}
				}
			}
		}
	}()
	budget, stop := context.WithTimeout(ctx, 3*time.Second)
	defer stop()
	if _, err = conn.Read(budget); err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	for i := 0; i < 32; i++ {
		if err = conn.WriteChannel(budget, []byte{200, byte(i)}, UnreliableSequenced, 0); err != nil {
			t.Fatal(err)
		}
	}
	if err = <-peerResult; err != nil {
		t.Fatal(err)
	}
	elapsed := time.Since(start)
	t.Logf("32 sequential application frames, quiet server: %v", elapsed)
	if elapsed > 250*time.Millisecond {
		t.Fatalf("outgoing movement accumulated socket-poll delay: %v", elapsed)
	}
}

func TestSocketReaderStopsWithFullHandoff(t *testing.T) {
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	udp, err := net.DialUDP("udp", nil, server.LocalAddr().(*net.UDPAddr))
	if err != nil {
		t.Fatal(err)
	}
	defer udp.Close()
	conn := &Conn{udp: udp}
	packets, stop := conn.readDatagrams()
	defer stop()
	for i := 0; i < 3; i++ {
		if _, err = server.WriteToUDP([]byte{byte(i)}, udp.LocalAddr().(*net.UDPAddr)); err != nil {
			t.Fatal(err)
		}
	}
	deadline := time.Now().Add(time.Second)
	for len(packets) == 0 && time.Now().Before(deadline) {
		time.Sleep(time.Millisecond)
	}
	if len(packets) != 1 {
		t.Fatal("reader did not reach its bounded handoff")
	}
	done := make(chan struct{})
	go func() { stop(); stop(); close(done) }()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("reader shutdown blocked behind unread packets")
	}
	// The old worker must be joined before the disconnect-drain reader starts.
	if _, err = server.WriteToUDP([]byte{99}, udp.LocalAddr().(*net.UDPAddr)); err != nil {
		t.Fatal(err)
	}
	_ = udp.SetReadDeadline(time.Now().Add(time.Second))
	buffer := make([]byte, 8)
	for {
		n, readErr := udp.Read(buffer)
		if readErr != nil {
			t.Fatal("socket ownership was not returned:", readErr)
		}
		if n == 1 && buffer[0] == 99 {
			break
		}
	}
}
