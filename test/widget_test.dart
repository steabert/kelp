// Smoke test: the app builds and shows the queue page.
//
// Note: the app tries to reach the MPD server configured in lib/main.dart,
// so we pump long enough for the connection attempt to resolve (it shows an
// error message if no MPD server is reachable, which is fine for this test).

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:kelp/main.dart';

void main() {
  testWidgets('shows the queue page with its app bar', (WidgetTester tester) async {
    await tester.pumpWidget(const Kelp());

    // Top tab navigation with both destinations, queue page shown initially.
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget); // tab label
    expect(find.text('Albums'), findsOneWidget); // tab label

    // Let the MPD connection attempt settle so no timer is left pending.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  });
}
