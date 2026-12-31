import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import '../player/player_controller.dart';

class RoomArtwork extends StatelessWidget {
  const RoomArtwork(this.track, {super.key});
  final PlayerTrack track;
  @override
  Widget build(BuildContext context) {
    final url = track.imageUrl;
    final hue = (track.title.hashCode % 360).toDouble();
    final note = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSLColor.fromAHSL(1, hue, .48, .42).toColor(),
            HSLColor.fromAHSL(1, (hue + 52) % 360, .48, .11).toColor(),
          ],
        ),
      ),
      child: const Icon(Icons.music_note_rounded, color: Colors.white70),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox.square(
        dimension: 56,
        child: ColoredBox(
          color: track.color,
          child: url == null || !url.startsWith('https://')
              ? note
              : CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  memCacheWidth: 180,
                  errorWidget: (_, _, _) => note,
                ),
        ),
      ),
    );
  }
}

class RoomAvatar extends StatelessWidget {
  const RoomAvatar(
    this.name, {
    super.key,
    this.photo,
    this.local,
    this.size = 36,
  });
  final String name;
  final String? photo;
  final File? local;
  final double size;
  @override
  Widget build(BuildContext context) {
    final initial = Text(
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
      style: TextStyle(
        fontSize: size * .44,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
    );
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(1),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white70,
      ),
      child: ClipOval(
        child: ColoredBox(
          color: Color.lerp(
            const Color(0xff322321),
            const Color(0xffa85732),
            name.hashCode % 100 / 100,
          )!,
          child: Center(
            child: local != null
                ? Image.file(
                    local!,
                    fit: BoxFit.cover,
                    width: size,
                    height: size,
                    cacheWidth: 128,
                    errorBuilder: (_, _, _) => initial,
                  )
                : photo?.startsWith('https://') == true
                ? CachedNetworkImage(
                    imageUrl: photo!,
                    fit: BoxFit.cover,
                    width: size,
                    height: size,
                    memCacheWidth: 128,
                    errorWidget: (_, _, _) => initial,
                  )
                : initial,
          ),
        ),
      ),
    );
  }
}
