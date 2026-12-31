part of 'player_controller.dart';

extension _DownloadJobs on PlayerController {
  Future<void> _prefetchNextTrack() async {
    if (_playQueue.isEmpty || debugStartPlayback != null) return;
    final current = _currentTrack;
    final currentIndex = _playQueue.indexWhere(
      (item) => _sameTrack(item, current),
    );
    final nextIndex = currentIndex + 1;
    if (currentIndex < 0 || nextIndex >= _playQueue.length) return;

    final next = _playQueue[nextIndex];
    if ((next.deezerId == null && next.videoId == null) ||
        next.localAudioPath != null) {
      return;
    }
    // Saving traffic: do not buffer a track that may be skipped.
    if (PlaybackSettings.instance.dataSaver &&
        await PlaybackSettings.instance.isMetered() == true) {
      return;
    }
    final downloaded = _downloadedTracks.any((item) => _sameTrack(item, next));
    if (downloaded) return;

    final key = _downloadKey(next);
    if (await _prefetch.has(key)) return;
    if (!_prefetchingTracks.add(key)) return;

    final client = http.Client();
    File? partialFile;
    var completed = false;
    try {
      // Resolve and buffer the next track into temporary cache, not the
      // user's Downloads playlist. The file is promoted to the active player
      // when the user advances to that track.
      final videoId = await _videoIdCandidates(
        next,
      ).first.timeout(PlayerController._transferTimeout);
      if (!_sameTrack(_currentTrack, current) || videoId.contains(':')) return;
      final stream = await NewPipeStreamService.instance
          .resolveAudioStream(videoId)
          .timeout(PlayerController._transferTimeout);
      if (!_sameTrack(_currentTrack, current)) return;

      final temporaryRoot = await getTemporaryDirectory();
      final cacheDirectory = Directory('${temporaryRoot.path}/flowly-prefetch');
      await cacheDirectory.create(recursive: true);
      final extension = stream.extension.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '',
      );
      partialFile = File(
        '${cacheDirectory.path}/$key.${extension.isEmpty ? 'audio' : extension}.part',
      );
      final request = http.Request('GET', Uri.parse(stream.url))
        ..headers['Accept'] = '*/*'
        ..headers['User-Agent'] = 'FlowLy/$flowLyVersion (Android)';
      final response = await client
          .send(request)
          .timeout(PlayerController._transferTimeout);
      if (response.statusCode != 200) {
        throw HttpException('Prefetch HTTP ${response.statusCode}.');
      }
      const maxPrefetchBytes = 64 * 1024 * 1024;
      final total = response.contentLength;
      if (total != null && total > maxPrefetchBytes) return;

      await _writeAudio(
        response,
        partialFile,
        extension,
        maxBytes: maxPrefetchBytes,
        idleTimeout: PlayerController._transferTimeout,
        onProgress: (_, _) {
          if (!_sameTrack(_currentTrack, current)) {
            throw const DownloadCancelled();
          }
        },
      );
      if (!_sameTrack(_currentTrack, current)) return;
      final latestCurrentIndex = _playQueue.indexWhere(
        (item) => _sameTrack(item, current),
      );
      if (latestCurrentIndex < 0 ||
          latestCurrentIndex + 1 >= _playQueue.length ||
          !_sameTrack(_playQueue[latestCurrentIndex + 1], next)) {
        return;
      }

      final finalFile = File(
        '${cacheDirectory.path}/$key.${DateTime.now().microsecondsSinceEpoch}.${extension.isEmpty ? 'audio' : extension}',
      );
      if (await finalFile.exists()) await finalFile.delete();
      await partialFile.rename(finalFile.path);
      partialFile = null;
      completed = true;
      await _prefetch.put(key, finalFile);
    } catch (_) {
      // Prefetch is opportunistic; normal playback remains the fallback.
    } finally {
      if (!completed && partialFile != null) {
        try {
          if (await partialFile.exists()) await partialFile.delete();
        } catch (_) {}
      }
      client.close();
      _prefetchingTracks.remove(key);
    }
  }

  // Await only the next lookup while the transfer is active. Cancelling during
  // a slow metadata search must not wait for the provider's timeout.
  Stream<String> _downloadCandidates(
    PlayerTrack track,
    _Transfer transfer,
  ) async* {
    final rows = StreamIterator(
      _videoIdCandidates(
        track,
        isCancelled: () => transfer.cancelled,
        includeStreamingOnly: false,
      ),
    );
    var found = false;
    try {
      while (await transfer.untilStopped(
        rows.moveNext().timeout(const Duration(seconds: 60)),
      )) {
        if (!rows.current.contains(':')) {
          found = true;
          yield rows.current;
        }
        transfer.check();
      }
      if (!found && !transfer.cancelled) {
        unawaited(
          _diagnostics.report(
            track,
            'youtube_music',
            'download',
            StateError('no match'),
            reason: 'no_match',
          ),
        );
      }
    } catch (error) {
      if (!transfer.cancelled) {
        unawaited(
          _diagnostics.report(track, 'youtube_music', 'download', error),
        );
      }
      rethrow;
    } finally {
      unawaited(rows.cancel().catchError((Object _) {}));
    }
  }

  Future<ResolvedAudioStream> _fetchAudio(
    PlayerTrack track,
    _Transfer transfer,
    File staged,
    void Function(int, int?)? onProgress,
  ) async {
    late ResolvedAudioStream resolved;
    var retries = 0;
    void reset(String stage) {
      transfer.stage = stage;
      transfer.unknownLength = false;
      transfer.progress = null;
      downloadRevision.value++;
    }

    await openFirstPlayable(
      _downloadCandidates(track, transfer),
      (candidate) async {
        transfer.check();
        reset('Поиск источника');
        transfer.check();
        try {
          final stream = await transfer.untilStopped(
            NewPipeStreamService.instance.resolveAudioStream(candidate),
          );
          transfer.check();
          await _receiveAudio(candidate, stream, transfer, staged, onProgress);
          transfer.check();
          resolved = stream;
        } catch (error) {
          transfer.check();
          transfer.canResume =
              (error is _InterruptedAudio ||
                  error is TimeoutException ||
                  error is SocketException ||
                  error is http.ClientException ||
                  error is PlatformException ||
                  error is _DownloadHttpError &&
                      (error.status >= 500 ||
                          const [403, 408, 410, 429].contains(error.status))) &&
              await _DownloadResume.fresh(staged) &&
              await staged.length() >= 16;
          if (!transfer.canResume) await _DownloadResume.discard(staged);
          if (error is! FileSystemException && !transfer.cancelled) {
            unawaited(
              _diagnostics.report(
                track,
                'youtube_music',
                'download',
                error is _DownloadHttpError
                    ? FlowLyApiException('Audio HTTP', statusCode: error.status)
                    : error,
                reason: error is FormatException ? 'invalid_audio' : null,
              ),
            );
          }
          rethrow;
        }
      },
      isCancelled: () => transfer.cancelled,
      fatal: (error) =>
          error is FileSystemException ||
          error is DownloadCancelled ||
          error is _DownloadHttpError && error.status == 429,
      maxRetries: 3,
      retryable: (error) =>
          transfer.canResume ||
          retries == 0 &&
              (error is TimeoutException ||
                  error is PlatformException &&
                      error.code == 'NEWPIPE_TIMEOUT' ||
                  error is SocketException ||
                  error is http.ClientException ||
                  error is _DownloadHttpError &&
                      (const [403, 408, 410].contains(error.status) ||
                          error.status >= 500)),
      beforeRetry: () {
        if (transfer.canResume) {
          transfer.stage = 'Ожидание докачивания';
          downloadRevision.value++;
        } else {
          reset('Повторная попытка');
        }
        final delay = (retryDelay ~/ 2) * (1 << retries++);
        return transfer.untilStopped(Future<void>.delayed(delay));
      },
    );
    transfer.check();
    return resolved;
  }

  Future<void> _receiveAudio(
    String candidate,
    ResolvedAudioStream stream,
    _Transfer transfer,
    File staged,
    void Function(int, int?)? onProgress,
  ) async {
    var resume = await _DownloadResume.read(staged, candidate, stream);
    while (true) {
      transfer.check();
      final request = http.Request('GET', Uri.parse(stream.url));
      request.headers['Accept'] = '*/*';
      request.headers['Accept-Encoding'] = 'identity';
      request.headers['User-Agent'] = 'FlowLy/$flowLyVersion (Android)';
      if (resume != null) {
        request.headers['Range'] = 'bytes=${resume.start}-';
        if (resume.validator != null) {
          request.headers['If-Range'] = resume.validator!;
        }
      }
      transfer.stage = resume == null ? 'Ожидание ответа' : 'Докачивание';
      if (resume != null) {
        transfer.progress = transferFraction(resume.offset, resume.total);
      }
      downloadRevision.value++;
      transfer.check();
      final response = await transfer.untilStopped(
        transfer.client
            .send(request)
            .timeout(PlayerController._transferTimeout),
      );
      transfer.check();
      if (response.statusCode == 200) {
        // If-Range mismatch or server without range support: replace the old bytes.
        resume = null;
      } else if (resume == null || !resume.accepts(response)) {
        await response.stream.listen(null).cancel();
        if (resume != null &&
            const [206, 412, 416].contains(response.statusCode)) {
          await _DownloadResume.discard(staged);
          resume = null;
          continue;
        }
        throw _DownloadHttpError(response.statusCode);
      }
      try {
        await _saveResponse(
          candidate,
          response,
          stream,
          transfer,
          staged,
          resume,
          onProgress,
        );
        return;
      } on _RangeMismatch {
        if (resume == null) rethrow;
        await _DownloadResume.discard(staged);
        resume = null;
      }
    }
  }

  Future<void> _saveResponse(
    String candidate,
    http.StreamedResponse response,
    ResolvedAudioStream stream,
    _Transfer transfer,
    File staged,
    _DownloadResume? resume,
    void Function(int, int?)? onProgress,
  ) async {
    transfer.stage = resume == null ? 'Скачивание' : 'Докачивание';
    final size = resume?.total ?? response.contentLength;
    transfer.unknownLength = size == null;
    transfer.progress = transferFraction(resume?.offset ?? 0, size);
    downloadRevision.value++;
    if (resume == null) {
      await _DownloadResume.begin(staged, candidate, stream, response);
    }
    await _writeAudio(
      response,
      staged,
      stream.extension,
      transfer: transfer,
      resume: resume,
      idleTimeout: PlayerController._transferTimeout,
      onProgress: (received, total) {
        final before = transfer.progress;
        final value = transferFraction(received, total);
        transfer.progress = value;
        onProgress?.call(received, total);
        if (value != null &&
            (before == null ||
                (before * 100).floor() != (value * 100).floor())) {
          downloadRevision.value++;
        }
      },
    );
  }

  Future<String> _runTransfer(
    PlayerTrack track,
    String key,
    _Transfer transfer,
    void Function(int received, int? total)? onProgress,
  ) async {
    final id = track.deezerId;
    final videoId = track.videoId;
    final playlistId = transfer.playlistId;
    final client = transfer.client;
    File? partialFile;
    try {
      // Let both the batch and the offline job acquire the transfer first.
      await (transfer.previous ?? Future<void>.value());
      transfer.check();
      downloadRevision.value++;
      final folder = await TrackFolder.current();
      transfer.check();
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/downloads');
      await directory.create(recursive: true);
      final safeId =
          id?.toString() ??
          'yt_${videoId!.replaceAll(RegExp(r"[^A-Za-z0-9_-]"), "_")}';
      final kind = playlistId == PlayerController.offlinePlaylistId
          ? 'offline'
          : 'manual';
      final staged = File('${directory.path}/$safeId.$kind.part');
      transfer.staged = partialFile = staged;
      transfer.canResume = await _DownloadResume.fresh(staged);
      transfer.check();
      final stream = await _fetchAudio(track, transfer, staged, onProgress);
      transfer.canResume = false;
      final metadata = _DownloadResume.metadata(staged);
      if (await metadata.exists()) await metadata.delete();
      final destination = File('${directory.path}/$safeId.${stream.extension}');
      transfer.check();
      transfer.stage = 'Сохранение';
      downloadRevision.value++;
      final withArtwork = await transfer.untilStopped(
        _cacheTrackArtwork(track, client: client),
      );
      transfer.check();
      final String savedPath;
      if (folder.uri == null) {
        partialFile.renameSync(destination.path);
        savedPath = destination.path;
        partialFile = null;
      } else {
        try {
          savedPath = await folder.publish(
            partialFile,
            '${track.artist} — ${track.title}',
            stream.extension,
          );
        } catch (_) {
          throw const TrackFolderException();
        }
        try {
          await partialFile.delete();
        } catch (_) {
          // Startup cleanup also collects unreferenced staging files.
        }
        partialFile = null;
        if (transfer.cancelled) {
          await TrackFolder.remove(savedPath);
          throw const DownloadCancelled();
        }
      }
      _readablePaths.add(savedPath);
      _activeDownloads.remove(key);
      final downloadsIndex = _playlists.indexWhere(
        (playlist) => playlist.id == playlistId,
      );
      if (downloadsIndex >= 0) {
        final downloads = _playlists[downloadsIndex];
        final tracks = [...downloads.tracks];
        final existingIndex = tracks.indexWhere(
          (item) => _sameTrack(item, track),
        );
        final downloaded = withArtwork.copyWith(localAudioPath: savedPath);
        if (existingIndex >= 0) {
          tracks[existingIndex] = downloaded;
        } else {
          tracks.add(downloaded);
        }
        final updated = [..._playlists];
        updated[downloadsIndex] = downloads.copyWith(tracks: tracks);
        _playlists = updated;
        _libraryChanged();
        await _persistPlaylists();
      }
      unawaited(_keepLyrics(track));
      return savedPath;
    } catch (_) {
      if (partialFile != null && (transfer.cancelled || !transfer.canResume)) {
        try {
          await _DownloadResume.discard(partialFile);
        } catch (_) {}
      }
      if (transfer.cancelled) throw const DownloadCancelled();
      rethrow;
    } finally {
      if (identical(_activeDownloads[key], transfer)) {
        _activeDownloads.remove(key);
      }
      client.close();
      _pendingTransfers.remove(transfer);
      transfer.finished.complete();
      downloadRevision.value++;
    }
  }

  Future<List<String>> _runBatch(
    List<PlayerTrack> tracks,
    _DownloadBatch batch,
    String? batchId,
  ) async {
    final failures = <String>[];
    try {
      for (final track in tracks) {
        if (batch.cancelled) break;
        try {
          final existing = savedTracks
              .where((item) => _sameTrack(item, track))
              .map((item) => item.localAudioPath)
              .whereType<String>()
              .firstOrNull;
          if (existing != null && await TrackFolder.readable(existing)) {
            _readablePaths.add(existing);
            continue;
          }
          if (batch.cancelled) break;
          final transfer = _startTransfer(
            track,
            PlayerController.downloadsPlaylistId,
          );
          batch.current = transfer;
          await transfer.result;
        } on DownloadCancelled {
          // Only the current transfer was skipped, unless the batch was cleared.
        } catch (error) {
          failures.add('${track.title}: $error');
        } finally {
          batch.done++;
          batch.current = null;
          if (!batch.cancelled) downloadRevision.value++;
        }
      }
    } finally {
      _runningBatches.remove(batch);
      if (identical(_batches[batchId], batch)) {
        _batches.remove(batchId);
        downloadRevision.value++;
      }
    }
    return failures;
  }
}
