import Flutter
import UIKit
import UserNotifications

// FlutterAppDelegate already conforms to UNUserNotificationCenterDelegate in the
// current Flutter/iOS SDK, so re-declaring it is a redundant-conformance build
// error. The delegate assignment below still compiles through the superclass.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // REQ-NOTIF-01: local notifications only. No remote-push registration
    // or credential file is introduced here (D-08).
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // `networkInterfaces` for the libbox interface bridge (com.u3set.mobile/vpn).
    // Android provides this on Kotlin; iOS enumerates `getifaddrs`. Best-effort;
    // no secrets. (NOT built/verified here; iOS PacketTunnel track.)
    let channel = FlutterMethodChannel(
      name: "com.u3set.mobile/vpn", binaryMessenger: engineBridge.pluginRegistry.registrar(forPlugin: "ThreeSetVpnChannel")!.messenger())
    channel.setMethodCallHandler { call, result in
      if call.method == "networkInterfaces" {
        result(Self.networkInterfacesJson())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func networkInterfacesJson() -> String {
    var result = [[String: Any]]()
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return "[]" }
    defer { freeifaddrs(ifaddrPtr) }
    var byName: [String: [String: Any]] = [:]
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let current = ptr {
      let name = String(cString: current.pointee.ifa_name)
      if !name.hasPrefix("tun"), !name.hasPrefix("utun"), name != "lo0" {
        let flags = Int32(current.pointee.ifa_flags)
        var entry = byName[name] ?? ["name": name, "index": Int(if_nametoindex(name)), "mtu": 1500,
                                     "loopback": false, "flags": 0, "addresses": [String]()]
        let isUp = (flags & Int32(IFF_UP)) != 0
        let isLoopback = (flags & Int32(IFF_LOOPBACK)) != 0
        if isUp { entry["flags"] = 0x1 | (isLoopback ? 0x8 : 0) | 0x1000; entry["loopback"] = isLoopback }
        if var addrs = entry["addresses"] as? [String] {
          if let sa = current.pointee.ifa_addr {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
              let ip = String(cString: host).split(separator: "%").first.map(String.init) ?? ""
              let family = Int32(sa.pointee.sa_family)
              if !ip.isEmpty, family == Int32(AF_INET) || family == Int32(AF_INET6) {
                let linkLocal = ip.hasPrefix("fe80:") || ip.hasPrefix("169.254.")
                let loopbackAddr = ip.hasPrefix("127.") || ip == "::1"
                if !linkLocal, !loopbackAddr {
                  // CIDR required: shim parses with netip.ParsePrefix. Use /32
                  // (IPv4) / /128 (IPv6); precise mask extraction is a follow-up.
                  let cidr = family == Int32(AF_INET) ? "\(ip)/32" : "\(ip)/128"
                  addrs.append(cidr)
                }
              }
            }
          }
          entry["addresses"] = addrs
        }
        byName[name] = entry
      }
      ptr = current.pointee.ifa_next
    }
    result = Array(byName.values)
    guard let data = try? JSONSerialization.data(withJSONObject: result),
          let json = String(data: data, encoding: .utf8) else { return "[]" }
    return json
  }
}
