import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

/// The shell (including the draggable player) lives below the root navigator.
Future<T?> openDetail<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      PageRouteBuilder<T>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => page,
      ),
    );

const subtle = TextStyle(color: Color(0xffababab), fontSize: 14, height: 1.4);
const heading = TextStyle(
  fontSize: 21,
  fontWeight: FontWeight.w700,
  letterSpacing: -.6,
  height: 1.22,
);
const rowStyle = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w600,
  height: 1.28,
);
const gap = SizedBox(height: 16);
const smallGap = SizedBox(height: 6);

enum Glass {
  mail,
  lock,
  download,
  bell,
  globe,
  box,
  shield,
  link,
  devices,
  cloud,
  file,
  history,
  heart,
  delete,
  sound,
  exclude,
}

class GlassArt extends StatelessWidget {
  const GlassArt(this.art, {super.key});
  final Glass art;
  @override
  Widget build(BuildContext context) {
    final wide = art == Glass.exclude || art == Glass.sound;
    final size = MediaQuery.sizeOf(context);
    final side = (size.width * .92).clamp(
      160.0,
      wide ? 390.0 : (size.height * .43).clamp(160.0, 320.0),
    );
    final height = side * (wide ? .61 : .79);
    // One atlas for all illustrations. Each viewport shows only its own cell.
    return Center(
      child: ClipRect(
        child: SizedBox(
          width: side,
          height: height,
          child: OverflowBox(
            minWidth: side * 4,
            maxWidth: side * 4,
            minHeight: side * 4,
            maxHeight: side * 4,
            child: Transform.translate(
              offset: Offset(
                (1.5 - art.index % 4) * side,
                (1.5 - art.index ~/ 4) * side,
              ),
              child: Image.asset(
                'assets/settings/glass.png',
                excludeFromSemantics: true,
                fit: BoxFit.fill,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

PreferredSizeWidget detailHeader(BuildContext context, String title) => AppBar(
  backgroundColor: Colors.black,
  surfaceTintColor: Colors.transparent,
  scrolledUnderElevation: 0,
  toolbarHeight: 60,
  leadingWidth: 70,
  centerTitle: false,
  titleSpacing: 0,
  leading: Center(
    child: IconButton(
      tooltip: 'Назад',
      onPressed: () => Navigator.maybePop(context),
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xff090909),
        side: const BorderSide(color: Colors.white24),
      ),
      icon: const Icon(CupertinoIcons.arrow_left, size: 21),
    ),
  ),
  title: Padding(
    padding: const EdgeInsets.only(right: 14),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(title, style: heading),
    ),
  ),
);

class DetailPage extends StatelessWidget {
  const DetailPage(this.title, this.children, {super.key, this.art});
  final String title;
  final List<Widget> children;
  final Glass? art;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: detailHeader(context, title),
    body: SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: ValueKey(title),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (art != null) ...[GlassArt(art!), gap],
            ...children,
          ],
        ),
      ),
    ),
  );
}

Widget section(String text) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 10),
  child: Text(text, style: heading),
);
Widget intro(String title, String caption) => Column(
  children: [
    Text(
      title,
      style: heading.copyWith(fontSize: 24),
      textAlign: TextAlign.center,
    ),
    if (caption.isNotEmpty) ...[
      smallGap,
      Text(caption, textAlign: TextAlign.center, style: subtle),
    ],
    gap,
  ],
);

Widget panel(List<Widget> rows) => Material(
  color: const Color(0xff0c0c0c),
  clipBehavior: Clip.antiAlias,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
    side: const BorderSide(color: Color(0xff262626)),
  ),
  child: Column(
    children: [
      for (final (i, row) in rows.indexed) ...[
        if (i > 0)
          const Divider(
            indent: 16,
            endIndent: 10,
            height: 1,
            color: Color(0xff292929),
          ),
        row,
      ],
    ],
  ),
);

Widget line(
  String title, {
  IconData? icon,
  String? note,
  Widget? end,
  VoidCallback? tap,
}) => InkWell(
  onTap: tap,
  child: Container(
    constraints: const BoxConstraints(minHeight: 50),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, color: Colors.white70, size: 21),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: rowStyle),
              if (note != null)
                Text(note, style: subtle.copyWith(fontSize: 12)),
            ],
          ),
        ),
        if (end != null) ...[
          const SizedBox(width: 6),
          end,
        ] else if (tap != null)
          const Icon(
            CupertinoIcons.chevron_right,
            color: Colors.white54,
            size: 15,
          ),
      ],
    ),
  ),
);

Widget choice(
  String title,
  bool selected,
  VoidCallback? change, {
  IconData? icon,
  String? note,
}) => Semantics(
  checked: selected,
  child: line(
    title,
    icon: icon,
    note: note,
    tap: change,
    end: Icon(
      selected
          ? CupertinoIcons.check_mark_circled_solid
          : CupertinoIcons.circle,
      color: selected ? Colors.white : Colors.white54,
      size: 22,
    ),
  ),
);

Widget toggle(
  String title,
  bool value,
  ValueChanged<bool> change, {
  String? note,
  IconData? icon,
}) => line(
  title,
  note: note,
  icon: icon,
  tap: () => change(!value),
  end: Switch.adaptive(
    value: value,
    onChanged: change,
    activeTrackColor: Colors.white,
    activeThumbColor: Colors.black,
  ),
);

Widget primary(String title, VoidCallback? onPressed, {bool outline = false}) =>
    SizedBox(
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 51),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
          side: outline ? const BorderSide(color: Colors.white54) : null,
          foregroundColor: outline ? Colors.white : Colors.black,
          backgroundColor: outline ? Colors.black : Colors.white,
          textStyle: rowStyle.copyWith(fontSize: 16, fontFamily: "Roboto"),
        ),
        onPressed: onPressed,
        child: Text(title, textAlign: TextAlign.center),
      ),
    );

InputDecoration fieldStyle(String hint, IconData icon) => InputDecoration(
  hintText: hint,
  prefixIcon: Icon(icon, size: 20, color: Colors.white60),
  filled: true,
  fillColor: const Color(0xff101010),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: Colors.white24),
  ),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
);
