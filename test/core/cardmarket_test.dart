import 'dart:ui';

import 'package:digi_card_app/core/links/cardmarket.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('searches Cardmarket for the printed number', () {
    expect(
      cardmarketSearchUri('BT1-010', const Locale('en')).toString(),
      'https://www.cardmarket.com/en/Digimon/Products/Search'
      '?searchString=BT1-010',
    );
  });

  test('opens in the interface language Cardmarket has', () {
    expect(
      cardmarketSearchUri('P-001', const Locale('es')).path,
      '/es/Digimon/Products/Search',
    );
    expect(
      cardmarketSearchUri('P-001', const Locale('gl')).path,
      '/es/Digimon/Products/Search',
    );
    expect(
      cardmarketSearchUri('P-001', const Locale('ja')).path,
      '/en/Digimon/Products/Search',
    );
  });
}
