/// Legacy backend fields rewritten before any sing-box 1.14 validation.
///
/// The deployed backend still emits the pre-1.14 Reality shape (`tls.pbk`,
/// `tls.shortId`, `tls.fingerprint`) and a VLESS `encryption` field that 1.14
/// rejects as unknown. Both the ping path and the TUN `/config` path pass every
/// outbound through this module, so one schema rule owns both.
///
/// The caller's map is never mutated: every node and nested TLS object is
/// copied, and no value is ever logged.
library;

/// Outbound fields sing-box 1.14 `CheckConfig` rejects as unknown.
const Set<String> legacyRejectedOutboundFields = <String>{"encryption"};

/// Normalises one outbound/endpoint node into the 1.14 schema.
Map<String, dynamic> normalizeLegacyOutbound(Map<String, dynamic> outbound) {
  final node = Map<String, dynamic>.from(outbound);
  for (final field in legacyRejectedOutboundFields) {
    node.remove(field);
  }
  final tls = node["tls"];
  if (tls is! Map) return node;

  final tlsCopy = Map<String, dynamic>.from(tls);
  final reality = tlsCopy["reality"];
  final realityCopy = reality is Map
      ? Map<String, dynamic>.from(reality)
      : <String, dynamic>{};

  // 1.14 moved the Reality key pair under `tls.reality`; the flat `pbk`/
  // `shortId` pair is the pre-1.14 spelling. A value already in the new shape
  // always wins over the legacy one.
  final publicKey = tlsCopy.remove("pbk");
  if (publicKey is String &&
      publicKey.isNotEmpty &&
      realityCopy["public_key"] == null) {
    realityCopy["public_key"] = publicKey;
  }
  final shortId = tlsCopy.remove("shortId");
  if (shortId is String &&
      shortId.isNotEmpty &&
      realityCopy["short_id"] == null) {
    realityCopy["short_id"] = shortId;
  }
  if (realityCopy.isNotEmpty) {
    realityCopy.putIfAbsent("enabled", () => true);
    tlsCopy["reality"] = realityCopy;
  }

  // `tls.security: "reality"` is the pre-1.14 marker: 1.14 keeps Reality
  // under `tls.reality.enabled` and rejects the sibling `security` key.
  final security = tlsCopy.remove("security");
  if (security is String && security == "reality") {
    realityCopy.putIfAbsent("enabled", () => true);
  }

  // `tls.serverName` is the pre-1.14 spelling; the 1.14 key is `server_name`.
  final serverName = tlsCopy.remove("serverName");
  if (serverName is String &&
      serverName.isNotEmpty &&
      tlsCopy["server_name"] == null) {
    tlsCopy["server_name"] = serverName;
  }

  // `tls.fingerprint` was the flat uTLS spelling; 1.14 keeps it under
  // `tls.utls.fingerprint` and requires the uTLS block to be enabled.
  final fingerprint = tlsCopy.remove("fingerprint");
  if (fingerprint is String && fingerprint.isNotEmpty) {
    final utls = tlsCopy["utls"];
    final utlsCopy = utls is Map
        ? Map<String, dynamic>.from(utls)
        : <String, dynamic>{};
    utlsCopy.putIfAbsent("enabled", () => true);
    utlsCopy.putIfAbsent("fingerprint", () => fingerprint);
    tlsCopy["utls"] = utlsCopy;
  }

  if (realityCopy.isNotEmpty) {
    tlsCopy["reality"] = realityCopy;
  }
  node["tls"] = tlsCopy;
  return node;
}

/// Copies [config] and normalises every outbound and endpoint node.
///
/// Non-map entries and every other key are kept exactly as received, so the
/// config stays opaque to the rest of the client.
Map<String, dynamic> normalizeLegacyConfig(Map<String, dynamic> config) {
  final normalized = Map<String, dynamic>.from(config);
  for (final key in const <String>["outbounds", "endpoints"]) {
    final nodes = normalized[key];
    if (nodes is! List) continue;
    normalized[key] = <Object?>[
      for (final node in nodes)
        node is Map<String, dynamic> ? normalizeLegacyOutbound(node) : node,
    ];
  }
  return normalized;
}
