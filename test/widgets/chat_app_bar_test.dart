import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_app_bar.dart';

Future<void> _pumpAppBar(WidgetTester tester, {required bool isSupporter}) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: ChatAppBar(displayName: 'Ash', isSupporter: isSupporter),
      ),
    ));

void main() {
  testWidgets('shows the supporter mark for a supporter', (tester) async {
    await _pumpAppBar(tester, isSupporter: true);

    expect(find.text('Ash'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Supporter')), findsOneWidget);
  });

  testWidgets('shows no supporter mark for other players', (tester) async {
    await _pumpAppBar(tester, isSupporter: false);

    expect(find.text('Ash'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Supporter')), findsNothing);
  });
}
