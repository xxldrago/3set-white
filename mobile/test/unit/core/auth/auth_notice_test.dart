// 23-UI-REVIEW Pillar 1: auth error copy is allowlisted. No raw exception,
// Dio message, URL, token or config fragment may reach a user-visible notice.
import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/auth/auth_notifier.dart";

void main() {
  test("every auth notice is frozen RU copy free of provider material", () {
    expect(authNotices, isNotEmpty);
    const leakFragments = <String>[
      "http://",
      "https://",
      "bearer ",
      "token=",
      "vless://",
      "fd=",
      "dioexception",
      "socketexception",
      ".exception",
      "\$e",
    ];
    for (final entry in authNotices.entries) {
      final copy = entry.value.toLowerCase();
      for (final fragment in leakFragments) {
        expect(copy.contains(fragment), isFalse,
            reason: "${entry.key} leaked '$fragment'");
      }
    }
  });

  test("unknown codes fail closed to the neutral retry notice", () {
    expect(authNotice("raw:error"), authNotices["internal"]);
    expect(authNotice("DioException: https://x/token=abc"),
        authNotices["internal"]);
  });

  test("the three stable status-code notices keep their locked copy", () {
    expect(authNotice("invalid_credentials"), "Неверный email или пароль");
    expect(authNotice("rate_limited"),
        "Слишком много попыток. Попробуйте позже");
    expect(authNotice("email_taken"), "Email уже зарегистрирован");
    expect(authNotice("bad_request"), "Неверные данные для регистрации");
  });

  test("auth screens and notifier no longer interpolate raw exceptions into copy",
      () {
    const forbidden = <String, List<String>>{
      "lib/features/auth/screens/register_screen.dart": <String>[
        "showErrorToast(context, 'Ошибка регистрации: \$e')",
      ],
      "lib/features/auth/screens/login_screen.dart": <String>[
        "showErrorToast(context, 'Ошибка входа: \$e')",
        "showErrorToast(context, 'Ошибка Telegram входа: \$e')",
      ],
      "lib/core/auth/auth_notifier.dart": <String>[
        "AuthState.error('Ошибка входа: \$e')",
        "AuthState.error('Ошибка регистрации: \$e')",
        "message = 'Ошибка входа: \${e.message}'",
        "message = 'Ошибка регистрации: \${e.message}'",
      ],
    };
    for (final entry in forbidden.entries) {
      final source = File("${Directory.current.path}/${entry.key}")
          .readAsStringSync();
      for (final fragment in entry.value) {
        expect(source.contains(fragment), isFalse,
            reason: "${entry.key} still interpolates raw error text: $fragment");
      }
    }
  });
}
