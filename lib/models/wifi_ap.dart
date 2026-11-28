import 'dart:math' as math;

enum WifiBand {
  b24('2.4 GHz', '2.4G'),
  b5('5 GHz', '5G'),
  b6('6 GHz', '6G');

  final String label;
  final String shortLabel;
  const WifiBand(this.label, this.shortLabel);
}

enum BandFilter {
  all('全部'),
  b24('2.4G'),
  b5('5G'),
  b6('6G');

  final String label;
  const BandFilter(this.label);

  bool matches(int freqMhz) {
    switch (this) {
      case BandFilter.all:
        return true;
      case BandFilter.b24:
        return detectBand(freqMhz) == WifiBand.b24;
      case BandFilter.b5:
        return detectBand(freqMhz) == WifiBand.b5;
      case BandFilter.b6:
        return detectBand(freqMhz) == WifiBand.b6;
    }
  }
}

enum ApSortMode {
  rssi('信号强度'),
  channel('信道'),
  bandwidth('带宽'),
  ssid('名称');

  final String label;
  const ApSortMode(this.label);
}

/// 根据中心/主频率（MHz）识别所属频段。
WifiBand? detectBand(int freqMhz) {
  if (freqMhz >= 2400 && freqMhz <= 2500) return WifiBand.b24;
  if (freqMhz >= 4900 && freqMhz < 5925) return WifiBand.b5;
  if (freqMhz >= 5925 && freqMhz <= 7125) return WifiBand.b6;
  return null;
}

/// 频率（MHz）-> IEEE 802.11 信道号。
/// 支持 2.4 GHz (ch 1-14)、5 GHz (ch 32-177)、6 GHz (ch 2 @ 5935 MHz, ch 1-233 @ 5955-7115 MHz)。
int freqToChannel(int freqMhz) {
  if (freqMhz == 2484) return 14;
  if (freqMhz >= 2412 && freqMhz <= 2472) {
    return ((freqMhz - 2412) ~/ 5) + 1;
  }
  if (freqMhz >= 5000 && freqMhz <= 5895) {
    return (freqMhz - 5000) ~/ 5;
  }
  if (freqMhz == 5935) return 2; // 6 GHz 特殊信道 2
  if (freqMhz >= 5955 && freqMhz <= 7115) {
    return ((freqMhz - 5950) ~/ 5);
  }
  return -1;
}

/// 将任意频率（包括 40/80/160/320 MHz 的 centerFreq0）转换为连续信道坐标，便于精确绘制频谱曲线。
double freqToContinuousChannel(int freqMhz, WifiBand band) {
  switch (band) {
    case WifiBand.b24:
      if (freqMhz == 2484) return 14.0;
      return (freqMhz - 2412) / 5.0 + 1.0;
    case WifiBand.b5:
      return (freqMhz - 5000) / 5.0;
    case WifiBand.b6:
      if (freqMhz == 5935) return 2.0;
      return (freqMhz - 5950) / 5.0;
  }
}

/// Android `ScanResult.CHANNEL_WIDTH_*` 常量转带宽（MHz）。
int channelWidthCodeToMhz(int? code) {
  switch (code) {
    case 5:
      return 320; // CHANNEL_WIDTH_320MHZ (API 33+)
    case 4:
      return 160; // CHANNEL_WIDTH_80MHZ_PLUS_MHZ (80+80)
    case 3:
      return 160; // CHANNEL_WIDTH_160MHZ
    case 2:
      return 80; // CHANNEL_WIDTH_80MHZ
    case 1:
      return 40; // CHANNEL_WIDTH_40MHZ
    case 0:
      return 20; // CHANNEL_WIDTH_20MHZ
    default:
      return 20;
  }
}

final _reEht = RegExp(r'\bEHT\b');
final _reHe = RegExp(r'\bHE\b');
final _reVht = RegExp(r'\bVHT\b');
final _reHt = RegExp(r'\bHT\b');

