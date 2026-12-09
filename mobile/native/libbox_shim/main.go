// Package main builds a minimal C-shared shim around sing-box libbox v1.14.4.
// One shim, two config modes: the no-TUN ping path (libbox_start + urltest /
// urltest_take with generate_204) and the TUN tunnel path
// (libbox_start_with_tun with a platform-owned fd + libbox_traffic counters).
// Both share setup, config validation, stop and generic error discipline.
//
// This is deliberately NOT gomobile: gomobile emits a JNI .aar / ObjC
// .xcframework, which dart:ffi cannot bind. Here we export a flat C ABI and
// let ffigen generate the Dart declarations from the generated header.
//
// NOTE: the real libbox API is CommandClient.URLTest(outboundTag string) error.
// It returns no RTT. RTT arrives asynchronously through
// CommandClientHandler.WriteGroups -> OutboundGroupItem.URLTestDelay/Time.
// There is no sing-box-provided urltest C symbol and no ICMP here.
package main

/*
#include <stdint.h>
#include <stdlib.h>

// Socket-protection handoff used by the TUN platform. The pointer is supplied
// by Dart (dart:ffi Pointer.fromFunction) and is called by sing-box's dialer
// control hook for each outbound socket, before it can be captured by our own
// full IPv4/IPv6 TUN routes (WR-02). The fd is opaque and never logged.
typedef void (*protect_handler_fn)(int32_t);
static protect_handler_fn goProtectHandler = NULL;
static void registerProtectHandler(void *handler) {
	goProtectHandler = (protect_handler_fn)handler;
}
static void invokeProtectHandler(int32_t fd) {
	if (goProtectHandler != NULL) goProtectHandler(fd);
}
*/
import "C"

import (
	"encoding/json"
	"errors"
	"os"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"

	"github.com/sagernet/sing-box/experimental/libbox"
)

var errUnsupported = errors.New("not supported by the ping-only libbox shim")

// errProtectFailed is returned to sing-box when the platform could not protect
// an outbound socket. Failing the dial is safer than looping through the TUN.
var errProtectFailed = errors.New("outbound socket protection failed")

// stringIterator adapts a Go slice to libbox.StringIterator. libbox's own
// iterator constructor is unexported, so the shim supplies its own.
type stringIterator struct {
	values []string
	index  int
}

func newStringIterator(values []string) *stringIterator {
	return &stringIterator{values: values}
}

func (i *stringIterator) Len() int32    { return int32(len(i.values)) }
func (i *stringIterator) HasNext() bool { return i.index < len(i.values) }
func (i *stringIterator) Next() string  { value := i.values[i.index]; i.index++; return value }

// networkInterfaceIterator adapts a Go slice to libbox.NetworkInterfaceIterator.
type networkInterfaceIterator struct {
	values []*libbox.NetworkInterface
	index  int
}

func (i *networkInterfaceIterator) HasNext() bool { return i.index < len(i.values) }
func (i *networkInterfaceIterator) Next() *libbox.NetworkInterface {
	value := i.values[i.index]
	i.index++
	return value
}

// defaultMonitor serialises the single process-wide interface-monitor goroutine.
var (
	defaultMonitorMu     sync.Mutex
	defaultMonitorCancel chan struct{}
	// defaultMonitorEvery throttles how often the interface list is re-read.
	defaultMonitorEvery = 3 * time.Second
)

// startDefaultInterfaceMonitor reports the underlying (non-VPN) interface to
// sing-box. The report must be asynchronous: the network manager registers its
// callback immediately AFTER Start returns, so a synchronous
// UpdateDefaultInterface would be dropped and every outbound dial would hang
// behind `ERROR network: missing default interface`.
func startDefaultInterfaceMonitor(listener libbox.InterfaceUpdateListener) {
	stopDefaultInterfaceMonitor()
	cancel := make(chan struct{})
	defaultMonitorMu.Lock()
	defaultMonitorCancel = cancel
	defaultMonitorMu.Unlock()

	go func() {
		// Let the network manager finish Start and register its callback.
		timer := time.NewTimer(50 * time.Millisecond)
		defer timer.Stop()
		select {
		case <-cancel:
			return
		case <-timer.C:
		}
		for {
			name, index := underlyingInterface()
			if index >= 0 {
				// The monitor dedups identical reports internally; repeating is
				// safe and recovers if the first report raced the finder.
				listener.UpdateDefaultInterface(name, index, false, false)
			}
			select {
			case <-cancel:
				return
			case <-time.After(defaultMonitorEvery):
			}
		}
	}()
}

