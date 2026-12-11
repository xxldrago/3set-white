//go:build windows

// 3setvpnhelper is the privileged Windows helper for the 3set VPN client.
//
// A VPN adapter (Wintun) and its routes/DNS need administrator rights. The
// Flutter app runs as a normal user, so it never creates the tunnel itself:
// this helper runs as a LocalSystem Windows service, loads libboxshim.dll and
// calls libbox_start_wintun from that context.
//
// The app talks to the service over a loopback TCP socket. Every request must
// carry the random token stored in %ProgramData%\3set-vpn\auth.token. The
// service accepts only a sanitized sing-box client config (see the shim) and
// exposes no shell or file operations.
//
// Access to the IPC files is limited by an explicit DACL: LocalSystem and
// Administrators always own them. Only the user who runs the app gets read
// access to endpoint.json, because the app runs as that user and needs the
// port and the token. No other local account can read endpoint.json, and
// auth.token stays closed to normal users. The app passes its own SID with
// the `install` argument, so the grant stays correct even when UAC is
// approved with different admin credentials.
//
// Usage:
//
//	3setvpnhelper install [sid]  (elevated) copy the runtime, register and start
//	3setvpnhelper uninstall      (elevated) stop, unregister and remove
//	3setvpnhelper run            started by the Service Control Manager
//
// The optional install SID names the user who runs the app. The app passes
// its own unelevated SID so the elevated process grants the app user even
// when UAC is approved with different admin credentials. When no argument
// is given, the token user of the install process is used.
package main

import (
	"bufio"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/mgr"
)

const (
	serviceName     = "3setVpnHelper"
	displayName     = "3set VPN helper"
	description     = "Creates the 3set VPN tunnel (Wintun) on request from the 3set app."
	dataDirName     = "3set-vpn"
	tokenName       = "auth.token"
	endpointName    = "endpoint.json"
	helperExe       = "3setvpnhelper.exe"
	clientSIDName   = "client.sid"
	installerSIDEnv = "THREESET_INSTALLER_SID"
)

// helperVersion is the protocol version this helper speaks. The app compares
// it with its bundled version in every `ping` reply and reinstalls when the
// running helper is older (or predates this field). Bump it whenever the
// helper or the ACL policy changes, so an upgraded app replaces a stale
// running helper instead of silently keeping the old binary.
//
// build.sh overrides it with -ldflags "-X main.helperVersion=1" to build
// the stale helper the Windows smoke test upgrades over. Go -X sets string
// variables only, so the version is a string here.
var helperVersion = "2"

func programDataDir() string {
	base := os.Getenv("ProgramData")
	if base == "" {
		base = `C:\ProgramData`
	}
	return filepath.Join(base, dataDirName)
}

func main() {
	args := os.Args[1:]
	if len(args) > 0 {
		switch args[0] {
		case "install":
			if err := install(installClientSID(args)); err != nil {
				fmt.Fprintln(os.Stderr, "install failed:", err)
				os.Exit(1)
			}
			fmt.Println("installed")
			return
		case "uninstall":
			if err := uninstall(); err != nil {
				fmt.Fprintln(os.Stderr, "uninstall failed:", err)
				os.Exit(1)
			}
			fmt.Println("uninstalled")
			return
		case "run":
			// Fall through to svc.Run below.
		default:
			fmt.Fprintln(os.Stderr, "usage: 3setvpnhelper [install [sid]|uninstall|run]")
			os.Exit(2)
		}
	}

	handler := &serviceHandler{}
	if err := svc.Run(serviceName, handler); err != nil {
		fmt.Fprintln(os.Stderr, "service failed:", err)
		os.Exit(1)
	}
}

// ---------- service control ----------

type serviceHandler struct {
	mu     sync.Mutex
	server *tunnelServer
}

