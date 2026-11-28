import 'package:flutter/material.dart';

import '../models/wifi_ap.dart';
import '../services/wifi_scanner_service.dart';

class HistoryTab extends StatefulWidget {
  final List<WifiAp> currentAps;
  final ValueChanged<HistoryEntry> onLoadSnapshot;
  final ThemeMode themeMode;
  final VoidCallback onCycleTheme;

  const HistoryTab({
    super.key,
    required this.currentAps,
    required this.onLoadSnapshot,
    required this.themeMode,
    required this.onCycleTheme,
  });

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final _storage = HistoryStorageService();
  final _remarkCtrl = TextEditingController();
  List<HistoryEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final list = await _storage.loadAll();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  Future<void> _saveCurrent() async {
    if (widget.currentAps.isEmpty) {
      _toast('当前暂无扫描结果可保存');
      return;
    }
    await _storage.appendSnapshot(
      aps: widget.currentAps,
      remark: _remarkCtrl.text,
    );
    _remarkCtrl.clear();
    await _reload();
    _toast('已保存当前快照（${widget.currentAps.length} 个网络）');
  }

  Future<void> _deleteEntry(HistoryEntry entry) async {
    final updated = _entries.where((e) => e.id != entry.id).toList();
    await _storage.saveAll(updated);
    if (!mounted) return;
    setState(() => _entries = updated);
    _toast('已删除记录');
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空所有历史记录？'),
        content: const Text('此操作将删除本地 wifi_scans.json 中的全部记录，且不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _storage.saveAll([]);
    if (!mounted) return;
    setState(() => _entries = []);
    _toast('已清空全部历史记录');
  }

  Future<void> _exportDownloads() async {
    try {
      final path = await _storage.exportToDownloads();
      _toast('已导出：$path');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  Future<void> _shareJson() async {
    final err = await _storage.shareJsonFile();
    if (err != null) _toast(err);
  }

  Future<void> _openJson() async {
    final err = await _storage.openJsonFile();
    if (err != null) _toast(err);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _formatTime(DateTime dt) {
    final l = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}:${two(l.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        // 保存当前扫描卡片
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bookmark_add_outlined, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    const Text(
                      '保存当前扫描快照',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    Text(
                      '${widget.currentAps.length} 个网络',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _remarkCtrl,
                        decoration: const InputDecoration(
                          hintText: '备注位置或场景（例如：客厅路由器旁）',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: widget.currentAps.isEmpty ? null : _saveCurrent,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: const Text('保存'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: Icon(
                        switch (widget.themeMode) {
                          ThemeMode.system => Icons.brightness_auto_rounded,
                          ThemeMode.light => Icons.light_mode_rounded,
                          ThemeMode.dark => Icons.dark_mode_rounded,
                        },
                        size: 16,
                      ),
                      label: Text(
                        switch (widget.themeMode) {
                          ThemeMode.system => '主题：跟随系统',
                          ThemeMode.light => '主题：浅色',
                          ThemeMode.dark => '主题：暖阳深色',
                        },
                      ),
                      onPressed: widget.onCycleTheme,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('导出 JSON'),
                      onPressed: _entries.isEmpty ? null : _exportDownloads,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.share_rounded, size: 16),
                      label: const Text('分享'),
                      onPressed: _entries.isEmpty ? null : _shareJson,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('打开文件'),
                      onPressed: _entries.isEmpty ? null : _openJson,
                    ),
                    if (_entries.isNotEmpty)
                      ActionChip(
                        avatar: Icon(Icons.delete_sweep_outlined,
                            size: 16, color: scheme.error),
                        label: Text('清空', style: TextStyle(color: scheme.error)),
                        onPressed: _clearAll,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        if (_loading)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_entries.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              child: Column(
                children: [
                  Icon(Icons.history_toggle_off_rounded,
                      size: 42, color: scheme.onSurfaceVariant),
                  const SizedBox(height: 10),
                  const Text(
                    '还没有历史快照',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '扫描 Wi-Fi 后点击上方“保存”，即可归档并随时回看频谱',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          )
        else
          ..._entries.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Dismissible(
                key: ValueKey(entry.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Icon(Icons.delete_outline_rounded,
                      color: scheme.onErrorContainer),
                ),
                onDismissed: (_) => _deleteEntry(entry),
                child: Card(
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${entry.results.length}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.onPrimaryContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    title: Text(
                      entry.remark.isEmpty ? '未命名快照' : entry.remark,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${_formatTime(entry.timestamp)} · ${entry.results.length} 个网络',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '载入到频谱图查看',
                          icon: Icon(Icons.auto_graph_rounded,
                              color: scheme.primary),
                          onPressed: () => widget.onLoadSnapshot(entry),
                        ),
                        IconButton(
                          tooltip: '删除',
                          icon: Icon(Icons.delete_outline_rounded,
                              color: scheme.onSurfaceVariant),
                          onPressed: () => _deleteEntry(entry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}
