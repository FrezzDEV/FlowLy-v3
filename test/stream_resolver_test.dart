import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/features/player/stream_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the next candidate is used when the first does not open', () async {
    final opened = <String>[];
    await openFirstPlayable(Stream.fromIterable(['a', 'a', 'b', 'c']), (
      id,
    ) async {
      opened.add(id);
      if (id == 'a') throw StateError('dead');
    }, isCancelled: () => false);
    expect(opened, ['a', 'b']);
  });

  test('the error is returned when nothing opens', () async {
    final opened = <String>[];
    await expectLater(
      openFirstPlayable(Stream.fromIterable(['a', 'b', 'c', 'd']), (id) async {
        opened.add(id);
        throw StateError(id);
      }, isCancelled: () => false),
      throwsStateError,
    );
    expect(opened, ['a', 'b', 'c']);
  });

  test('offline errors are told apart from unavailable tracks', () {
    expect(isNetworkError('SocketException: Failed host lookup'), isTrue);
    expect(isNetworkError('Video unavailable'), isFalse);
    for (final code in [408, 429, 502, 503, 504]) {
      expect(isNetworkError('FlowLy API HTTP $code'), isTrue);
      expect(
        isNetworkError(FlowLyApiException('busy', statusCode: code)),
        isTrue,
      );
    }
    expect(
      isNetworkError(const FlowLyApiException('missing', statusCode: 404)),
      isFalse,
    );
  });

  test('a failed fallback cannot mask a temporary source failure', () async {
    const failure = FlowLyApiException('busy', statusCode: 503);
    await expectLater(
      openFirstPlayable(Stream.fromIterable(['a', 'b']), (id) async {
        if (id == 'a') throw failure;
        throw StateError('not found');
      }, isCancelled: () => false),
      throwsA(same(failure)),
    );
  });

  test('a failing lookup cannot mask an earlier temporary failure', () async {
    Stream<String> candidates() async* {
      yield 'first';
      throw StateError('no fallback sources');
    }

    const failure = FlowLyApiException('busy', statusCode: 429);
    await expectLater(
      openFirstPlayable(
        candidates(),
        (_) async => throw failure,
        isCancelled: () => false,
      ),
      throwsA(same(failure)),
    );
  });
}