// stopDefaultInterfaceMonitor cancels the active monitor goroutine, if any.
func stopDefaultInterfaceMonitor() {
	defaultMonitorMu.Lock()
	cancel := defaultMonitorCancel
	defaultMonitorCancel = nil
	defaultMonitorMu.Unlock()
	if cancel != nil {
		close(cancel)
	}
}

// sysInterface is one entry read from /sys/class/net, used because Android
// blocks Go's netlink-based net.Interfaces() for app processes.
type sysInterface struct {
	Name      string
	Index     int32
	MTU       int32
	Flags     int32
	Addresses []string
}

const sysClassNet = "/sys/class/net"

// syntheticInterface/syntheticIndex name a stable fallback uplink used only
// when no real interface was pushed. sing-box routes outbound traffic through
// the protect hook, not source binding, so this satisfies the default
// interface monitor; Android blocks Go from reading network state itself.
const (
	syntheticInterface = "wlan0"
	syntheticIndex     = int32(1)
)

// Linux IFF_* bits libbox's linkFlags understands.
const (
	iffUp       int32 = 0x1
	iffLoopback int32 = 0x8
)

// underlyingInterface returns the interface sing-box should treat as the
// default. Android's VPN adds a 0.0.0.0/0 route via tun0, so the /proc default
// route usually points at our own tunnel; such names are skipped in favour of
// the real uplink (wlan0/rmnet/eth).
func underlyingInterface() (string, int32) {
	interfaces := listSysInterfaces()
	if name := defaultRouteInterface(); name != "" && !isTunnelInterface(name) {
		for _, iface := range interfaces {
			if iface.Name == name {
				return iface.Name, iface.Index
			}
		}
	}
	var fallback *sysInterface
	for i := range interfaces {
		iface := &interfaces[i]
		if iface.Flags&iffUp == 0 ||
			iface.Flags&iffLoopback != 0 ||
			isTunnelInterface(iface.Name) {
			continue
		}
		if fallback == nil {
			fallback = iface
		}
		if strings.HasPrefix(iface.Name, "wlan") ||
			strings.HasPrefix(iface.Name, "eth") ||
			strings.HasPrefix(iface.Name, "ap") {
			return iface.Name, iface.Index
		}
	}
	if fallback != nil {
		return fallback.Name, fallback.Index
	}
	return "", -1
}

// listSysInterfaces enumerates interfaces from /sys/class/net instead of Go's
// netlink helper, which Android denies to app processes (netlinkrib permission
// denied). Names, ifindex, mtu and flags are world-readable there.
func listSysInterfaces() []sysInterface {
	networkInterfacesMu.Lock()
	raw := networkInterfacesJSON
	networkInterfacesMu.Unlock()
	var entries []struct {
		Name      string   `json:"name"`
		Index     int32    `json:"index"`
		MTU       int32    `json:"mtu"`
		Flags     int32    `json:"flags"`
		Addresses []string `json:"addresses"`
	}
	_ = json.Unmarshal([]byte(raw), &entries)
	result := make([]sysInterface, 0, len(entries))
	for _, e := range entries {
		if isTunnelInterface(e.Name) {
			continue
		}
		result = append(result, sysInterface{Name: e.Name, Index: e.Index, MTU: e.MTU, Flags: e.Flags, Addresses: e.Addresses})
	}
	if len(result) == 0 {
		result = append(result, sysInterface{Name: syntheticInterface, Index: syntheticIndex, MTU: 1500, Flags: iffUp | 0x1000})
	}
	return result
}

// readIntFile reads a single integer from path, returning fallback on error.
func readIntFile(path string, fallback int32) int32 {
	raw, err := os.ReadFile(path)
	if err != nil {
		return fallback
	}
	value, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	if err != nil {
		return fallback
	}
	return int32(value)
}

// readFlagsFile reads Linux IFF_* flags (hex like "0x1003") from path.
func readFlagsFile(path string) int32 {
	raw, err := os.ReadFile(path)
	if err != nil {
		return 0
	}
	value, err := strconv.ParseInt(strings.TrimSpace(string(raw)), 0, 32)
	if err != nil {
		return 0
	}
	return int32(value)
}

