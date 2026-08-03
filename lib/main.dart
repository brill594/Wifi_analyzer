import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_filex/open_filex.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}
const _wifiStdChannel = MethodChannel('wifi_std');

Future<Map<String, Map<String, dynamic>>> fetchSystemScanStandards() async {
  try {
    final List<dynamic> raw =
        await _wifiStdChannel.invokeMethod<List<dynamic>>('getScanStandards')
            ?? const [];
    // 用 BSSID 做 key，便于和 wifi_scan 的结果合并
    final map = <String, Map<String, dynamic>>{};
    for (final e in raw) {
      final m = Map<String, dynamic>.from(e as Map);
      final bssid = (m['bssid'] as String?)?.toLowerCase() ?? '';
      if (bssid.isNotEmpty) map[bssid] = m;
    }
    return map;
  } catch (e) {
    debugPrint('fetchSystemScanStandards error: $e');
    return {};
  }
}

// 把系统常量转成人类可读
/// 终极 Wi-Fi 标准判断函数（三层校验）
String determineWifiStandard({
  required int? code,
  required String capabilities,
  required int freq,
  required int bw,
}) {
  // --- 第一层：相信可靠的系统 Code ---
  switch (code) {
    case 8: return '802.11be';
    case 7: return '802.11be';
    case 6: return '802.11ax';
    case 5: return '802.11ac';
    case 4: return '802.11n';
    case 1: return (freq < 2500) ? '802.11b/g' : '802.11a';
  }

  // --- 第二层：如果 Code 不可靠，解析 capabilities 字符串 (最重要！) ---
  final caps = capabilities.toUpperCase();
  // 必须从新到旧判断，因为新标准会兼容旧标准的标识
  if (caps.contains('EHT')) return '802.11be';
  if (caps.contains('HE')) return '802.11ax';
  if (caps.contains('VHT')) return '802.11ac';
  if (caps.contains('HT')) return '802.11n';

  // --- 第三层：如果 capabilities 也无效，启用最终兜底 ---
  if (freq >= 5955) return '802.11ax/be'; // 6GHz 频段
  if (bw >= 320) return '802.11be';
  if (bw >= 160) return '802.11ac/ax/be'; // 160MHz 可能是 ac/ax/be
  if (bw >= 80)  return '802.11ac/ax';   // 80MHz 可能是 ac/ax
  if (bw == 40)  return '802.11n';
  return (freq < 2500) ? '802.11b/g' : '802.11a';
}

// WifiManager 的 channelWidth 常量转 MHz
int channelWidthCodeToMhz(int? code) {
  switch (code) {
    case 5: return 320; // ANDROID 14+
    case 4: return 160; // 80+80 近似按160画
    case 3: return 160;
    case 2: return 80;
    case 1: return 40;
    case 0: return 20;
  }
  return 20;
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    const seed = Colors.teal;
    return MaterialApp(
      title: 'Wi-Fi Analyzer',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const HomePage(),
    );
  }
}

/* ------------------------------ 数据结构 ------------------------------ */

class AP {
  final String ssid;
  final String bssid;
  final int rssi;              // dBm
  final int frequency;         // MHz
  final int channel;           // 中心信道
  final int bandwidthMhz;      // 估算带宽（20/40/80/160/320）
  final String standard;       // 显示用：802.11ax / ac / ...
  final String capabilities;   // 仅展示

  // —— 系统 API 原始字段（用于详情弹窗）——
  final int? wifiStandardCode;     // 1/4/5/6/7（legacy/n/ac/ax/be）
  final String? wifiStandardRaw;   // e.g. WIFI_STANDARD_11AX
  final String? channelWidthRaw;   // e.g. WiFiChannelWidth.width80
  final int? centerFreq0;          // MHz
  final int? centerFreq1;          // MHz

  AP({
    required this.ssid,
    required this.bssid,
    required this.rssi,
    required this.frequency,
    required this.channel,
    required this.bandwidthMhz,
    required this.standard,
    required this.capabilities,
    this.wifiStandardCode,
    this.wifiStandardRaw,
    this.channelWidthRaw,
    this.centerFreq0,
    this.centerFreq1,
  });

