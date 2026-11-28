import 'dart:convert';
import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../models/wifi_ap.dart';

class DeviceWifiCapabilities {
  final int sdkInt;
  final String release;
  final bool isWifiEnabled;
  final bool isLocationEnabled;
  final bool is5GHzSupported;
  final bool is6GHzSupported;
  final bool isWifi6Supported;
  final bool isWifi7Supported;

  const DeviceWifiCapabilities({
    required this.sdkInt,
    required this.release,
    required this.isWifiEnabled,
    required this.isLocationEnabled,
    required this.is5GHzSupported,
    required this.is6GHzSupported,
    required this.isWifi6Supported,
    required this.isWifi7Supported,
  });

  factory DeviceWifiCapabilities.fromMap(Map<dynamic, dynamic> map) {
    return DeviceWifiCapabilities(
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 33,
      release: (map['release'] as String?) ?? '13+',
      isWifiEnabled: map['isWifiEnabled'] == true,
      isLocationEnabled: map['isLocationEnabled'] == true,
      is5GHzSupported: map['is5GHzSupported'] == true,
      is6GHzSupported: map['is6GHzSupported'] == true,
      isWifi6Supported: map['isWifi6Supported'] == true,
      isWifi7Supported: map['isWifi7Supported'] == true,
    );
  }
}

enum ScanFailureType {
  none,
  permissionDenied,
  permissionPermanentlyDenied,
  wifiDisabled,
  locationDisabled,
  unsupportedPlatform,
  unknown,
}

class ScanOutcome {
  final List<WifiAp> aps;
  final bool updated;
  final bool throttled;
  final ScanFailureType failureType;
  final String? errorMessage;

  const ScanOutcome({
    required this.aps,
    this.updated = false,
    this.throttled = false,
    this.failureType = ScanFailureType.none,
    this.errorMessage,
  });

  bool get isSuccess => failureType == ScanFailureType.none;
}

class WifiScannerService {
  static const _channel = MethodChannel('wifi_std');

  Future<DeviceWifiCapabilities?> getSystemInfo() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('getSystemInfo');
      if (raw == null) return null;
      return DeviceWifiCapabilities.fromMap(raw);
    } catch (e) {
      debugPrint('getSystemInfo error: $e');
      return null;
    }
  }

  /// Android 13-16 权限检查与申请：
  /// `WifiManager.getScanResults()` 需要 `ACCESS_FINE_LOCATION`，同时申请 `NEARBY_WIFI_DEVICES`。
  Future<ScanFailureType> ensurePermissions() async {
    if (!Platform.isAndroid) return ScanFailureType.unsupportedPlatform;

    final statuses = await [
      Permission.locationWhenInUse,
      Permission.nearbyWifiDevices,
    ].request();

    final locStatus = statuses[Permission.locationWhenInUse];
    if (locStatus == null || !locStatus.isGranted) {
      if (locStatus?.isPermanentlyDenied == true) {
        return ScanFailureType.permissionPermanentlyDenied;
      }
      return ScanFailureType.permissionDenied;
    }

    return ScanFailureType.none;
  }

  Future<ScanOutcome> scan({bool cachedOnly = false}) async {
    if (!Platform.isAndroid) {
      return const ScanOutcome(
        aps: [],
        failureType: ScanFailureType.unsupportedPlatform,
        errorMessage: '当前平台不支持原生 Wi-Fi 频谱扫描，请在 Android 13+ 设备上运行。',
      );
    }

    final permResult = await ensurePermissions();
    if (permResult != ScanFailureType.none) {
      return ScanOutcome(
        aps: const [],
        failureType: permResult,
        errorMessage: permResult == ScanFailureType.permissionPermanentlyDenied
            ? '定位权限已被永久拒绝，请前往系统设置开启精确定位权限。'
            : '需要精确定位与附近 Wi-Fi 权限才能扫描周围网络。',
      );
    }

    try {
      final method = cachedOnly ? 'getCachedScanResults' : 'scanWifi';
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(method);
      if (raw == null) {
        return const ScanOutcome(
          aps: [],
          failureType: ScanFailureType.unknown,
          errorMessage: '未收到系统扫描数据。',
        );
      }

      final updated = raw['updated'] == true;
      final throttled = raw['throttled'] == true;
      final listRaw = (raw['results'] as List<dynamic>?) ?? const [];

      final aps = listRaw
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => WifiAp.fromNativeMap(Map<String, dynamic>.from(e)))
          .where((ap) => ap.bssid.isNotEmpty)
          .toList()
        ..sort((a, b) => b.rssi.compareTo(a.rssi));

      return ScanOutcome(
        aps: aps,
        updated: updated,
        throttled: throttled,
      );
    } on PlatformException catch (e) {
      final failure = switch (e.code) {
        'PERMISSION_DENIED' => ScanFailureType.permissionDenied,
        'WIFI_DISABLED' => ScanFailureType.wifiDisabled,
        'LOCATION_DISABLED' => ScanFailureType.locationDisabled,
        _ => ScanFailureType.unknown,
      };
      return ScanOutcome(
        aps: const [],
        failureType: failure,
        errorMessage: e.message ?? '扫描失败（${e.code}）',
      );
    } catch (e) {
      return ScanOutcome(
        aps: const [],
        failureType: ScanFailureType.unknown,
        errorMessage: '扫描异常：$e',
      );
    }
  }
}

