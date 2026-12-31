import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/data/metadata/track_metadata.dart';
import '../../core/ui/flowly_skeleton.dart';
import '../../design_system/style.dart' as ui;
import 'player_controller.dart';

class AlbumCover extends StatelessWidget {
  const AlbumCover({super.key, required this.track, required this.size});

  final PlayerTrack track;
  final double size;

  static ImageProvider? artworkFor(PlayerTrack track) {
    final path = track.localArtworkPath;
    final url = TrackMetadataService.instance.coverFor(track);
    return path != null && path.isNotEmpty
        ? FileImage(File(path))
        : url == null || url.isEmpty
        ? null
        : NetworkImage(url);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TrackMetadataService.instance,
    builder: (context, _) {
      final source = artworkFor(track);
      final placeholder = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(track.color, ui.brand, .35)!,
              track.color,
              ui.canvas,
            ],
          ),
        ),
        child: Center(
          child: Icon(track.icon, color: Colors.white70, size: size * .44),
        ),
      );
      return SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .08),
          child: source == null
              ? placeholder
              : Image(
                  image: source,
                  fit: BoxFit.cover,
                  frameBuilder: (_, child, frame, _) => frame == null
                      ? FlowLySkeletonBlock(width: size, height: size)
                      : child,
                  errorBuilder: (_, _, _) => placeholder,
                ),
        ),
      );
    },
  );
}