// readIPv4Addresses returns CIDR-prefixed IPv4 addresses for name, or nil when
// the platform does not expose them. Address-less reporting is acceptable:
// sing-box routes via the protected socket hook, not source binding.
func readIPv4Addresses(name string) []string {
	return nil
}

// isTunnelInterface reports whether name looks like our VPN tunnel rather than
// the physical uplink.
func isTunnelInterface(name string) bool {
	return strings.HasPrefix(name, "tun") ||
		strings.HasPrefix(name, "utun") ||
		strings.HasPrefix(name, "ipsec") ||
		strings.HasPrefix(name, "wg")
}

// defaultRouteInterface parses the IPv4 default route from /proc/net/route.
func defaultRouteInterface() string {
	raw, err := os.ReadFile("/proc/net/route")
	if err != nil {
		return ""
	}
	for _, line := range strings.Split(string(raw), "\n")[1:] {
		fields := strings.Fields(line)
		if len(fields) < 4 {
			continue
		}
		if fields[1] != "00000000" || fields[7] != "00000000" {
			continue
		}
		return fields[0]
	}
	return ""
}

// interfaceType classifies an interface for sing-box's network reports.
func interfaceType(name string) int32 {
	switch {
	case strings.HasPrefix(name, "wlan"),
		strings.HasPrefix(name, "ap"),
		strings.HasPrefix(name, "wi"):
		return libbox.InterfaceTypeWIFI
	case strings.HasPrefix(name, "rmnet"),
		strings.HasPrefix(name, "ccmni"),
		strings.HasPrefix(name, "pdp"),
		strings.HasPrefix(name, "wwan"):
		return libbox.InterfaceTypeCellular
	case strings.HasPrefix(name, "eth"):
		return libbox.InterfaceTypeEthernet
	default:
		return libbox.InterfaceTypeOther
	}
}

// protectHookForTesting is a Go-only seam: _test.go files cannot import cgo.
// Production always goes through the registered Dart callback below.
var protectHookForTesting func(int32) bool

func protectSocket(fd int32) bool {
	if hook := protectHookForTesting; hook != nil {
		return hook(fd)
	}
	// Synchronous protect. The Dart callback is a `NativeCallable.listener`
	// (safe from any thread), applies VpnService.protect(fd) on the platform
	// isolate and then calls back `libbox_protect_complete`. We block the Go
	// dial thread until that happens (or a short timeout) so the socket is
	// already protected before sing-box dials it — no routing-loop race.
	done := make(chan bool, 1)
	protectWaiters.Store(fd, done)
	C.invokeProtectHandler(C.int32_t(fd))
	select {
	case ok := <-done:
		protectWaiters.Delete(fd)
		return ok
	case <-time.After(protectTimeout):
		protectWaiters.Delete(fd)
		return false
	}
}

// protectWaiters maps a socket fd to the channel awaiting `protect` completion.
var protectWaiters sync.Map

// protectTimeout bounds how long a dial waits for platform protect confirmation.
const protectTimeout = 2 * time.Second

// libbox_protect_complete is called back from Dart after `protect(fd)` resolves.
//
//export libbox_protect_complete
func libbox_protect_complete(fd C.int32_t, ok C.int32_t) {
	if waiter, found := protectWaiters.Load(int32(fd)); found {
		if ch, valid := waiter.(chan bool); valid {
			ch <- ok != 0
		}
	}
}

// noopPlatform is an intentionally inert PlatformInterface. Phase 19 only
// needs outbound URLTest against a no-TUN config, so no platform tunnel,
// notification, DNS or shell integration is wired.
type noopPlatform struct{}

