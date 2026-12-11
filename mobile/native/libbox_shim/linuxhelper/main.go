//go:build linux

// 3setvpnhelper is the privileged Linux helper for the 3set VPN client.
//
// A TUN device and its routes/DNS need root. The Flutter app runs as a normal
// user, so it never creates the tunnel itself: this helper runs as a root
// systemd service, loads libboxshim.so and calls libbox_start_tun from that
// context.
//
// The app talks to the service over a Unix socket in the helper's data
// directory. Every request must carry the random token stored in
// /var/lib/3set-vpn/auth.token. The service accepts only a sanitized sing-box
// client config (see the shim) and exposes no shell or file operations.
//
// Access is limited with plain Unix ownership: the socket is owned by the app
// user with mode 0600, and endpoint.json (socket path + token) is owned by the
// app user with mode 0400. auth.token and client.uid stay closed to normal
// users. The app passes its own uid with `install <uid>`, so the grant names
// the app user and not the admin who approved the polkit prompt.
//
// Usage:
//
//	3setvpnhelper install [uid]  (root) copy the runtime, register and start
//	3setvpnhelper uninstall      (root) stop, unregister and remove
//	3setvpnhelper run            started by systemd
package main

/*
#cgo LDFLAGS: -ldl
#include <dlfcn.h>
#include <stdlib.h>

static void *helper_dlopen(const char *path) {
	return dlopen(path, RTLD_NOW | RTLD_LOCAL);
}
static void *helper_dlsym(void *handle, const char *name) {
	return dlsym(handle, name);
}
static char *helper_call_start(void *fn, const char *cfg) {
	return ((char *(*)(const char *))fn)(cfg);
}
static void helper_call_stop(void *fn) {
	((void (*)(void))fn)();
}
static int helper_call_running(void *fn) {
	return ((int (*)(void))fn)();
}
static char *helper_call_traffic(void *fn) {
	return ((char *(*)(void))fn)();
}
static void helper_call_free(void *fn, char *text) {
	((void (*)(char *))fn)(text);
}
*/
import "C"

