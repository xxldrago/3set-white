import "dart:math" as math;

import "package:flutter/material.dart";

import "../../../app/theme.dart";
import "../../../core/vpn/connection_state.dart";

/// Big round connect action placed above the server list.
///
/// States follow [ConnPhase] (and the no-key gate) with distinct colors and
/// motion so the user can see what is happening without reading logs.
class ConnectButton extends StatefulWidget {
  const ConnectButton({
    required this.phase,
    required this.hasKey,
    required this.onPressed,
    super.key,
  });

  final ConnPhase phase;
  final bool hasKey;
  final VoidCallback? onPressed;

  @override
  State<ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<ConnectButton>
    with TickerProviderStateMixin {
  late final AnimationController _spin;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant ConnectButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase || oldWidget.hasKey != widget.hasKey) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    final busy = widget.phase == ConnPhase.connecting ||
        widget.phase == ConnPhase.pinging ||
        widget.phase == ConnPhase.disconnecting;
    if (busy) {
      _spin.repeat();
    } else {
      _spin.stop();
      _spin.reset();
    }
    // No infinite pulse: it would prevent pumpAndSettle in widget tests.
    _pulse.stop();
    _pulse.value = 0;
  }

  @override
  void dispose() {
    _spin.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = _styleFor(widget.phase, widget.hasKey);
    final enabled = widget.onPressed != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            button: true,
            enabled: enabled,
            label: style.label,
            child: GestureDetector(
              onTap: enabled ? widget.onPressed : null,
              child: AnimatedBuilder(
                animation: Listenable.merge(<Listenable>[_spin, _pulse]),
                builder: (context, _) {
                  final pulse = _pulse.value;
                  final scale = 1.0 +
                      (style.pulse ? (pulse * 0.035) : 0.0);
                  return Transform.scale(
                    scale: scale,
                    child: SizedBox(
                      width: 168,
                      height: 168,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          // Outer glow.
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            width: 168,
                            height: 168,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: style.glow.withValues(
                                    alpha: 0.18 + (style.pulse ? pulse * 0.18 : 0.0),
                                  ),
                                  blurRadius: 28 + (style.pulse ? pulse * 14 : 0),
                                  spreadRadius: 2 + (style.pulse ? pulse * 4 : 0),
                                ),
                              ],
                            ),
                          ),
                          // Progress ring for busy states.
                          if (style.showRing)
                            Transform.rotate(
                              angle: _spin.value * math.pi * 2,
                              child: CustomPaint(
                                size: const Size(168, 168),
                                painter: _RingPainter(
                                  color: style.ringColor,
                                  trackColor: style.ringTrack,
                                ),
                              ),
                            ),
                          // Main circle.
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            width: 146,
                            height: 146,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: style.fill,
                              ),
                              border: Border.all(
                                color: style.border,
                                width: 2,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Icon(
                                  style.icon,
                                  color: style.foreground,
                                  size: 34,
                                ),
                                const SizedBox(height: 10),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: Text(
                                    style.label,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      color: style.foreground,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              style.hint,
              key: ValueKey<String>(style.hint),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: style.hintColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  _ConnectStyle _styleFor(ConnPhase phase, bool hasKey) {
    if (!hasKey) {
      return _ConnectStyle(
        label: "Купить",
        hint: "Нужен активный ключ",
        icon: Icons.shopping_bag_outlined,
        fill: const <Color>[AppTheme.surface2, AppTheme.surface],
        foreground: AppTheme.muted,
        border: AppTheme.line2,
        glow: Colors.transparent,
        ringColor: AppTheme.dim,
        ringTrack: AppTheme.line,
        hintColor: AppTheme.red,
        showRing: false,
        pulse: false,
      );
    }
    switch (phase) {
      case ConnPhase.idle:
        return _ConnectStyle(
          label: "Подключить",
          hint: "Нажмите, чтобы включить VPN",
          icon: Icons.power_settings_new_rounded,
          fill: const <Color>[AppTheme.gradStart, AppTheme.gradEnd],
          foreground: const Color(0xFF10210f),
          border: AppTheme.lime2,
          glow: AppTheme.lime,
          ringColor: AppTheme.lime,
          ringTrack: AppTheme.line,
          hintColor: AppTheme.muted,
          showRing: false,
          pulse: false,
        );
      case ConnPhase.pinging:
      case ConnPhase.connecting:
        return _ConnectStyle(
          label: phase == ConnPhase.pinging ? "Поиск…" : "Подключение…",
          hint: phase == ConnPhase.pinging
              ? "Проверяем серверы"
              : "Устанавливаем защищённое соединение",
          icon: Icons.sync_rounded,
          fill: const <Color>[AppTheme.surface3, AppTheme.surface2],
          foreground: AppTheme.lime2,
          border: AppTheme.lime,
          glow: AppTheme.lime,
          ringColor: AppTheme.lime,
          ringTrack: AppTheme.line,
          hintColor: AppTheme.lime2,
          showRing: true,
          pulse: true,
        );
      case ConnPhase.connected:
        return _ConnectStyle(
          label: "Отключить",
          hint: "VPN подключён · трафик защищён",
          icon: Icons.shield_rounded,
          fill: const <Color>[AppTheme.gradTealStart, AppTheme.gradTealEnd],
          foreground: const Color(0xFF062018),
          border: AppTheme.teal,
          glow: AppTheme.teal,
          ringColor: AppTheme.teal,
          ringTrack: AppTheme.line,
          hintColor: AppTheme.teal,
          showRing: false,
          pulse: true,
        );
      case ConnPhase.disconnecting:
        return _ConnectStyle(
          label: "Отключение…",
          hint: "Закрываем соединение",
          icon: Icons.power_settings_new_rounded,
          fill: const <Color>[AppTheme.surface2, AppTheme.surface],
          foreground: AppTheme.muted,
          border: AppTheme.line2,
          glow: Colors.transparent,
          ringColor: AppTheme.muted,
          ringTrack: AppTheme.line,
          hintColor: AppTheme.muted,
          showRing: true,
          pulse: false,
        );
      case ConnPhase.error:
        return _ConnectStyle(
          label: "Повторить",
          hint: "Не удалось подключиться",
          icon: Icons.refresh_rounded,
          fill: const <Color>[Color(0xFF3A1C1C), Color(0xFF2A1414)],
          foreground: AppTheme.red,
          border: AppTheme.red,
          glow: AppTheme.red,
          ringColor: AppTheme.red,
          ringTrack: AppTheme.line,
          hintColor: AppTheme.red,
          showRing: false,
          pulse: false,
        );
    }
  }
}

class _ConnectStyle {
  const _ConnectStyle({
    required this.label,
    required this.hint,
    required this.icon,
    required this.fill,
    required this.foreground,
    required this.border,
    required this.glow,
    required this.ringColor,
    required this.ringTrack,
    required this.hintColor,
    required this.showRing,
    required this.pulse,
  });

  final String label;
  final String hint;
  final IconData icon;
  final List<Color> fill;
  final Color foreground;
  final Color border;
  final Color glow;
  final Color ringColor;
  final Color ringTrack;
  final Color hintColor;
  final bool showRing;
  final bool pulse;
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.color, required this.trackColor});

  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 4;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = trackColor;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 1.1,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.trackColor != trackColor;
  }
}
