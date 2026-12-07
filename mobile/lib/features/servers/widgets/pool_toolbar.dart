import "package:flutter/material.dart";

import "../../../app/theme.dart";

/// Maps the real, read-only network label to its matching icon (D-07).
///
/// `Icons.wifi` is honest only for an actual Wi-Fi connection: LTE and
/// Ethernet must not be rendered as wireless. Offline keeps its own glyph.
IconData networkIconForLabel(String label) {
  if (label == "Нет сети") return Icons.wifi_off;
  if (label == "LTE") return Icons.signal_cellular_alt;
  if (label == "Ethernet") return Icons.settings_ethernet;
  return Icons.wifi;
}

/// Toolbar: read-only network chip and refresh.
class PoolToolbar extends StatelessWidget {
  /// Creates the toolbar.
  const PoolToolbar({
    required this.networkLabel,
    required this.refreshing,
    required this.onRefresh,
    super.key,
  });

  /// Read-only network label («Wi-Fi», «LTE», «Нет сети»).
  final String networkLabel;

  /// Whether a full ping refresh is running.
  final bool refreshing;

  /// Starts a full ping refresh.
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: <Widget>[
          _networkChip(theme),
          const Spacer(),
          IconButton(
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
        ],
      ),
    );
  }

  Widget _networkChip(ThemeData theme) {
    final offline = networkLabel == "Нет сети";
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            networkIconForLabel(networkLabel),
            size: 14,
            color: offline ? AppTheme.red : AppTheme.teal,
          ),
          const SizedBox(width: 5),
          Text(
            networkLabel,
            style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.text),
          ),
        ],
      ),
    );
  }
}
