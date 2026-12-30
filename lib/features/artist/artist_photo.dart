import '../../core/data/metadata/track_metadata.dart';
import 'dart:io' show Platform;
import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Look up artist portraits only. Album art and playback use their own sources.
class ArtistPortraits {
  static const deadline = Duration(seconds: 3);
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

  static Future<ImageProvider?> provider(String name) async {
    final key = 'ytm-artist:${name.trim().toLowerCase()}';
    // Resolve a warm portrait even after a restart, without waiting on a
    // second network lookup. CachedNetworkImage handles revalidation.
    try {
      final hit = await CachedNetworkImageProvider.defaultCacheManager
          .getFileFromCache(key);
      if (hit != null && hit.validTill.isAfter(DateTime.now())) {
        return CachedNetworkImageProvider(hit.originalUrl, cacheKey: key);
      }
    } catch (_) {
      // Fall through when the cache was cleared or is unavailable.
    }
    final url = await lookup(name);
    return url == null ? null : CachedNetworkImageProvider(url, cacheKey: key);
  }

  static Future<String?> _fetch(String name) async {
    try {
      final url = await _channel
          .invokeMethod<String>('artistPhoto', {'name': name})
          .timeout(deadline);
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
    this.portraitLoader,
    this.alignment = Alignment.center,
  });
  factory ArtistPhoto.fromMap(Map<String, dynamic> item, double size) =>
      ArtistPhoto(
        item['name']?.toString() ?? '',
        (item['picture_big'] ?? item['picture_medium'] ?? item['picture'])
            ?.toString(),
        size: size,
      );
  final Future<ImageProvider?> Function(String name)? portraitLoader;
  final String name;
  final String? fallback;
  final double? size;
  final Alignment alignment;
  @override
  State<ArtistPhoto> createState() => _ArtistPhotoState();
}

class _ArtistPhotoState extends State<ArtistPhoto> {
  ImageProvider? _portrait;
  Timer? _deadline;
  bool _useFallback = false;
  bool _visible = false;
  Future<ArtistCredit>? _catalogue;
  String? _catalogueUrl;

  void _fallback() {
    _useFallback = true;
    _portrait = null;
    final name = widget.name.trim();
    if (name.isEmpty ||
        (widget.fallback ?? '').isNotEmpty ||
        _catalogue != null) {
      return;
    }
    final request = _catalogue = TrackMetadataService.instance.resolveArtist(
      ArtistCredit(name),
    );
    request.then((credit) {
      if (mounted && request == _catalogue && credit.picture != null) {
        setState(() => _catalogueUrl = credit.picture);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled == _visible) return;
    _visible = enabled;
    if (enabled) {
      _start();
    } else if (_deadline?.isActive == true) {
      _reset();
    }
  }

  @override
  void didUpdateWidget(ArtistPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name ||
        oldWidget.portraitLoader != widget.portraitLoader) {
      _reset();
      _start();
    }
  }

  void _reset() {
    _deadline?.cancel();
    _deadline = null;
    _portrait = null;
    _useFallback = false;
    _catalogue = null;
    _catalogueUrl = null;
  }

  // One deadline for artist lookup, network transfer and first decoded frame.
  // Never build a second network image as a loading placeholder.
  void _start() {
    if (!_visible || _deadline != null || _useFallback) return;
    final loader = widget.portraitLoader;
    if (widget.name.trim().isEmpty || (!Platform.isAndroid && loader == null)) {
      _fallback();
      return;
    }
    final timer = _deadline = Timer(ArtistPortraits.deadline, () {
      setState(_fallback);
    });
    (loader ?? ArtistPortraits.provider)(widget.name).then((image) {
      if (timer.isActive && image != null) setState(() => _portrait = image);
    });
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const empty = ColoredBox(
      color: Color(0xff242528),
      child: Icon(Icons.person_outline, color: Colors.white60),
    );
    final previous = (widget.fallback ?? '').isNotEmpty
        ? widget.fallback!
        : _catalogueUrl ?? '';
    final primary = _portrait;
    Widget photo = empty;
    if (_useFallback && previous.isNotEmpty) {
      photo = CachedNetworkImage(
        imageUrl: previous,
        fit: BoxFit.cover,
        alignment: widget.alignment,
        errorWidget: (_, _, _) => empty,
        placeholder: (_, _) => empty,
      );
    } else if (primary != null) {
      final timer = _deadline;
      photo = Image(
        key: ValueKey(widget.name),
        image: primary,
        fit: BoxFit.cover,
        alignment: widget.alignment,
        frameBuilder: (_, child, frame, _) {
          if (frame == null) return empty;
          timer?.cancel();
          return child;
        },
        errorBuilder: (_, _, _) => empty,
      );
    }
    return SizedBox(width: widget.size, height: widget.size, child: photo);
  }
}
