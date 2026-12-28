import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

class PublicationDialog extends StatefulWidget {
  const PublicationDialog({
    super.key,
    required this.title,
    required this.author,
  });
  final String title;
  final String author;

  @override
  State<PublicationDialog> createState() => _PublicationDialogState();
}

class _PublicationDialogState extends State<PublicationDialog> {
  Alignment light = const Alignment(-.8, -1);

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(32);
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x50000000),
                blurRadius: 32,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Listener(
                onPointerMove: reduce
                    ? null
                    : (event) {
                        final size = context
                            .findRenderObject()
                            ?.paintBounds
                            .size;
                        if (size == null) return;
                        setState(
                          () => light = Alignment(
                            (event.localPosition.dx / size.width * 2.4 - 1)
                                .clamp(-1, 1),
                            (event.localPosition.dy / size.height * 4 - 1)
                                .clamp(-1, 1),
                          ),
                        );
                      },
                onPointerUp: (_) =>
                    setState(() => light = const Alignment(-.8, -1)),
                child: AnimatedContainer(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(1.1),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: light,
                      end: -light,
                      colors: const [
                        Color(0xcaffffff),
                        Color(0x28ffffff),
                        Color(0x0affffff),
                        Color(0x66ffffff),
                      ],
                      stops: const [0, .27, .70, 1],
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(31),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xf4454650),
                          Color(0xcc17191e),
                          Color(0xe522232c),
                        ],
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 24, 22, 19),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.public_rounded,
                                color: Colors.white70,
                                size: 20,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Плейлисты слушателей',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Опубликовать на главной?',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              height: 1.12,
                              letterSpacing: -.6,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '«${widget.title}»',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Автор — ${widget.author}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Плейлист увидят все. Его можно будет сохранить в библиотеку. Повторная публикация обновит список треков.',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: Color(0xffdedee4),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.end,
                              children: [
                                TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(78, 46),
                                  ),
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Отмена'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: Colors.black,
                                    minimumSize: const Size(138, 46),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                  ),
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Опубликовать'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
