//go:build !ios

package main

// commandServerEndpoint keeps sing-box's default unix-socket command server.
func commandServerEndpoint() (int32, string) {
	return 0, ""
}
