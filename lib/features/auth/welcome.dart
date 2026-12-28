import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'black_hole.dart';

class Welcome extends StatelessWidget {
  const Welcome({
    super.key,
    required this.onCreate,
    required this.onLogin,
    required this.onGoogle,
    this.busy = false,
    this.error,
  });

  final VoidCallback onCreate;
  final VoidCallback onLogin;
  final VoidCallback onGoogle;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: Colors.black,
      minimumSize: const Size.fromHeight(48),
      textStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: SizedBox(
              height: math.max(box.maxHeight, 480.0),
              child: Column(
                children: [
                  const Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: FractionallySizedBox(
                        heightFactor: .90,
                        alignment: Alignment.topCenter,
                        widthFactor: 1,
                        child: BlackHole(),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 26),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          FilledButton(
                            style: button,
                            onPressed: busy ? null : onCreate,
                            child: const Text('Создать аккаунт'),
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            style: button.copyWith(
                              backgroundColor: const WidgetStatePropertyAll(
                                Colors.black,
                              ),
                              foregroundColor: const WidgetStatePropertyAll(
                                Colors.white,
                              ),
                              side: const WidgetStatePropertyAll(
                                BorderSide(color: Colors.white54),
                              ),
                            ),
                            onPressed: busy ? null : onLogin,
                            child: const Text('Войти'),
                          ),
                          const SizedBox(height: 27),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _social(
                                'Войти через Apple',
                                const Icon(Icons.apple, size: 29),
                                () {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Вход через Apple пока недоступен',
                                        ),
                                      ),
                                    );
                                },
                              ),
                              const SizedBox(width: 29),
                              _social(
                                'Войти через Google',
                                busy
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const CustomPaint(
                                        size: Size.square(22),
                                        painter: _GoogleMark(),
                                      ),
                                onGoogle,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _social(String label, Widget icon, VoidCallback action) => IconButton(
    tooltip: label,
    onPressed: busy ? null : action,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(50),
      foregroundColor: Colors.white,
      side: const BorderSide(color: Colors.white54),
      shape: const CircleBorder(),
    ),
    icon: icon,
  );
}

class _GoogleMark extends CustomPainter {
  const _GoogleMark();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2;
    canvas.drawArc(const Rect.fromLTWH(2, 2, 18, 18), -.80, -5.48, false, pen);
    canvas.drawLine(const Offset(11, 11), const Offset(22, 11), pen);
  }

  @override
  bool shouldRepaint(_GoogleMark oldDelegate) => false;
}