import (
	"bufio"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

const (
	serviceName     = "3set-vpn-helper"
	unitPath        = "/etc/systemd/system/3set-vpn-helper.service"
	dataDirPath     = "/var/lib/3set-vpn"
	tokenName       = "auth.token"
	endpointName    = "endpoint.json"
	socketName      = "helper.sock"
	helperExe       = "3setvpnhelper"
	shimLibraryName = "libboxshim.so"
	clientUIDName   = "client.uid"
	installerUID    = "THREESET_INSTALLER_UID"
	// skipSystemdEnv is a test seam for containers without PID 1 systemd: the
	// smoke test then starts the helper directly. A desktop never sets it.
	skipSystemdEnv = "THREESET_SKIP_SYSTEMD"
)

// helperVersion is the protocol version this helper speaks. The app compares
// it with its bundled version in every `ping` reply and reinstalls when the
// running helper is older (or predates this field).
//
// build.sh overrides it with -ldflags "-X main.helperVersion=1" to build the
// stale helper the Linux smoke test upgrades over. Go -X sets string variables
// only, so the version is a string here.
var helperVersion = "2"

func dataDir() string {
	if dir := strings.TrimSpace(os.Getenv("THREESET_DATA_DIR")); dir != "" {
		return dir
	}
	return dataDirPath
}

func main() {
	log.SetFlags(0)
	args := os.Args[1:]
	if len(args) > 0 {
		switch args[0] {
		case "install":
			if os.Geteuid() != 0 {
				fmt.Fprintln(os.Stderr, "install failed: must run as root")
				os.Exit(1)
			}
			if err := install(installClientUID(args)); err != nil {
				fmt.Fprintln(os.Stderr, "install failed:", err)
				os.Exit(1)
			}
			fmt.Println("installed")
			return
		case "uninstall":
			if os.Geteuid() != 0 {
				fmt.Fprintln(os.Stderr, "uninstall failed: must run as root")
				os.Exit(1)
			}
			if err := uninstall(); err != nil {
				fmt.Fprintln(os.Stderr, "uninstall failed:", err)
				os.Exit(1)
			}
			fmt.Println("uninstalled")
			return
		case "run":
			// Fall through to the service loop below.
		default:
			fmt.Fprintln(os.Stderr, "usage: 3setvpnhelper [install [uid]|uninstall|run]")
			os.Exit(2)
		}
	}

	if os.Geteuid() != 0 {
		fmt.Fprintln(os.Stderr, "run failed: must run as root")
		os.Exit(1)
	}
	server, err := newTunnelServer()
	if err != nil {
		fmt.Fprintln(os.Stderr, "helper start failed:", err)
		os.Exit(1)
	}
	if err := server.serve(); err != nil {
		fmt.Fprintln(os.Stderr, "helper listen failed:", err)
		os.Exit(1)
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGTERM, syscall.SIGINT)
	<-stop
	server.shutdown()
}

// ---------- install / uninstall ----------

// installClientUID returns the uid named by the call: the app's own uid as the
// second argument, then the smoke-test variable, then the sudo caller, then 0.
func installClientUID(args []string) int {
	for _, arg := range args[1:] {
		if uid, err := strconv.Atoi(strings.TrimSpace(arg)); err == nil && uid > 0 {
			return uid
		}
	}
	if uid, err := strconv.Atoi(strings.TrimSpace(os.Getenv(installerUID))); err == nil && uid > 0 {
		return uid
	}
	if uid, err := strconv.Atoi(strings.TrimSpace(os.Getenv("SUDO_UID"))); err == nil && uid > 0 {
		return uid
	}
	return 0
}

func install(clientUID int) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	self, err = filepath.Abs(self)
	if err != nil {
		return err
	}
	sourceDir := filepath.Dir(self)
	targetDir := dataDir()
	if err := os.MkdirAll(targetDir, 0o755); err != nil {
		return err
	}

	// A running service holds its files; stop it before replacing them.
	_ = stopService()

	targetExe := filepath.Join(targetDir, helperExe)
	if !samePath(self, targetExe) {
		if err := copyFile(self, targetExe); err != nil {
			return err
		}
	}
	if err := os.Chmod(targetExe, 0o755); err != nil {
		return err
	}
	for _, name := range []string{shimLibraryName} {
		src := filepath.Join(sourceDir, name)
		if _, err := os.Stat(src); err != nil {
			return fmt.Errorf("%s is missing next to the helper: %w", name, err)
		}
		if err := copyFile(src, filepath.Join(targetDir, name)); err != nil {
			return err
		}
	}
	if err := ensureToken(targetDir); err != nil {
		return err
	}
	// Remember who runs the app. The running service reads this file on every
	// start to grant endpoint.json and the socket to exactly that user.
	if clientUID > 0 {
		if err := os.WriteFile(filepath.Join(targetDir, clientUIDName), []byte(strconv.Itoa(clientUID)), 0o600); err != nil {
			return err
		}
	}
	if err := hardenFiles(targetDir); err != nil {
		return err
	}
	if os.Getenv(skipSystemdEnv) != "" {
		return nil
	}
	if err := writeUnit(); err != nil {
		return err
	}

	if err := runSystemctl("daemon-reload"); err != nil {
		return err
	}
	if err := runSystemctl("enable", serviceName); err != nil {
		return err
	}
	return runSystemctl("restart", serviceName)
}

func uninstall() error {
	_ = stopService()
	_ = runSystemctl("disable", serviceName)
	if err := os.Remove(unitPath); err != nil && !os.IsNotExist(err) {
		return err
	}
	_ = runSystemctl("daemon-reload")
	return os.RemoveAll(dataDir())
}

func writeUnit() error {
	unit := fmt.Sprintf(`[Unit]
Description=3set VPN helper
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=%s run
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
`, filepath.Join(dataDir(), helperExe))
	return os.WriteFile(unitPath, []byte(unit), 0o644)
}

func stopService() error {
	return runSystemctl("stop", serviceName)
}

func runSystemctl(args ...string) error {
	command := exec.Command("systemctl", args...)
	output, err := command.CombinedOutput()
	if err != nil {
		return fmt.Errorf("systemctl %s: %w: %s", strings.Join(args, " "), err, strings.TrimSpace(string(output)))
	}
	return nil
}

// hardenFiles keeps the token and the app uid with root only. endpoint.json and
// the socket are written by the running service and get the app uid there.
func hardenFiles(dir string) error {
	for _, name := range []string{tokenName, clientUIDName, helperExe, shimLibraryName} {
		path := filepath.Join(dir, name)
		if _, err := os.Lstat(path); err != nil {
			continue
		}
		if err := os.Chown(path, 0, 0); err != nil {
			return fmt.Errorf("chown %s: %w", name, err)
		}
	}
	for _, name := range []string{tokenName, clientUIDName} {
		if err := os.Chmod(filepath.Join(dir, name), 0o600); err != nil && !os.IsNotExist(err) {
			return err
		}
	}
	return nil
}

// logLine appends one line to the helper log. The file is capped so a long
// running service cannot fill the disk; it holds shim reasons only, never a
// config, a token or a route.
func logLine(message string) {
	path := filepath.Join(dataDir(), "helper.log")
	if info, err := os.Stat(path); err == nil && info.Size() > 1024*1024 {
		_ = os.Remove(path)
	}
	file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	if err != nil {
		return
	}
	defer file.Close()
	fmt.Fprintf(file, "%s %s\n", time.Now().Format(time.RFC3339), message)
}

