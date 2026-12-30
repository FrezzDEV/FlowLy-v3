import '../../core/data/api/flowly_api_service.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import '../../core/firebase/flowly_firebase.dart';
import '../../design_system/style.dart' as ui;
import '../links/flow_link.dart';
import 'playlist_detail_screen.dart';
import 'publication_dialog.dart';
import '../player/models.dart';

class Community {
  static final base = '${FlowLyApiService.communityBase}/public-playlists';
  static final revision = ValueNotifier(0);
  static bool get signedIn =>
      FlowLyFirebase.auth?.currentUser?.isAnonymous == false;

  static Future<dynamic> request(
    String method,
    String path, {
    String? payload,
  }) async {
    final req = http.Request(method, Uri.parse('$base$path'))
      ..followRedirects = false;
    if (path.startsWith('/mine/')) {
      final user = FlowLyFirebase.auth?.currentUser;
      if (user == null || user.isAnonymous) {
        throw const FormatException('Войдите в аккаунт FlowLy в настройках.');
      }
      final token = await user.getIdToken(payload != null);
      if (token == null) {
        throw const FormatException('Войдите в аккаунт заново.');
      }
      req.headers['Authorization'] = 'Bearer $token';
    }
    if (payload != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode({'payload': payload, 'show_author': true});
    }
    final response = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 60)),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const FormatException('Войдите в аккаунт FlowLy в настройках.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const FormatException(
        'Не удалось выполнить запрос. Повторите позже.',
      );
    }
    if (method != 'GET') revision.value++;
    return response.statusCode == 204
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }

  static String snapshot(MusicPlaylist playlist) {
    if (playlist.tracks.isEmpty) {
      throw const FormatException('Сначала добавьте треки.');
    }
    if (playlist.tracks.any(
      (t) => (t.deezerId ?? 0) <= 0 && (t.videoId ?? '').isEmpty,
    )) {
      throw const FormatException(
        'Для публикации выберите плейлист без локальных файлов.',
      );
    }
    final link = FlowLink.snapshot(
      LinkKind.playlist,
      playlist.name,
      playlist.tracks,
    );
    if (link == null) {
      throw const FormatException(
        'Слишком большой плейлист. Попробуйте сократить список.',
      );
    }
    return link.fragment;
  }

  static Future<void> publish(
    BuildContext context,
    MusicPlaylist playlist,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!signedIn) {
        throw const FormatException(
          'Для публикации войдите в аккаунт в настройках.',
        );
      }
      final payload = snapshot(playlist);
      final name = FlowLyFirebase.auth?.currentUser?.displayName?.trim() ?? '';
      final source = context
          .findAncestorRenderObjectOfType<RenderRepaintBoundary>();
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black26,
        builder: (_) => PublicationDialog(
          source: source,
          title: playlist.name,
          author: name.isEmpty || name.contains('@')
              ? 'Слушатель FlowLy'
              : name,
        ),
      );
      if (ok != true) return;
      await request(
        'PUT',
        '/mine/${Uri.encodeComponent(playlist.id)}',
        payload: payload,
      );
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Плейлист опубликован. На главной нажмите «Мои», чтобы управлять публикациями.',
            ),
          ),
        );
      }
    } catch (e) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException
                  ? e.message
                  : 'Не удалось опубликовать плейлист.',
            ),
          ),
        );
      }
    }
  }
}

class CommunitySection extends StatefulWidget {
  const CommunitySection({super.key});
  @override
  State<CommunitySection> createState() => _CommunitySectionState();
}

class _CommunitySectionState extends State<CommunitySection>
    with AutomaticKeepAliveClientMixin {
  bool mine = false;
  StreamSubscription<String?>? account;
  late Future<dynamic> feed = Community.request('GET', '');
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    Community.revision.addListener(_refresh);
    account = FlowLyFirebase.auth
        ?.authStateChanges()
        .map((user) => user?.uid)
        .distinct()
        .listen((_) {
          if (!mounted) return;
          if (mine) {
            mine = false;
            _refresh();
          } else {
            setState(() {});
          }
        });
  }

  @override
  void dispose() {
    account?.cancel();
    Community.revision.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!Community.signedIn) mine = false;
    setState(() => feed = Community.request('GET', mine ? '/mine/list' : ''));
  }

  Future<void> _open(Map item) async {
    try {
      final data = await Community.request('GET', '/${item["id"]}');
      if (!mounted) return;
      final link = FlowLink(
        LinkKind.playlist,
        'shared',
        data['payload'] as String,
      );
      final snapshot = await link.unpack();
      if (!mounted) return;
      final playlist = MusicPlaylist(
        id: 'community_${item["id"]}',
        name: snapshot.name,
        tracks: snapshot.tracks,
        author: data['author'] as String? ?? 'Слушатель FlowLy',
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistDetailScreen(
            playlistId: playlist.id,
            publication: playlist,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Плейлист недоступен. Обновите список.'),
          ),
        );
      }
    }
  }

  Future<void> _remove(Map item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Снять с публикации?'),
        content: Text(
          '«${item["title"]}» исчезнет с главной. Сохранённые копии останутся.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Снять'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Community.request('DELETE', '/mine/${item["local_id"]}');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось снять плейлист с публикации.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    mine ? 'Мои публикации' : 'Плейлисты слушателей',
                    style: ui.sectionHeading,
                  ),
                ),
                if (Community.signedIn || mine)
                  TextButton(
                    onPressed: () {
                      mine = !mine;
                      _refresh();
                    },
                    child: Text(mine ? 'Все' : 'Мои'),
                  ),
              ],
            ),
          ),
          FutureBuilder<dynamic>(
            future: feed,
            builder: (context, state) {
              if (state.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator(minHeight: 2);
              }
              if (state.hasError) {
                return TextButton(
                  onPressed: _refresh,
                  child: const Text('Повторить загрузку'),
                );
              }
              final rows = state.data as List;
              if (rows.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    Community.signedIn
                        ? 'Нажмите на значок глобуса в своём плейлисте, чтобы опубликовать его здесь.'
                        : 'Пока нет публикаций. Войдите в аккаунт, чтобы поделиться своим плейлистом на главной.',
                    style: ui.rowSubtitle,
                  ),
                );
              }
              return SizedBox(
                height: 226,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final item = rows[i] as Map;
                    final cover = item['cover'];
                    return SizedBox(
                      width: 144,
                      child: InkWell(
                        onTap: () => _open(item),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Stack(
                                children: [
                                  Container(
                                    width: 144,
                                    height: 144,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Colors
                                              .primaries[i %
                                                  Colors.primaries.length]
                                              .shade700,
                                          ui.surface,
                                        ],
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.queue_music_rounded,
                                      size: 46,
                                    ),
                                  ),
                                  if (cover != null)
                                    Image.network(
                                      'https://e-cdns-images.dzcdn.net/images/cover/$cover/250x250-000000-80-0-0.jpg',
                                      width: 144,
                                      height: 144,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
                                  if (mine)
                                    Positioned(
                                      right: 4,
                                      top: 4,
                                      child: IconButton.filled(
                                        tooltip: 'Снять с публикации',
                                        icon: const Icon(
                                          Icons.public_off_rounded,
                                        ),
                                        onPressed: () => _remove(item),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: Text(
                                item['title'],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ui.rowTitle,
                              ),
                            ),
                            Text(
                              item['author'] as String? ?? 'Слушатель FlowLy',
                              style: ui.rowSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Треков — ${item["count"]}',
                              style: ui.rowSubtitle,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
