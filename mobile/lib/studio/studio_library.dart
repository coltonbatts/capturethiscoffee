// The labels shown on the front screen. Changes run one at a time, so a slow
// save can never land on top of a newer one.

import 'package:flutter/foundation.dart';

import 'studio_document.dart';
import 'studio_pictures.dart';
import 'studio_store.dart';

class StudioLibrary extends ChangeNotifier {
  StudioLibrary(this._store);

  final StudioStore _store;

  /// Pictures on the labels being shown.
  late final pictures = StudioPictures(_store.readPicture);
  final Map<String, StudioDocument> _labels = {};
  List<StudioUnreadable> _unreadable = const [];
  Future<void> _last = Future<void>.value();
  String? _error;
  bool _loaded = false;
  bool _disposed = false;

  bool get loaded => _loaded;
  String? get error => _error;
  List<StudioUnreadable> get unreadable => _unreadable;

  /// Newest work first.
  List<StudioDocument> get labels => _labels.values.toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Future<void> load() async {
    await _change('Your labels could not be opened. Restart the app.',
        () async {
      final contents = await _store.list();
      _labels
        ..clear()
        ..addEntries(contents.labels.map((label) => MapEntry(label.id, label)));
      _unreadable = contents.unreadable;
      _loaded = true;
      // Tidy up after deleted labels, before anything new can be added. A label
      // that can't be read might still use a picture, so then keep them all.
      if (_unreadable.isEmpty) {
        try {
          await _store.keepPictures(studioPictureIds(
              contents.labels.expand((label) => label.elements)));
        } catch (_) {
          // Spare files do no harm, and the labels themselves are fine.
        }
      }
    });
  }

  /// Saves a picture for use on a label. Null if it couldn't be.
  Future<String?> addPicture(StudioImport picture) async {
    final id = newStudioId(DateTime.now().toUtc());
    final saved = await _change(
        'That picture was not saved. Your phone may be out of space.',
        () => _store.savePicture(id, picture.png));
    return saved ? id : null;
  }

  Future<bool> save(StudioDocument label) => _change(
      'That label was not saved. Your phone may be out of space.',
      () => _put(label));

  Future<bool> rename(String id, String name) =>
      _change('That name was not saved. Try again.', () async {
        final label = _labels[id];
        if (label != null) await _put(label.withName(name));
      });

  Future<bool> duplicate(String id) =>
      _change('The copy was not saved. Your phone may be out of space.',
          () async {
        final label = _labels[id];
        if (label != null) await _put(label.copy());
      });

  Future<bool> delete(String id) =>
      _change('That label was not deleted. Try again.', () async {
        await _store.delete(id);
        _labels.remove(id);
      });

  Future<void> _put(StudioDocument label) async {
    await _store.save(label);
    _labels[label.id] = label;
  }

  Future<bool> _change(String failure, Future<void> Function() action) {
    final result = _last.then((_) async {
      try {
        await action();
        _error = null;
        return true;
      } catch (_) {
        _error = failure;
        return false;
      } finally {
        if (!_disposed) notifyListeners();
      }
    });
    _last = result;
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    pictures.dispose();
    super.dispose();
  }
}