  Map<String, dynamic> toJson() => {
    'ssid': ssid,
    'bssid': bssid,
    'rssi': rssi,
    'frequency_mhz': frequency,
    'channel': channel,
    'bandwidth_mhz': bandwidthMhz,
    'standard': standard,
    'wifiStandardCode': wifiStandardCode,
    'wifiStandardRaw': wifiStandardRaw,
    'channelWidthRaw': channelWidthRaw,
    'centerFreq0': centerFreq0,
    'centerFreq1': centerFreq1,
  };
}


enum Band { any, b24, b5, b6 }

bool _inBand(int f, Band b) {
  switch (b) {
    case Band.any:
      return true;
    case Band.b24:
      return f >= 2400 && f <= 2500;
    case Band.b5:
      return f >= 5000 && f < 5925;
    case Band.b6:
      return f >= 5925 && f <= 7125;
  }
}

/// 频率(MHz) -> 信道号（按常见定义）
/// 2.4G: 2412->1, 2484->14；5G: ch = freq/5 - 1000；6G: ch = (freq-5955)/5 + 1
int freqToChannel(int freq) {
  if (freq == 2484) return 14;
  if (freq >= 2412 && freq <= 2472) return ((freq - 2412) ~/ 5) + 1;
  if (freq >= 5000 && freq <= 5895) return (freq ~/ 5) - 1000;
  if (freq >= 5955 && freq <= 7115) return ((freq - 5955) ~/ 5) + 1;
  return -1;
}