func (h *serviceHandler) Execute(_ []string, requests <-chan svc.ChangeRequest, changes chan<- svc.Status) (bool, uint32) {
	changes <- svc.Status{State: svc.StartPending}

	server, err := newTunnelServer()
	if err != nil {
		fmt.Fprintln(os.Stderr, "helper start failed:", err)
		return false, 1
	}
	h.mu.Lock()
	h.server = server
	h.mu.Unlock()
	if err := server.serve(); err != nil {
		fmt.Fprintln(os.Stderr, "helper listen failed:", err)
		return false, 1
	}

	changes <- svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	for request := range requests {
		switch request.Cmd {
		case svc.Interrogate:
			changes <- request.CurrentStatus
		case svc.Stop, svc.Shutdown:
			changes <- svc.Status{State: svc.StopPending}
			server.shutdown()
			return false, 0
		}
	}
	return false, 0
}

// ---------- install / uninstall ----------

// installClientSID returns the client SID named by the call. The app passes
// its own unelevated user SID as the second argument, so the DACL grants the
// app user even when UAC is approved with different admin credentials. The
// environment variable is kept for the smoke test, which installs from an
// already elevated runner but must name a standard user as the app user.
// With no argument and no variable, install uses the SID of its own token.
func installClientSID(args []string) string {
	for _, arg := range args[1:] {
		if sid := strings.TrimSpace(arg); sid != "" {
			return sid
		}
	}
	if sid := strings.TrimSpace(os.Getenv(installerSIDEnv)); sid != "" {
		return sid
	}
	return tokenUserSID()
}

func install(clientSID string) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	self, err = filepath.Abs(self)
	if err != nil {
		return err
	}
	sourceDir := filepath.Dir(self)
	targetDir := programDataDir()
	if err := os.MkdirAll(targetDir, 0o755); err != nil {
		return err
	}
	// The directory holds the IPC token, so it must not inherit the permissive
	// ProgramData ACL. Only the client user keeps traverse rights: the app runs
	// as that user and reads endpoint.json by its full path.
	if err := allowOnly(targetDir, clientSID, windows.GENERIC_READ|windows.GENERIC_EXECUTE); err != nil {
		return fmt.Errorf("restrict %s: %w", targetDir, err)
	}

	// A running service holds its files; stop it before replacing them.
	_ = stopService(15 * time.Second)

	targetExe := filepath.Join(targetDir, helperExe)
	if !samePath(self, targetExe) {
		if err := copyFile(self, targetExe); err != nil {
			return err
		}
	}
	for _, name := range []string{"libboxshim.dll", "wintun.dll"} {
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
	// start to grant endpoint.json to exactly that user.
	if clientSID != "" {
		if err := os.WriteFile(filepath.Join(targetDir, clientSIDName), []byte(clientSID), 0o600); err != nil {
			return err
		}
	}
	if err := hardenFiles(targetDir, readClientSID()); err != nil {
		return err
	}

	manager, err := mgr.Connect()
	if err != nil {
		return err
	}
	defer manager.Disconnect()

	service, err := manager.OpenService(serviceName)
	if err != nil {
		config := mgr.Config{
			DisplayName:  displayName,
			Description:  description,
			StartType:    mgr.StartAutomatic,
			ErrorControl: mgr.ErrorNormal,
		}
		service, err = manager.CreateService(serviceName, targetExe, config)
		if err != nil {
			return err
		}
	}
	defer service.Close()

	status, err := service.Query()
	if err == nil && status.State != svc.Stopped {
		return nil
	}
	return service.Start()
}

func uninstall() error {
	_ = stopService(15 * time.Second)

	manager, err := mgr.Connect()
	if err != nil {
		return err
	}
	service, err := manager.OpenService(serviceName)
	if err == nil {
		err = service.Delete()
		service.Close()
	}
	manager.Disconnect()
	if err != nil {
		return err
	}
	return os.RemoveAll(programDataDir())
}

func stopService(timeout time.Duration) error {
	manager, err := mgr.Connect()
	if err != nil {
		return err
	}
	defer manager.Disconnect()
	service, err := manager.OpenService(serviceName)
	if err != nil {
		return err
	}
	defer service.Close()

	status, err := service.Query()
	if err != nil || status.State == svc.Stopped {
		return err
	}
	if _, err := service.Control(svc.Stop); err != nil {
		return err
	}
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		status, err = service.Query()
		if err == nil && status.State == svc.Stopped {
			return nil
		}
		time.Sleep(250 * time.Millisecond)
	}
	return errors.New("service did not stop")
}

