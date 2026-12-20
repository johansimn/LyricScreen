import 'package:material_ui/material_ui.dart';

import 'symbol_lexicon.dart';

/// Word -> pictogram for the Visual styles, after the Mac's SymbolMatcher.
///
/// The Mac tags each line with NLTagger (lemmas and parts of speech). Here a function-word list
/// stands in for the part-of-speech filter and a crude stemmer for the lemma; the curated lexicon,
/// the phrases, the explicit forms and the never-twice-in-a-row rule are the Mac's own.
class SymbolMatcher {
  const SymbolMatcher();

  List<String?> symbols(List<String> words) {
    final normal = [for (final w in words) normalise(w)];
    final lemmas = [for (final n in normal) symbolIrregular[n] ?? n];
    final out = List<String?>.filled(words.length, null);
    var i = 0;
    while (i < words.length) {
      if (i + 1 < words.length) {
        final s = symbolPhrases['${normal[i]} ${normal[i + 1]}'] ?? symbolPhrases['${lemmas[i]} ${lemmas[i + 1]}'];
        if (s != null) {
          out[i + 1] = s;
          i += 2;
          continue;
        }
      }
      final explicit = symbolExplicit[normal[i]] ?? symbolExplicit[_censored(words[i])];
      if (explicit != null) {
        if (i == 0 || out[i - 1] != explicit) out[i] = explicit;
      } else if (normal[i].isNotEmpty && !_functionWords.contains(normal[i])) {
        final l = lemmas[i];
        final hit = symbolTable[l] ??
            symbolTable['$l|n'] ??
            symbolTable['$l|v'] ??
            symbolTable['$l|a'] ??
            symbolTable[normal[i]] ??
            symbolTable[stem(normal[i])] ??
            symbolTable['${stem(normal[i])}|n'] ??
            symbolTable['${stem(normal[i])}|v'];
        if (hit != null && hit != '-' && !(i > 0 && out[i - 1] == hit)) out[i] = hit;
      }
      i++;
    }
    return out;
  }

  static String normalise(String raw) {
    var s = raw.toLowerCase().replaceAll('\u2019', "'").replaceAll('\u2018', "'");
    s = s.replaceAll(RegExp(r"^[^\p{L}\p{N}']+|[^\p{L}\p{N}']+$", unicode: true), '');
    final full = symbolSlang[s];
    if (full != null) return full;
    if (s.endsWith("in'") && s.length > 4) s = '${s.substring(0, s.length - 1)}g';
    return s.replaceAll(RegExp(r"^'+|'+$"), '');
  }

  static String _censored(String raw) => raw
      .toLowerCase()
      .replaceAll('•', '*')
      .replaceAll('＊', '*')
      .replaceAll(RegExp(r'^[^\p{L}\p{N}*]+|[^\p{L}\p{N}*]+$', unicode: true), '');

  static String stem(String w) {
    if (w.endsWith('ies') && w.length > 4) return '${w.substring(0, w.length - 3)}y';
    if (w.endsWith('ing') && w.length > 5) {
      final s = w.substring(0, w.length - 3);
      if (s.length > 2 && s[s.length - 1] == s[s.length - 2]) return s.substring(0, s.length - 1);
      return s;
    }
    if (w.endsWith('ed') && w.length > 4) return w.substring(0, w.length - 2);
    if (w.endsWith('s') && !w.endsWith('ss') && w.length > 3) return w.substring(0, w.length - 1);
    return w;
  }

