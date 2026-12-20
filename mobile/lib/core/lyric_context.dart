import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum NotifAccent { violet, pink, amber, emerald, cyan, coral }

class MoneyCue {
  const MoneyCue({
    required this.counterparty,
    required this.amountValue,
    required this.statusNoun,
  });

  final String counterparty;
  final double amountValue;
  final String statusNoun;

  bool get isDebit => amountValue < 0;
}

class NotifCue {
  const NotifCue({
    required this.app,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.widgetIcon,
    required this.widgetCaption,
    this.glyph,
    this.widgetSymbol,
  });

  final String app;
  final String? subtitle;
  final IconData icon;
  final NotifAccent accent;
  final IconData widgetIcon;
  final String widgetCaption;

  /// The Mac's SF Symbols for the app icon and the widget (drawn where the phone has them, iOS).
  final String? glyph, widgetSymbol;

  Color get accentColor => switch (accent) {
        NotifAccent.emerald => const Color(0xFF2ED673),
        NotifAccent.pink => const Color(0xFFF5478F),
        NotifAccent.amber => const Color(0xFFFA9E33),
        NotifAccent.coral => const Color(0xFFFF5C57),
        NotifAccent.cyan => const Color(0xFF38B8FA),
        NotifAccent.violet => const Color(0xFF944DF5),
      };
}

/// Deterministic contextual matcher extracting realistic payment & notification cues from lyric text.
/// Mirrors `Sources/Styles/LyricContext.swift` across Money & Notifications styles.
class LyricContext {
  LyricContext._();

  static const _fallbackFriends = [
    'Maya Ortiz',
    'Jonah Reed',
    'Ines Park',
    'Theo Brandt',
    'Lena Vos',
    'Omar Haddad',
    'Priya Nair',
    'Sam Okafor',
    'Nora Lind',
    'Felix Moreau',
    'Ada Kim',
    'Luca Bianchi',
    'Zoe Hart',
    'Kai Moreno',
    'Ruth Adler',
    'Milo Grant',
    'Esme Quinn',
    'Tariq Bell',
    'Johan Simon',
    'Amrit Ilindra',
    'Ethan Carrera',
    'Habibi',
  ];

  /// LyricContext.hashPick: a 64-bit splitmix of the line index, song seed and salt, read as the
  /// unsigned value Swift's UInt64 holds.
  static _U64 _hashPick(int index, int seed, int salt) {
    var x = seed ^ (index * 0x9E3779B97F4A7C15) ^ salt;
    x = (x ^ (x >>> 30)) * 0xBF58476D1CE4E5B9;
    x = (x ^ (x >>> 27)) * 0x94D049BB133111EB;
    return _U64(x ^ (x >>> 31));
  }

  static bool _containsAny(String text, List<String> keys) {
    for (final k in keys) {
      if (text.contains(k)) return true;
    }
    return false;
  }

  static double? _parseDollarAmount(String raw) {
    final m = RegExp(r'\$([0-9][0-9,]*(?:\.[0-9]+)?)([kK])?').firstMatch(raw);
    if (m == null) return null;
    final clean = (m.group(1) ?? '').replaceAll(',', '');
    var val = double.tryParse(clean);
    if (val == null || val <= 0) return null;
    if (m.group(2) != null) val *= 1000;
    return math.min(val, 250000);
  }

  static double _cents(_U64 h) {
    const choices = [0.0, 0.0, 0.50, 0.25, 0.75, 0.99];
    if (h % 5 < 3) return choices[h % choices.length];
    return (h % 99) / 100.0;
  }