func (noopPlatform) LocalDNSTransport() libbox.LocalDNSTransport { return nil }
func (noopPlatform) UsePlatformAutoDetectInterfaceControl() bool { return false }
func (noopPlatform) AutoDetectInterfaceControl(int32) error      { return nil }
func (noopPlatform) OpenTun(libbox.TunOptions) (int32, error) {
	return 0, errUnsupported
}
func (noopPlatform) FindConnectionOwner(int32, string, int32, string, int32) (*libbox.ConnectionOwner, error) {
	return nil, errUnsupported
}
func (noopPlatform) StartDefaultInterfaceMonitor(listener libbox.InterfaceUpdateListener) error {
	startDefaultInterfaceMonitor(listener)
	return nil
}
func (noopPlatform) CloseDefaultInterfaceMonitor(libbox.InterfaceUpdateListener) error {
	stopDefaultInterfaceMonitor()
	return nil
}
func (noopPlatform) GetInterfaces() (libbox.NetworkInterfaceIterator, error) {
	interfaces := listSysInterfaces()
	result := make([]*libbox.NetworkInterface, 0, len(interfaces))
	for _, iface := range interfaces {
		result = append(result, &libbox.NetworkInterface{
			Index:     iface.Index,
			MTU:       iface.MTU,
			Name:      iface.Name,
			Addresses: newStringIterator(iface.Addresses),
			Flags:     iface.Flags,
			Type:      interfaceType(iface.Name),
		})
	}
	return &networkInterfaceIterator{values: result}, nil
}

// networkInterfacesJSON is the latest interface list pushed by the platform
// (Kotlin NetworkInterface → Dart → shim). Android blocks Go from reading
// network state itself, so `GetInterfaces` serves this.
var networkInterfacesMu sync.Mutex
var networkInterfacesJSON string

// libbox_set_network_interfaces receives a JSON array:
// [{"name","index","mtu","flags","addresses":["cidr",...],"loopback":bool}].
// No secrets cross this boundary.
//
//export libbox_set_network_interfaces
func libbox_set_network_interfaces(payload *C.char) {
	networkInterfacesMu.Lock()
	networkInterfacesJSON = C.GoString(payload)
	networkInterfacesMu.Unlock()
}

func (noopPlatform) UnderNetworkExtension() bool { return false }
func (noopPlatform) IncludeAllNetworks() bool    { return false }
func (noopPlatform) ReadWIFIState() *libbox.WIFIState {
	return nil
}
func (noopPlatform) ClearDNSCache()                              {}
func (noopPlatform) SendNotification(*libbox.Notification) error { return nil }
func (noopPlatform) CancelNotification(string, int32) error      { return nil }
func (noopPlatform) StartNeighborMonitor(libbox.NeighborUpdateListener) error {
	return nil
}
func (noopPlatform) CloseNeighborMonitor(libbox.NeighborUpdateListener) error {
	return nil
}
func (noopPlatform) RegisterMyInterface(string) {}
func (noopPlatform) UsePlatformShell() bool     { return false }
func (noopPlatform) CheckPlatformShell() error  { return nil }
func (noopPlatform) OpenShellSession(*libbox.PlatformUser, string, libbox.StringIterator, string, int32, int32) (libbox.ShellSession, error) {
	return nil, errUnsupported
}
func (noopPlatform) LookupUser(string) (*libbox.PlatformUser, error) {
	return nil, errUnsupported
}
func (noopPlatform) LookupSFTPServer() (string, error) { return "", errUnsupported }
func (noopPlatform) ReadSystemSSHHostKey() (string, error) {
	return "", errUnsupported
}
func (noopPlatform) TailscaleHostname() string { return "" }
func (noopPlatform) UsePlatformBridge() bool   { return false }
func (noopPlatform) CreateBridge(*libbox.BridgeOptions) (libbox.BridgeSession, error) {
	return nil, errUnsupported
}

// tunPlatform is the TUN-mode PlatformInterface. The fd is owned by the native
// platform (Android VpnService / iOS tunnel flow); libbox queries the interface
// name from it and dups it internally, so the original fd is never closed here.
// All other platform callbacks stay inert, inherited from noopPlatform.
type tunPlatform struct {
	noopPlatform
	fd int32
}

func (p *tunPlatform) OpenTun(libbox.TunOptions) (int32, error) {
	return p.fd, nil
}

// UsePlatformAutoDetectInterfaceControl makes sing-box call the hook below for
// every outbound dial instead of trying to bind to an interface itself (which
// is unreliable on Android). Combined with route.auto_detect_interface in the
// TUN config, this is the real routing-loop guard (WR-02).
func (p *tunPlatform) UsePlatformAutoDetectInterfaceControl() bool { return true }

func (p *tunPlatform) AutoDetectInterfaceControl(fd int32) error {
	if fd >= 0 && protectSocket(fd) {
		return nil
	}
	return errProtectFailed
}