/// 三层 Wi-Fi 标准判定（修复原代码将 code=7 误判为 802.11be 的缺陷：7 是 802.11ad，8 才是 802.11be）。
String determineWifiStandard({
  required int? code,
  required String capabilities,
  required int freqMhz,
  required int bandwidthMhz,
}) {
  // 第一层：Android ScanResult.WIFI_STANDARD_* 官方常量（API 30-36）
  switch (code) {
    case 8:
      return '802.11be'; // WIFI_STANDARD_11BE (Wi-Fi 7)
    case 7:
      return '802.11ad'; // WIFI_STANDARD_11AD (60 GHz WiGig)
    case 6:
      return '802.11ax'; // WIFI_STANDARD_11AX (Wi-Fi 6 / 6E)
    case 5:
      return '802.11ac'; // WIFI_STANDARD_11AC (Wi-Fi 5)
    case 4:
      return '802.11n'; // WIFI_STANDARD_11N (Wi-Fi 4)
    case 1:
      return (freqMhz < 2500) ? '802.11b/g' : '802.11a'; // WIFI_STANDARD_LEGACY
  }

  // 第二层：仅当系统返回 UNKNOWN(0) 或缺失时，使用词边界匹配 capabilities
  final caps = capabilities.toUpperCase();
  if (_reEht.hasMatch(caps)) return '802.11be';
  if (_reHe.hasMatch(caps)) return '802.11ax';
  if (_reVht.hasMatch(caps)) return '802.11ac';
  if (_reHt.hasMatch(caps)) return '802.11n';

  // 第三层：频段与带宽兜底推断
  if (freqMhz >= 5925) return bandwidthMhz >= 320 ? '802.11be' : '802.11ax';
  if (bandwidthMhz >= 320) return '802.11be';
  if (bandwidthMhz >= 160) return '802.11ac/ax';
  if (bandwidthMhz >= 80) return '802.11ac/ax';
  if (bandwidthMhz == 40) return '802.11n';
  return (freqMhz < 2500) ? '802.11b/g' : '802.11a';
}

/// 将 802.11 标准转换为现代世代短标签（Wi-Fi 7 / 6E / 6 / 5 / 4 / Legacy）。
String wifiGenerationBadge(String standard, int freqMhz) {
  switch (standard) {
    case '802.11be':
      return 'Wi-Fi 7';
    case '802.11ax':
      return freqMhz >= 5925 ? 'Wi-Fi 6E' : 'Wi-Fi 6';
    case '802.11ac':
      return 'Wi-Fi 5';
    case '802.11n':
      return 'Wi-Fi 4';
    case '802.11ad':
      return 'WiGig';
    default:
      if (standard.contains('be')) return 'Wi-Fi 7';
      if (standard.contains('ax')) {
        return freqMhz >= 5925 ? 'Wi-Fi 6E' : 'Wi-Fi 6';
      }
      if (standard.contains('ac')) return 'Wi-Fi 5';
      return 'Legacy';
  }
}

/// 信号强度文字评估
String signalQualityLabel(int rssi) {
  if (rssi >= -55) return '极佳';
  if (rssi >= -67) return '良好';
  if (rssi >= -78) return '一般';
  return '较弱';
}

/// 将 RSSI (-100 ~ -30 dBm) 归一化到 0.0 ~ 1.0
double signalNormalized(int rssi) {
  return ((rssi.clamp(-100, -30) + 100) / 70.0).clamp(0.0, 1.0);
}

class WifiAp {
  final String ssid;
  final String bssid;
  final int rssi;
  final int frequency;
  final int channel;
  final double centerChannel;
  final double? secondaryCenterChannel;
  final int bandwidthMhz;
  final bool is80Plus80;
  final String standard;
  final String capabilities;
  final List<String> securityTypes;

  // Android 13+ 原生系统字段
  final int? wifiStandardCode;
  final String? wifiStandardRaw;
  final int? channelWidthCode;
  final String? channelWidthRaw;
  final int? centerFreq0;
  final int? centerFreq1;
  final String? apMldMacAddress;
  final int? apMloLinkId;
  final bool is80211mcResponder;
  final bool isPasspointNetwork;
  final int? timestampMicros;

  const WifiAp({
    required this.ssid,
    required this.bssid,
    required this.rssi,
    required this.frequency,
    required this.channel,
    required this.centerChannel,
    this.secondaryCenterChannel,
    required this.bandwidthMhz,
    this.is80Plus80 = false,
    required this.standard,
    required this.capabilities,
    this.securityTypes = const [],
    this.wifiStandardCode,
    this.wifiStandardRaw,
    this.channelWidthCode,
    this.channelWidthRaw,
    this.centerFreq0,
    this.centerFreq1,
    this.apMldMacAddress,
    this.apMloLinkId,
    this.is80211mcResponder = false,
    this.isPasspointNetwork = false,
    this.timestampMicros,
  });

