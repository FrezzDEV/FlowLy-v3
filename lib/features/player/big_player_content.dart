import 'package:flowly/core/ui/track_count.dart';
import '../../core/storage/track_storage.dart';
import '../links/flow_link.dart';
import 'package:flowly/design_system/style.dart' as ui;
import '../../core/data/metadata/ai_labels.dart';
import 'player_icons.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../../core/ui/flowly_sheet.dart';
import 'artist_tap.dart';
import 'external_catalogs.dart';
import 'sleep_timer_sheet.dart';
import 'player_controller.dart';
import 'vertical_track_label.dart';

class Track {
  const Track(
    this.title,
    this.artist, {
    required this.id,
    required this.playerTrack,
  });

  final String id;
  final String title;
  final String artist;
  final PlayerTrack playerTrack;
}

class BigPlayerContent extends StatefulWidget {
  const BigPlayerContent({
    super.key,
    required this.player,
    required this.active,
    required this.onOpenLyrics,
    required this.onOpenArtist,
  });

  final PlayerController player;
  final bool active;
  final VoidCallback onOpenLyrics;
  final ValueChanged<ArtistCredit> onOpenArtist;

  @override
  State<BigPlayerContent> createState() => BigPlayerContentState();
}

class BigPlayerContentState extends State<BigPlayerContent>
    with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration? _lastElapsed;
  double _t = 0;
  double _shown = 0;
  final ValueNotifier<double> _shownPosition = ValueNotifier<double>(0);

  late Track _track;
  final Map<String, bool> _likes = <String, bool>{};
  DlState _dl = DlState.idle;
  (MusicPlaylist?, MusicPlaylist?)? _observedDownloads;
  (MusicPlaylist?, MusicPlaylist?) get _downloadLists => (
    _player.playlistById(PlayerController.downloadsPlaylistId),
    _player.playlistById(PlayerController.offlinePlaylistId),
  );
  bool _reduceMotion = false;

  PlayerController get _player => widget.player;
  Widget _artistLine(BuildContext context) {
    const style = TextStyle(
      color: Colors.white70,
      fontSize: 16,
      fontWeight: FontWeight.w400,
    );
    final metadata = TrackMetadataService.instance;
    final track = _track.playerTrack;
    final text = metadata.artistLine(track);
    return GestureDetector(
      key: const ValueKey('big-player-artist'),
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final credits = metadata.creditsFor(track);
        final index = artistIndexAt(
          names: [for (final credit in credits) credit.name],
          dx: details.localPosition.dx,
          style: DefaultTextStyle.of(context).style.merge(style),
          textScaler: MediaQuery.textScalerOf(context),
        );
        widget.onOpenArtist(credits[index]);
      },
      child: VerticalTrackLabel(
        text: text,
        trackKey: _track.id,
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 210),
        style: style,
      ),
    );
  }

  double get _durationSeconds =>
      math.max(1.0, _player.currentPlaybackDuration.inMilliseconds / 1000.0);

  String _recordingId(PlayerTrack source) {
    if (source.deezerId != null) return 'd${source.deezerId}';
    if (source.videoId != null) return 'v${source.videoId}';
    return '${source.title}|${source.artist}';
  }

  Track _trackFor(PlayerTrack source) => Track(
    source.title,
    source.artist,
    id: _recordingId(source),
    playerTrack: source,
  );

  @override
  void initState() {
    super.initState();
    _track = _trackFor(_player.currentTrack);
    _t = _player.progress * _durationSeconds;
    _shown = _t;
    _shownPosition.value = _shown;

    _player.addListener(_handlePlayerChanged);
    _player.positionTick.addListener(_handlePlayerChanged);
    _player.setExternalPlaybackClock(widget.active);
    _player.downloadRevision.addListener(_refreshDownload);
    for (final item
        in _player.playlistById(PlayerController.favoritesPlaylistId)?.tracks ??
            const <PlayerTrack>[]) {
      _likes[_recordingId(item)] = true;
    }

    _ticker = createTicker(_onTick);
    if (widget.active) _ticker.start();
    _observedDownloads = _downloadLists;
    _dl = _downloadState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(covariant BigPlayerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    _lastElapsed = null;
    if (widget.active) {
      // Re-sync to the internal playback clock after the mini-player was active.
      _t = (_player.progress * _durationSeconds)
          .clamp(0.0, _durationSeconds)
          .toDouble();
      _shown = _t;
      _shownPosition.value = _shown;
      _player.setExternalPlaybackClock(true);
      _ticker.start();
    } else {
      _ticker.stop();
      _player.setExternalPlaybackClock(false);
    }
  }

  void _onTick(Duration elapsed) {
    final previous = _lastElapsed;
    _lastElapsed = elapsed;
    if (previous == null) return;
    final dt = (elapsed - previous).inMicroseconds / 1000000.0;
    if (dt <= 0) return;

    _t = (_player.progress * _durationSeconds)
        .clamp(0.0, _durationSeconds)
        .toDouble();
    _shown += (_t - _shown) * math.min(1.0, dt * 12.0).toDouble();
    _shownPosition.value = _shown.clamp(0.0, _durationSeconds).toDouble();
  }

  void _handlePlayerChanged() {
    final next = _trackFor(_player.currentTrack);
    if (next.id != _track.id) {
      _track = next;
      _t = (_player.progress * _durationSeconds)
          .clamp(0.0, _durationSeconds)
          .toDouble();
      _shown = _t;
      _shownPosition.value = _shown;
      _refreshLike();
      _refreshDownload();
      if (mounted) setState(() {});
      return;
    }

    final favorite = _isFavorite(_track);
    if (_likes[_track.id] != favorite && mounted) {
      setState(() => _likes[_track.id] = favorite);
    }
    // Position updates should not rescan the entire offline library.
    if (_downloadLists != _observedDownloads) _refreshDownload();
  }

  bool _isFavorite(Track track) => _player.isTrackFavorite(track.playerTrack);

  void _refreshLike() {
    final liked = _isFavorite(_track);
    if (_likes[_track.id] == liked || !mounted) return;
    setState(() => _likes[_track.id] = liked);
  }

  void _onLikeTap() {
    final liked = !(_likes[_track.id] ?? _isFavorite(_track));
    setState(() => _likes[_track.id] = liked);
    if (liked) {
      unawaited(
        _player.addTrackToPlaylist(
          PlayerController.favoritesPlaylistId,
          _track.playerTrack,
        ),
      );
    } else {
      unawaited(
        _player.removeTrackFromPlaylist(
          PlayerController.favoritesPlaylistId,
          _track.playerTrack,
        ),
      );
    }
  }

  DlState _downloadState() {
    final item = _track.playerTrack;
    if (_player.isDownloadInProgress(item)) return DlState.busy;
    return _player.hasDownload(item) ? DlState.done : DlState.idle;
  }

  void _refreshDownload() {
    if (!mounted) return;
    _observedDownloads = _downloadLists;
    final next = _downloadState();
    if (_dl != next) setState(() => _dl = next);
  }

  Future<void> _startDownload() async {
    final item = _track.playerTrack;
    if (_player.isDownloadInProgress(item)) return;
    try {
      await _player.downloadTrack(item);
    } on DownloadCancelled {
      return;
    } on TrackFolderException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось скачать трек. Проверь подключение и повтори попытку.',
          ),
        ),
      );
    }
  }

  Future<void> _onDownloadTap() async {
    switch (_dl) {
      case DlState.idle:
        await _startDownload();
        break;
      case DlState.busy:
        final item = _track.playerTrack;
        final cancel = _player.pendingCancellation(item);
        if (cancel != null &&
            await showDeleteDialog(
                  context,
                  item,
                  disableAnimations: _reduceMotion,
                  cancelTransfer: true,
                ) ==
                true) {
          cancel();
        }
        break;
      case DlState.done:
        final target = _track;
        if (!await _player.verifyDownload(target.playerTrack)) {
          if (mounted && target.id == _track.id) await _startDownload();
          return;
        }
        if (!mounted || target.id != _track.id) return;
        final ok = await showDeleteDialog(
          context,
          target.playerTrack,
          disableAnimations: _reduceMotion,
        );
        if (ok != true || !mounted) return;
        try {
          await _player.removeDownload(target.playerTrack);
        } on TrackFolderException {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Не удалось удалить файл. Проверьте доступ к папке.',
                ),
              ),
            );
          }
          return;
        }
        _refreshDownload();
        break;
    }
  }

  Future<void> _shareCurrentTrack() async {
    final link = FlowLink.track(_track.playerTrack);
    await SharePlus.instance.share(
      ShareParams(
        title: 'FlowLy',
        text:
            '${_track.title} — ${_track.artist}\n${link ?? 'Слушаю в FlowLy'}',
      ),
    );
  }

  Future<void> _reportCurrentTrackAsAi() async {
    final deezerId = _track.playerTrack.deezerId;
    if (deezerId == null) return;
    final confirmed = await showFlowLySheet<bool>(
      context,
      (sheetContext) => FlowLySheet(
        title: 'Пожаловаться на ИИ-трек',
        subtitle:
            'Отправить команде FlowLy жалобу на возможную ИИ-генерацию этого трека?',
        actionLabel: 'Отправить',
        onAction: () => Navigator.pop(sheetContext, true),
        children: const [],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FlowLyApiService.instance.reportAiTrack(deezerId);
      await AiLabels.instance.markReported(deezerId);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Жалоба отправлена')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось отправить жалобу')),
        );
      }
    }
  }

  void _seek(double value) {
    _t = (value * _durationSeconds).clamp(0.0, _durationSeconds).toDouble();
    _shown = _t;
    _shownPosition.value = _shown;
    _player.seek(value.clamp(0.0, 1.0).toDouble());
  }

  static String _formatSeconds(double value) {
    final total = value.floor().clamp(0, 24 * 60 * 60);
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _player.downloadRevision.removeListener(_refreshDownload);
    _player.removeListener(_handlePlayerChanged);
    _player.positionTick.removeListener(_handlePlayerChanged);
    _player.setExternalPlaybackClock(false);
    _ticker.dispose();
    _shownPosition.dispose();
    super.dispose();
  }

  Future<void> showQueue() async {
    const queueColor = Color(0xFF202020);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: queueColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => AnimatedBuilder(
        animation: _player,
        builder: (context, _) {
          final tracks = _player.queue;
          final currentIndex = _player.currentQueueIndex;
          final visibleTracks = tracks.isEmpty
              ? <PlayerTrack>[_player.currentTrack]
              : tracks;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * .72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 12, bottom: 18),
                      decoration: BoxDecoration(
                        color: Colors.white30,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Очередь воспроизведения',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          trackCountLabel(visibleTracks.length),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      proxyDecorator: (child, index, animation) => Material(
                        color: queueColor,
                        surfaceTintColor: Colors.transparent,
                        child: child,
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: visibleTracks.length,
                      onReorderItem: (from, to) =>
                          _player.moveInQueue(from, to > from ? to + 1 : to),
                      itemBuilder: (context, index) {
                        final track = visibleTracks[index];
                        final isCurrent =
                            index == currentIndex ||
                            (currentIndex < 0 && index == 0);
                        // Only what is still to play can be moved or removed.
                        final canEdit = !isCurrent && index > currentIndex;
                        final key = ValueKey(
                          'queue:${track.deezerId ?? track.videoId}:'
                          '${track.title}:${track.artist}',
                        );
                        final row = ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 46,
                              height: 46,
                              child:
                                  track.imageUrl != null &&
                                      track.imageUrl!.isNotEmpty
                                  ? Image.network(
                                      track.imageUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => ColoredBox(
                                        color: track.color,
                                        child: const Icon(
                                          Icons.music_note_rounded,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    )
                                  : ColoredBox(
                                      color: track.color,
                                      child: const Icon(
                                        Icons.music_note_rounded,
                                        color: Colors.white70,
                                      ),
                                    ),
                            ),
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: isCurrent
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            isCurrent
                                ? 'Сейчас играет · ${track.artist}'
                                : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent
                                  ? Colors.white70
                                  : Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                          trailing: isCurrent
                              ? PlayingBarsIcon(isPlaying: _player.isPlaying)
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _formatSeconds(
                                        track.playbackDuration.inSeconds
                                            .toDouble(),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white38,
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (canEdit)
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: const SizedBox(
                                          width: 40,
                                          height: 44,
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                          onTap: isCurrent
                              ? () => Navigator.of(sheetContext).pop()
                              : () {
                                  Navigator.of(sheetContext).pop();
                                  unawaited(_player.playQueuedTrack(track));
                                },
                        );
                        if (!canEdit) return KeyedSubtree(key: key, child: row);
                        return Dismissible(
                          key: key,
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 22),
                            color: Colors.red.withValues(alpha: .18),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                            ),
                          ),
                          onDismissed: (_) => _player.removeFromQueue(track),
                          child: row,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final duration = _durationSeconds;
    final canPause = _player.isPlaying || _player.isRecoveringStream;
    final padding = MediaQuery.paddingOf(context);
    final compact = MediaQuery.sizeOf(context).height - padding.vertical < 710;
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VerticalTrackLabel(
                      text: _track.title,
                      trackKey: _track.id,
                      duration: _reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 230),
                      maxLines: 2,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: TrackMetadataService.instance,
                      builder: (context, _) => _artistLine(context),
                    ),
                    if (_player.isRecoveringStream ||
                        _player.playbackError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _player.isRecoveringStream
                              ? 'Восстанавливаем поток…'
                              : _player.playbackError!,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  SizedBox.square(
                    dimension: 44,
                    child: IconButton(
                      tooltip: 'Источник воспроизведения',
                      padding: EdgeInsets.zero,
                      iconSize: 22,
                      color: _player.playingCatalog == null
                          ? Colors.white70
                          : Colors.white,
                      icon: const Icon(Icons.graphic_eq_rounded),
                      onPressed: () =>
                          showCatalogs(context, _track.playerTrack),
                    ),
                  ),
                  SizedBox.square(
                    dimension: 44,
                    child: IconButton(
                      tooltip: 'Пожаловаться',
                      padding: EdgeInsets.zero,
                      iconSize: 22,
                      icon: const Icon(
                        Icons.report_outlined,
                        color: Colors.white70,
                      ),
                      onPressed: () => unawaited(_reportCurrentTrackAsAi()),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              _LikeAction(
                liked: _likes[_track.id] ?? _isFavorite(_track),
                key: ValueKey('favorite-${_track.id}'),
                ink: ink,
                onTap: _onLikeTap,
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 28),
          ValueListenableBuilder<double>(
            valueListenable: _shownPosition,
            builder: (context, seconds, _) => Column(
              children: [
                Material(
                  color: Colors.transparent,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayColor: Colors.transparent,
                      trackHeight: 4,
                    ),
                    child: Slider(
                      value: (seconds / duration).clamp(0.0, 1.0).toDouble(),
                      onChanged: _seek,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatSeconds(seconds),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (_dl == DlState.busy)
                        Flexible(
                          child: ValueListenableBuilder<int>(
                            valueListenable: _player.downloadRevision,
                            builder: (context, _, _) => Text(
                              _player.downloadStageOf(_track.playerTrack) ?? '',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      Text(
                        _formatSeconds(duration),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 6 : 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoundAction(
                icon: Icons.share_rounded,
                label: 'Поделиться треком',
                onTap: () => unawaited(_shareCurrentTrack()),
              ),
              _RoundAction(
                icon: Icons.skip_previous_rounded,
                label: 'Предыдущий трек',
                onTap: _player.previous,
              ),
              Semantics(
                button: true,
                label: canPause ? 'Пауза' : 'Играть',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _player.togglePlay,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                      color: ui.defaultStyle ? Colors.white : ui.brand,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      canPause ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 42,
                    ),
                  ),
                ),
              ),
              _RoundAction(
                icon: Icons.skip_next_rounded,
                label: 'Следующий трек',
                onTap: _player.next,
              ),
              _DownloadAction(
                state: _dl,
                revision: _player.downloadRevision,
                progress: () => _player.downloadProgressOf(_track.playerTrack),
                ink: ink,
                key: ValueKey('download-${_track.id}'),
                onTap: () => unawaited(_onDownloadTap()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Перемешать',
                onPressed: _player.toggleShuffle,
                color: _player.isShuffled ? Colors.white : Colors.white60,
                icon: const Icon(Icons.shuffle_rounded),
              ),
              IconButton(
                tooltip: switch (_player.repeatMode) {
                  PlaybackRepeatMode.off => 'Повтор выключен',
                  PlaybackRepeatMode.one => 'Повтор трека',
                  PlaybackRepeatMode.all => 'Повтор очереди',
                },
                onPressed: _player.cycleRepeatMode,
                color: _player.repeatMode == PlaybackRepeatMode.off
                    ? Colors.white60
                    : Colors.white,
                icon: Icon(
                  _player.repeatMode == PlaybackRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenLyrics,
                child: const _LyricsLetterButton(),
              ),
              IconButton(
                tooltip: 'Таймер сна',
                onPressed: () => unawaited(showSleepTimerSheet(context)),
                color: _player.hasSleepTimer ? Colors.white : Colors.white60,
                icon: const Icon(Icons.bedtime_outlined),
              ),
              IconButton(
                tooltip: 'Очередь',
                onPressed: () => unawaited(showQueue()),
                color: Colors.white,
                icon: const Icon(Icons.queue_music_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(child: Icon(icon, color: Colors.white, size: 26)),
      ),
    ),
  );
}

class _LikeAction extends StatelessWidget {
  const _LikeAction({
    required this.liked,
    super.key,
    required this.ink,
    required this.onTap,
  });

  final bool liked;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: liked,
    label: liked ? 'Убрать из избранного' : 'Добавить в избранное',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: FavoriteIcon(liked: liked, ink: ink),
        ),
      ),
    ),
  );
}

class _DownloadAction extends StatelessWidget {
  const _DownloadAction({
    super.key,
    required this.state,
    required this.revision,
    required this.progress,
    required this.ink,
    required this.onTap,
  });

  final DlState state;
  final ValueListenable<int> revision;
  final double? Function() progress;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: switch (state) {
      DlState.done => 'Удалить из загрузок',
      DlState.busy => 'Отменить загрузку',
      DlState.idle => 'Скачать трек',
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: ValueListenableBuilder<int>(
            valueListenable: revision,
            builder: (context, _, _) => PlayerDownloadIcon(
              state: state,
              ink: ink,
              progress: state == DlState.busy ? progress() : null,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<bool?> showDeleteDialog(
  BuildContext context,
  PlayerTrack track, {
  required bool disableAnimations,
  bool cancelTransfer = false,
}) {
  return showGeneralDialog<bool>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Закрыть',
    barrierColor: Colors.black.withValues(alpha: .5),
    transitionDuration: disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, __) =>
        _DeleteDialog(track: track, cancelTransfer: cancelTransfer),
    transitionBuilder: (ctx, animation, _, child) {
      if (disableAnimations) return child;
      final curve = CurvedAnimation(
        parent: animation,
        curve: const Cubic(.3, 1.3, .5, 1),
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .05),
            end: Offset.zero,
          ).animate(curve),
          child: ScaleTransition(
            scale: Tween<double>(begin: .92, end: 1).animate(curve),
            child: child,
          ),
        ),
      );
    },
  );
}

class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({required this.track, required this.cancelTransfer});
  final bool cancelTransfer;
  final PlayerTrack track;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final title = cancelTransfer ? 'Отменить загрузку?' : 'Удалить трек?';
    final body = cancelTransfer
        ? 'Загрузка трека «${track.title}» — ${track.artist} остановится. Незавершённый файл будет удалён.'
        : 'Трек «${track.title}» от автора ${track.artist} будет удалён из загрузок.';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: '$title $body',
          child: Material(
            color: scheme.surface,
            elevation: 16,
            shadowColor: Colors.black.withValues(alpha: .24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: ink.withValues(alpha: .1)),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    body,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: TextButton(
                            autofocus: true,
                            onPressed: () => Navigator.of(context).pop(false),
                            style: TextButton.styleFrom(
                              backgroundColor: ink.withValues(alpha: .1),
                              foregroundColor: ink,
                              shape: const StadiumBorder(),
                              overlayColor: Colors.transparent,
                            ),
                            child: const Text('Нет'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: TextButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFFE0313F),
                              foregroundColor: Colors.white,
                              shape: const StadiumBorder(),
                              overlayColor: Colors.transparent,
                            ),
                            child: const Text('Да'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricsLetterButton extends StatelessWidget {
  const _LyricsLetterButton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Текст песни',
    child: Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF24262B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: const Text(
        'Т',
        style: TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          height: 1,
          letterSpacing: -1.2,
        ),
      ),
    ),
  );
}