// libbox_register_protect_handler installs the Dart-provided bridge that
// ultimately calls Android VpnService.protect(fd) / the iOS equivalent. Pass
// nullptr to clear it. No fd, config or secret is ever logged here.
//
//export libbox_register_protect_handler
func libbox_register_protect_handler(handler unsafe.Pointer) {
	C.registerProtectHandler(handler)
}

// withAutoDetectInterface enables sing-box's ProtectFunc path for a TUN
// session. It is applied inside the shim (not by the backend builder) because
// it is a platform transport detail, not part of the opaque server config.
func withAutoDetectInterface(configJSON string) string {
	var parsed map[string]any
	if err := json.Unmarshal([]byte(configJSON), &parsed); err != nil {
		return configJSON
	}
	route, ok := parsed["route"].(map[string]any)
	if !ok {
		route = map[string]any{}
		parsed["route"] = route
	}
	route["auto_detect_interface"] = true
	encoded, err := json.Marshal(parsed)
	if err != nil {
		return configJSON
	}
	return string(encoded)
}

// noopServerHandler satisfies libbox.CommandServerHandler without exposing
// any system-proxy or crash surface to the ping-only shim.
type noopServerHandler struct{}

func (noopServerHandler) ServiceStop() error   { return nil }
func (noopServerHandler) ServiceReload() error { return nil }
func (noopServerHandler) GetSystemProxyStatus() (*libbox.SystemProxyStatus, error) {
	return nil, nil
}
func (noopServerHandler) SetSystemProxyEnabled(bool) error { return nil }
func (noopServerHandler) TriggerNativeCrash() error        { return nil }
func (noopServerHandler) WriteDebugMessage(string)         {}
func (noopServerHandler) ConnectSSHAgent() (int32, error)  { return 0, errUnsupported }

// urltestRecord is the last observed async group item for one outbound tag.
// URLTestTime is Unix seconds and URLTestDelay is milliseconds; (0,0) means
// "no history" — including the failed case, where sing-box deletes history.
type urltestRecord struct {
	delayMs int32
	timeS   int64
	seq     uint64
}

// urltestHandler captures WriteGroups results and wakes in-flight urltest
// callers when a tag's group item is refreshed.
type urltestHandler struct {
	mu       sync.Mutex
	records  map[string]urltestRecord
	waiters  map[string]map[chan struct{}]struct{}
	groupFor map[string]string // urltest group member tag -> group tag
	seq      uint64

	// Traffic counters captured from WriteStatus (CommandStatus=1). Stored
	// under the same mutex as the group records; never fabricated or logged.
	trafficAvailable bool
	downTotal        int64
	upTotal          int64
}

func newURLTestHandler() *urltestHandler {
	return &urltestHandler{
		records:  make(map[string]urltestRecord),
		waiters:  make(map[string]map[chan struct{}]struct{}),
		groupFor: make(map[string]string),
	}
}

// setGroups records which outbound tags belong to a urltest group. The Dart
// side configures the group's fixed generate_204 probe URL (D-06); triggering
// URLTest on a member tag is redirected to its group so that URL is used.
func (h *urltestHandler) setGroups(groups map[string]string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.groupFor = groups
}

// signal wakes every waiter registered for tag. Waiters stay registered until
// the triggering call returns, so a zero-history snapshot followed by the real
// sample both notify; a closed-and-deleted channel would drop the real one.
func (h *urltestHandler) signal(tag string) {
	for ch := range h.waiters[tag] {
		select {
		case ch <- struct{}{}:
		default:
		}
	}
}

func (h *urltestHandler) WriteGroups(iterator libbox.OutboundGroupIterator) {
	h.mu.Lock()
	defer h.mu.Unlock()
	for iterator.HasNext() {
		group := iterator.Next()
		if group == nil {
			break
		}
		items := group.GetItems()
		for items.HasNext() {
			item := items.Next()
			if item == nil {
				break
			}
			h.seq++
			record := urltestRecord{
				delayMs: item.URLTestDelay,
				timeS:   item.URLTestTime,
				seq:     h.seq,
			}
			h.records[item.Tag] = record
			h.signal(item.Tag)
			if group, ok := h.groupFor[item.Tag]; ok {
				// Mirror the member sample under the group tag so a caller that
				// triggered URLTest on the group can read it back as well.
				h.records[group] = record
				h.signal(group)
			}
		}
	}
}

