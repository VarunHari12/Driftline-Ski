import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/access_inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('sample access inventory', () async {
    final data = {
      for (final r in await regions()) r.cacheKey: await inventory(r),
    };
    File(Platform.environment['ACCESS_PATH'] ?? 'access.json')
        .writeAsStringSync(jsonEncode(data));
    stdout.writeln(
      '${data.length} packs; ${data.values.fold<int>(0, (s, x) => s + x.length)} labels',
    );
  }, timeout: const Timeout(Duration(minutes: 4)));
}
