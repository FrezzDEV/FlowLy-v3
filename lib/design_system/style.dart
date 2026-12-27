import 'package:material_ui/material_ui.dart';
import 'edition.dart';

const target = String.fromEnvironment(
  "FLOWLY_TEST_EDITION",
  defaultValue: edition,
);
const defaultStyle = true;
const bold = false;
const appFont = defaultStyle
    ? 'Roboto'
    : bold
    ? 'Onest'
    : 'Manrope';
const canvas = Color(
  defaultStyle
      ? 0xFF08090B
      : bold
      ? 0xFF050605
      : 0xFF090A0F,
);
const surface = Color(
  defaultStyle
      ? 0xFF17191D
      : bold
      ? 0xFF111411
      : 0xFF151720,
);
const surfaceHigh = Color(
  defaultStyle
      ? 0xFF202126
      : bold
      ? 0xFF21261F
      : 0xFF202331,
);
const brand = Color(
  defaultStyle
      ? 0xFFF5F5F5
      : bold
      ? 0xFFC8FF56
      : 0xFFB49AFF,
);
const secondary = Color(bold ? 0xFFBD9CFF : 0xFF74DCCB);
const navHeight = defaultStyle
    ? 54.0
    : bold
    ? 64.0
    : 68.0;
const paletteMs = defaultStyle
    ? 0
    : bold
    ? 600
    : 450;
Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);