func (h *urltestHandler) Connected()                   {}
func (h *urltestHandler) Disconnected(string)          {}
func (h *urltestHandler) SetDefaultLogLevel(int32)     {}
func (h *urltestHandler) ClearLogs()                   {}
func (h *urltestHandler) WriteLogs(libbox.LogIterator) {}
func (h *urltestHandler) WriteStatus(status *libbox.StatusMessage) {
	if status == nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	h.trafficAvailable = status.TrafficAvailable
	h.downTotal = status.DownlinkTotal
	h.upTotal = status.UplinkTotal
}
func (h *urltestHandler) WriteOutbounds(libbox.OutboundGroupItemIterator)   {}
func (h *urltestHandler) InitializeClashMode(libbox.StringIterator, string) {}
func (h *urltestHandler) UpdateClashMode(string)                            {}
func (h *urltestHandler) WriteConnectionEvents(*libbox.ConnectionEvents)    {}

// Service state is process-global: one no-TUN sing-box instance per app.
var (
	serviceMu     sync.Mutex
	commandServer *libbox.CommandServer
	commandClient *libbox.CommandClient
	activeHandler *urltestHandler
	// tunnelActive marks a live TUN session. While set, a no-TUN ping start is
	// refused so it cannot replace the tunnel config under the OS interface.
	tunnelActive bool
)

// urltestResult is the JSON contract read by urltest_take on the Dart side.
type urltestResult struct {
	Online bool `json:"online"`
	RttMs  int  `json:"rttMs"`
}

// trafficResult is the JSON contract read by libbox_traffic on the Dart side.
// int64 counters are encoded losslessly; "available" reports whether libbox
// supplied live counters for this session. No value is fabricated here.
type trafficResult struct {
	Down      int64 `json:"down"`
	Up        int64 `json:"up"`
	Available bool  `json:"available"`
}

func cEmptyString() *C.char {
	return C.CString("")
}

// cErrorMessage deliberately returns a generic message: sing-box errors can
// echo configuration fragments, which must never reach logs or the UI.
func cErrorMessage(generic string) *C.char {
	return C.CString(generic)
}

// configPayload matches inline JSON fragments a sing-box error may echo.
var configPayload = regexp.MustCompile(`\{[^{}]*\}`)

// safeConfigError keeps the reason a config was rejected (a field path, an
// unknown key) but never the config itself: inline payloads are replaced,
// whitespace is collapsed and the text is capped. This is the only detail
// allowed to cross the FFI boundary for a rejected configuration.
func safeConfigError(err error) *C.char {
	message := configPayload.ReplaceAllString(err.Error(), "<config>")
	message = strings.Join(strings.Fields(message), " ")
	if runes := []rune(message); len(runes) > 200 {
		message = string(runes[:200])
	}
	if message == "" {
		message = "invalid configuration"
	}
	return C.CString(message)
}

// checkConfigErrorText is the Go-side view of libbox_check_config's returned C
// string. cgo cannot be imported from _test.go files, so unit tests use this
// seam to assert that only the fixed generic message crosses the FFI boundary.
func checkConfigErrorText(config string) string {
	ptr := C.CString(config)
	defer C.free(unsafe.Pointer(ptr))
	result := libbox_check_config(ptr)
	defer libbox_free_string(result)
	return C.GoString(result)
}

// urltestGroups maps each urltest group member tag to the group tag. The group
// carries the fixed generate_204 probe URL from the Dart-generated config.
func urltestGroups(configJSON string) map[string]string {
	groups := make(map[string]string)
	var parsed struct {
		Outbounds []struct {
			Type      string   `json:"type"`
			Tag       string   `json:"tag"`
			Outbounds []string `json:"outbounds"`
		} `json:"outbounds"`
	}
	if err := json.Unmarshal([]byte(configJSON), &parsed); err != nil {
		return groups
	}
	for _, out := range parsed.Outbounds {
		if out.Type != "urltest" || out.Tag == "" {
			continue
		}
		for _, member := range out.Outbounds {
			groups[member] = out.Tag
		}
	}
	return groups
}

//export libbox_setup
func libbox_setup(basePath *C.char, workingPath *C.char, tempPath *C.char) *C.char {
	port, secret := commandServerEndpoint()
	err := libbox.Setup(&libbox.SetupOptions{
		BasePath:                C.GoString(basePath),
		WorkingPath:             C.GoString(workingPath),
		TempPath:                C.GoString(tempPath),
		CommandServerListenPort: port,
		CommandServerSecret:     secret,
		AppVersion:              "3set-mobile",
	})
	if err != nil {
		return cErrorMessage("libbox setup failed")
	}
	return cEmptyString()
}

