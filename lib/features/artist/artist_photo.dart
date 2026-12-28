import 'dart:io' show Platform;
import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Look up artist portraits only. Album art and playback use their own sources.
class ArtistPortraits {
  static const _channel = MethodChannel('com.frezzdev.flowly/newpipe');
  static final _cache = <String, ({DateTime until, Future<String?> request})>{};
  static Future<String?> lookup(String name) {
    final key = name.trim().toLowerCase();
    if (!Platform.isAndroid || key.isEmpty) return Future.value();
    final now = DateTime.now();
    final cached = _cache[key];
    if (cached != null && cached.until.isAfter(now)) return cached.request;
    if (_cache.length >= 256) _cache.remove(_cache.keys.first);
    final request = _fetch(name.trim());
    _cache[key] = (
      until: now.add(const Duration(minutes: 2)),
      request: request,
    );
    request.then((value) {
      if (value != null && _cache[key]?.request == request) {
        _cache[key] = (
          until: now.add(const Duration(hours: 12)),
          request: request,
        );
      }
    });
    return request;
  }

  static Future<String?> _fetch(String name) async {
    try {
      final url = await _channel
          .invokeMethod<String>('artistPhoto', {'name': name})
          .timeout(const Duration(seconds: 12));
      if (url != null && url.startsWith('https://')) return url;
    } catch (_) {
      /* Keep the existing catalogue artwork offline. */
    }
    return null;
  }
}

class ArtistPhoto extends StatefulWidget {
  const ArtistPhoto(
    this.name,
    this.fallback, {
    super.key,
    this.size,
    this.alignment = Alignment.center,
  });
  factory ArtistPhoto.fromMap(Map<String, dynamic> item, double size) =>
      ArtistPhoto(
        item['name']?.toString() ?? '',
        (item['picture_big'] ?? item['picture_medium'] ?? item['picture'])
            ?.toString(),
        size: size,
      );
  final String name;
  final String? fallback;
  final double? size;
  final Alignment alignment;
  @override
  State<ArtistPhoto> createState() => _ArtistPhotoState();
}

class _ArtistPhotoState extends State<ArtistPhoto> {
  String? url;
  Timer? timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(ArtistPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) {
      url = null;
      _schedule();
    }
  }

  void _schedule() {
    timer?.cancel();
    if (!TickerMode.valuesOf(context).enabled || url != null) return;
    final name = widget.name;
    timer = Timer(const Duration(milliseconds: 220), () async {
      final result = await ArtistPortraits.lookup(name);
      if (mounted && name == widget.name && result != null)
        setState(() => url = result);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const empty = ColoredBox(
      color: Color(0xff242528),
      child: Icon(Icons.person_outline, color: Colors.white60),
    );
    final previous = widget.fallback ?? '';
    Widget fallback() => previous.isEmpty
        ? empty
        : CachedNetworkImage(
            imageUrl: previous,
            fit: BoxFit.cover,
            alignment: widget.alignment,
            errorWidget: (_, _, _) => empty,
            placeholder: (_, _) => empty,
          );
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: url == null
          ? fallback()
          : CachedNetworkImage(
              imageUrl: url!,
              fit: BoxFit.cover,
              alignment: widget.alignment,
              placeholder: (_, _) => fallback(),
              errorWidget: (_, _, _) => fallback(),
            ),
    );
  }
}
