import 'package:fincollect/widgets/app_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(ValueChanged<String?> onChanged, String? value) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 240,
          child: AppDropdown<String>(
            value: value,
            labelText: 'Choice',
            items: const [
              DropdownMenuItem(value: 'first', child: Text('First')),
              DropdownMenuItem(value: 'second', child: Text('Second')),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('can repeatedly open and close the menu', (tester) async {
    await tester.pumpWidget(_host((_) {}, null));

    final field = find.byType(InputDecorator);
    final option = find.text('First');

    for (var i = 0; i < 10; i++) {
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(option, findsOneWidget, reason: 'menu opens on cycle $i');

      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(option, findsNothing, reason: 'menu closes on cycle $i');
    }
  });

  testWidgets('keeps the overlay reusable after the selected value changes',
      (tester) async {
    var value = 'first';
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _host((nextValue) {
          setState(() => value = nextValue!);
        }, value),
      ),
    );

    final field = find.byType(InputDecorator);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);

    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
  });
}