  /// Determiners, pronouns, prepositions, conjunctions and auxiliaries: NLTagger's non-content classes.
  static const Set<String> _functionWords = {
    'a', 'an', 'the', 'this', 'that', 'these', 'those', 'my', 'your', 'his', 'her', 'its', 'our', 'their',
    'i', 'me', 'you', 'he', 'him', 'she', 'it', 'we', 'us', 'they', 'them', 'myself', 'yourself', 'itself',
    'who', 'whom', 'whose', 'which', 'what', 'whatever', 'some', 'any', 'each', 'every', 'all', 'both',
    'in', 'on', 'at', 'by', 'for', 'with', 'about', 'against', 'between', 'into', 'through', 'during',
    'before', 'after', 'above', 'below', 'to', 'from', 'of', 'off', 'over', 'under', 'again', 'onto',
    'upon', 'within', 'without', 'across', 'along', 'around', 'behind', 'beyond', 'toward', 'towards',
    'and', 'but', 'or', 'nor', 'so', 'yet', 'if', 'because', 'as', 'until', 'while', 'than', 'though',
    'although', 'unless', 'since', 'whether', 'is', 'am', 'are', 'was', 'were', 'be', 'been', 'being',
    'have', 'has', 'had', 'do', 'does', 'did', 'will', 'would', 'shall', 'should', 'can', 'could', 'may',
    'might', 'must', 'not', "n't", 'no', 'how', 'when', 'where', 'why', 'there', 'here', 'just', 'very',
    'too', 'also', 'only', 'then', 'now', 'such', 'own', 'same', 'other', 'another', 'more', 'most',
    "i'm", "you're", "it's", "don't", "can't", "won't", "i'll", "i've", "i'd", "we're", "they're",
  };
}

/// The Material icon drawn for each SF Symbol name in the lexicon.
IconData? materialForSymbol(String? name) => name == null ? null : _icons[name];

/// Every SF Symbol name in the lexicon with its Material stand-in.
Iterable<MapEntry<String, IconData>> get materialSymbolEntries => _icons.entries;

