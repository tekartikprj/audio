import 'dart:isolate';

/// Runs [action] in another isolate: an app keeps drawing.
Future<T> runOffThread<T>(T Function() action) => Isolate.run(action);
