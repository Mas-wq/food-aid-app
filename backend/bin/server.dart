import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;

import '../lib/src/database.dart';
import '../lib/src/server.dart';

Future<void> main() async {
  final database = FoodAidDatabase.open();
  final app = FoodAidServer(database);
  app.expireRecords();
  Timer.periodic(const Duration(seconds: 30), (_) => app.expireRecords());

  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8765;
  final bindAddress = Platform.environment['HOST'] == '0.0.0.0'
      ? InternetAddress.anyIPv4
      : InternetAddress.loopbackIPv4;
  final server = await shelf_io.serve(app.handler, bindAddress, port);
  print(
    'Food Aid Dart API listening on http://${server.address.address}:${server.port}/api',
  );
  print('SQLite file: ${database.filePath}');
  print('SMS mode: simulated local inbox (no SMS is sent)');
}