func ensureToken(dir string) error {
	path := filepath.Join(dir, tokenName)
	if _, err := os.Stat(path); err == nil {
		return nil
	}
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return err
	}
	return os.WriteFile(path, []byte(hex.EncodeToString(raw)), 0o600)
}

// readClientUID returns the app uid saved by `install`, or 0 when there is
// none. The service runs as root, so its own uid must never be used.
func readClientUID() int {
	raw, err := os.ReadFile(filepath.Join(dataDir(), clientUIDName))
	if err != nil {
		return 0
	}
	uid, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	if err != nil {
		return 0
	}
	return uid
}

// ---------- Unix socket IPC ----------

type tunnelServer struct {
	mu       sync.Mutex
	token    string
	clientID int
	running  bool
	shim     *shimLibrary
	listener net.Listener
	closed   bool
}

type request struct {
	Token  string          `json:"token"`
	Cmd    string          `json:"cmd"`
	Config json.RawMessage `json:"config"`
}

type response struct {
	OK    bool   `json:"ok"`
	Error string `json:"error,omitempty"`
	// Detail is the shim's already-sanitized reason (no config fragments).
	// The app shows only Error; Detail goes to the helper log and to the
	// Linux smoke test so a failed start is diagnosable.
	Detail    string `json:"detail,omitempty"`
	Running   bool   `json:"running,omitempty"`
	Down      int64  `json:"down,omitempty"`
	Up        int64  `json:"up,omitempty"`
	Available bool   `json:"available,omitempty"`
	Version   string `json:"version,omitempty"`
}

func newTunnelServer() (*tunnelServer, error) {
	dir := dataDir()
	token, err := os.ReadFile(filepath.Join(dir, tokenName))
	if err != nil {
		return nil, fmt.Errorf("read token: %w", err)
	}
	shim, err := loadShim(filepath.Dir(mustExecutable()))
	if err != nil {
		return nil, err
	}
	return &tunnelServer{token: string(token), clientID: readClientUID(), shim: shim}, nil
}

func (s *tunnelServer) serve() error {
	socketPath := filepath.Join(dataDir(), socketName)
	// A restarted service leaves the old socket inode behind.
	_ = os.Remove(socketPath)
	old := syscall.Umask(0o077)
	listener, err := net.Listen("unix", socketPath)
	syscall.Umask(old)
	if err != nil {
		return err
	}
	if err := os.Chown(socketPath, s.clientID, -1); err != nil {
		listener.Close()
		return fmt.Errorf("chown socket: %w", err)
	}
	if err := os.Chmod(socketPath, 0o600); err != nil {
		listener.Close()
		return err
	}
	s.listener = listener

	if err := s.writeEndpoint(socketPath); err != nil {
		listener.Close()
		return err
	}

	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			go s.handle(conn)
		}
	}()
	return nil
}

// writeEndpoint writes the socket path and the token for the app user. The
// service rewrites this file on every start, so its ownership is applied here
// and not only in install.
func (s *tunnelServer) writeEndpoint(socketPath string) error {
	encoded, err := json.Marshal(map[string]any{"socket": socketPath, "token": s.token})
	if err != nil {
		return err
	}
	temp := filepath.Join(dataDir(), endpointName+".tmp")
	if err := os.WriteFile(temp, encoded, 0o600); err != nil {
		return err
	}
	if err := os.Chown(temp, s.clientID, -1); err != nil {
		_ = os.Remove(temp)
		return fmt.Errorf("chown endpoint: %w", err)
	}
	if err := os.Chmod(temp, 0o400); err != nil {
		_ = os.Remove(temp)
		return err
	}
	return os.Rename(temp, filepath.Join(dataDir(), endpointName))
}

func (s *tunnelServer) handle(conn net.Conn) {
	defer conn.Close()
	scanner := bufio.NewScanner(conn)
	scanner.Buffer(make([]byte, 64*1024), 4*1024*1024)
	writer := bufio.NewWriter(conn)
	for scanner.Scan() {
		var req request
		if err := json.Unmarshal(scanner.Bytes(), &req); err != nil {
			s.reply(writer, response{Error: "bad_request"})
			continue
		}
		if subtle.ConstantTimeCompare([]byte(req.Token), []byte(s.token)) != 1 {
			s.reply(writer, response{Error: "unauthorized"})
			continue
		}
		s.reply(writer, s.dispatch(req))
	}
}

func (s *tunnelServer) reply(writer *bufio.Writer, res response) {
	if res.Version == "" {
		res.Version = helperVersion
	}
	encoded, _ := json.Marshal(res)
	writer.Write(encoded)
	writer.WriteByte('\n')
	writer.Flush()
}

