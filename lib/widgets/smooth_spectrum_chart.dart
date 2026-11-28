import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../models/wifi_ap.dart';
import '../theme/app_theme.dart';

/// 平滑曲线 Wi-Fi 频谱图（三次贝塞尔平滑钟形曲线；支持单频段及“全部”多频段分区全景视图）
class SmoothSpectrumChart extends StatelessWidget {
  final List<WifiAp> aps;
  /// 为 null 时展示“全部”多频段分区全景图
  final WifiBand? band;
  final String? selectedBssid;
  final ValueChanged<WifiAp?>? onSelectAp;

  const SmoothSpectrumChart({
    super.key,
    required this.aps,
    required this.band,
    this.selectedBssid,
    this.onSelectAp,
  });

  List<WifiAp> get _visibleAps {
    if (band == null) {
      return aps.where((ap) => ap.band != null && ap.channel > 0).toList();
    }
    return aps.where((ap) => ap.band == band && ap.channel > 0).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visible = _visibleAps;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onSelectAp == null
              ? null
              : (details) {
                  final hit = _hitTestAp(
                    details.localPosition,
                    size,
                    visible,
                    band,
                  );
                  if (hit != null && hit.bssid == selectedBssid) {
                    onSelectAp!(null);
                  } else {
                    onSelectAp!(hit);
                  }
                },
          child: CustomPaint(
            size: size,
            painter: _SmoothSpectrumPainter(
              aps: visible,
              band: band,
              selectedBssid: selectedBssid,
              scheme: scheme,
            ),
          ),
        );
      },
    );
  }

  WifiAp? _hitTestAp(
    Offset pos,
    Size size,
    List<WifiAp> visibleAps,
    WifiBand? band,
  ) {
    if (visibleAps.isEmpty) return null;
    final layout = _MultiBandLayout.compute(size, visibleAps, band);
    if (!layout.chartRect.inflate(16).contains(pos)) return null;

    WifiAp? best;
    double bestDist = 42.0;
    for (final ap in visibleAps) {
      final apBand = ap.band;
      if (apBand == null) continue;
      final cx = layout.xOf(apBand, ap.centerChannel);
      if (cx == null) continue;
      final cy = layout.yOf(ap.rssi);
      final d = (pos - Offset(cx, cy)).distance;
      if (d < bestDist) {
        bestDist = d;
        best = ap;
      }
    }
    return best;
  }
}

class _BandZone {
  final WifiBand band;
  final double left;
  final double right;
  final double minCh;
  final double maxCh;

  const _BandZone({
    required this.band,
    required this.left,
    required this.right,
    required this.minCh,
    required this.maxCh,
  });

  double xOf(double ch) =>
      left + ((ch - minCh) / (maxCh - minCh)) * (right - left);
}

class _MultiBandLayout {
  static const int minRssi = -100;
  static const int maxRssi = -20;

  final Rect chartRect;
  final List<_BandZone> zones;

  const _MultiBandLayout({
    required this.chartRect,
    required this.zones,
  });