class HistoryEntry {
  final String id;
  final DateTime timestamp;
  final String remark;
  final List<WifiAp> results;

  const HistoryEntry({
    required this.id,
    required this.timestamp,
    required this.remark,
    required this.results,
  });

  factory HistoryEntry.fromJson(Map<String, dynamic> json, int fallbackIndex) {
    final tsStr = (json['timestamp'] as String?) ?? '';
    final ts = DateTime.tryParse(tsStr) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final resultsRaw = (json['results'] as List<dynamic>?) ?? const [];
    final aps = resultsRaw
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => WifiAp.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return HistoryEntry(
      id: (json['id'] as String?) ?? '${tsStr}_$fallbackIndex',
      timestamp: ts,
      remark: (json['remark'] as String?) ?? '',
      results: aps,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'remark': remark,
        'count': results.length,
        'results': results.map((e) => e.toJson()).toList(),
      };
}

class HistoryStorageService {
  Future<File> _jsonFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/wifi_scans.json');
  }

  Future<List<HistoryEntry>> loadAll() async {
    final file = await _jsonFile();
    if (!await file.exists()) return [];
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final list = <HistoryEntry>[];
      for (int i = 0; i < decoded.length; i++) {
        final item = decoded[i];
        if (item is Map<dynamic, dynamic>) {
          list.add(HistoryEntry.fromJson(Map<String, dynamic>.from(item), i));
        }
      }
      return list;
    } catch (e) {
      debugPrint('HistoryStorageService.loadAll error: $e');
      return [];
    }
  }

  Future<File> saveAll(List<HistoryEntry> entries) async {
    final file = await _jsonFile();
    final jsonStr = const JsonEncoder.withIndent('  ')
        .convert(entries.map((e) => e.toJson()).toList());
    await file.writeAsString(jsonStr, flush: true);
    return file;
  }

  Future<File> appendSnapshot({
    required List<WifiAp> aps,
    required String remark,
  }) async {
    final all = await loadAll();
    final now = DateTime.now();
    all.insert(
      0,
      HistoryEntry(
        id: now.microsecondsSinceEpoch.toString(),
        timestamp: now,
        remark: remark.trim(),
        results: aps,
      ),
    );
    return saveAll(all);
  }

  Future<String?> openJsonFile() async {
    final file = await _jsonFile();
    if (!await file.exists()) return '尚未保存任何 JSON 记录。';
    final res = await OpenFilex.open(file.path, type: 'application/json');
    if (res.type != ResultType.done) {
      return '无法直接打开，文件路径：${file.path}';
    }
    return null;
  }

  Future<String?> shareJsonFile() async {
    final file = await _jsonFile();
    if (!await file.exists()) return '尚未保存任何 JSON 记录。';
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: 'Wi-Fi Analyzer 扫描记录（JSON）',
      ),
    );
    return null;
  }

  Future<String> exportToDownloads() async {
    final file = await _jsonFile();
    if (!await file.exists()) {
      throw StateError('尚未保存任何 JSON 记录。');
    }
    final bytes = await file.readAsBytes();
    final savedPath = await FileSaver.instance.saveFile(
      name: 'wifi_scans',
      bytes: bytes,
      fileExtension: 'json',
      mimeType: MimeType.json,
    );
    return savedPath;
  }
}
