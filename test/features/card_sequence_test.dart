import 'package:digi_card_app/features/library/card_detail_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one page per card, in the order the list showed them', () {
    // A list showing alternate arts repeats a number; each card's printings
    // are already on its own page.
    final sequence = CardSequence([
      'BT1-010',
      'BT1-010',
      'BT1-002',
      'BT1-010',
      'BT1-005',
    ]);

    expect(sequence.numbers, ['BT1-010', 'BT1-002', 'BT1-005']);
  });
}
