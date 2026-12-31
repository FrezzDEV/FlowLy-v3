/// Tries several stream candidates for one track until one really opens.
library;

import 'dart:async';
import 'dart:io';
import '../../core/data/api/flowly_api_service.dart' show FlowLyApiException;

/// Try distinct candidates. A bounded retry budget across the whole operation
/// calls [open] again so it can obtain a fresh URL for the same recording.
Future<void> openFirstPlayable(
  Stream<String> candidates,
  Future<void> Function(String candidate) open, {
  required bool Function() isCancelled,
  int maxAttempts = 3,
  int maxRetries = 1,
  Future<void> Function()? beforeRetry,
  bool Function(Object error)? retryable,
  bool Function(Object error)? fatal,
}) async {
  final tried = <String>{};
  Object? lastError;
  Object? transientError;
  var retries = 0;
  try {
    await for (final candidate in candidates) {
      if (isCancelled()) return;
      if (!tried.add(candidate)) continue;
      while (!isCancelled()) {
        try {
          await open(candidate);
          return;
        } catch (error) {
          if (isCancelled()) return;
          if (fatal?.call(error) == true) rethrow;
          lastError = error;
          if (isNetworkError(error)) transientError = error;
          if (retries >= maxRetries ||
              beforeRetry == null ||
              retryable?.call(error) != true) {
            break;
          }
          retries++;
          await beforeRetry();
          if (isCancelled()) return;
        }
      }
      if (tried.length >= maxAttempts) break;
    }
  } catch (error) {
    if (fatal?.call(error) == true) rethrow;
    // Looking up further candidates can itself fail.
    lastError = error;
    if (isNetworkError(error)) transientError = error;
  }
  if (isCancelled()) return;
  throw transientError ?? lastError ?? StateError('no playable source');
}

/// A service can be busy while the phone is still online. Keep the queue
/// selected for a retry instead of switching to an unrelated offline track.
bool isTemporaryHttpError(Object error) {
  if (error is FlowLyApiException && error.statusCode != null) {
    final status = error.statusCode!;
    return status == 408 || status == 429 || (status >= 500 && status < 600);
  }
  return RegExp(
    r'HTTP (?:408|429|5\d\d)\b',
    caseSensitive: false,
  ).hasMatch(error.toString());
}

/// Temporary failures do not mean that the track is unavailable.
bool isNetworkError(Object error) {
  if (isTemporaryHttpError(error)) return true;
  if (error is FlowLyApiException && error.statusCode != null) return false;
  if (error is TimeoutException || error is SocketException) return true;
  return RegExp(
    'SocketException|Failed host lookup|UnknownHost|Unable to resolve host|'
    'Network is unreachable|Connection (refused|reset|closed|timed out)|'
    'TimeoutException|NEWPIPE_TIMEOUT|did not resolve|reCAPTCHA',
    caseSensitive: false,
  ).hasMatch(error.toString());
}
