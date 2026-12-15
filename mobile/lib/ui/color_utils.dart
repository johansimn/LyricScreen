import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/style_catalog.dart';

extension RgbaColor on RGBA {
  Color get color => Color(argb);
}

Color colorOfHex(String hex) => Color(colorFromHex(hex));

Color blendColor(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;
