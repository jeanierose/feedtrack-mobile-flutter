import 'dart:js_interop';

@JS('navigator.locks')
external _LockManager? get _locks;

extension type _LockManager._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> request(JSString name, JSFunction callback);
}

Future<void> withOfflineLock(String scope, Future<void> Function() body) async {
  final locks = _locks;
  if (locks == null) {
    throw StateError(
      'This browser cannot safely synchronize transactions across tabs.',
    );
  }
  Object? failure;
  StackTrace? trace;
  await locks
      .request(
        'feedtrack-sync:$scope'.toJS,
        ((JSAny? _) {
          return (() async {
            try {
              await body();
            } catch (error, stack) {
              failure = error;
              trace = stack;
            }
            return null;
          })().toJS;
        }).toJS,
      )
      .toDart;
  if (failure != null) Error.throwWithStackTrace(failure!, trace!);
}
