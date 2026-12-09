import "dart:io";

import "package:drift/drift.dart";
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/db/app_database.dart";

/// Opens the real SQLite library on the host and uses a file database, the
/// same way the app does on desktop. On Windows there is no system SQLite, so
/// this test fails unless package:sqlite3 provides its bundled library.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("file-backed database is created, written and read back", () async {
    final dir = Directory.systemTemp.createTempSync("drift_file_test");
    addTearDown(() => dir.deleteSync(recursive: true));

    final file = File("${dir.path}/app_db.sqlite");
    var database = AppDatabase(NativeDatabase(file));
    addTearDown(() => database.close());

    await database.into(database.settings).insertOnConflictUpdate(
          const SettingsCompanion(
            id: Value(1),
            autoConnect: Value(true),
          ),
        );

    final rows = await database.select(database.settings).get();
    expect(rows, hasLength(1));
    expect(rows.single.autoConnect, isTrue);

    // The schema and the row survive a close/reopen cycle on the same file.
    await database.close();
    database = AppDatabase(NativeDatabase(file));
    final reopened = await database.select(database.settings).get();
    expect(reopened.single.autoConnect, isTrue);
  });
}
