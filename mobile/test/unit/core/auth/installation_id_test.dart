import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/auth/installation_id.dart';

InstallationId buildStore(
  Map<String, String> data, {
  bool failRead = false,
  bool failWrite = false,
}) {
  return InstallationId(
    read: (key) async {
      if (failRead) throw StateError('storage unavailable');
      return data[key];
    },
    write: (key, value) async {
      if (failWrite) throw StateError('storage unavailable');
      data[key] = value;
    },
  );
}

void main() {
  group('InstallationId', () {
    test('generates and persists a 32-char id on first use', () async {
      final data = <String, String>{};

      final id = await buildStore(data).resolve();

      expect(id, isNotNull);
      expect(id, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(data[InstallationId.storageKey], id);
    });

    test('reuses the stored id instead of minting a new one', () async {
      final data = <String, String>{InstallationId.storageKey: 'stored-id-1234'};
      final store = buildStore(data);

      expect(await store.resolve(), 'stored-id-1234');
      expect(await store.resolve(), 'stored-id-1234');
    });

    test('replaces a stored value the backend would reject', () async {
      final data = <String, String>{InstallationId.storageKey: 'bad id'};

      final id = await buildStore(data).resolve();

      expect(id, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(data[InstallationId.storageKey], id);
    });

    test('returns null when the stored value cannot be read', () async {
      final data = <String, String>{};

      expect(await buildStore(data, failRead: true).resolve(), isNull);
      expect(data, isEmpty);
    });

    test('returns null when the storage read hangs', () async {
      final data = <String, String>{};
      final store = InstallationId(
        read: (_) => Completer<String?>().future,
        write: (key, value) async => data[key] = value,
        storageTimeout: const Duration(milliseconds: 10),
      );

      expect(await store.resolve(), isNull);
      expect(data, isEmpty);
    });

    test('keeps the generated id when the write hangs', () async {
      final store = InstallationId(
        read: (_) async => null,
        write: (_, _) => Completer<void>().future,
        storageTimeout: const Duration(milliseconds: 10),
      );

      expect(await store.resolve(), matches(RegExp(r'^[a-f0-9]{32}$')));
    });

    test('keeps the generated id when the write fails', () async {
      final data = <String, String>{};

      final id = await buildStore(data, failWrite: true).resolve();

      expect(id, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(data, isEmpty);
    });
  });
}
