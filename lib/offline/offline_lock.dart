import 'dart:async';

final _locks = <String, Future<void>>{};

Future<void> withOfflineLock(String scope, Future<void> Function() body) async {
  final previous = _locks[scope];
  final acquired = Completer<void>();
  _locks[scope] = acquired.future;
  try {
    await previous;
    await body();
  } finally {
    acquired.complete();
    if (identical(_locks[scope], acquired.future)) _locks.remove(scope);
  }
}
