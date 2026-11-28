import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wifi_analyzer/main.dart';
import 'package:wifi_analyzer/models/wifi_ap.dart';
import 'package:wifi_analyzer/widgets/smooth_spectrum_chart.dart';

void main() {
  group('Wi-Fi standard & RF math', () {
    test('determineWifiStandard maps Android ScanResult constants accurately', () {
      expect(
        determineWifiStandard(code: 8, capabilities: '', freqMhz: 5180, bandwidthMhz: 160),
        '802.11be',
      );
      // 7 是 WIFI_STANDARD_11AD，不是 802.11be
      expect(
        determineWifiStandard(code: 7, capabilities: '', freqMhz: 60480, bandwidthMhz: 20),
        '802.11ad',
      );
      expect(
        determineWifiStandard(code: 6, capabilities: '', freqMhz: 5975, bandwidthMhz: 160),
        '802.11ax',
      );
      expect(
        determineWifiStandard(code: 5, capabilities: '', freqMhz: 5180, bandwidthMhz: 80),
        '802.11ac',
      );
      expect(
        determineWifiStandard(code: 4, capabilities: '', freqMhz: 2437, bandwidthMhz: 40),
        '802.11n',
      );
      expect(
        determineWifiStandard(code: 1, capabilities: '', freqMhz: 2412, bandwidthMhz: 20),
        '802.11b/g',
      );
    });

    test('determineWifiStandard avoids substring false positives in capabilities', () {
      // "AUTH" 包含 "HT" 子串，不应被误判为 802.11n
      expect(
        determineWifiStandard(
          code: 0,
          capabilities: '[WPA2-AUTH-CCMP][ESS]',
          freqMhz: 2412,
          bandwidthMhz: 20,
        ),
        '802.11b/g',
      );
      expect(
        determineWifiStandard(
          code: 0,
          capabilities: '[WPA3-SAE][HE][ESS]',
          freqMhz: 5180,
          bandwidthMhz: 80,
        ),
        '802.11ax',
      );
    });

    test('freqToChannel supports 2.4G, 5G, and 6G (including ch 2 @ 5935 MHz)', () {
      expect(freqToChannel(2412), 1);
      expect(freqToChannel(2437), 6);
      expect(freqToChannel(2484), 14);
      expect(freqToChannel(5180), 36);
      expect(freqToChannel(5745), 149);
      expect(freqToChannel(5935), 2);
      expect(freqToChannel(5955), 1);
      expect(freqToChannel(6115), 33);
    });

    test('WifiAp computes centerChannel from centerFreq0 for wide channels', () {
      final ap = WifiAp.fromNativeMap({
        'ssid': 'Home-5G',
        'bssid': 'aa:bb:cc:dd:ee:ff',
        'rssi': -52,
        'frequency': 5180, // primary ch 36
        'channelWidthCode': 2, // 80 MHz
        'centerFreq0': 5210, // center ch 42
        'wifiStandardCode': 8, // 802.11be
        'securityTypes': ['WPA3-SAE'],
      });
      expect(ap.channel, 36);
      expect(ap.centerChannel, 42.0);
      expect(ap.bandwidthMhz, 80);
      expect(ap.standard, '802.11be');
      expect(ap.generationLabel, 'Wi-Fi 7');
      expect(ap.primarySecurityLabel, 'WPA3');
    });

    test('recommendBestChannel picks least congested 2.4 GHz channel', () {
      final aps = [
        WifiAp.fromNativeMap({
          'ssid': 'A',
          'bssid': '00:00:00:00:00:01',
          'rssi': -45,
          'frequency': 2412, // ch 1
          'channelWidthCode': 0,
        }),
        WifiAp.fromNativeMap({
          'ssid': 'B',
          'bssid': '00:00:00:00:00:02',
          'rssi': -48,
          'frequency': 2437, // ch 6
          'channelWidthCode': 0,
        }),
      ];
      expect(recommendBestChannel(aps, WifiBand.b24), 11);
    });
  });

  group('Widget tests', () {
    testWidgets('SmoothSpectrumChart renders cleanly with sample APs', (tester) async {
      final aps = [
        WifiAp.fromNativeMap({
          'ssid': 'Sakura-5G',
          'bssid': '11:22:33:44:55:66',
          'rssi': -50,
          'frequency': 5180,
          'channelWidthCode': 2,
          'centerFreq0': 5210,
          'wifiStandardCode': 6,
        }),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 240,
              child: SmoothSpectrumChart(
                aps: aps,
                band: null,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(SmoothSpectrumChart), findsOneWidget);
    });

    testWidgets('MyApp builds modern Material 3 HomeShell', (tester) async {
      await tester.pumpWidget(const MyApp());
      await tester.pump();
      expect(find.text('全部(0)'), findsOneWidget);
      expect(find.text('频谱'), findsOneWidget);
      expect(find.text('网络'), findsOneWidget);
      expect(find.text('记录'), findsOneWidget);
    });
  });
}
