package main

import (
	"encoding/binary"
	"testing"
)

func grpcFrame(flag byte, payload string) []byte {
	frame := make([]byte, 5+len(payload))
	frame[0] = flag
	binary.BigEndian.PutUint32(frame[1:5], uint32(len(payload)))
	copy(frame[5:], payload)
	return frame
}

func TestKagentRPCRequiresSuccessfulTrailers(t *testing.T) {
	data := grpcFrame(0, "")
	success := append(append([]byte{}, data...), grpcFrame(0x80, "grpc-status: 0\r\n")...)
	if err := grpcWebSuccess(success); err != nil {
		t.Fatal(err)
	}
	for _, invalid := range [][]byte{
		nil, data, {0, 0, 0},
		append(append([]byte{}, data...), grpcFrame(0x80, "grpc-status: 7\r\n")...),
		success[:len(success)-1],
	} {
		if err := grpcWebSuccess(invalid); err == nil {
			t.Fatal("HTTP 200 alone must not hide a denied or incomplete gRPC-Web call")
		}
	}
}