//export libbox_check_config
func libbox_check_config(configJSON *C.char) *C.char {
	if err := libbox.CheckConfig(C.GoString(configJSON)); err != nil {
		return safeConfigError(err)
	}
	return cEmptyString()
}

//export libbox_start
func libbox_start(configJSON *C.char) *C.char {
	config := C.GoString(configJSON)
	if err := libbox.CheckConfig(config); err != nil {
		return safeConfigError(err)
	}
	groups := urltestGroups(config)

	serviceMu.Lock()
	defer serviceMu.Unlock()

	// A TUN session owns the process-global service and the OS interface. A
	// no-TUN ping config must never replace it: doing so leaves the TUN fd
	// unread and silently kills all user traffic while the FSM shows connected.
	if tunnelActive {
		return cErrorMessage("tunnel is active")
	}

	if commandServer != nil {
		if activeHandler != nil {
			activeHandler.setGroups(groups)
		}
		if err := commandServer.StartOrReloadService(config, &libbox.OverrideOptions{}); err != nil {
			return cErrorMessage("failed to start sing-box service")
		}
		return cEmptyString()
	}

	server, err := libbox.NewCommandServer(noopServerHandler{}, noopPlatform{})
	if err != nil {
		return cErrorMessage("failed to create command server")
	}
	if err := server.Start(); err != nil {
		return cErrorMessage("failed to start command server")
	}
	if err := server.StartOrReloadService(config, &libbox.OverrideOptions{}); err != nil {
		server.Close()
		return cErrorMessage("failed to start sing-box service")
	}

	handler := newURLTestHandler()
	handler.setGroups(groups)
	options := &libbox.CommandClientOptions{}
	options.AddCommand(libbox.CommandGroup)
	options.AddCommand(libbox.CommandStatus)
	client := libbox.NewCommandClient(handler, options)
	if err := client.Connect(); err != nil {
		server.Close()
		return cErrorMessage("failed to connect command client")
	}

	commandServer = server
	commandClient = client
	activeHandler = handler
	return cEmptyString()
}

// stopServiceLocked tears down the process-global service. Caller holds serviceMu.
func stopServiceLocked() {
	tunnelActive = false
	if commandClient != nil {
		_ = commandClient.Disconnect()
		commandClient = nil
	}
	if commandServer != nil {
		// CloseService() closes the running instance, releasing the bbolt
		// cache-file handle; CommandServer.Close() alone leaves it open, so
		// the NEXT start times out on `initialize cache-file: timeout`
		// (bbolt retries 10x1s) and every ping after the first silently fell
		// back to Socket TCP. Close the service BEFORE the server.
		_ = commandServer.CloseService()
		commandServer.Close()
		commandServer = nil
	}
	activeHandler = nil
}

//export libbox_stop
func libbox_stop() {
	serviceMu.Lock()
	defer serviceMu.Unlock()
	stopServiceLocked()
}

//export libbox_start_with_tun
func libbox_start_with_tun(fd C.int32_t, cfg *C.char) *C.char {
	// WR-02: enable the platform socket-protection hook for this TUN session.
	// The backend-built config is left untouched; this is a transport detail.
	config := withAutoDetectInterface(C.GoString(cfg))
	if err := libbox.CheckConfig(config); err != nil {
		return safeConfigError(err)
	}
	groups := urltestGroups(config)

	serviceMu.Lock()
	defer serviceMu.Unlock()

	// A no-TUN ping service cannot accept a TUN config: its platform has no fd
	// to hand to libbox. Stop it first so the fd-carrying platform is the one
	// libbox actually uses for this session.
	stopServiceLocked()

	server, err := libbox.NewCommandServer(noopServerHandler{}, &tunPlatform{fd: int32(fd)})
	if err != nil {
		return cErrorMessage("failed to create command server")
	}
	if err := server.Start(); err != nil {
		return cErrorMessage("failed to start command server")
	}
	if err := server.StartOrReloadService(config, &libbox.OverrideOptions{}); err != nil {
		server.Close()
		return cErrorMessage("failed to start sing-box service")
	}

	handler := newURLTestHandler()
	handler.setGroups(groups)
	options := &libbox.CommandClientOptions{}
	options.AddCommand(libbox.CommandGroup)
	options.AddCommand(libbox.CommandStatus)
	client := libbox.NewCommandClient(handler, options)
	if err := client.Connect(); err != nil {
		server.Close()
		return cErrorMessage("failed to connect command client")
	}

	commandServer = server
	commandClient = client
	activeHandler = handler
	tunnelActive = true
	return cEmptyString()
}

