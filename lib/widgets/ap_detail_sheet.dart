import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/wifi_ap.dart';
import '../theme/app_theme.dart';

Future<void> showApDetailSheet(BuildContext context, WifiAp ap) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _ApDetailSheetContent(ap: ap),
  );
}

class _ApDetailSheetContent extends StatelessWidget {
  final WifiAp ap;
  const _ApDetailSheetContent({required this.ap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sigColor = AppTheme.signalColor(ap.rssi, scheme.brightness);
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.64,
      minChildSize: 0.42,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          children: [
            // 顶部标题与信号胶囊
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ap.displaySsid,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: ap.bssid));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制 BSSID')),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(ap.bssid, style: mono),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.copy_rounded,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: sigColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: sigColor.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${ap.rssi} dBm',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: sigColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        signalQualityLabel(ap.rssi),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: sigColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // 特性标签组
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TagPill(
                  label: '${ap.generationLabel} (${ap.standard})',
                  bg: scheme.primaryContainer,
                  fg: scheme.onPrimaryContainer,
                ),
                if (ap.band != null)
                  _TagPill(
                    label: ap.band!.label,
                    bg: scheme.secondaryContainer,
                    fg: scheme.onSecondaryContainer,
                  ),
                _TagPill(
                  label: ap.bandwidthLabel,
                  bg: scheme.tertiaryContainer,
                  fg: scheme.onTertiaryContainer,
                ),
                _TagPill(
                  label: ap.primarySecurityLabel,
                  bg: scheme.surfaceContainerHigh,
                  fg: scheme.onSurface,
                ),
                if (ap.is80211mcResponder)
                  _TagPill(
                    label: '802.11mc RTT',
                    bg: scheme.surfaceContainerHigh,
                    fg: scheme.onSurface,
                  ),
                if (ap.isPasspointNetwork)
                  _TagPill(
                    label: 'Passpoint',
                    bg: scheme.surfaceContainerHigh,
                    fg: scheme.onSurface,
                  ),
              ],
            ),

            const SizedBox(height: 18),

            // 射频参数卡片
            _SectionCard(
              title: '射频与信道参数',
              children: [
                _KvRow('主信道 / 频率', 'CH ${ap.channel} · ${ap.frequency} MHz'),
                _KvRow(
                  '中心信道',
                  ap.secondaryCenterChannel != null
                      ? 'CH ${ap.centerChannel.toStringAsFixed(0)} + CH ${ap.secondaryCenterChannel!.toStringAsFixed(0)}'
                      : 'CH ${ap.centerChannel.toStringAsFixed(ap.centerChannel % 1 == 0 ? 0 : 1)}',
                ),
                _KvRow('信道带宽', ap.bandwidthLabel),
                _KvRow(
                  'centerFreq0 / 1',
                  '${ap.centerFreq0 ?? '—'} / ${ap.centerFreq1 ?? '—'} MHz',
                ),
                if (ap.securityTypes.isNotEmpty)
                  _KvRow('安全协议', ap.securityTypes.join(' · ')),
              ],
            ),

            const SizedBox(height: 12),

            // Android 13+ 原生系统字段
            _SectionCard(
              title: 'Android 系统原始字段',
              children: [
                _KvRow(
                  'wifiStandardCode',
                  ap.wifiStandardCode?.toString() ?? '—',
                ),
                _KvRow('wifiStandardRaw', ap.wifiStandardRaw ?? '—'),
                _KvRow('channelWidthRaw', ap.channelWidthRaw ?? '—'),
                if (ap.apMldMacAddress != null)
                  _KvRow('Wi-Fi 7 MLD MAC', ap.apMldMacAddress!),
                if (ap.apMloLinkId != null)
                  _KvRow('MLO Link ID', '${ap.apMloLinkId}'),
              ],
            ),

            const SizedBox(height: 12),

            // capabilities 折叠区
            Card(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Text(
                  '原始 Capabilities',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: SelectableText(
                      ap.capabilities.isEmpty ? '（空）' : ap.capabilities,
                      style: mono,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  final String label;
  final String value;
  const _KvRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 132,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  const _TagPill({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
