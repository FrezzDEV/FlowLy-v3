import '../../design_system/style.dart' as ui;
import 'package:material_ui/material_ui.dart';

const LinearGradient favoritesGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: false
      ? [ui.secondary, Color(0xff6039b6)]
      : false
      ? [ui.brand, Color(0xff7242bc)]
      : [Color(0xFFFF5E9C), Color(0xFF8E54E9)],
);

const LinearGradient downloadsGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: false
      ? [ui.brand, Color(0xff466904)]
      : false
      ? [ui.secondary, Color(0xff216d84)]
      : [Color(0xFF2EE59D), Color(0xFF1E88E5)],
);

const LinearGradient offlineGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFFB347), Color(0xFFFF5F6D), Color(0xFF845EF7)],
);