/* ------------------------------ 页面 ------------------------------ */

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<AP> aps = [];
  bool scanning = false;
  String status = '点击“扫描”获取周围 Wi-Fi';
  final remarkCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  Band band = Band.any;

  File? _lastJsonFile; // 最近保存的 JSON

  @override
  void dispose() {
    remarkCtrl.dispose();
    searchCtrl.dispose();
    super.dispose();
  }
  /* ---------- JSON 文件工具 ---------- */

  Future<File> _jsonFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/wifi_scans.json');
  }

  Future<List<dynamic>> _readAllEntries() async {
    final file = await _jsonFile();
    if (await file.exists()) {
      final t = await file.readAsString();
      if (t.trim().isNotEmpty) {
        try {
          final v = jsonDecode(t);
          if (v is List) return v;
        } catch (_) {}
      }
    }
    return [];
  }

  Future<void> _writeAllEntries(List<dynamic> all) async {
    final file = await _jsonFile();
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(all), flush: true);
    _lastJsonFile = file;
  }

  /* ---------- 扫描 ---------- */

  Future<void> scanOnce() async {
    setState(() {
      scanning = true;
      status = '正在请求权限 / 检查环境…';
    });

    final results = await WiFiScan.instance.getScannedResults();
    final systemStandards = await fetchSystemScanStandards();

    final mapped = results.map((e) {
      final bssidLower = e.bssid.toLowerCase();
      final systemInfo = systemStandards[bssidLower] ?? {};

      // --- 完整地从原生数据中提取所有字段 ---
      final int? sysWifiStdCode = systemInfo['wifiStandardCode'] as int?;
      final int? sysChanWidthCode = systemInfo['channelWidthCode'] as int?;
      final String caps = (systemInfo['capabilities'] as String?) ?? e.capabilities;
      final String? sysWifiStdRaw = systemInfo['wifiStandardRaw'] as String?;
      final String? sysChanWidthRaw = systemInfo['channelWidthRaw'] as String?;
      final int? sysCenterFreq0 = systemInfo['centerFreq0'] as int?;
      final int? sysCenterFreq1 = systemInfo['centerFreq1'] as int?;

      final bw = channelWidthCodeToMhz(sysChanWidthCode);

      final label = determineWifiStandard(
        code: sysWifiStdCode,
        capabilities: caps,
        freq: e.frequency,
        bw: bw,
      );

      // --- 将所有字段完整地传递给 AP 构造函数 ---
      return AP(
        ssid: e.ssid,
        bssid: e.bssid,
        rssi: e.level,
        frequency: e.frequency,
        channel: freqToChannel(e.frequency),
        bandwidthMhz: bw,
        standard: label,
        capabilities: caps,

        // --- 这是最关键的修复：把所有原生数据都保存起来！ ---
        wifiStandardCode: sysWifiStdCode,
        wifiStandardRaw: sysWifiStdRaw,
        channelWidthRaw: sysChanWidthRaw,
        centerFreq0: sysCenterFreq0,
        centerFreq1: sysCenterFreq1,
      );
    }).toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));

    setState(() {
      aps = mapped;
      scanning = false;
      status = '共发现 ${aps.length} 个网络';
    });
  }

  /* ---------- 保存 / 打开 / 分享 / 导出 ---------- */

  Future<void> saveToJson() async {
    if (aps.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有扫描结果可保存。')),
      );
      return;
    }

    final all = await _readAllEntries();
    final entry = {
      'timestamp': DateTime.now().toIso8601String(),
      'remark': remarkCtrl.text.trim(),
      'count': aps.length,
      'results': aps.map((e) => e.toJson()).toList(),
    };
    all.add(entry);
    await _writeAllEntries(all);

    if (!mounted) return;
    final f = _lastJsonFile!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已保存到 ${f.path.split('/').last}（应用文档目录）'),
        action: SnackBarAction(label: '打开', onPressed: _openJson),
      ),
    );
  }

  Future<void> _openJson() async {
    final f = _lastJsonFile ?? await _jsonFile();
    if (await f.exists()) {
      final res = await OpenFilex.open(f.path, type: 'application/json');
      if (res.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('无法打开，文件在：${f.path}')),
        );
      }
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('尚未生成 wifi_scans.json')));
    }
  }

  Future<void> _shareJson() async {
    final f = _lastJsonFile ?? await _jsonFile();
    if (await f.exists()) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(f.path)], text: 'Wi-Fi 扫描记录（JSON）'),
      );
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('尚未生成 wifi_scans.json')));
    }
  }

  /// 导出到「Downloads」（Android：MediaStore/SAF；iOS/桌面：系统保存面板）
  Future<void> _exportToDownloads() async {
    final f = _lastJsonFile ?? await _jsonFile();
    if (!await f.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('尚未生成 wifi_scans.json')));
      return;
    }
    try {
      final bytes = await f.readAsBytes();
      final savedPath = await FileSaver.instance.saveFile(
        name: 'wifi_scans',
        bytes: bytes,
        fileExtension: 'json',
        mimeType: MimeType.other,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导出：$savedPath')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  /* ---------- 历史记录（查看/删除） ---------- */

  Future<void> _openHistory() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const HistoryPage()),
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('历史已更新')));
    }
  }

  /* ---------- 过滤 ---------- */

  List<AP> get _filtered {
    final q = searchCtrl.text.trim().toLowerCase();
    return aps.where((e) {
      final okBand = _inBand(e.frequency, band);
      final okQuery =
          q.isEmpty || e.ssid.toLowerCase().contains(q) || e.bssid.toLowerCase().contains(q);
      return okBand && okQuery;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final hasData = list.isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        actions: [
          IconButton(tooltip: '历史', onPressed: _openHistory, icon: const Icon(Icons.history)),
          IconButton(tooltip: '打开 JSON', onPressed: _openJson, icon: const Icon(Icons.insert_drive_file_outlined)),
          IconButton(tooltip: '分享 JSON', onPressed: _shareJson, icon: const Icon(Icons.ios_share)),
          IconButton(tooltip: '导出到 Downloads', onPressed: _exportToDownloads, icon: const Icon(Icons.download_outlined)),
          IconButton(tooltip: '保存 JSON', onPressed: hasData ? saveToJson : null, icon: const Icon(Icons.save_alt)),
          IconButton(tooltip: '重新扫描', onPressed: scanning ? null : scanOnce, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(
        children: [
          // 工具条
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<Band>(
                        segments: const [
                          ButtonSegment(value: Band.any, label: Text('全部')),
                          ButtonSegment(value: Band.b24, label: Text('2.4G')),
                          ButtonSegment(value: Band.b5, label: Text('5G')),
                          ButtonSegment(value: Band.b6, label: Text('6G')),
                        ],
                        selected: {band},
                        onSelectionChanged: (s) => setState(() => band = s.first),
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: scanning ? null : scanOnce,
                      icon: const Icon(Icons.wifi_tethering),
                      label: Text(scanning ? '扫描中…' : '扫描'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: TextField(
                        controller: remarkCtrl,
                        decoration: InputDecoration(
                          labelText: '备注（可选）',
                          hintText: '例如：客厅',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 6,
                      child: TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: '搜索 SSID 或 BSSID',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    status,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),

          // 图表
          SizedBox(
            height: wifiChartHeight(
              MediaQuery.sizeOf(context).height,
              list.length,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant, width: 1),
                ),
                child: WifiChart(
                  aps: list,
                  brightness: Theme.of(context).brightness,
                ),
              ),
            ),
          ),

          // 表格（替代之前的横向卡片）
          Expanded(
            flex: 7,
            child: _ApTable(data: list),
          ),
        ],
      ),
    );
  }
}

/* ------------------------------ 表格控件 ------------------------------ */

class _ApTable extends StatelessWidget {
  final List<AP> data;
  const _ApTable({required this.data});

  void _showDetail(BuildContext context, AP ap) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final onBg = Theme.of(ctx).colorScheme.onSurfaceVariant;
        final mono = TextStyle(fontFeatures: const [FontFeature.tabularFigures()], color: onBg);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              Text(ap.ssid.isEmpty ? '<隐藏SSID>' : ap.ssid,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(ap.bssid, style: mono),
              const Divider(height: 16),
              _kv('标准', ap.standard),
              _kv('系统 wifiStandardCode', ap.wifiStandardCode?.toString() ?? '—'),
              _kv('系统 wifiStandardRaw', ap.wifiStandardRaw?.toString() ?? '—'),
              _kv('channelWidthRaw', ap.channelWidthRaw ?? '—'),
              _kv('centerFreq0 / 1', '${ap.centerFreq0 ?? '—'} / ${ap.centerFreq1 ?? '—'} MHz'),
              _kv('频率 / 信道', '${ap.frequency} MHz / ch ${ap.channel}'),
              _kv('带宽', '${ap.bandwidthMhz} MHz'),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text('capabilities'),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(ctx).dividerColor),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      ap.capabilities.isEmpty ? '（空）' : ap.capabilities,
                      style: mono,
                    ),
                  )
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 140, child: Text(k)),
          Expanded(child: Text(v, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const Center(child: Text('没有数据'));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final table = DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 44,
            columns: const [
              DataColumn(label: Text('名称')),
              DataColumn(label: Text('设备')),
              DataColumn(label: Text('强度')),
              DataColumn(label: Text('频率')),
              DataColumn(label: Text('信道')),
              DataColumn(label: Text('带宽')),
              DataColumn(label: Text('标准')), // ← 这里有 ℹ️
            ],
            rows: data.map((ap) {
              return DataRow(cells: [
                DataCell(SizedBox(width: 160, child: Text(ap.ssid.isEmpty ? '<隐藏SSID>' : ap.ssid, overflow: TextOverflow.ellipsis))),
                DataCell(SizedBox(width: 160, child: Text(ap.bssid, overflow: TextOverflow.ellipsis))),
                DataCell(Text('${ap.rssi} dBm')),
                DataCell(Text('${ap.frequency} MHz')),
                DataCell(Text('${ap.channel}')),
                DataCell(Text('${ap.bandwidthMhz} MHz')),
                DataCell(SizedBox(
                  width: 150,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(ap.standard, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: '查看系统字段',
                        icon: const Icon(Icons.info_outline, size: 18),
                        onPressed: () => _showDetail(context, ap),
                      ),
                    ],
                  ),
                )),
              ]);
            }).toList(),
          );

          // 纵向 + 横向双滚动
          return Scrollbar(
            thumbVisibility: true,
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: table,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}



