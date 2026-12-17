import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/lyric_context.dart';

void main() {
  test('LyricContext moneyCue subtracts on spending and luxury purchases', () {
    final louis = LyricContext.moneyCue('Just bought some Louis V glasses', 0);
    expect(louis.isDebit, isTrue);
    expect(louis.amountValue, lessThan(0));
    expect(louis.counterparty, 'Louis Vuitton');
    expect(louis.statusNoun, 'Paid');

    final rolex = LyricContext.moneyCue('Put a Rolex on my wrist', 1);
    expect(rolex.isDebit, isTrue);
    expect(rolex.amountValue, lessThan(0));

    final rent = LyricContext.moneyCue('Gotta pay the rent on the first', 2);
    expect(rent.isDebit, isTrue);
    expect(rent.amountValue, lessThan(0));

    final tour = LyricContext.moneyCue('Sold out the arena tour check', 3);
    expect(tour.isDebit, isFalse);
    expect(tour.amountValue, greaterThan(0));
    expect(tour.statusNoun, 'Received');

    expect(LyricContext.formatMoney(-890.50), '-\$890.50');
    expect(LyricContext.formatMoney(24800.00), '\$24,800.00');
  });

  test('LyricContext notificationCue matches callers, accountant alerts, and activities', () {
    final call = LyricContext.notificationCue('This girl is calling me nonstop', 0);
    expect(call.app, 'Phone');
    expect(call.subtitle, contains('Incoming Call'));

    final cpa = LyricContext.notificationCue('My accountant asked why I spent so much', 1);
    expect(cpa.app, contains('Accountant'));
    expect(cpa.subtitle, contains('Alert'));

    final flight = LyricContext.notificationCue('Boarding a late flight to Tokyo', 2);
    expect(flight.app, 'Delta');
  });
}
