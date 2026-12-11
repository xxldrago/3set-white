//go:build linux

// Linux TUN support for the shim.
//
// The mobile clients hand libbox a platform-owned TUN descriptor (VpnService /
// NetworkExtension). A Linux desktop has no such descriptor: sing-box creates
// the interface itself. This file therefore runs a full sing-box instance from
// the same config the mobile clients use, with the `tun` inbound rewritten for
// a Linux interface (sing-tun creates the device, adds routes, sets DNS and
// applies strict_route as nftables rules).
//
// The helper service (native/libbox_shim/linuxhelper) loads libboxshim.so and
// calls the exports below from the root systemd service, so the interface is
// created with the rights it needs.
package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"strconv"
	"strings"
	"sync"

	"github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	sjson "github.com/sagernet/sing/common/json"
)

// linuxInterfaceName is the interface shown by `ip link` while connected.
const linuxInterfaceName = "3set"

var errLinuxNoTun = errors.New("config has no tun inbound")

var (
	linuxMu      sync.Mutex
	linuxBox     *box.Box
	linuxDown    uint64
	linuxUp      uint64
	linuxStarted bool
)

// linuxConfig rewrites the opaque mobile config for a Linux desktop TUN.
//
// The config is built by the backend for a platform-owned fd, so this drops
// every mobile-only tun key, forces the interface name, keeps one tun inbound
// and removes listeners/services that a VPN client never needs.
func linuxConfig(configJSON string) (string, error) {
	var root map[string]any
	if err := json.Unmarshal([]byte(configJSON), &root); err != nil {
		return "", err
	}

	allowed := map[string]bool{
		"log":          true,
		"dns":          true,
		"inbounds":     true,
		"outbounds":    true,
		"endpoints":    true,
		"route":        true,
		"experimental": true,
	}
	for key := range root {
		if !allowed[key] {
			delete(root, key)
		}
	}

	inbounds, _ := root["inbounds"].([]any)
	var tun map[string]any
	for _, raw := range inbounds {
		candidate, ok := raw.(map[string]any)
		if !ok || candidate["type"] != "tun" {
			continue
		}
		tun = candidate
		break
	}
	if tun == nil {
		return "", errLinuxNoTun
	}

	// Keys that only work when the platform owns the interface. `auto_redirect`
	// is an Android VpnService flag and is rejected on a desktop.
	for _, key := range []string{
		"file_descriptor",
		"platform",
		"auto_redirect",
		"include_android_user",
		"exclude_android_user",
		"include_package",
		"exclude_package",
		"include_uid",
		"exclude_uid",
		"include_uid_range",
		"exclude_uid_range",
		"include_interface",
		"exclude_interface",
		"include_mac_address",
		"exclude_mac_address",
		"gso",
	} {
		delete(tun, key)
	}

	tun["interface_name"] = linuxInterfaceName
	tun["auto_route"] = true
	if _, ok := tun["mtu"]; !ok {
		tun["mtu"] = 1500
	}
	if _, ok := tun["strict_route"]; !ok {
		// Kill switch: no traffic may leave outside the tunnel.
		tun["strict_route"] = true
	}
	root["inbounds"] = []any{tun}

	// Outbound sockets must leave through the physical uplink. Without this
	// they would take the tunnel routes and loop back into the tunnel.
	route, ok := root["route"].(map[string]any)
	if !ok {
		route = map[string]any{}
		root["route"] = route
	}
	route["auto_detect_interface"] = true

	// No local control listeners on the user's desktop.
	if experimental, ok := root["experimental"].(map[string]any); ok {
		delete(experimental, "clash_api")
		delete(experimental, "v2ray_api")
		if len(experimental) == 0 {
			delete(root, "experimental")
		}
	}

	encoded, err := json.Marshal(root)
	if err != nil {
		return "", err
	}
	return string(encoded), nil
}

// libbox_start_tun starts the Linux TUN. The config is opaque and never
// logged or echoed in an error. Returns an empty string on success.
//
//export libbox_start_tun
func libbox_start_tun(cfg *C.char) *C.char {
	if cfg == nil {
		return cErrorMessage("empty config")
	}
	sanitized, err := linuxConfig(C.GoString(cfg))
	if err != nil {
		return safeConfigError(err)
	}

	// The registry context is what lets option parsing resolve outbound, DNS
	// and endpoint types; without it every typed option decodes as empty.
	ctx := include.Context(context.Background())
	options, err := sjson.UnmarshalExtendedContext[option.Options](ctx, []byte(sanitized))
	if err != nil {
		return safeConfigError(err)
	}
	instance, err := box.New(box.Options{Options: options, Context: ctx})
	if err != nil {
		return safeConfigError(err)
	}

	linuxMu.Lock()
	defer linuxMu.Unlock()
	if linuxBox != nil {
		linuxBox.Close()
		linuxBox = nil
	}
	linuxStarted = false
	linuxDown, linuxUp = 0, 0

	if err := instance.Start(); err != nil {
		instance.Close()
		return safeConfigError(err)
	}
	linuxBox = instance
	linuxStarted = true
	// The interface exists now (Start waits for the inbound); remember its
	// counters so the first traffic read reports this session only.
	if down, up, available := linuxInterfaceCounters(); available {
		linuxDown, linuxUp = down, up
	}
	return cEmptyString()
}

// libbox_stop_tun tears the Linux TUN down; call it before the process exits
// so the interface and the rules it added are removed.
//
//export libbox_stop_tun
func libbox_stop_tun() {
	linuxMu.Lock()
	defer linuxMu.Unlock()
	linuxStarted = false
	if linuxBox == nil {
		return
	}
	_ = linuxBox.Close()
	linuxBox = nil
}

// libbox_tun_running reports whether a TUN session is alive. The helper uses
// it for its status reply and for the `core_stopped` event.
//
//export libbox_tun_running
func libbox_tun_running() C.int {
	linuxMu.Lock()
	defer linuxMu.Unlock()
	if linuxStarted && linuxBox != nil {
		return 1
	}
	return 0
}

// libbox_tun_traffic reads live counters from the Linux interface. Values are
// session totals: the first read also records the interface baseline.
//
//export libbox_tun_traffic
func libbox_tun_traffic() *C.char {
	linuxMu.Lock()
	if !linuxStarted {
		linuxMu.Unlock()
		return cEmptyString()
	}
	down, up, available := linuxInterfaceCounters()
	if available {
		if down >= linuxDown {
			down -= linuxDown
		}
		if up >= linuxUp {
			up -= linuxUp
		}
	}
	linuxMu.Unlock()

	encoded, err := json.Marshal(trafficResult{
		Down:      int64(down),
		Up:        int64(up),
		Available: available,
	})
	if err != nil {
		return cEmptyString()
	}
	return C.CString(string(encoded))
}

// linuxInterfaceCounters sums the tunnel interface byte counters from sysfs.
func linuxInterfaceCounters() (uint64, uint64, bool) {
	base := "/sys/class/net/" + linuxInterfaceName + "/statistics/"
	rx, err := readCounter(base + "rx_bytes")
	if err != nil {
		return 0, 0, false
	}
	tx, err := readCounter(base + "tx_bytes")
	if err != nil {
		return 0, 0, false
	}
	return rx, tx, true
}

func readCounter(path string) (uint64, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return 0, err
	}
	return strconv.ParseUint(strings.TrimSpace(string(raw)), 10, 64)
}
