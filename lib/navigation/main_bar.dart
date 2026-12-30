import 'package:material_ui/material_ui.dart';
import '../design_system/style.dart' as ui;

class MainTabs extends InheritedWidget {
  const MainTabs({
    super.key,
    required this.select,
    this.playerInset = 0,
    required super.child,
  });
  final ValueChanged<int> select;
  // Extra scroll extent lets the last item clear a floating player without
  // covering the page with an opaque strip behind the card.
  final double playerInset;
  static double insetOf(BuildContext context) =>
      maybeOf(context)?.playerInset ?? 0;
  static MainTabs? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MainTabs>();
  @override
  bool updateShouldNotify(MainTabs oldWidget) =>
      select != oldWidget.select || playerInset != oldWidget.playerInset;
}

Widget mainBar(
  BuildContext context,
  int selected,
  ValueChanged<int> select, {
  bool filled = false,
}) => NavigationBar(
  height: ui.navHeight,
  labelBehavior: ui.defaultStyle
      ? NavigationDestinationLabelBehavior.alwaysHide
      : NavigationDestinationLabelBehavior.alwaysShow,
  selectedIndex: selected,
  onDestinationSelected: select,
  backgroundColor: filled ? Colors.transparent : ui.canvas,
  elevation: 0,
  indicatorColor: ui.defaultStyle
      ? Colors.transparent
      : ui.brand.withValues(alpha: .16),
  animationDuration: ui.defaultStyle ? null : ui.motion(context, 300),
  destinations: [
    NavigationDestination(
      icon: Icon(
        Icons.home_rounded,
        size: 24,
        color: selected == 0 ? Colors.white : const Color(0xFF8E8E8E),
      ),
      selectedIcon: const Icon(
        Icons.home_rounded,
        size: 26,
        color: ui.defaultStyle ? Colors.white : ui.brand,
      ),
      label: 'Главная',
    ),
    NavigationDestination(
      icon: Icon(
        Icons.search_rounded,
        size: 24,
        color: selected == 1 ? Colors.white : const Color(0xFF8E8E8E),
      ),
      selectedIcon: const Icon(
        Icons.search_rounded,
        size: 26,
        color: ui.defaultStyle ? Colors.white : ui.brand,
      ),
      label: 'Поиск',
    ),
    const NavigationDestination(
      icon: LibraryNavIcon(color: Color(0xFF8E8E8E)),
      selectedIcon: LibraryNavIcon(
        color: ui.defaultStyle ? Colors.white : ui.brand,
      ),
      label: 'Библиотека',
    ),
    const NavigationDestination(
      icon: Icon(Icons.settings_rounded, size: 24, color: Color(0xFF8E8E8E)),
      selectedIcon: Icon(Icons.settings_rounded, size: 26, color: Colors.white),
      label: 'Настройки',
    ),
  ],
);

/// Custom "Your Library" waveform-like glyph from the original FlowLy app.
class LibraryNavIcon extends StatelessWidget {
  const LibraryNavIcon({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 24,
    child: CustomPaint(painter: _LibraryNavPainter(color)),
  );
}

class _LibraryNavPainter extends CustomPainter {
  const _LibraryNavPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const centerY = 12.0;
    canvas.drawLine(const Offset(3, centerY - 7), const Offset(3, centerY + 7), paint);
    canvas.drawLine(const Offset(9, centerY - 9), const Offset(9, centerY + 8), paint);
    canvas.drawLine(const Offset(15, centerY - 6), const Offset(15, centerY + 8), paint);
    canvas.drawLine(const Offset(20, centerY - 8), const Offset(22, centerY + 7), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LibraryNavPainter oldDelegate) =>
      oldDelegate.color != color;
}