  factory _MultiBandLayout.compute(
    Size size,
    List<WifiAp> aps,
    WifiBand? singleBand,
  ) {
    const padding = EdgeInsets.fromLTRB(44, 24, 14, 34);
    final rect = Rect.fromLTWH(
      padding.left,
      padding.top,
      math.max(10, size.width - padding.left - padding.right),
      math.max(10, size.height - padding.top - padding.bottom),
    );

    final List<WifiBand> activeBands;
    if (singleBand != null) {
      activeBands = [singleBand];
    } else {
      final present = WifiBand.values
          .where((b) => aps.any((a) => a.band == b))
          .toList();
      activeBands = present.isEmpty ? [WifiBand.b24, WifiBand.b5] : present;
    }

    const gap = 8.0;
    final totalGap = gap * (activeBands.length - 1);
    final usableW = math.max(10.0, rect.width - totalGap);

    // 多频段模式按各频段 AP 数量加权分配宽度（保证最少占 28%）
    final weights = <double>[];
    if (activeBands.length == 1) {
      weights.add(1.0);
    } else {
      for (final b in activeBands) {
        final cnt = aps.where((a) => a.band == b).length;
        weights.add(math.max(2.0, cnt.toDouble()));
      }
      final sum = weights.reduce((a, b) => a + b);
      for (int i = 0; i < weights.length; i++) {
        weights[i] = (weights[i] / sum).clamp(0.28, 0.72);
      }
      final norm = weights.reduce((a, b) => a + b);
      for (int i = 0; i < weights.length; i++) {
        weights[i] /= norm;
      }
    }

    final zones = <_BandZone>[];
    double cursorX = rect.left;
    for (int i = 0; i < activeBands.length; i++) {
      final b = activeBands[i];
      final w = usableW * weights[i];
      final bandAps = aps.where((a) => a.band == b).toList();
      final (minCh, maxCh) = _channelRange(b, bandAps);
      zones.add(_BandZone(
        band: b,
        left: cursorX,
        right: cursorX + w,
        minCh: minCh,
        maxCh: maxCh,
      ));
      cursorX += w + gap;
    }

    return _MultiBandLayout(chartRect: rect, zones: zones);
  }

  static (double, double) _channelRange(WifiBand band, List<WifiAp> aps) {
    switch (band) {
      case WifiBand.b24:
        return (-1.5, 16.5);
      case WifiBand.b5:
        if (aps.isEmpty) return (32.0, 170.0);
        double lo = double.infinity;
        double hi = double.negativeInfinity;
        for (final ap in aps) {
          final half = (ap.is80Plus80 ? 80 : ap.bandwidthMhz) / 10.0;
          lo = math.min(lo, ap.centerChannel - half);
          hi = math.max(hi, ap.centerChannel + half);
          if (ap.secondaryCenterChannel != null) {
            lo = math.min(lo, ap.secondaryCenterChannel! - 8.0);
            hi = math.max(hi, ap.secondaryCenterChannel! + 8.0);
          }
        }
        final minCh = (lo - 6).clamp(28.0, 160.0);
        final maxCh = math.max(hi + 6, minCh + 28).clamp(48.0, 184.0);
        return (minCh, maxCh);
      case WifiBand.b6:
        if (aps.isEmpty) return (0.0, 235.0);
        double lo = double.infinity;
        double hi = double.negativeInfinity;
        for (final ap in aps) {
          final half = (ap.is80Plus80 ? 80 : ap.bandwidthMhz) / 10.0;
          lo = math.min(lo, ap.centerChannel - half);
          hi = math.max(hi, ap.centerChannel + half);
        }
        final minCh = (lo - 8).clamp(-4.0, 220.0);
        final maxCh = math.max(hi + 8, minCh + 32).clamp(28.0, 242.0);
        return (minCh, maxCh);
    }
  }

  _BandZone? zoneOf(WifiBand band) {
    for (final z in zones) {
      if (z.band == band) return z;
    }
    return null;
  }

  double? xOf(WifiBand band, double ch) => zoneOf(band)?.xOf(ch);

  double yOf(int rssi) {
    final rr = rssi.clamp(minRssi, maxRssi).toDouble();
    final t = (rr - minRssi) / (maxRssi - minRssi);
    return chartRect.bottom - t * chartRect.height;
  }
}

class _SmoothSpectrumPainter extends CustomPainter {
  final List<WifiAp> aps;
  final WifiBand? band;
  final String? selectedBssid;
  final ColorScheme scheme;

