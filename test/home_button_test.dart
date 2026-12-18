import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/widgets/home_button.dart';

void main() {
  testWidgets('the house goes back to the start screen from three screens deep', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('start'))));
    for (final name in ['share', 'folder', 'now playing']) {
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: Text(name), actions: const [HomeButton()]))));
      await tester.pumpAndSettle();
    }
    expect(find.text('now playing'), findsOneWidget);
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.text('start'), findsOneWidget);
    expect(nav.currentState!.canPop(), isFalse);
  });
}