// logLine appends one line to the helper log. The file is capped so a long
// running service cannot fill the disk; it holds shim reasons only, never a
// config, a token or a route.
func logLine(message string) {
	path := filepath.Join(programDataDir(), "helper.log")
	if info, err := os.Stat(path); err == nil && info.Size() > 1024*1024 {
		_ = os.Remove(path)
	}
	file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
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

// ---------- IPC file access ----------

// tokenUserSID returns the SID string of the account that runs this process,
// or "" on failure.
func tokenUserSID() string {
	user, err := windows.GetCurrentProcessToken().GetTokenUser()
	if err != nil || user == nil || user.User.Sid == nil {
		return ""
	}
	return user.User.Sid.String()
}

// readClientSID returns the client SID saved by `install`, or "" when
// there is none. The service runs as LocalSystem, so its own token SID must
// never be used as the app user.
func readClientSID() string {
	raw, err := os.ReadFile(filepath.Join(programDataDir(), clientSIDName))
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(raw))
}

// allowOnly replaces the DACL of path with LocalSystem and Administrators full
// control plus, when userSID is set and userMask is not 0, read access for
// exactly that user. Inheritance is removed so a permissive parent directory
// cannot widen the path again.
func allowOnly(path, userSID string, userMask uint32) error {
	entries := make([]windows.EXPLICIT_ACCESS, 0, 3)
	add := func(sid *windows.SID, mask uint32) {
		entries = append(entries, windows.EXPLICIT_ACCESS{
			AccessPermissions: windows.ACCESS_MASK(mask),
			AccessMode:        windows.GRANT_ACCESS,
			Inheritance:       windows.NO_INHERITANCE,
			Trustee: windows.TRUSTEE{
				TrusteeForm:  windows.TRUSTEE_IS_SID,
				TrusteeType:  windows.TRUSTEE_IS_UNKNOWN,
				TrusteeValue: windows.TrusteeValueFromSID(sid),
			},
		})
	}
	system, err := windows.CreateWellKnownSid(windows.WinLocalSystemSid)
	if err != nil {
		return err
	}
	admins, err := windows.CreateWellKnownSid(windows.WinBuiltinAdministratorsSid)
	if err != nil {
		return err
	}
	add(system, windows.GENERIC_ALL)
	add(admins, windows.GENERIC_ALL)
	if userSID != "" && userMask != 0 {
		user, err := windows.StringToSid(userSID)
		if err != nil {
			return err
		}
		add(user, userMask)
	}
	dacl, err := windows.ACLFromEntries(entries, nil)
	if err != nil {
		return err
	}
	return windows.SetNamedSecurityInfo(path, windows.SE_FILE_OBJECT,
		windows.DACL_SECURITY_INFORMATION|windows.PROTECTED_DACL_SECURITY_INFORMATION,
		nil, nil, dacl, nil)
}

// hardenFiles applies the token policy to the files that already exist:
// auth.token and client.sid stay with LocalSystem and Administrators only;
// endpoint.json adds read access for the client user (clientSID), because
// the app runs as that user and needs the port and the token.
func hardenFiles(dir, clientSID string) error {
	files := []struct {
		name     string
		userMask uint32
	}{
		{tokenName, 0},
		{clientSIDName, 0},
		{endpointName, windows.GENERIC_READ},
	}
	for _, file := range files {
		path := filepath.Join(dir, file.name)
		if _, err := os.Stat(path); err != nil {
			continue
		}
		if err := allowOnly(path, clientSID, file.userMask); err != nil {
			return fmt.Errorf("restrict %s: %w", file.name, err)
		}
	}
	return nil
}

// ---------- loopback IPC ----------

type tunnelServer struct {
	mu       sync.Mutex
	token    string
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
	// Windows smoke test so a failed start is diagnosable.
	Detail    string `json:"detail,omitempty"`
	Running   bool   `json:"running,omitempty"`
	Down      int64  `json:"down,omitempty"`
	Up        int64  `json:"up,omitempty"`
	Available bool   `json:"available,omitempty"`
	// Version is the helper protocol version, set on every reply so the app
	// can spot a stale helper that predates an upgrade. Old helpers never
	// send it; the app treats a missing or smaller version as stale.
	Version string `json:"version,omitempty"`
}