/* ------------------------------ 历史页：查看 + 删除 ------------------------------ */

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<dynamic> entries = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<File> _jsonFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/wifi_scans.json');
  }

  Future<void> _load() async {
    final f = await _jsonFile();
    if (await f.exists()) {
      final t = await f.readAsString();
      if (t.trim().isNotEmpty) {
        try {
          final v = jsonDecode(t);
          if (v is List) entries = v;
        } catch (_) {}
      }
    }
    setState(() => loading = false);
  }

  Future<void> _persist() async {
    final f = await _jsonFile();
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(entries), flush: true);
  }

  Future<void> _deleteAt(int index) async {
    final removed = entries.removeAt(index);
    await _persist();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已删除：${_titleOf(removed)}')),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('清空历史？'),
        content: const Text('这将删除 wifi_scans.json 中的所有记录，不可恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
        ],
      ),
    );
    if (ok != true) return;
    entries.clear();
    await _persist();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已清空历史')));
    Navigator.of(context).pop(true);
  }

  String _titleOf(dynamic e) {
    try {
      final ts = DateTime.tryParse(e['timestamp'] ?? '')?.toLocal();
      final remark = (e['remark'] ?? '').toString();
      final count = e['count'] ?? (e['results'] as List?)?.length ?? 0;
      final timeStr = ts != null ? ts.toString().replaceFirst('T', ' ').split('.').first : '未知时间';
      return '$timeStr（$count 条）${remark.isEmpty ? '' : ' · $remark'}';
    } catch (_) {
      return '未知记录';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史记录'),
        actions: [
          IconButton(
            tooltip: '清空全部',
            onPressed: entries.isEmpty ? null : _clearAll,
            icon: const Icon(Icons.delete_forever),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
          ? const Center(child: Text('暂无历史'))
          : ListView.separated(
        itemCount: entries.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (ctx, i) {
          final e = entries[i];
          final title = _titleOf(e);
          final results = (e['results'] as List?) ?? [];
          return Dismissible(
            key: ValueKey('hist_$i'),
            direction: DismissDirection.endToStart,
            background: Container(
              color: Theme.of(context).colorScheme.errorContainer,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onErrorContainer),
            ),
            confirmDismiss: (_) async {
              return await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('删除这条记录？'),
                  content: Text(title),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
                  ],
                ),
              );
            },
            onDismissed: (_) => _deleteAt(i),
            child: ListTile(
              title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('包含 ${results.length} 个网络'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('删除这条记录？'),
                      content: Text(title),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
                      ],
                    ),
                  );
                  if (ok == true) _deleteAt(i);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/* ------------------------------ 绘图（平顶台形） ------------------------------ */

double wifiChartContentWidth(double viewportWidth, int apCount) {
  final widthForSignals = apCount * 64.0;
  return widthForSignals > viewportWidth ? widthForSignals : viewportWidth;
}

double wifiChartHeight(double screenHeight, int apCount) {
  final extraSignals = (apCount - 6).clamp(0, 12);
  final desiredHeight = 280.0 + extraSignals * 12;
  final viewportLimit = screenHeight * 0.46;
  final limitedHeight = viewportLimit < 420.0 ? viewportLimit : 420.0;
  final maxHeight = limitedHeight < 240.0 ? 240.0 : limitedHeight;
  return desiredHeight.clamp(240.0, maxHeight).toDouble();
}

class WifiChart extends StatefulWidget {
  final List<AP> aps;
  final Brightness brightness;

  const WifiChart({
    super.key,
    required this.aps,
    required this.brightness,
  });

  @override
  State<WifiChart> createState() => _WifiChartState();
}

class _WifiChartState extends State<WifiChart> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth =
            wifiChartContentWidth(constraints.maxWidth, widget.aps.length);
        final canScroll = contentWidth > constraints.maxWidth;

        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: canScroll,
          scrollbarOrientation: ScrollbarOrientation.bottom,
          child: SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: contentWidth,
              height: constraints.maxHeight,
              child: CustomPaint(
                painter: WifiChartPainter(
                  aps: widget.aps,
                  brightness: widget.brightness,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class WifiChartPainter extends CustomPainter {
  final List<AP> aps;
  final Brightness brightness;
  WifiChartPainter({required this.aps, required this.brightness});

  static const int minRssi = -100;
  static const int maxRssi = -30;

  @override
  void paint(Canvas canvas, Size size) {
    final padding = const EdgeInsets.fromLTRB(72, 52, 12, 40);
    final chart = Rect.fromLTWH(
      padding.left,
      padding.top,
      size.width - padding.left - padding.right,
      size.height - padding.top - padding.bottom,
    );

    final textColor = brightness == Brightness.dark ? Colors.white : Colors.black87;
    final gridColor = (brightness == Brightness.dark ? Colors.white70 : Colors.black87).withValues(alpha: 0.22);
    final axisColor = gridColor.withValues(alpha: 0.55);

    // 水平网格
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5
      ..color = gridColor;
    const rows = 7;
    for (int i = 0; i <= rows; i++) {
      final y = chart.top + i * chart.height / rows;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), grid);
    }

    // 外框
    final axis = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = axisColor;
    canvas.drawRect(chart, axis);

    // 按信号实际带宽决定范围，给 1 信道左侧和最高信道右侧留出完整空间。
    final chartAps = aps.where((e) => e.channel > 0).toList();
    final occupied = chartAps.map((e) => e.channel).toSet().toList()..sort();
    int minCh, maxCh;
    if (occupied.isEmpty) {
      minCh = 1;
      maxCh = 165;
    } else {
      final minSignalChannel = chartAps
          .map<double>((ap) => ap.channel - ap.bandwidthMhz / 10)
          .reduce((a, b) => a < b ? a : b);
      final maxSignalChannel = chartAps
          .map<double>((ap) => ap.channel + ap.bandwidthMhz / 10)
          .reduce((a, b) => a > b ? a : b);
      minCh = (minSignalChannel - 1).floor();
      maxCh = (maxSignalChannel + 1).ceil();
      if (maxCh - minCh < 10) maxCh = minCh + 10;
    }

    double xOf(num ch) => chart.left + ((ch - minCh) / (maxCh - minCh)) * chart.width;
    double yOf(int rssi) {
      final rr = rssi.clamp(minRssi, maxRssi).toDouble();
      final t = (rr - minRssi) / (maxRssi - minRssi);
      return chart.bottom - t * chart.height;
    }

    // 刻度
    final tickStyle =
        TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.75));
    for (int r = -100; r <= -30; r += 10) {
      final y = yOf(r);
      final tick = _measure('$r dBm', tickStyle);
      tick.paint(
        canvas,
        Offset(chart.left - tick.width - 8, y - tick.height / 2),
      );
    }
    if (occupied.isNotEmpty) {
      var lastLabelRight = double.negativeInfinity;
      for (final ch in occupied) {
        final x = xOf(ch);
        final tick = _measure(
          '$ch',
          TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.75)),
        );
        final labelLeft = (x - tick.width / 2)
            .clamp(chart.left, chart.right - tick.width)
            .toDouble();
        if (labelLeft < lastLabelRight + 8) continue;
        canvas.drawLine(Offset(x, chart.bottom), Offset(x, chart.bottom + 4), axis);
        tick.paint(canvas, Offset(labelLeft, chart.bottom + 6));
        lastLabelRight = labelLeft + tick.width;
      }
    }

    // 调色板
    final palette = brightness == Brightness.dark
        ? [Colors.cyanAccent, Colors.orangeAccent, Colors.pinkAccent, Colors.lightGreenAccent, Colors.amberAccent, Colors.blueAccent, Colors.limeAccent, Colors.tealAccent]
        : [Colors.blue.shade800, Colors.red.shade700, Colors.green.shade700, Colors.purple.shade700, Colors.orange.shade800, Colors.indigo.shade800, Colors.teal.shade800, Colors.brown.shade700];

    // 平顶台形：左右斜边+平顶，脚落在底线
    final baseY = chart.bottom - 1;
    final placedLabels = <Rect>[];

    canvas.save();
    canvas.clipRect(chart);
    for (int i = 0; i < chartAps.length; i++) {
      final ap = chartAps[i];
      final color = palette[i % palette.length];

      final widthCh = (ap.bandwidthMhz / 5.0); // MHz -> 信道宽度
      final slopeCh = widthCh * 0.18;          // 斜边宽度（18%）
      final leftBase = ap.channel - widthCh / 2;
      final rightBase = ap.channel + widthCh / 2;
      final leftTop = leftBase + slopeCh;
      final rightTop = rightBase - slopeCh;

      final topY = yOf(ap.rssi);

      final path = Path()
        ..moveTo(xOf(leftBase), baseY)         // 左脚
        ..lineTo(xOf(leftTop), topY)           // 左斜边上升
        ..lineTo(xOf(rightTop), topY)          // 平顶
        ..lineTo(xOf(rightBase), baseY)        // 右斜边下降
        ..close();

      final bounds = Rect.fromLTRB(xOf(leftBase), topY, xOf(rightBase), baseY);
      final fill = Paint()
        ..style = PaintingStyle.fill
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.06)],
        ).createShader(bounds);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color;

      canvas.drawPath(path, fill);
      canvas.drawPath(path, stroke);
    }

    // 最后绘制标签，避免被后续信号图形覆盖。
    for (int i = 0; i < chartAps.length; i++) {
      final ap = chartAps[i];
      final color = palette[i % palette.length];
      final topY = yOf(ap.rssi);
      final label = ap.ssid.isEmpty ? ap.bssid : ap.ssid;
      final tp = _measure(label,
          TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
          maxWidth: 160);
      final cx = xOf(ap.channel.toDouble());
      final labelWidth = tp.width + 12;
      final labelHeight = tp.height + 6;
      final labelLeft = (cx - labelWidth / 2)
          .clamp(chart.left + 4, chart.right - labelWidth - 4)
          .toDouble();
      final minLabelTop = chart.top + 4;
      final maxLabelTop = chart.bottom - labelHeight - 4;
      final preferredTop = (topY - labelHeight - 8)
          .clamp(minLabelTop, maxLabelTop)
          .toDouble();
      final laneStep = labelHeight + 4;
      final maxLanes = (chart.height / laneStep).ceil();
      Rect? labelRect;
      for (int i = 0; i <= maxLanes * 2; i++) {
        final distance = ((i + 1) ~/ 2) * laneStep;
        final offset = i == 0 ? 0.0 : (i.isOdd ? distance : -distance);
        final candidateTop = (preferredTop + offset)
            .clamp(minLabelTop, maxLabelTop)
            .toDouble();
        final candidate =
            Rect.fromLTWH(labelLeft, candidateTop, labelWidth, labelHeight);
        if (placedLabels.every((placed) => !placed.inflate(2).overlaps(candidate))) {
          labelRect = candidate;
          placedLabels.add(candidate);
          break;
        }
      }
      if (labelRect == null) continue;
      final rect = RRect.fromRectAndRadius(
        labelRect,
        const Radius.circular(6),
      );
      final bg = Paint()..color = Colors.black.withValues(alpha: 0.45);
      canvas.drawRRect(rect, bg);
      tp.paint(canvas, Offset(rect.left + 6, rect.top + 3));
    }
    canvas.restore();

    _drawText(canvas, 'RSSI (dBm)', const Offset(20, 10),
        TextStyle(fontSize: 12, color: textColor));
    _drawText(canvas, '信道 (Channel)', Offset(chart.right - 110, chart.bottom + 22),
        TextStyle(fontSize: 12, color: textColor));
  }

  @override
  bool shouldRepaint(covariant WifiChartPainter old) =>
      old.aps != aps || old.brightness != brightness;

  TextPainter _measure(String s, TextStyle style, {double maxWidth = 200}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: 0, maxWidth: maxWidth);
    return tp;
  }

  void _drawText(Canvas canvas, String s, Offset p, TextStyle style) {
    final tp = _measure(s, style);
    tp.paint(canvas, p);
  }
}
