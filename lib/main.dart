import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'models/wifi_ap.dart';
import 'pages/history_page.dart';
import 'services/wifi_scanner_service.dart';
import 'theme/app_theme.dart';
import 'widgets/ap_card.dart';
import 'widgets/ap_detail_sheet.dart';
import 'widgets/smooth_spectrum_chart.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _cycleThemeMode() {
    setState(() {
      _themeMode = switch (_themeMode) {
        ThemeMode.system => ThemeMode.light,
        ThemeMode.light => ThemeMode.dark,
        ThemeMode.dark => ThemeMode.system,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wi-Fi Analyzer',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: HomeShell(
        themeMode: _themeMode,
        onCycleTheme: _cycleThemeMode,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final ThemeMode themeMode;
  final VoidCallback onCycleTheme;

  const HomeShell({
    super.key,
    required this.themeMode,
    required this.onCycleTheme,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scanner = WifiScannerService();
  final _searchCtrl = TextEditingController();

  int _navIndex = 0;
  BandFilter _chartBandFilter = BandFilter.all;
  BandFilter _listBandFilter = BandFilter.all;
  ApSortMode _sortMode = ApSortMode.rssi;

  WifiBand? get _selectedChartBand => switch (_chartBandFilter) {
        BandFilter.all => null,
        BandFilter.b24 => WifiBand.b24,
        BandFilter.b5 => WifiBand.b5,
        BandFilter.b6 => WifiBand.b6,
      };

  List<WifiAp> _aps = const [];
  String? _selectedBssid;
  bool _scanning = false;
  bool _viewingSnapshot = false;
  String? _snapshotTitle;
  String _statusText = '下拉页面即可扫描周围 Wi-Fi';
  ScanFailureType _lastFailure = ScanFailureType.none;

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  Future<void> _initialLoad() async {
    await _runScan(cachedOnly: true);
    if (mounted && _lastFailure == ScanFailureType.none) {
      await _runScan(cachedOnly: false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runScan({bool cachedOnly = false}) async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _viewingSnapshot = false;
      _snapshotTitle = null;
      _lastFailure = ScanFailureType.none;
      _statusText = cachedOnly ? '正在读取系统扫描缓存…' : '正在扫描周围 Wi-Fi 频谱…';
    });

    final outcome = await _scanner.scan(cachedOnly: cachedOnly);

    if (!mounted) return;
    setState(() {
      _scanning = false;

      if (!outcome.isSuccess) {
        _lastFailure = outcome.failureType;
        _statusText = outcome.errorMessage ?? '扫描失败';
        return;
      }

      _aps = outcome.aps;
      _selectedBssid = null;

      if (_aps.isEmpty) {
        _statusText = '未发现周围 Wi-Fi 网络 · 下拉刷新重试';
      } else if (outcome.throttled) {
        _statusText = '共 ${_aps.length} 个网络（系统限流，已展示最新缓存 · 下拉刷新）';
      } else if (cachedOnly) {
        _statusText = '已载入 ${_aps.length} 个缓存网络 · 正在刷新…';
      } else {
        _statusText = '扫描完成 · 共发现 ${_aps.length} 个网络 · 下拉刷新';
      }
    });
  }

  void _loadSnapshot(HistoryEntry entry) {
    setState(() {
      _aps = entry.results;
      _viewingSnapshot = true;
      _snapshotTitle = entry.remark.isEmpty ? '历史快照' : entry.remark;
      _selectedBssid = null;
      _lastFailure = ScanFailureType.none;
      _statusText = '正在预览快照：$_snapshotTitle（${entry.results.length} 个网络）';
      _navIndex = 0;
    });
  }

  List<WifiAp> get _filteredSortedList {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = _aps.where((ap) {
      if (!_listBandFilter.matches(ap.frequency)) return false;
      if (q.isEmpty) return true;
      return ap.ssid.toLowerCase().contains(q) ||
          ap.bssid.toLowerCase().contains(q) ||
          ap.standard.toLowerCase().contains(q) ||
          ap.generationLabel.toLowerCase().contains(q);
    }).toList();

    switch (_sortMode) {
      case ApSortMode.rssi:
        list.sort((a, b) => b.rssi.compareTo(a.rssi));
      case ApSortMode.channel:
        list.sort((a, b) => a.channel.compareTo(b.channel));
      case ApSortMode.bandwidth:
        list.sort((a, b) => b.bandwidthMhz.compareTo(a.bandwidthMhz));
      case ApSortMode.ssid:
        list.sort((a, b) => a.displaySsid.toLowerCase().compareTo(b.displaySsid.toLowerCase()));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _navIndex,
          children: [
            _buildSpectrumTab(context),
            _buildNetworksTab(context),
            HistoryTab(
              currentAps: _aps,
              onLoadSnapshot: _loadSnapshot,
              themeMode: widget.themeMode,
              onCycleTheme: widget.onCycleTheme,
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (i) => setState(() => _navIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.ssid_chart_outlined),
            selectedIcon: Icon(Icons.ssid_chart_rounded),
            label: '频谱',
          ),
          NavigationDestination(
            icon: Icon(Icons.wifi_outlined),
            selectedIcon: Icon(Icons.wifi_rounded),
            label: '网络',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: '记录',
          ),
        ],
      ),
    );
  }

  Widget _buildSpectrumTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = AppTheme.spectrumPalette(scheme.brightness);
    final selectedBand = _selectedChartBand;
    final visibleAps = selectedBand == null
        ? _aps.where((ap) => ap.band != null && ap.channel > 0).toList()
        : _aps.where((ap) => ap.band == selectedBand && ap.channel > 0).toList();
    final bestCh = selectedBand != null
        ? recommendBestChannel(_aps, selectedBand)
        : recommendBestChannel(_aps, WifiBand.b5) ?? recommendBestChannel(_aps, WifiBand.b24);
    final strongest = visibleAps.isNotEmpty ? visibleAps.first : null;
    final chartTitle = selectedBand == null
        ? '全频段信道频谱图'
        : '${selectedBand.label} 信道频谱图';
    final kpiCountLabel = selectedBand == null
        ? '全部网络'
        : '${selectedBand.shortLabel} 网络';
    final kpiRecLabel = selectedBand == null ? '推荐 5G 信道' : '推荐信道';

    return RefreshIndicator(
      onRefresh: () => _runScan(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_lastFailure != ScanFailureType.none) ...[
            _ErrorBanner(
              failureType: _lastFailure,
              message: _statusText,
              onRetry: () => _runScan(),
              onOpenSettings: openAppSettings,
            ),
            const SizedBox(height: 12),
          ],

          if (_viewingSnapshot) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.history_rounded,
                      size: 18, color: scheme.onSecondaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '正在查看历史快照：$_snapshotTitle',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _runScan(),
                    child: const Text('返回实时'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 频段切换器：全部 / 2.4G / 5G / 6G
          Row(
            children: [
              Expanded(
                child: SegmentedButton<BandFilter>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: BandFilter.all,
                      label: Text('全部(${_aps.length})'),
                    ),
                    ButtonSegment(
                      value: BandFilter.b24,
                      label: Text('2.4G(${_countBand(WifiBand.b24)})'),
                    ),
                    ButtonSegment(
                      value: BandFilter.b5,
                      label: Text('5G(${_countBand(WifiBand.b5)})'),
                    ),
                    ButtonSegment(
                      value: BandFilter.b6,
                      label: Text('6G(${_countBand(WifiBand.b6)})'),
                    ),
                  ],
                  selected: {_chartBandFilter},
                  onSelectionChanged: (s) => setState(() {
                    _chartBandFilter = s.first;
                    _selectedBssid = null;
                  }),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // 三个轻量 KPI 指标块
          Row(
            children: [
              Expanded(
                child: _KpiTile(
                  label: kpiCountLabel,
                  value: '${visibleAps.length}',
                  accent: scheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiTile(
                  label: '最强信号',
                  value: strongest != null ? '${strongest.rssi} dBm' : '—',
                  accent: scheme.secondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiTile(
                  label: kpiRecLabel,
                  value: bestCh != null ? 'CH $bestCh' : '—',
                  accent: scheme.tertiary,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // 平滑曲线频谱图卡片
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          chartTitle,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _selectedBssid != null ? '点击空白取消高亮' : '点击曲线或列表高亮',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 250,
                    child: SmoothSpectrumChart(
                      aps: _aps,
                      band: selectedBand,
                      selectedBssid: _selectedBssid,
                      onSelectAp: (ap) => setState(() {
                        _selectedBssid = ap?.bssid;
                      }),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _statusText,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),

          const SizedBox(height: 10),

          if (visibleAps.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                child: Column(
                  children: [
                    Icon(Icons.wifi_off_rounded,
                        size: 36, color: scheme.onSurfaceVariant),
                    const SizedBox(height: 8),
                    Text(
                      selectedBand == null
                          ? '暂未发现周围 Wi-Fi 接入点'
                          : '${selectedBand.label} 频段暂未发现接入点',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            )
          else
            ...List.generate(visibleAps.length, (i) {
              final ap = visibleAps[i];
              final color = palette[i % palette.length];
              final isSelected = ap.bssid == _selectedBssid;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ApCard(
                  ap: ap,
                  accentColor: color,
                  selected: isSelected,
                  onTap: () => setState(() {
                    _selectedBssid = isSelected ? null : ap.bssid;
                  }),
                  onInfoTap: () => showApDetailSheet(context, ap),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildNetworksTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = _filteredSortedList;

    return RefreshIndicator(
      onRefresh: () => _runScan(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: '搜索 SSID、BSSID 或 Wi-Fi 标准',
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...BandFilter.values.map((bf) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(bf.label),
                      selected: _listBandFilter == bf,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _listBandFilter = bf),
                    ),
                  );
                }),
                const SizedBox(width: 6),
                PopupMenuButton<ApSortMode>(
                  tooltip: '排序方式',
                  initialValue: _sortMode,
                  onSelected: (m) => setState(() => _sortMode = m),
                  itemBuilder: (ctx) => ApSortMode.values
                      .map((m) => PopupMenuItem(
                            value: m,
                            child: Text('按${m.label}排序'),
                          ))
                      .toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sort_rounded,
                            size: 16, color: scheme.primary),
                        const SizedBox(width: 6),
                        Text(
                          _sortMode.label,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded,
                        size: 40, color: scheme.onSurfaceVariant),
                    const SizedBox(height: 8),
                    const Text(
                      '没有匹配的网络',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            )
          else
            ...list.map(
              (ap) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ApCard(
                  ap: ap,
                  onTap: () => showApDetailSheet(context, ap),
                  onInfoTap: () => showApDetailSheet(context, ap),
                ),
              ),
            ),
        ],
      ),
    );
  }

  int _countBand(WifiBand band) =>
      _aps.where((ap) => ap.band == band && ap.channel > 0).length;
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;
  const _KpiTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final ScanFailureType failureType;
  final String message;
  final VoidCallback onRetry;
  final Future<bool> Function() onOpenSettings;

  const _ErrorBanner({
    required this.failureType,
    required this.message,
    required this.onRetry,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final needsSettings =
        failureType == ScanFailureType.permissionPermanentlyDenied ||
            failureType == ScanFailureType.permissionDenied;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 20, color: scheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (needsSettings)
                TextButton(
                  onPressed: onOpenSettings,
                  child: const Text('前往设置'),
                ),
              const SizedBox(width: 6),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('重试扫描'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