  WifiBand? get band => detectBand(frequency);

  String get displaySsid => ssid.isEmpty ? '<隐藏网络>' : ssid;

  String get generationLabel => wifiGenerationBadge(standard, frequency);

  String get bandwidthLabel => is80Plus80 ? '80+80 MHz' : '$bandwidthMhz MHz';

  String get primarySecurityLabel {
    if (securityTypes.isNotEmpty) {
      if (securityTypes.contains('WPA3-SAE')) return 'WPA3';
      if (securityTypes.contains('WPA3-Enterprise') ||
          securityTypes.contains('WPA3-Enterprise 192-bit')) {
        return 'WPA3-EAP';
      }
      if (securityTypes.contains('OWE')) return 'OWE';
      if (securityTypes.contains('WPA/WPA2-PSK')) return 'WPA2';
      if (securityTypes.contains('WPA/WPA2-EAP')) return 'WPA2-EAP';
      return securityTypes.first;
    }
    final upper = capabilities.toUpperCase();
    if (upper.contains('SAE')) return 'WPA3';
    if (upper.contains('WPA2')) return 'WPA2';
    if (upper.contains('WPA')) return 'WPA';
    if (upper.contains('WEP')) return 'WEP';
    return 'Open';
  }

  factory WifiAp.fromNativeMap(Map<String, dynamic> map) {
    final freq = (map['frequency'] as num?)?.toInt() ?? 0;
    final primaryCh = freqToChannel(freq);
    final band = detectBand(freq);
    final cwCode = (map['channelWidthCode'] as num?)?.toInt();
    final bw = channelWidthCodeToMhz(cwCode);
    final is80Plus80 = cwCode == 4;
    final cf0 = (map['centerFreq0'] as num?)?.toInt();
    final cf1 = (map['centerFreq1'] as num?)?.toInt();

    double resolvedCenterCh = primaryCh.toDouble();
    if (band != null) {
      if (bw > 20 && cf0 != null && cf0 > 0) {
        resolvedCenterCh = freqToContinuousChannel(cf0, band);
      } else if (freq > 0) {
        resolvedCenterCh = freqToContinuousChannel(freq, band);
      }
    }

    double? secondaryCh;
    if (is80Plus80 && band != null && cf1 != null && cf1 > 0) {
      secondaryCh = freqToContinuousChannel(cf1, band);
    }

    final stdCode = (map['wifiStandardCode'] as num?)?.toInt();
    final caps = (map['capabilities'] as String?) ?? '';
    final std = determineWifiStandard(
      code: stdCode,
      capabilities: caps,
      freqMhz: freq,
      bandwidthMhz: bw,
    );

    final secRaw = map['securityTypes'];
    final secList = secRaw is List
        ? secRaw.map((e) => e.toString()).toList()
        : <String>[];

    final mloLinkIdRaw = (map['apMloLinkId'] as num?)?.toInt();

    return WifiAp(
      ssid: (map['ssid'] as String?) ?? '',
      bssid: (map['bssid'] as String?) ?? '',
      rssi: (map['rssi'] as num?)?.toInt() ?? -100,
      frequency: freq,
      channel: primaryCh,
      centerChannel: resolvedCenterCh,
      secondaryCenterChannel: secondaryCh,
      bandwidthMhz: bw,
      is80Plus80: is80Plus80,
      standard: std,
      capabilities: caps,
      securityTypes: secList,
      wifiStandardCode: stdCode,
      wifiStandardRaw: map['wifiStandardRaw'] as String?,
      channelWidthCode: cwCode,
      channelWidthRaw: map['channelWidthRaw'] as String?,
      centerFreq0: cf0,
      centerFreq1: cf1,
      apMldMacAddress: map['apMldMacAddress'] as String?,
      apMloLinkId: (mloLinkIdRaw != null && mloLinkIdRaw >= 0) ? mloLinkIdRaw : null,
      is80211mcResponder: map['is80211mcResponder'] == true,
      isPasspointNetwork: map['isPasspointNetwork'] == true,
      timestampMicros: (map['timestamp'] as num?)?.toInt(),
    );
  }

