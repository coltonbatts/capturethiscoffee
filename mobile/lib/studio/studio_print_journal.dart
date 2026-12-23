// Remembers, across a crash or force-quit, that a label was sent and nobody
// knows yet whether it came out. Separate from coffee print recovery: there is
// no order here and nothing to sync.

import 'package:shared_preferences/shared_preferences.dart';

abstract interface class StudioPrintJournalStore {
  Future<bool> read();
  Future<void> write(bool pending);
}

class PreferencesStudioPrintJournalStore implements StudioPrintJournalStore {
  static const _key = 'studio.print.pending.v1';

  @override
  Future<bool> read() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  @override
  Future<void> write(bool pending) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool(_key, pending)) {
      throw StateError('The phone could not save the print record.');
    }
  }
}

class MemoryStudioPrintJournalStore implements StudioPrintJournalStore {
  bool _pending = false;

  @override
  Future<bool> read() async => _pending;
  @override
  Future<void> write(bool pending) async => _pending = pending;
}

class StudioPrintJournal {
  StudioPrintJournal._(this._store, this._pending);

  static Future<StudioPrintJournal> load(StudioPrintJournalStore store) async =>
      StudioPrintJournal._(store, await store.read());

  final StudioPrintJournalStore _store;
  bool _pending;

  bool get pending => _pending;

  Future<void> begin() => _set(true);
  Future<void> clear() => _set(false);

  Future<void> _set(bool value) async {
    await _store.write(value);
    _pending = value;
  }
}