const Map<String, IconData> _icons = {
  'alarm.fill': Icons.alarm,
  'arrow.down': Icons.arrow_downward,
  'arrow.up': Icons.arrow_upward,
  'bag.fill': Icons.shopping_bag,
  'balloon.fill': Icons.celebration,
  'banknote.fill': Icons.payments,
  'battery.100': Icons.battery_full,
  'beach.umbrella.fill': Icons.beach_access,
  'bed.double.fill': Icons.bed,
  'bell.fill': Icons.notifications,
  'bird.fill': Icons.flutter_dash,
  'birthday.cake.fill': Icons.cake,
  'bolt.fill': Icons.bolt,
  'book.fill': Icons.menu_book,
  'brain.head.profile': Icons.psychology,
  'bubble.left': Icons.chat_bubble_outline,
  'bubble.left.fill': Icons.chat_bubble,
  'building.2.fill': Icons.location_city,
  'bus.fill': Icons.directions_bus,
  'cable.connector': Icons.cable,
  'camera.fill': Icons.photo_camera,
  'camera.macro': Icons.local_florist,
  'car.fill': Icons.directions_car,
  'cart.fill': Icons.shopping_cart,
  'cat.fill': Icons.pets,
  'clock.arrow.circlepath': Icons.history,
  'clock.fill': Icons.schedule,
  'cloud.bolt.fill': Icons.thunderstorm,
  'cloud.bolt.rain.fill': Icons.thunderstorm,
  'cloud.fill': Icons.cloud,
  'cloud.fog.fill': Icons.foggy,
  'cloud.rain.fill': Icons.water_drop,
  'cloud.sun.fill': Icons.wb_cloudy,
  'creditcard.fill': Icons.credit_card,
  'cross.case.fill': Icons.medical_services,
  'crown.fill': Icons.workspace_premium,
  'cup.and.saucer.fill': Icons.coffee,
  'diamond.fill': Icons.diamond,
  'doc.fill': Icons.description,
  'dog.fill': Icons.pets,
  'dollarsign.circle.fill': Icons.monetization_on,
  'door.left.hand.open': Icons.door_front_door,
  'drop.fill': Icons.water_drop,
  'ear.fill': Icons.hearing,
  'envelope.fill': Icons.mail,
  'exclamationmark.bubble.fill': Icons.feedback,
  'exclamationmark.circle.fill': Icons.error,
  'eye.fill': Icons.visibility,
  'eye.slash.fill': Icons.visibility_off,
  'face.smiling': Icons.sentiment_satisfied_alt,
  'ferry.fill': Icons.directions_boat,
  'figure.2.and.child.holdinghands': Icons.family_restroom,
  'figure.2.arms.open': Icons.people,
  'figure.boxing': Icons.sports_mma,
  'figure.child': Icons.child_care,
  'figure.climbing': Icons.hiking,
  'figure.dance': Icons.nightlife,
  'figure.pool.swim': Icons.pool,
  'figure.run': Icons.directions_run,
  'figure.walk': Icons.directions_walk,
  'film.fill': Icons.movie,
  'fish.fill': Icons.set_meal,
  'flag.fill': Icons.flag,
  'flame.fill': Icons.local_fire_department,
  'fork.knife': Icons.restaurant,
  'gamecontroller.fill': Icons.sports_esports,
  'gift.fill': Icons.card_giftcard,
  'globe.americas.fill': Icons.public,
  'graduationcap.fill': Icons.school,
  'guitars.fill': Icons.music_note,
  'hand.point.up.left.fill': Icons.touch_app,
  'hand.raised.fill': Icons.back_hand,
  'hand.wave.fill': Icons.waving_hand,
  'hare.fill': Icons.cruelty_free,
  'heart.fill': Icons.favorite,
  'heart.slash.fill': Icons.heart_broken,
  'house.fill': Icons.home,
  'key.fill': Icons.key,
  'ladybug.fill': Icons.bug_report,
  'lamp.desk.fill': Icons.light,
  'leaf.fill': Icons.eco,
  'light.beacon.max.fill': Icons.emergency,
  'lightbulb.fill': Icons.lightbulb,
  'location.north.line.fill': Icons.navigation,
  'location.slash.fill': Icons.location_off,
  'lock.fill': Icons.lock,
  'lungs.fill': Icons.air,
  'map.fill': Icons.map,
  'medal.fill': Icons.military_tech,
  'megaphone.fill': Icons.campaign,
  'message.fill': Icons.message,
  'metronome.fill': Icons.timer,
  'moon.circle.fill': Icons.brightness_3,
  'moon.fill': Icons.nightlight,
  'moon.stars.fill': Icons.bedtime,
  'mountain.2.fill': Icons.landscape,
  'mouth.fill': Icons.record_voice_over,
  'mug.fill': Icons.local_cafe,
  'music.mic': Icons.mic,
  'music.note': Icons.music_note,
  'music.quarternote.3': Icons.queue_music,
  'opticaldisc.fill': Icons.album,
  'paintbrush.fill': Icons.brush,
  'paintpalette.fill': Icons.palette,
  'paperplane.fill': Icons.send,
  'party.popper.fill': Icons.celebration,
  'pawprint.fill': Icons.pets,
  'person.2.fill': Icons.people,
  'person.3.fill': Icons.groups,
  'person.fill': Icons.person,
  'person.fill.questionmark': Icons.person_search,
  'phone.fill': Icons.phone,
  'photo.fill': Icons.photo,
  'pills.fill': Icons.medication,
  'puzzlepiece.fill': Icons.extension,
  'radio.fill': Icons.radio,
  'road.lanes': Icons.add_road,
  'sailboat.fill': Icons.sailing,
  'shield.fill': Icons.shield,
  'shippingbox.fill': Icons.inventory_2,
  'shoe.fill': Icons.ice_skating,
  'smoke.fill': Icons.smoking_rooms,
  'sofa.fill': Icons.weekend,
  'sparkle': Icons.auto_awesome,
  'speaker.slash.fill': Icons.volume_off,
  'speaker.wave.3.fill': Icons.volume_up,
  'star.fill': Icons.star,
  'suitcase.fill': Icons.luggage,
  'sun.max.fill': Icons.wb_sunny,
  'sunrise.fill': Icons.wb_twilight,
  'sunset.fill': Icons.wb_twilight,
  'text.quote': Icons.format_quote,
  'thermometer.snowflake': Icons.ac_unit,
  'thermometer.sun.fill': Icons.thermostat,
  'ticket.fill': Icons.confirmation_number,
  'tortoise.fill': Icons.slow_motion_video,
  'tram.fill': Icons.tram,
  'trash.fill': Icons.delete,
  'tree.fill': Icons.park,
  'trophy.fill': Icons.emoji_events,
  'tshirt.fill': Icons.checkroom,
  'tv.fill': Icons.tv,
  'umbrella.fill': Icons.umbrella,
  'wand.and.stars': Icons.auto_fix_high,
  'water.waves': Icons.waves,
  'waveform.path.ecg': Icons.monitor_heart,
  'window.vertical.closed': Icons.window,
  'wineglass.fill': Icons.wine_bar,
};