//export libbox_traffic
func libbox_traffic() *C.char {
	serviceMu.Lock()
	handler := activeHandler
	serviceMu.Unlock()
	result := trafficResult{}
	if handler != nil {
		handler.mu.Lock()
		result.Down = handler.downTotal
		result.Up = handler.upTotal
		result.Available = handler.trafficAvailable
		handler.mu.Unlock()
	}
	encoded, err := json.Marshal(result)
	if err != nil {
		return cEmptyString()
	}
	return C.CString(string(encoded))
}

//export urltest
func urltest(tag *C.char, timeoutMs C.int) C.int {
	outboundTag := C.GoString(tag)
	serviceMu.Lock()
	client := commandClient
	handler := activeHandler
	serviceMu.Unlock()
	if outboundTag == "" || client == nil || handler == nil {
		return -1
	}

	timeout := time.Duration(timeoutMs) * time.Millisecond
	if timeout <= 0 {
		timeout = 2 * time.Second
	}
	deadline := time.Now().Add(timeout)

	// Drop any previous history for this tag so a stale success cannot be
	// mistaken for the result of this trigger.
	ch := make(chan struct{}, 1)
	handler.mu.Lock()
	// When the caller passes a urltest group member, trigger the group instead:
	// only the group carries the fixed generate_204 probe URL (D-06). The
	// waiter stays on the member tag, which WriteGroups signals directly.
	triggerTag := outboundTag
	if group, ok := handler.groupFor[outboundTag]; ok {
		triggerTag = group
		delete(handler.records, group)
	}
	delete(handler.records, outboundTag)
	if handler.waiters[outboundTag] == nil {
		handler.waiters[outboundTag] = make(map[chan struct{}]struct{})
	}
	handler.waiters[outboundTag][ch] = struct{}{}
	handler.mu.Unlock()
	defer func() {
		handler.mu.Lock()
		delete(handler.waiters[outboundTag], ch)
		if len(handler.waiters[outboundTag]) == 0 {
			delete(handler.waiters, outboundTag)
		}
		handler.mu.Unlock()
	}()

	errCh := make(chan error, 1)
	go func() { errCh <- client.URLTest(triggerTag) }()

	select {
	case err := <-errCh:
		if err != nil {
			return -2
		}
	case <-time.After(time.Until(deadline)):
		return -3
	}

	// The RTT is pushed asynchronously via WriteGroups. sing-box emits an
	// initial group snapshot with zero history right after the trigger, so
	// accepting the FIRST wakeup reports "offline" for a healthy server.
	// Wait until a record with real history (time > 0) arrives, or the
	// deadline passes.
	for {
		select {
		case <-ch:
			handler.mu.Lock()
			record := handler.records[outboundTag]
			handler.mu.Unlock()
			if record.timeS > 0 && record.delayMs > 0 {
				return 1
			}
			// Zero-history snapshot: keep waiting for the real sample.
		case <-time.After(time.Until(deadline)):
			handler.mu.Lock()
			record := handler.records[outboundTag]
			online := record.timeS > 0 && record.delayMs > 0
			handler.mu.Unlock()
			if online {
				return 1
			}
			return 0
		}
	}
}

//export urltest_take
func urltest_take(tag *C.char) *C.char {
	serviceMu.Lock()
	handler := activeHandler
	serviceMu.Unlock()
	result := urltestResult{Online: false, RttMs: 0}
	if handler != nil {
		handler.mu.Lock()
		record := handler.records[C.GoString(tag)]
		result.Online = record.timeS > 0 && record.delayMs > 0
		if result.Online {
			result.RttMs = int(record.delayMs)
		}
		handler.mu.Unlock()
	}
	encoded, err := json.Marshal(result)
	if err != nil {
		return cEmptyString()
	}
	return C.CString(string(encoded))
}

//export libbox_free_string
func libbox_free_string(value *C.char) {
	if value != nil {
		C.free(unsafe.Pointer(value))
	}
}

func main() {}
