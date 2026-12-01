import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/features/customer/presentation/screens/onboarding_screen.dart';

void main() {
  testWidgets('OnboardingScreen hides Pune Live badge and uses local Government of India hero banner', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: OnboardingScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Choose Your Language'), findsOneWidget);
    expect(find.text('Pune • Live'), findsNothing);
    expect(find.text('100% Union Backed • Direct Karigar Payouts'), findsOneWidget);

    final bannerContainer = find.byWidgetPredicate((widget) {
      if (widget is! Container || widget.decoration is! BoxDecoration) return false;
      final dec = widget.decoration as BoxDecoration;
      final img = dec.image?.image;
      return img is AssetImage && img.assetName == 'assets/images/govt_india_hero_banner.png';
    });
    expect(bannerContainer, findsOneWidget);
  });
}
