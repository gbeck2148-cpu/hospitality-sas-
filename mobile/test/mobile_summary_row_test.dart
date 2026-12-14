import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/ui/mobile_summary_row.dart';

void main() {
  testWidgets('summary rows fit narrow widths without horizontal overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(12),
            child: MobileSummaryRow(
              label: 'Long identifier label',
              value: Text(
                'A value that wraps onto multiple lines on small screens',
              ),
            ),
          ),
        ),
      ),
    );

    final label = tester.getTopLeft(find.text('Long identifier label'));
    final value = tester.getTopLeft(
      find.text('A value that wraps onto multiple lines on small screens'),
    );
    expect(value.dy, greaterThan(label.dy));
    expect(
      find.text('A value that wraps onto multiple lines on small screens'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary rows remain side by side when space allows', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(12),
            child: MobileSummaryRow(
              label: 'Status',
              value: SelectableText('Confirmed'),
            ),
          ),
        ),
      ),
    );

    final label = tester.getTopLeft(find.text('Status'));
    final value = tester.getTopLeft(find.text('Confirmed'));
    expect(value.dx, greaterThan(label.dx));
    expect(tester.takeException(), isNull);
  });
}
