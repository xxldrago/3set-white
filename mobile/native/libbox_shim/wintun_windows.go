//go:build windows

// Windows TUN support for the shim.
//
// libbox's own TUN path needs a platform-owned file descriptor (Android
// VpnService / iOS tunnel). Windows has no such descriptor: sing-box creates a
// Wintun adapter itself. This file therefore runs a full sing-box instance from
// the same config the mobile clients use, with the `tun` inbound rewritten for
// Wintun (sing-tun creates the adapter, adds routes, sets DNS and applies
// strict_route through the Windows firewall).
//
// The helper service (native/libbox_winhelper) loads this DLL and calls the
// exports below from the LocalSystem context, so the adapter is created with
// the rights it needs.
package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
	"unsafe"

	"github.com/sagernet/sing-box"
	_ "github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	"golang.org/x/sys/windows"
)

// wintunInterfaceName is the adapter name shown in the Windows network list.
const wintunInterfaceName = "3set"

var errWintunNoTun = errors.New("config has no tun inbound")

var (
	wintunMu      sync.Mutex
	wintunBox     *box.Box
	wintunDown    uint64
	wintunUp      uint64
	wintunStarted bool
)

// wintunConfig rewrites the opaque mobile config for a Windows desktop TUN.
//
// The config is built by the backend for a platform-owned fd, so this drops
// every mobile-only tun key, forces a Wintun interface, keeps one tun inbound
// and removes listeners/services that a VPN client never needs.
func wintunConfig(configJSON string) (string, error) {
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
		return "", errWintunNoTun
	}

	// Keys that only work when the platform owns the interface.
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

	tun["interface_name"] = wintunInterfaceName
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
	// they would take the Wintun routes and loop back into the tunnel.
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

// libbox_start_wintun starts the Windows TUN. The config is opaque and never
// logged or echoed in an error. Returns an empty string on success.
//
//export libbox_start_wintun
func libbox_start_wintun(cfg *C.char) *C.char {
	if cfg == nil {
		return cErrorMessage("empty config")
	}
	sanitized, err := wintunConfig(C.GoString(cfg))
	if err != nil {
		return safeConfigError(err)
	}

	var options option.Options
	if err := json.Unmarshal([]byte(sanitized), &options); err != nil {
		return safeConfigError(err)
	}
	instance, err := box.New(box.Options{
		Options: options,
		Context: context.Background(),
	})
	if err != nil {
		return cErrorMessage("failed to create sing-box instance")
	}

	wintunMu.Lock()
	defer wintunMu.Unlock()
	if wintunBox != nil {
		wintunBox.Close()
		wintunBox = nil
	}
	wintunStarted = false
	wintunDown, wintunUp = 0, 0

	if err := instance.Start(); err != nil {
		instance.Close()
		return cErrorMessage("failed to start sing-box service")
	}
	wintunBox = instance
	wintunStarted = true
	// The adapter exists now; remember its counters so traffic is per session.
	go recordWintunBaseline()
	return cEmptyString()
}

// libbox_stop_wintun tears the Windows TUN down; call it before the process
// exits so the adapter is removed and the routes are restored.
//
//export libbox_stop_wintun
func libbox_stop_wintun() {
	wintunMu.Lock()
	defer wintunMu.Unlock()
	wintunStarted = false
	if wintunBox == nil {
		return
	}
	_ = wintunBox.Close()
	wintunBox = nil
}

// libbox_wintun_running reports whether a TUN session is alive. The helper
// uses it for its status reply and for the `core_stopped` event.
//
//export libbox_wintun_running
func libbox_wintun_running() C.int {
	wintunMu.Lock()
	defer wintunMu.Unlock()
	if wintunStarted && wintunBox != nil {
		return 1
	}
	return 0
}

// libbox_wintun_traffic reads live counters from the Wintun adapter. Values are
// session totals: the first read also records the adapter baseline.
//
//export libbox_wintun_traffic
func libbox_wintun_traffic() *C.char {
	wintunMu.Lock()
	if !wintunStarted {
		wintunMu.Unlock()
		return cEmptyString()
	}
	down, up, available := wintunAdapterCounters()
	if available {
		if down >= wintunDown {
			down -= wintunDown
		}
		if up >= wintunUp {
			up -= wintunUp
		}
	}
	wintunMu.Unlock()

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

// recordWintunBaseline stores the adapter counters at session start so the
// first traffic read reports bytes of this session only.
func recordWintunBaseline() {
	down, up, available := wintunAdapterCounters()
	if !available {
		return
	}
	wintunMu.Lock()
	wintunDown, wintunUp = down, up
	wintunMu.Unlock()
}

// wintunAdapterCounters sums the Wintun adapter byte counters.
func wintunAdapterCounters() (uint64, uint64, bool) {
	var table *windows.MibIfTable2
	if err := windows.GetIfTable2Ex(windows.MibIfEntryNormal, &table); err != nil {
		return 0, 0, false
	}
	if table == nil {
		return 0, 0, false
	}
	defer windows.FreeMibTable(unsafe.Pointer(table))

	rows := unsafe.Slice(&table.Table[0], int(table.NumEntries))
	for _, row := range rows {
		alias := windows.UTF16ToString(row.Alias[:])
		if alias != wintunInterfaceName {
			continue
		}
		return row.InOctets, row.OutOctets, true
	}
	return 0, 0, false
}