func newTunnelServer() (*tunnelServer, error) {
	dir := programDataDir()
	token, err := os.ReadFile(filepath.Join(dir, tokenName))
	if err != nil {
		return nil, fmt.Errorf("read token: %w", err)
	}
	shim, err := loadShim(filepath.Dir(mustExecutable()))
	if err != nil {
		return nil, err
	}
	return &tunnelServer{token: string(token), shim: shim}, nil
}

func (s *tunnelServer) serve() error {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return err
	}
	s.listener = listener
	port := listener.Addr().(*net.TCPAddr).Port
	endpoint := map[string]any{"port": port, "token": s.token}
	encoded, _ := json.Marshal(endpoint)
	if err := os.WriteFile(filepath.Join(programDataDir(), endpointName), encoded, 0o600); err != nil {
		listener.Close()
		return err
	}
	// The service rewrites this file on every start, so the DACL is applied
	// again here and not only in install.
	if err := hardenFiles(programDataDir(), readClientSID()); err != nil {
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
	_ = os.Remove(filepath.Join(programDataDir(), endpointName))
}

// ---------- libboxshim.dll ----------

type shimLibrary struct {
	dll       *windows.DLL
	startFn   *windows.Proc
	stopFn    *windows.Proc
	runFn     *windows.Proc
	trafficFn *windows.Proc
	free      *windows.Proc
}

func loadShim(dir string) (*shimLibrary, error) {
	dll, err := windows.LoadDLL(filepath.Join(dir, "libboxshim.dll"))
	if err != nil {
		return nil, fmt.Errorf("load libboxshim.dll: %w", err)
	}
	lib := &shimLibrary{dll: dll}
	names := []struct {
		name string
		slot **windows.Proc
	}{
		{"libbox_start_wintun", &lib.startFn},
		{"libbox_stop_wintun", &lib.stopFn},
		{"libbox_wintun_running", &lib.runFn},
		{"libbox_wintun_traffic", &lib.trafficFn},
		{"libbox_free_string", &lib.free},
	}
	for _, entry := range names {
		proc, err := dll.FindProc(entry.name)
		if err != nil {
			dll.Release()
			return nil, fmt.Errorf("find %s: %w", entry.name, err)
		}
		*entry.slot = proc
	}
	return lib, nil
}

func (s *shimLibrary) start(config string) error {
	pointer, err := syscall.BytePtrFromString(config)
	if err != nil {
		return err
	}
	result, _, _ := s.startFn.Call(uintptr(unsafe.Pointer(pointer)))
	message := takeString(s.free, result)
	if message != "" {
		return errors.New(message)
	}
	return nil
}

func (s *shimLibrary) stop() {
	s.stopFn.Call()
}

func (s *shimLibrary) running() bool {
	result, _, _ := s.runFn.Call()
	return result == 1
}

func (s *shimLibrary) traffic() (int64, int64, bool) {
	raw, _, _ := s.trafficFn.Call()
	payload := takeString(s.free, raw)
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

func takeString(free *windows.Proc, pointer uintptr) string {
	if pointer == 0 {
		return ""
	}
	value := windows.BytePtrToString((*byte)(unsafe.Pointer(pointer)))
	free.Call(pointer)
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

func isSharingViolation(err error) bool {
	var errno syscall.Errno
	if errors.As(err, &errno) {
		return errno == windows.ERROR_SHARING_VIOLATION || errno == windows.ERROR_LOCK_VIOLATION
	}
	return false
}

func copyFile(src, dst string) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	// A stopped service can still hold the old binary open for a moment, and
	// AV tools can too. Retry the replace briefly instead of failing the
	// upgrade on a sharing violation.
	var werr error
	for attempt := 0; attempt < 20; attempt++ {
		werr = os.WriteFile(dst, data, 0o755)
		if werr == nil {
			return nil
		}
		if !isSharingViolation(werr) {
			return werr
		}
		time.Sleep(250 * time.Millisecond)
	}
	return werr
}
