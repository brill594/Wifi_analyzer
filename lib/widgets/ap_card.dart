import 'package:flutter/material.dart';

import '../models/wifi_ap.dart';
import '../theme/app_theme.dart';

/// 清爽二次元风格 Material 3 接入点卡片（无磨玻璃，纯色层次 + 细描边）
class ApCard extends StatelessWidget {
  final WifiAp ap;
  final Color? accentColor;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onInfoTap;

  const ApCard({
    super.key,
    required this.ap,
    this.accentColor,
    this.selected = false,
    this.onTap,
    this.onInfoTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sigColor = AppTheme.signalColor(ap.rssi, scheme.brightness);
    final borderColor = selected
        ? (accentColor ?? scheme.primary)
        : scheme.outlineVariant;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected
            ? (accentColor ?? scheme.primary).withValues(alpha: 0.08)
            : scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: borderColor,
          width: selected ? 1.6 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // 左侧色条 / 信号指示块
              _SignalBadge(
                rssi: ap.rssi,
                color: sigColor,
                accentDot: accentColor,
              ),
              const SizedBox(width: 12),

              // 中间 SSID + 参数行
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ap.displaySsid,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: ap.ssid.isEmpty
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _GenChip(label: ap.generationLabel),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ap.bssid,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                        fontFamily: 'monospace',
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _MiniMeta('CH ${ap.channel}'),
                        _MiniMeta('${ap.frequency} MHz'),
                        _MiniMeta(ap.bandwidthLabel),
                        _MiniMeta(ap.primarySecurityLabel),
                      ],
                    ),
                  ],
                ),
              ),

              if (onInfoTap != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '查看详细参数',
                  onPressed: onInfoTap,
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SignalBadge extends StatelessWidget {
  final int rssi;
  final Color color;
  final Color? accentDot;

  const _SignalBadge({
    required this.rssi,
    required this.color,
    this.accentDot,
  });

  @override
  Widget build(BuildContext context) {
    final norm = signalNormalized(rssi);
    final activeBars = (norm * 4).ceil().clamp(1, 4);

    return Container(
      width: 56,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(4, (i) {
              final active = i < activeBars;
              return Container(
                width: 4.5,
                height: 6.0 + i * 3.5,
                margin: const EdgeInsets.symmetric(horizontal: 1.3),
                decoration: BoxDecoration(
                  color: active ? color : color.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (accentDot != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: accentDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 3),
              ],
              Text(
                '$rssi',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GenChip extends StatelessWidget {
  final String label;
  const _GenChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (label) {
      'Wi-Fi 7' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      'Wi-Fi 6E' || 'Wi-Fi 6' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'Wi-Fi 5' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ => (scheme.surfaceContainerHigh, scheme.onSurfaceVariant),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}

class _MiniMeta extends StatelessWidget {
  final String text;
  const _MiniMeta(this.text);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