func (s *tunnelServer) dispatch(req request) response {
	s.mu.Lock()
	defer s.mu.Unlock()

	switch req.Cmd {
	case "start":
		if len(req.Config) == 0 {
			return response{Error: "config_invalid"}
		}
		if err := s.shim.start(string(req.Config)); err != nil {
			logLine("start failed: " + err.Error())
			return response{Error: "config_invalid", Detail: err.Error()}
		}
		s.running = true
		return response{OK: true, Running: true}
	case "stop":
		s.shim.stop()
		s.running = false
		return response{OK: true}
	case "status":
		running := s.running && s.shim.running()
		s.running = running
		return response{OK: true, Running: running}
	case "traffic":
		down, up, available := s.shim.traffic()
		return response{OK: true, Down: down, Up: up, Available: available}
	case "ping":
		return response{OK: true}
	default:
		return response{Error: "bad_request"}
	}
}

func (s *tunnelServer) shutdown() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.closed = true
	s.running = false
	s.shim.stop()
	if s.listener != nil {
		s.listener.Close()
	}
	_ = os.Remove(filepath.Join(dataDir(), socketName))
	_ = os.Remove(filepath.Join(dataDir(), endpointName))
}

// ---------- libboxshim.so ----------

type shimLibrary struct {
	handle    unsafe.Pointer
	startFn   unsafe.Pointer
	stopFn    unsafe.Pointer
	runFn     unsafe.Pointer
	trafficFn unsafe.Pointer
	free      unsafe.Pointer
}

func loadShim(dir string) (*shimLibrary, error) {
	path := filepath.Join(dir, shimLibraryName)
	cpath := C.CString(path)
	defer C.free(unsafe.Pointer(cpath))
	handle := C.helper_dlopen(cpath)
	if handle == nil {
		return nil, fmt.Errorf("load %s: %s", shimLibraryName, lastDLError())
	}
	lib := &shimLibrary{handle: handle}
	names := []struct {
		name string
		slot *unsafe.Pointer
	}{
		{"libbox_start_tun", &lib.startFn},
		{"libbox_stop_tun", &lib.stopFn},
		{"libbox_tun_running", &lib.runFn},
		{"libbox_tun_traffic", &lib.trafficFn},
		{"libbox_free_string", &lib.free},
	}
	for _, entry := range names {
		cname := C.CString(entry.name)
		symbol := C.helper_dlsym(handle, cname)
		C.free(unsafe.Pointer(cname))
		if symbol == nil {
			return nil, fmt.Errorf("find %s: %s", entry.name, lastDLError())
		}
		*entry.slot = symbol
	}
	return lib, nil
}

func lastDLError() string {
	message := C.dlerror()
	if message == nil {
		return "unknown error"
	}
	return C.GoString(message)
}

func (s *shimLibrary) start(config string) error {
	cpath := C.CString(config)
	defer C.free(unsafe.Pointer(cpath))
	message := s.takeString(C.helper_call_start(s.startFn, cpath))
	if message != "" {
		return errors.New(message)
	}
	return nil
}

func (s *shimLibrary) stop() {
	C.helper_call_stop(s.stopFn)
}

func (s *shimLibrary) running() bool {
	return C.helper_call_running(s.runFn) == 1
}

func (s *shimLibrary) traffic() (int64, int64, bool) {
	payload := s.takeString(C.helper_call_traffic(s.trafficFn))
	if payload == "" {
		return 0, 0, false
	}
	var decoded struct {
		Down      int64 `json:"down"`
		Up        int64 `json:"up"`
		Available bool  `json:"available"`
	}
	if err := json.Unmarshal([]byte(payload), &decoded); err != nil {
		return 0, 0, false
	}
	return decoded.Down, decoded.Up, decoded.Available
}

func (s *shimLibrary) takeString(pointer *C.char) string {
	if pointer == nil {
		return ""
	}
	value := C.GoString(pointer)
	C.helper_call_free(s.free, pointer)
	return value
}

// ---------- small helpers ----------

func mustExecutable() string {
	path, err := os.Executable()
	if err != nil {
		return "."
	}
	return path
}

func samePath(a, b string) bool {
	return filepath.Clean(a) == filepath.Clean(b)
}

func copyFile(src, dst string) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	// A stopped service can still hold the old file open for a moment. Retry
	// the replace briefly instead of failing the upgrade.
	var werr error
	for attempt := 0; attempt < 20; attempt++ {
		werr = os.WriteFile(dst, data, 0o755)
		if werr == nil {
			return nil
		}
		time.Sleep(250 * time.Millisecond)
	}
	return werr
}