  factory WifiAp.fromJson(Map<String, dynamic> json) {
    final freq = (json['frequency_mhz'] as num?)?.toInt() ?? 0;
    final ch = (json['channel'] as num?)?.toInt() ?? freqToChannel(freq);
    final bw = (json['bandwidth_mhz'] as num?)?.toInt() ?? 20;
    final band = detectBand(freq);
    final cf0 = (json['centerFreq0'] as num?)?.toInt();
    final cf1 = (json['centerFreq1'] as num?)?.toInt();
    final is80Plus80 = json['channelWidthRaw'] == 'CHANNEL_WIDTH_80MHZ_PLUS_MHZ';

    double resolvedCenterCh = ch.toDouble();
    if (band != null && bw > 20 && cf0 != null && cf0 > 0) {
      resolvedCenterCh = freqToContinuousChannel(cf0, band);
    }
    double? secondaryCh;
    if (is80Plus80 && band != null && cf1 != null && cf1 > 0) {
      secondaryCh = freqToContinuousChannel(cf1, band);
    }

    final secRaw = json['securityTypes'];
    return WifiAp(
      ssid: (json['ssid'] as String?) ?? '',
      bssid: (json['bssid'] as String?) ?? '',
      rssi: (json['rssi'] as num?)?.toInt() ?? -100,
      frequency: freq,
      channel: ch,
      centerChannel: resolvedCenterCh,
      secondaryCenterChannel: secondaryCh,
      bandwidthMhz: bw,
      is80Plus80: is80Plus80,
      standard: (json['standard'] as String?) ?? '802.11a/b/g',
      capabilities: (json['capabilities'] as String?) ?? '',
      securityTypes: secRaw is List ? secRaw.map((e) => e.toString()).toList() : const [],
      wifiStandardCode: (json['wifiStandardCode'] as num?)?.toInt(),
      wifiStandardRaw: json['wifiStandardRaw'] as String?,
      channelWidthCode: (json['channelWidthCode'] as num?)?.toInt(),
      channelWidthRaw: json['channelWidthRaw'] as String?,
      centerFreq0: cf0,
      centerFreq1: cf1,
      apMldMacAddress: json['apMldMacAddress'] as String?,
      apMloLinkId: (json['apMloLinkId'] as num?)?.toInt(),
      is80211mcResponder: json['is80211mcResponder'] == true,
      isPasspointNetwork: json['isPasspointNetwork'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'ssid': ssid,
        'bssid': bssid,
        'rssi': rssi,
        'frequency_mhz': frequency,
        'channel': channel,
        'center_channel': centerChannel,
        'bandwidth_mhz': bandwidthMhz,
        'standard': standard,
        'generation': generationLabel,
        'securityTypes': securityTypes,
        'capabilities': capabilities,
        'wifiStandardCode': wifiStandardCode,
        'wifiStandardRaw': wifiStandardRaw,
        'channelWidthCode': channelWidthCode,
        'channelWidthRaw': channelWidthRaw,
        'centerFreq0': centerFreq0,
        'centerFreq1': centerFreq1,
        if (apMldMacAddress != null) 'apMldMacAddress': apMldMacAddress,
        if (apMloLinkId != null) 'apMloLinkId': apMloLinkId,
        if (is80211mcResponder) 'is80211mcResponder': true,
        if (isPasspointNetwork) 'isPasspointNetwork': true,
      };
}

/// 推荐指定频段中干扰最小的候选信道。
int? recommendBestChannel(List<WifiAp> aps, WifiBand band) {
  final bandAps = aps.where((ap) => ap.band == band && ap.channel > 0).toList();
  final candidates = switch (band) {
    WifiBand.b24 => const [1, 6, 11],
    WifiBand.b5 => const [36, 40, 44, 48, 149, 153, 157, 161, 165],
    WifiBand.b6 => const [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165],
  };

  if (bandAps.isEmpty) return candidates.first;

  int bestCh = candidates.first;
  double bestScore = double.infinity;

  for (final cand in candidates) {
    double interference = 0;
    for (final ap in bandAps) {
      final halfWidthCh = (ap.is80Plus80 ? 80 : ap.bandwidthMhz) / 10.0;
      final dist = (cand - ap.centerChannel).abs();
      final overlap = (halfWidthCh + 2.0 - dist);
      if (overlap > 0) {
        final powerWeight = math.pow(10, (ap.rssi + 100) / 25.0).toDouble();
        interference += (overlap / (halfWidthCh + 2.0)) * powerWeight;
      }
    }
    if (interference < bestScore) {
      bestScore = interference;
      bestCh = cand;
    }
  }
  return bestCh;
}
