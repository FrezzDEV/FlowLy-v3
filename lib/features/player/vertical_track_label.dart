import 'package:material_ui/material_ui.dart';

/// The incoming text sizes the stack using its actual width and text scale.
/// The outgoing label is positioned so it cannot affect the new layout.
class VerticalTrackLabel extends StatefulWidget {
  const VerticalTrackLabel({
    super.key,
    required this.text,
    required this.trackKey,
    required this.duration,
    required this.style,
    this.maxLines = 1,
  });

  final String text;
  final String trackKey;
  final Duration duration;
  final TextStyle style;
  final int maxLines;

  @override
  State<VerticalTrackLabel> createState() => _VerticalTrackLabelState();
}

class _VerticalTrackLabelState extends State<VerticalTrackLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition;
  late String _shownText;
  String? _previousText;

  @override
  void initState() {
    super.initState();
    _shownText = widget.text;
    _transition = AnimationController(
      vsync: this,
      value: 1,
      duration: widget.duration,
    )..addStatusListener(_onStatusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _transition.duration = Duration.zero;
      _previousText = null;
      _transition.value = 1;
    } else {
      _transition.duration = widget.duration;
    }
  }

  @override
  void didUpdateWidget(covariant VerticalTrackLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackKey == widget.trackKey &&
        oldWidget.text == widget.text) {
      if (oldWidget.duration != widget.duration) {
        _transition.duration = widget.duration;
      }
      return;
    }

    _transition.stop();
    _previousText = _shownText;
    _shownText = widget.text;
    _transition.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : widget.duration;
    _transition.forward(from: 0);
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _previousText != null &&
        mounted) {
      setState(() => _previousText = null);
    }
  }

  // Keep the transition tied to the visible text edge, not the viewport height.
  // A small fixed offset avoids the large jump on two-line titles.
  static const double _edgeOffset = 4;

  Widget _text(String value) => Text(
    value,
    maxLines: widget.maxLines,
    overflow: TextOverflow.ellipsis,
    softWrap: widget.maxLines > 1,
    style: widget.style,
  );

  @override
  void dispose() {
    _transition
      ..removeStatusListener(_onStatusChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: _transition,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_transition.value);
        return Stack(
          fit: StackFit.passthrough,
          alignment: AlignmentDirectional.centerStart,
          children: [
            if (_previousText != null)
              Positioned.fill(
                child: Opacity(
                  opacity: (1 - t).clamp(0.0, 1.0).toDouble(),
                  child: Transform.translate(
                    offset: Offset(0, -_edgeOffset * t),
                    child: _text(_previousText!),
                  ),
                ),
              ),
            Opacity(
              opacity: t.clamp(0.0, 1.0).toDouble(),
              child: Transform.translate(
                offset: Offset(0, _edgeOffset * (1 - t)),
                child: _text(_shownText),
              ),
            ),
          ],
        );
      },
    ),
  );
}
