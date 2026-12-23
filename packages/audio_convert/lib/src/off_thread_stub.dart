/// Runs [action] here: no isolate on the web.
Future<T> runOffThread<T>(T Function() action) async => action();
