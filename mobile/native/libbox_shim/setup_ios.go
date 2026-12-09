//go:build ios

package main

import (
	"crypto/rand"
	"encoding/hex"
	"os"
)

// commandServerEndpoint makes libbox use a loopback TCP command server on iOS.
//
// The default unix socket is BasePath/command.sock, but an iOS app container
// path is longer than the 104-byte sun_path limit:
// /private/var/mobile/Containers/Data/Application/<uuid>/tmp/libbox/command.sock
// is 108 bytes, so listen fails and every ping silently falls back to TCP.
//
// The port is derived from the pid so the app and its extensions (separate
// processes) do not collide, and the secret keeps the listener private.
func commandServerEndpoint() (int32, string) {
	port := int32(20000 + os.Getpid()%20000)
	var buf [16]byte
	if _, err := rand.Read(buf[:]); err != nil {
		return port, ""
	}
	return port, hex.EncodeToString(buf[:])
}
