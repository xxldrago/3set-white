import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/vpn/legacy_config.dart";

void main() {
  test("drops the VLESS encryption field the 1.14 parser rejects", () {
    final outbound = <String, dynamic>{
      "type": "vless",
      "tag": "srv-1",
      "encryption": "none",
      "uuid": "uuid-value",
    };

    final normalized = normalizeLegacyOutbound(outbound);

    expect(normalized.containsKey("encryption"), isFalse);
    expect(normalized["uuid"], "uuid-value");
    // The caller's map is never mutated.
    expect(outbound["encryption"], "none");
  });

  test("moves flat Reality keys under tls.reality and the fingerprint to utls",
      () {
    final outbound = <String, dynamic>{
      "type": "vless",
      "tag": "srv-1",
      "tls": <String, dynamic>{
        "enabled": true,
        "security": "reality",
        "serverName": "example.test",
        "pbk": "public-key",
        "shortId": "short-id",
        "fingerprint": "chrome",
      },
    };

    final tls = normalizeLegacyOutbound(outbound)["tls"] as Map<String, dynamic>;

    expect(tls.containsKey("pbk"), isFalse);
    expect(tls.containsKey("shortId"), isFalse);
    expect(tls.containsKey("fingerprint"), isFalse);
    expect(tls.containsKey("security"), isFalse);
    expect(tls.containsKey("serverName"), isFalse);
    expect(tls["server_name"], "example.test");
    expect(
      tls["reality"],
      <String, dynamic>{
        "enabled": true,
        "public_key": "public-key",
        "short_id": "short-id",
      },
    );
    expect(tls["utls"], <String, dynamic>{
      "enabled": true,
      "fingerprint": "chrome",
    });
  });

  test("keeps the 1.14 shape when the backend already emits it", () {
    const tls = <String, dynamic>{
      "enabled": true,
      "reality": <String, dynamic>{
        "enabled": true,
        "public_key": "new-key",
        "short_id": "new-short",
      },
      "utls": <String, dynamic>{"enabled": true, "fingerprint": "firefox"},
    };
    final outbound = <String, dynamic>{"type": "vless", "tls": tls};

    final normalized = normalizeLegacyOutbound(outbound);

    expect(normalized["tls"], tls);
  });

  test("normalises outbounds and endpoints without touching other keys", () {
    final config = <String, dynamic>{
      "log": <String, dynamic>{"level": "error"},
      "outbounds": <Object?>[
        <String, dynamic>{"type": "direct", "tag": "direct"},
        <String, dynamic>{
          "type": "vless",
          "tag": "srv-1",
          "encryption": "none",
          "tls": <String, dynamic>{"pbk": "key", "shortId": "sid"},
        },
      ],
      "endpoints": <Object?>[
        <String, dynamic>{"type": "wireguard", "tag": "wg", "encryption": "x"},
      ],
    };

    final normalized = normalizeLegacyConfig(config);

    expect(normalized["log"], config["log"]);
    final outbounds = normalized["outbounds"] as List<Object?>;
    expect((outbounds[0] as Map<String, dynamic>)["type"], "direct");
    final vless = outbounds[1] as Map<String, dynamic>;
    expect(vless.containsKey("encryption"), isFalse);
    final reality = (vless["tls"] as Map<String, dynamic>)["reality"];
    expect(reality, <String, dynamic>{
      "enabled": true,
      "public_key": "key",
      "short_id": "sid",
    });
    final endpoint = (normalized["endpoints"] as List<Object?>).single;
    expect((endpoint as Map<String, dynamic>).containsKey("encryption"), isFalse);
    // The original config is untouched.
    expect((config["outbounds"] as List<Object?>)[1], contains("encryption"));
  });
}