  _SmoothSpectrumPainter({
    required this.aps,
    required this.band,
    required this.selectedBssid,
    required this.scheme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final layout = _MultiBandLayout.compute(size, aps, band);
    final rect = layout.chartRect;

    _drawGridAndAxes(canvas, layout);

    if (aps.isEmpty) {
      final tp = _measure(
        band == null ? '暂无 Wi-Fi 频谱数据' : '当前 ${band!.label} 频段暂无信号',
        TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      );
      tp.paint(
        canvas,
        Offset(
          rect.center.dx - tp.width / 2,
          rect.center.dy - tp.height / 2,
        ),
      );
      return;
    }

    final palette = AppTheme.spectrumPalette(scheme.brightness);
    final hasSelection =
        selectedBssid != null && aps.any((a) => a.bssid == selectedBssid);

    final ordered = <({WifiAp ap, Color color, bool selected})>[];
    for (int i = 0; i < aps.length; i++) {
      final ap = aps[i];
      ordered.add((
        ap: ap,
        color: palette[i % palette.length],
        selected: ap.bssid == selectedBssid,
      ));
    }
    ordered.sort((a, b) {
      if (a.selected != b.selected) return a.selected ? 1 : -1;
      return a.ap.rssi.compareTo(b.ap.rssi);
    });

    // 每个频段区独立裁剪绘制，避免跨区溢出
    for (final zone in layout.zones) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(zone.left, rect.top - 4, zone.right, rect.bottom + 1),
      );
      for (final item in ordered) {
        if (item.ap.band != zone.band) continue;
        final opacityFactor = hasSelection && !item.selected ? 0.24 : 1.0;
        final bwForLobe = item.ap.is80Plus80 ? 80 : item.ap.bandwidthMhz;

        _drawSmoothLobe(
          canvas: canvas,
          zone: zone,
          layout: layout,
          centerCh: item.ap.centerChannel,
          bandwidthMhz: bwForLobe,
          rssi: item.ap.rssi,
          color: item.color,
          opacityFactor: opacityFactor,
          emphasized: item.selected,
        );

        if (item.ap.is80Plus80 && item.ap.secondaryCenterChannel != null) {
          _drawSmoothLobe(
            canvas: canvas,
            zone: zone,
            layout: layout,
            centerCh: item.ap.secondaryCenterChannel!,
            bandwidthMhz: 80,
            rssi: item.ap.rssi,
            color: item.color,
            opacityFactor: opacityFactor,
            emphasized: item.selected,
          );
        }
      }
      canvas.restore();
    }

