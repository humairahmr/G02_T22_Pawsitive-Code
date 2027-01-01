import 'dart:async';

/// Remembers the latest cloud save for each item (a package id or a booking
/// reference), so a screen can wait for the server to confirm it before it
/// tells the admin that the change was saved.
class SaveTracker {
  final Map<String, Future<void>> _saves = {};

  /// Starts [save] for [key]. If it fails, [onFailed] runs so the caller can
  /// put the item back the way the server still has it.
  void track(
    String key,
    FutureOr<void> Function() save, {
    void Function()? onFailed,
  }) {
    final future = Future<void>.sync(save);
    _saves[key] = future;
    future.then<void>(
      (_) {
        if (identical(_saves[key], future)) _saves.remove(key);
      },
      onError: (Object _) {
        // The failure stays in the map so whenSaved() can report it.
        if (identical(_saves[key], future)) onFailed?.call();
      },
    );
  }

  /// Nothing to wait for, for example when the app is not using Firebase.
  void clear(String key) => _saves.remove(key);

  /// Completes when the latest save of [key] is confirmed, or throws the error
  /// if it failed. Completes at once when nothing is being saved.
  Future<void> whenSaved(String key) => _saves[key] ?? Future<void>.value();
}

/// Waits up to [patience] for [save]. Returns true once the server confirmed
/// it and false while it is still waiting (for example, with no connection).
/// Throws the error if the save failed.
Future<bool> confirmedWithin(
  Future<void> save, {
  Duration patience = const Duration(seconds: 8),
}) async {
  try {
    await save.timeout(patience);
    return true;
  } on TimeoutException {
    return false;
  }
}

/// A save refused because someone else changed the same item first, for
/// example another admin deciding the same payment on another phone.
class SaveConflict implements Exception {
  const SaveConflict(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A short reason for a failed save that the admin can act on.
String saveFailureText(Object error) => switch (error) {
  SaveConflict(:final message) => message,
  StateError(:final message) => message,
  _ => 'Check your connection and try again.',
};
