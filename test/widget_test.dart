import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wifi_analyzer/main.dart';

void main() {
  testWidgets('home app bar keeps actions without a title', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(appBar.title, isNull);
    expect(find.byTooltip('历史'), findsOneWidget);
    expect(
      scaffold.resizeToAvoidBottomInset,
      isFalse,
      reason: 'opening the keyboard must not compress the fixed-height chart',
    );
  });

  test('chart grows only when signals need more horizontal room', () {
    expect(wifiChartContentWidth(400, 3), 400);
    expect(wifiChartContentWidth(400, 10), 640);
  });

  test('dense charts grow vertically without exceeding their height limit', () {
    expect(wifiChartHeight(800, 3), 280);
    expect(wifiChartHeight(800, 12), 352);
    expect(wifiChartHeight(1200, 100), 420);
  });

  testWidgets('dense chart expands and can be dragged horizontally', (
    WidgetTester tester,
  ) async {
    final aps = List.generate(
      12,
      (index) => AP(
        ssid: 'Network $index',
        bssid: '00:00:00:00:00:${index.toString().padLeft(2, '0')}',
        rssi: -30,
        frequency: 2412 + index * 5,
        channel: index + 1,
        bandwidthMhz: 20,
        standard: '802.11ax',
        capabilities: '',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: WifiChart(aps: aps, brightness: Brightness.light),
          ),
        ),
      ),
    );

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, 368);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-200, 0),
    );
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, greaterThan(0));
    expect(
      tester.takeException(),
      isNull,
      reason: 'strong-signal labels must stay inside the chart canvas',
    );
  });
}