    _drawLabels(canvas, layout, ordered, hasSelection);
  }

  void _drawGridAndAxes(Canvas canvas, _MultiBandLayout layout) {
    final rect = layout.chartRect;
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = scheme.outlineVariant.withValues(alpha: 0.65);

    final axisPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = scheme.outlineVariant;

    final labelStyle = TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    // 水平虚线网格 + RSSI 刻度（-100 ~ -20 dBm）
    for (int r = _MultiBandLayout.minRssi;
        r <= _MultiBandLayout.maxRssi;
        r += 10) {
      final y = layout.yOf(r);
      if (r == _MultiBandLayout.minRssi) {
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), axisPaint);
      } else {
        _drawDashedHLine(canvas, rect.left, rect.right, y, gridPaint);
      }
      if (r % 20 == 0 || r == -30 || r == -50 || r == -70 || r == -90) {
        final tp = _measure('$r', labelStyle);
        tp.paint(canvas, Offset(rect.left - tp.width - 7, y - tp.height / 2));
      }
    }

    final unitTp = _measure(
      'dBm',
      labelStyle.copyWith(fontSize: 10, color: scheme.primary),
    );
    unitTp.paint(canvas, Offset(8, 4));

    // 多频段模式下的分区分割线与顶部频段角标
    final isMulti = layout.zones.length > 1;
    for (int zi = 0; zi < layout.zones.length; zi++) {
      final zone = layout.zones[zi];

      if (isMulti) {
        if (zi > 0) {
          final divX = (layout.zones[zi - 1].right + zone.left) / 2;
          _drawDashedVLine(canvas, divX, rect.top, rect.bottom, axisPaint);
        }
        final headerTp = _measure(
          zone.band.label,
          TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: scheme.primary,
          ),
        );
        headerTp.paint(
          canvas,
          Offset((zone.left + zone.right) / 2 - headerTp.width / 2, 4),
        );
      }

      // 分区内 X 轴信道刻度
      final ticks = _computeChannelTicks(zone);
      double lastTickRight = zone.left - 10;
      for (final ch in ticks) {
        final x = zone.xOf(ch.toDouble());
        if (x < zone.left + 2 || x > zone.right - 2) continue;
        final tp = _measure('$ch', labelStyle);
        final left = x - tp.width / 2;
        if (left < lastTickRight + 6) continue;

        canvas.drawLine(
          Offset(x, rect.bottom),
          Offset(x, rect.bottom + 4),
          axisPaint,
        );
        tp.paint(canvas, Offset(left, rect.bottom + 7));
        lastTickRight = left + tp.width;
      }
    }

    final chUnit = _measure(
      'CH',
      labelStyle.copyWith(fontSize: 10, color: scheme.primary),
    );
    chUnit.paint(canvas, Offset(rect.right - chUnit.width, rect.bottom + 20));
  }

  List<int> _computeChannelTicks(_BandZone zone) {
    switch (zone.band) {
      case WifiBand.b24:
        return const [1, 3, 6, 9, 11, 13];
      case WifiBand.b5:
        const std5 = [
          36, 40, 44, 48, 52, 56, 60, 64,
          100, 108, 116, 124, 132, 140, 149, 157, 165, 173,
        ];
        return std5
            .where((c) => c >= zone.minCh && c <= zone.maxCh)
            .toList();
      case WifiBand.b6:
        final res = <int>[];
        for (int c = 1; c <= 233; c += 32) {
          if (c >= zone.minCh && c <= zone.maxCh) res.add(c);
        }
        return res;
    }
  }

  void _drawSmoothLobe({
    required Canvas canvas,
    required _BandZone zone,
    required _MultiBandLayout layout,
    required double centerCh,
    required int bandwidthMhz,
    required int rssi,
    required Color color,
    required double opacityFactor,
    required bool emphasized,
  }) {
    final widthCh = bandwidthMhz / 5.0;
    final halfCh = widthCh / 2.0;

    final leftX = zone.xOf(centerCh - halfCh);
    final rightX = zone.xOf(centerCh + halfCh);
    final centerX = zone.xOf(centerCh);
    final baseY = layout.chartRect.bottom;
    final topY = layout.yOf(rssi);
    final spanX = (rightX - leftX).abs();

    if (spanX < 1.0) return;

    final kBase = spanX * 0.22;
    final kPeak = spanX * 0.24;

    final curvePath = Path()
      ..moveTo(leftX, baseY)
      ..cubicTo(
        leftX + kBase,
        baseY,
        centerX - kPeak,
        topY,
        centerX,
        topY,
      )
      ..cubicTo(
        centerX + kPeak,
        topY,
        rightX - kBase,
        baseY,
        rightX,
        baseY,
      );

    final fillPath = Path.from(curvePath)..close();
    final bounds = Rect.fromLTRB(leftX, topY, rightX, baseY);

    final topAlpha = (emphasized ? 0.34 : 0.20) * opacityFactor;
    final bottomAlpha = (emphasized ? 0.06 : 0.02) * opacityFactor;

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: topAlpha),
          color.withValues(alpha: bottomAlpha),
        ],
      ).createShader(bounds);

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = emphasized ? 2.8 : 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: emphasized ? 1.0 : 0.92 * opacityFactor);

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(curvePath, strokePaint);

    if (emphasized) {
      canvas.drawCircle(
        Offset(centerX, topY),
        4.2,
        Paint()..color = scheme.surfaceContainerLowest,
      );
      canvas.drawCircle(
        Offset(centerX, topY),
        3.0,
        Paint()..color = color,
      );
    }
  }

  void _drawLabels(
    Canvas canvas,
    _MultiBandLayout layout,
    List<({WifiAp ap, Color color, bool selected})> ordered,
    bool hasSelection,
  ) {
    final rect = layout.chartRect;
    final placedRects = <Rect>[];

    final candidates = List.of(ordered)
      ..sort((a, b) {
        if (a.selected != b.selected) return a.selected ? -1 : 1;
        return b.ap.rssi.compareTo(a.ap.rssi);
      });

    int count = 0;
    for (final item in candidates) {
      if (hasSelection && !item.selected && count >= 4) continue;
      if (count >= 8) break;
      final apBand = item.ap.band;
      if (apBand == null) continue;
      final cx = layout.xOf(apBand, item.ap.centerChannel);
      if (cx == null || cx < rect.left || cx > rect.right) continue;

      final topY = layout.yOf(item.ap.rssi);
      final labelText = item.ap.ssid.isEmpty ? '<隐藏>' : item.ap.ssid;
      final darkSelectedText =
          scheme.brightness == Brightness.dark ? const Color(0xFF1F1610) : Colors.white;
      final tp = _measure(
        labelText,
        TextStyle(
          fontSize: item.selected ? 11.5 : 10.5,
          fontWeight: FontWeight.w700,
          color: item.selected ? darkSelectedText : scheme.onSurface,
        ),
        maxWidth: 108,
      );

      final pillW = tp.width + 18;
      final pillH = tp.height + 6;
      final left = (cx - pillW / 2).clamp(rect.left + 2, rect.right - pillW - 2);
      double top = (topY - pillH - 6).clamp(18.0, rect.bottom - pillH - 4);

      Rect candidateRect = Rect.fromLTWH(left, top, pillW, pillH);

      int attempts = 0;
      while (placedRects.any((r) => r.inflate(2).overlaps(candidateRect)) &&
          attempts < 5) {
        top += (attempts.isEven ? -(pillH + 3) : (pillH + 3) * (attempts + 1) / 2);
        top = top.clamp(18.0, rect.bottom - pillH - 4);
        candidateRect = Rect.fromLTWH(left, top, pillW, pillH);
        attempts++;
      }
      if (placedRects.any((r) => r.inflate(1).overlaps(candidateRect)) &&
          !item.selected) {
        continue;
      }

      placedRects.add(candidateRect);
      count++;

      final rrect = RRect.fromRectAndRadius(
        candidateRect,
        const Radius.circular(999),
      );
      final bgPaint = Paint()
        ..color = item.selected ? item.color : scheme.surfaceContainerLowest;
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = item.color.withValues(alpha: item.selected ? 1.0 : 0.78);

      canvas.drawRRect(rrect, bgPaint);
      canvas.drawRRect(rrect, borderPaint);

      canvas.drawCircle(
        Offset(candidateRect.left + 8, candidateRect.center.dy),
        3.0,
        Paint()..color = item.selected ? darkSelectedText : item.color,
      );
      tp.paint(canvas, Offset(candidateRect.left + 14, candidateRect.top + 3));
    }
  }

  void _drawDashedHLine(
    Canvas canvas,
    double x1,
    double x2,
    double y,
    Paint paint,
  ) {
    const dash = 4.0;
    const gap = 4.0;
    double x = x1;
    while (x < x2) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + dash, x2), y), paint);
      x += dash + gap;
    }
  }

  void _drawDashedVLine(
    Canvas canvas,
    double x,
    double y1,
    double y2,
    Paint paint,
  ) {
    const dash = 4.0;
    const gap = 4.0;
    double y = y1;
    while (y < y2) {
      canvas.drawLine(Offset(x, y), Offset(x, math.min(y + dash, y2)), paint);
      y += dash + gap;
    }
  }

  TextPainter _measure(String s, TextStyle style, {double maxWidth = 200}) {
    return TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: 0, maxWidth: maxWidth);
  }

  @override
  bool shouldRepaint(covariant _SmoothSpectrumPainter old) =>
      old.aps != aps ||
      old.band != band ||
      old.selectedBssid != selectedBssid ||
      old.scheme != scheme;
}
