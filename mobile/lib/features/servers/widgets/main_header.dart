import "package:flutter/material.dart";

import "../../../app/theme.dart";
import "../server.dart";

/// Derives the avatar initial from the REAL greeting name, never a hardcoded
/// letter. The generic «друг» fallback means no identity is known, so a
/// neutral person icon is used instead of fabricating an initial.
String? avatarInitial(String greetingName) {
  final trimmed = greetingName.trim();
  if (trimmed.isEmpty || trimmed == "друг") return null;
  return trimmed.substring(0, 1).toUpperCase();
}

/// Prototype main-screen header (`.main-head`).
///
/// Renders brand, greeting, status pill, key pill (D-20), date pill and the
/// refresh/shop/logic/avatar actions (D-15/D-19). The status pill mirrors the
/// real connection phase: «VPN активен» only while the tunnel is up, never a
/// simulated or timer-derived state.
class MainHeader extends StatelessWidget {
  /// Creates the prototype header.
  const MainHeader({
    required this.keyMeta,
    required this.refreshing,
    required this.onRefresh,
    required this.onShop,
    required this.onLogic,
    required this.onProfile,
    this.connected = false,
    this.greetingName = "друг",
    super.key,
  });

  /// Active-key metadata driving the key pill (D-20).
  final ServerKey? keyMeta;

  /// Whether a full ping refresh is currently running.
  final bool refreshing;

  /// Opens a full ping refresh and shows «Пинг обновлён» on completion.
  final VoidCallback onRefresh;

  /// Opens the real Shop Screen («Купить» / «Магазин»).
  final VoidCallback onShop;

  /// Opens the «Как это работает» sheet (the prototype's six steps).
  final VoidCallback onLogic;

  /// Opens the profile sheet.
  final VoidCallback onProfile;

  /// Whether the tunnel is actually up (`ConnPhase.connected`).
  final bool connected;

  /// Short user name used in the localized greeting.
  final String greetingName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _brand(theme)),
              _actions(theme),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            "${_greeting(now)} $greetingName",
            style: theme.textTheme.headlineSmall?.copyWith(
              fontFamily: AppTheme.fontDisplay,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _statusPill(theme),
              _pill(
                label: _keyLabel(keyMeta),
                color: keyMeta?.active == true ? AppTheme.lime : AppTheme.muted,
                theme: theme,
              ),
              _pill(label: _ruDate(now), color: AppTheme.muted, theme: theme),
            ],
          ),
        ],
      ),
    );
  }

  Widget _brand(ThemeData theme) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            colors: <Color>[AppTheme.gradStart, AppTheme.gradEnd],
          ),
        ),
        child: const Icon(Icons.bolt, color: AppTheme.bg, size: 20),
      ),
      const SizedBox(width: 8),
      RichText(
        text: TextSpan(
          children: <TextSpan>[
            TextSpan(
              text: "3",
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            TextSpan(
              text: "set",
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppTheme.lime,
              ),
            ),
            TextSpan(
              text: ".online",
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12,
                color: AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  /// Accessibility (22.12): every icon-only action carries an explicit Russian
  /// [Semantics] label. The copy is frozen and never contains a device token,
  /// subscription link or provider text (T-22-29).
  Widget _actions(ThemeData theme) {
    final initial = avatarInitial(greetingName);
    return Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Semantics(
        label: "Как это работает",
        button: true,
        child: IconButton(
          tooltip: "Как это работает",
          icon: const Icon(Icons.help_outline),
          onPressed: onLogic,
        ),
      ),
      Semantics(
        label: "Купить ключ",
        button: true,
        child: IconButton(
          tooltip: "Купить ключ",
          icon: const Icon(Icons.shopping_bag_outlined),
          onPressed: onShop,
        ),
      ),
      Semantics(
        label: "Обновить пинг",
        button: true,
        child: IconButton(
          tooltip: "Обновить пинг",
          icon: refreshing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
          onPressed: refreshing ? null : onRefresh,
        ),
      ),
      const SizedBox(width: 2),
      Semantics(
        label: "Профиль",
        button: true,
        child: GestureDetector(
          onTap: onProfile,
          child: CircleAvatar(
            radius: 17,
            backgroundColor: AppTheme.surface3,
            child: initial == null
                ? const Icon(Icons.person_outline,
                    color: AppTheme.lime2, size: 20)
                : Text(
                    initial,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppTheme.lime2,
                    ),
                  ),
          ),
        ),
      ),
    ],
    );
  }

  Widget _statusPill(ThemeData theme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: connected
          ? AppTheme.lime.withValues(alpha: 0.05)
          : AppTheme.surface2,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color: connected ? AppTheme.line2 : AppTheme.line,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: connected ? AppTheme.lime : AppTheme.muted,
            boxShadow: connected
                ? <BoxShadow>[
                    BoxShadow(
                      color: AppTheme.lime.withValues(alpha: 0.8),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          connected ? "VPN активен" : "VPN выключен",
          style: theme.textTheme.labelMedium?.copyWith(
            color: connected ? AppTheme.lime2 : AppTheme.text,
          ),
        ),
      ],
    ),
  );

  Widget _pill({
    required String label,
    required Color color,
    required ThemeData theme,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: AppTheme.surface2,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: AppTheme.line),
    ),
    child: Text(
      label,
      style: theme.textTheme.labelMedium?.copyWith(color: color),
    ),
  );

  String _greeting(DateTime now) {
    final hour = now.hour;
    if (hour >= 5 && hour < 12) {
      return "Доброе утро,";
    }
    if (hour >= 12 && hour < 18) {
      return "Добрый день,";
    }
    return "Добрый вечер,";
  }

  String _keyLabel(ServerKey? key) {
    if (key == null) {
      return "Нет ключа";
    }
    if (!key.active) {
      return "Ключ истёк";
    }
    final days = key.remainingDays ?? _daysUntil(key.expireAt);
    if (days == null) {
      return "ключ · активен";
    }
    if (days <= 0) {
      return "Ключ истёк";
    }
    return "ключ · $days дн.";
  }

  int? _daysUntil(String? expireAt) {
    if (expireAt == null) {
      return null;
    }
    final parsed = DateTime.tryParse(expireAt);
    if (parsed == null) {
      return null;
    }
    final now = DateTime.now();
    if (!parsed.isAfter(now)) {
      return 0;
    }
    return parsed.difference(now).inDays + 1;
  }

  String _ruDate(DateTime now) {
    const weekdays = <String>[
      "воскресенье",
      "понедельник",
      "вторник",
      "среда",
      "четверг",
      "пятница",
      "суббота",
    ];
    const months = <String>[
      "января",
      "февраля",
      "марта",
      "апреля",
      "мая",
      "июня",
      "июля",
      "августа",
      "сентября",
      "октября",
      "ноября",
      "декабря",
    ];
    return "${weekdays[now.weekday % 7]}, ${now.day} ${months[now.month - 1]}";
  }
}