  static MoneyCue moneyCue(String rawText, int lineIndex, {int seed = 107}) {
    final t = rawText.toLowerCase();
    final h = _hashPick(lineIndex, seed, 0xA41B);
    final cents = _cents(h);
    final parsed = _parseDollarAmount(rawText);

    if (_containsAny(t, [
      'louis',
      'lv ',
      ' lv',
      'vuitton',
      'gucci',
      'prada',
      'balenci',
      'dior',
      'chanel',
      'versace',
      'fendi',
      'hermes',
      'birkin',
      'chrome hearts',
    ])) {
      final brand = t.contains('gucci')
          ? 'Gucci'
          : t.contains('prada')
              ? 'Prada Milano'
              : t.contains('dior')
                  ? 'Christian Dior'
                  : t.contains('chanel')
                      ? 'Chanel Boutique'
                      : t.contains('chrome')
                          ? 'Chrome Hearts'
                          : 'Louis Vuitton';
      final amt = parsed ??
          ((_containsAny(t, ['bag', 'birkin', 'coat', 'jacket', 'watch'])
                  ? 1450 + (h % 2400)
                  : 640 + (h % 680)) +
              cents);
      return MoneyCue(counterparty: brand, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['rolex', 'patek', 'audemars', 'ap ', 'cartier', 'chain', 'diamond', 'vvs', 'ring', 'jewelry', 'jewels', 'iced', 'wrist'])) {
      final shop = _containsAny(t, ['rolex', 'patek', 'audemars', 'cartier']) ? 'Tourneau Timepieces' : 'Ben Baller Jewels';
      final amt = parsed ?? (2800 + (h % 6200) + cents);
      return MoneyCue(counterparty: shop, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['glasses', 'shades', 'frames', 'sunglasses', 'drip', 'kicks', 'jordan', 'sneaker', 'shoes', 'outfit', 'designer', 'fit '])) {
      final shop = _containsAny(t, ['kicks', 'jordan', 'sneaker', 'shoes'])
          ? 'Flight Club'
          : _containsAny(t, ['glasses', 'shades', 'frames'])
              ? 'Gentle Monster'
              : 'Saks Fifth Avenue';
      final amt = parsed ?? (320 + (h % 780) + cents);
      return MoneyCue(counterparty: shop, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['lambo', 'ferrari', 'porsche', 'benz', 'maybach', 'bentley', 'rolls', 'bmw', 'g wagon'])) {
      final amt = parsed ?? (1250 + (h % 3400) + cents);
      return MoneyCue(counterparty: 'Beverly Hills Motors', amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['jet', 'first class', 'flight', 'ticket', 'airline', 'airport', 'fly out'])) {
      final merchant = t.contains('jet') ? 'NetJets Charter' : 'Delta First Class';
      final amt = parsed ?? ((t.contains('jet') ? 4200 + (h % 4800) : 580 + (h % 1100)) + cents);
      return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['uber', 'lyft', 'cab', 'taxi', 'valet', 'gas', 'hotel', 'suite', 'penthouse'])) {
      final merchant = t.contains('uber')
          ? 'Uber Black'
          : t.contains('lyft')
              ? 'Lyft Lux'
              : t.contains('gas')
                  ? 'Shell Station'
                  : t.contains('valet')
                      ? 'VIP Valet'
                      : 'Four Seasons Hotel';
      final amt = parsed ??
          ((_containsAny(t, ['hotel', 'suite', 'penthouse']) ? 690 + (h % 950) : 28 + (h % 85)) + cents);
      return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['bottle', 'champagne', 'patron', 'henny', 'casamigos', 'nobu', 'steak', 'dinner', 'table', 'vip', 'club', 'bar', 'drinks', 'shots', 'tab'])) {
      final place = t.contains('nobu')
          ? 'Nobu Malibu'
          : _containsAny(t, ['bottle', 'vip', 'table', 'club'])
              ? '1 OAK Bottle Service'
              : 'Carbone NYC';
      final amt = parsed ?? (160 + (h % 940) + cents);
      return MoneyCue(counterparty: place, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['coffee', 'matcha', 'latte', 'espresso', 'boba', 'erewhon', 'brunch', 'lunch'])) {
      final place = t.contains('erewhon') ? 'Erewhon Market' : 'Blue Bottle Coffee';
      final amt = parsed ?? (9 + (h % 28) + cents);
      return MoneyCue(counterparty: place, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['bought', 'buy', 'copped', 'cop ', 'spend', 'spent', 'paid for', 'owe ', 'rent', 'tax', 'irs', 'bill', 'fine', 'bail', 'broke', 'cost', 'swiped', 'studio', 'accountant'])) {
      final merchant = _containsAny(t, ['tax', 'irs'])
          ? 'IRS E-Payment'
          : t.contains('rent')
              ? 'Parkside Properties'
              : t.contains('studio')
                  ? 'Record Plant Studio'
                  : t.contains('accountant')
                      ? 'Chen & Partners CPA'
                      : 'Apple Pay';
      final amt = parsed ?? (85 + (h % 740) + cents);
      return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: 'Paid');
    }

    if (_containsAny(t, ['royalt', 'publish', 'stream', 'spotify', 'apple music', 'tour', 'sold out', 'deposit', 'check', 'paid me', 'bands', 'racks', 'profit', 'bonus', 'earned', 'million', 'cash in', 'payroll', 'payout', 'venmo', 'zelle'])) {
      final sender = _containsAny(t, ['royalt', 'stream', 'publish', 'spotify'])
          ? 'UMG Royalties'
          : _containsAny(t, ['tour', 'sold out', 'payout'])
              ? 'Live Nation Payout'
              : 'Direct Deposit';
      final amt = parsed ?? (240 + (h % 1850) + cents);
      return MoneyCue(counterparty: sender, amountValue: amt, statusNoun: 'Received');
    }

    final friend = _fallbackFriends[h % _fallbackFriends.length];
    final isDebit = (h ~/ 7) % 3 == 0;
    final k = (h % 100) / 100.0;
    final baseDollars = parsed ?? (k < 0.45 ? 12 + (h % 34) : (k < 0.85 ? 35 + (h % 95) : 110 + (h % 180)));
    final amt = baseDollars + cents;
    final firstName = friend.split(' ').first;
    return MoneyCue(
      counterparty: isDebit ? 'Apple Pay · $firstName' : friend,
      amountValue: isDebit ? -amt : amt,
      statusNoun: isDebit ? 'Paid' : 'Received',
    );
  }

  static String formatMoney(double v) {
    final sign = v < 0 ? '-' : '';
    final absCents = (v.abs() * 100).round();
    var dollars = (absCents ~/ 100).toString();
    final parts = <String>[];
    while (dollars.length > 3) {
      parts.insert(0, dollars.substring(dollars.length - 3));
      dollars = dollars.substring(0, dollars.length - 3);
    }
    parts.insert(0, dollars);
    final rem = (absCents % 100).toString().padLeft(2, '0');
    return '$sign\$${parts.join(',')}.$rem';
  }

  static NotifCue notificationCue(String rawText, int lineIndex, {int seed = 41}) {
    final t = rawText.toLowerCase();
    final h = _hashPick(lineIndex, seed, 0xC109);

    if (_containsAny(t, ['calling', 'call me', 'call ', 'ringing', 'phone', 'facetime', 'voicemail', 'missed', 'girl', 'shorty', 'babe', 'baby', 'ex ', 'her ', 'she '])) {
      const names = ['Maya', 'Sofia', 'Madison', 'Elena', 'Chloe', 'Nadia'];
      final caller = names[h % names.length];
      if (_containsAny(t, ['facetime', 'video'])) {
        return NotifCue(
          app: 'FaceTime',
          subtitle: 'Incoming Video · $caller',
          icon: Icons.videocam_rounded,
          accent: NotifAccent.emerald,
          widgetIcon: Icons.videocam_rounded,
          widgetCaption: 'FaceTime · $caller', glyph: 'video.fill', widgetSymbol: 'video.fill');
      }
      if (_containsAny(t, ['missed', 'voicemail'])) {
        return NotifCue(
          app: 'Phone',
          subtitle: 'Missed Call · $caller',
          icon: Icons.phone_missed_rounded,
          accent: NotifAccent.coral,
          widgetIcon: Icons.phone_missed_rounded,
          widgetCaption: 'Missed · $caller', glyph: 'phone.arrow.down.left.fill', widgetSymbol: 'phone.badge.waveform.fill');
      }
      if (_containsAny(t, ['call', 'ring', 'phone'])) {
        return NotifCue(
          app: 'Phone',
          subtitle: 'Incoming Call · $caller',
          icon: Icons.phone_in_talk_rounded,
          accent: NotifAccent.emerald,
          widgetIcon: Icons.phone_in_talk_rounded,
          widgetCaption: '$caller · mobile', glyph: 'phone.fill', widgetSymbol: 'phone.fill');
      }
      return NotifCue(
        app: 'Messages',
        subtitle: caller,
        icon: Icons.chat_bubble_rounded,
        accent: NotifAccent.pink,
        widgetIcon: Icons.favorite_rounded,
        widgetCaption: caller, glyph: 'message.fill', widgetSymbol: 'heart.fill');
    }

    if (_containsAny(t, ['accountant', 'cpa', 'tax', 'irs', 'overspend', 'budget', 'bought', 'spend', 'spent', 'louis', 'gucci', 'rolex', 'broke', 'bank', 'card', 'money'])) {
      if (_containsAny(t, ['accountant', 'cpa', 'tax', 'irs', 'spend', 'spent', 'bought', 'broke'])) {
        return const NotifCue(
          app: 'Accountant · David',
          subtitle: 'Spending Alert',
          icon: Icons.warning_amber_rounded,
          accent: NotifAccent.amber,
          widgetIcon: Icons.attach_money_rounded,
          widgetCaption: 'CPA Review', glyph: 'exclamationmark.triangle.fill', widgetSymbol: 'dollarsign.circle.fill');
      }
      return const NotifCue(
        app: 'Chase Private',
        subtitle: 'Card Activity',
        icon: Icons.credit_card_rounded,
        accent: NotifAccent.cyan,
        widgetIcon: Icons.credit_card_rounded,
        widgetCaption: 'Spending Alert', glyph: 'creditcard.fill', widgetSymbol: 'creditcard.fill');
    }

    if (_containsAny(t, ['text', 'dm', 'reply', 'read', 'typed', 'typing', 'ghost', 'message', 'snap'])) {
      final sender = const ['Jordan', 'Tessa', 'Sam', 'Kai'][h % 4];
      return NotifCue(
        app: 'Messages',
        subtitle: 'iMessage · $sender',
        icon: Icons.chat_bubble_rounded,
        accent: NotifAccent.cyan,
        widgetIcon: Icons.forum_rounded,
        widgetCaption: sender, glyph: 'message.fill', widgetSymbol: 'bubble.left.and.bubble.right.fill');
    }

    if (_containsAny(t, ['flight', 'plane', 'fly', 'airport', 'jet', 'boarding', 'passport', 'tokyo', 'paris', 'london'])) {
      return const NotifCue(
        app: 'Delta',
        subtitle: 'Gate B14 · Boarding',
        icon: Icons.flight_takeoff_rounded,
        accent: NotifAccent.cyan,
        widgetIcon: Icons.flight_rounded,
        widgetCaption: 'Flight Status', glyph: 'airplane', widgetSymbol: 'airplane');
    }

    if (_containsAny(t, ['car', 'drive', 'whip', 'porsche', 'lambo', 'benz', 'uber', 'lyft', 'highway', 'road', 'home'])) {
      return const NotifCue(
        app: 'Uber Black',
        subtitle: 'Driver nearby',
        icon: Icons.directions_car_rounded,
        accent: NotifAccent.violet,
        widgetIcon: Icons.directions_car_rounded,
        widgetCaption: '2 min away', glyph: 'car.fill', widgetSymbol: 'car.fill');
    }

    if (_containsAny(t, ['studio', 'mic', 'beat', 'track', 'song', 'sing', 'record', 'music', 'radio', 'vibe'])) {
      return const NotifCue(
        app: 'Voice Memos',
        subtitle: 'Studio B · Take 4',
        icon: Icons.graphic_eq_rounded,
        accent: NotifAccent.violet,
        widgetIcon: Icons.music_note_rounded,
        widgetCaption: 'Now Playing', glyph: 'waveform', widgetSymbol: 'music.note');
    }

    if (_containsAny(t, ['love', 'heart', 'miss', 'kiss', 'hold', 'alone', 'cry', 'tears'])) {
      return const NotifCue(
        app: 'Messages',
        subtitle: 'Maya',
        icon: Icons.favorite_rounded,
        accent: NotifAccent.pink,
        widgetIcon: Icons.favorite_rounded,
        widgetCaption: 'Pinned', glyph: 'heart.fill', widgetSymbol: 'heart.fill');
    }

    if (_containsAny(t, ['night', 'moon', 'stars', '2am', '3am', 'midnight', 'late', 'morning', 'rain', 'storm'])) {
      if (_containsAny(t, ['rain', 'storm', 'cold', 'cloud', 'wind'])) {
        return const NotifCue(
          app: 'Weather',
          subtitle: 'Storm Warning',
          icon: Icons.thunderstorm_rounded,
          accent: NotifAccent.cyan,
          widgetIcon: Icons.cloud_rounded,
          widgetCaption: 'Tonight', glyph: 'cloud.rain.fill', widgetSymbol: 'cloud.moon.rain.fill');
      }
      return const NotifCue(
        app: 'Focus',
        subtitle: 'Do Not Disturb',
        icon: Icons.nights_stay_rounded,
        accent: NotifAccent.violet,
        widgetIcon: Icons.nights_stay_rounded,
        widgetCaption: 'Tonight', glyph: 'moon.stars.fill', widgetSymbol: 'moon.stars.fill');
    }

    const fallbacks = [
      NotifCue(app: 'Messages', subtitle: 'Sam', icon: Icons.chat_bubble_rounded, accent: NotifAccent.cyan, widgetIcon: Icons.chat_bubble_rounded, widgetCaption: 'Messages', glyph: 'message.fill', widgetSymbol: 'message.fill'),
      NotifCue(app: 'Spotify', subtitle: 'On Repeat', icon: Icons.music_note_rounded, accent: NotifAccent.emerald, widgetIcon: Icons.queue_music_rounded, widgetCaption: 'Playing', glyph: 'music.note', widgetSymbol: 'music.note.list'),
      NotifCue(app: 'Calendar', subtitle: 'Up next', icon: Icons.event_rounded, accent: NotifAccent.coral, widgetIcon: Icons.event_rounded, widgetCaption: 'Tonight', glyph: 'calendar', widgetSymbol: 'calendar'),
      NotifCue(app: 'Night Mode', subtitle: null, icon: Icons.nights_stay_rounded, accent: NotifAccent.violet, widgetIcon: Icons.auto_awesome_rounded, widgetCaption: 'For you', glyph: 'moon.stars.fill', widgetSymbol: 'sparkles'),
    ];
    return fallbacks[h % fallbacks.length];
  }
}

/// An unsigned 64-bit hash: % and ~/ use the unsigned value, as UInt64 arithmetic does in Swift.
class _U64 {
  _U64(int bits) : value = BigInt.from(bits).toUnsigned(64);
  _U64._(this.value);
  final BigInt value;
  int operator %(int n) => (value % BigInt.from(n)).toInt();
  _U64 operator ~/(int n) => _U64._(value ~/ BigInt.from(n));
}
