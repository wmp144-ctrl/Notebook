import 'dart:async';

/// Coalesces rapid calls (typing, resizing) into one trailing action.
class Debouncer {
  Debouncer(this.duration);

  final Duration duration;
  Timer? _timer;

  bool get isPending => _timer?.isActive ?? false;

  void run(void Function() action) {
    _timer?.cancel();
    _timer = Timer(duration, action);
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  /// Cancels the pending timer and runs [action] immediately if one was queued.
  void flush(void Function() action) {
    final bool pending = isPending;
    cancel();
    if (pending) action();
  }

  void dispose() => cancel();
}
