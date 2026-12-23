// Prints finished labels one at a time and never reprints on its own.

import 'package:flutter/widgets.dart';

import '../printer_controller.dart';
import 'studio_print_journal.dart';
import 'studio_raster.dart';

class StudioPrintController extends ChangeNotifier with WidgetsBindingObserver {
  StudioPrintController(this.printer, this._store) {
    printer.addListener(_emit);
    WidgetsBinding.instance.addObserver(this);
  }

  final PrinterController printer;
  final StudioPrintJournalStore _store;
  StudioPrintJournal? _journal;
  bool _working = false;
  bool _leftApp = false;
  bool _disposed = false;
  String? _error;

  /// A label was sent and only a person can say whether it came out.
  bool get needsAnswer => !_working && (_journal?.pending ?? false);
  bool get busy => _working || printer.printerBusy;
  bool get ready => _journal != null;
  String? get error => _error;

  Future<void> start() async {
    try {
      _journal = await StudioPrintJournal.load(_store);
    } catch (_) {
      _error = 'Print history could not be read, so printing is off. '
          'Restart the app.';
    }
    _emit();
  }

  /// Connects first when needed, so the person only ever presses Print.
  Future<bool> connectAndPrint(StudioRaster raster) async {
    if (busy || needsAnswer || !ready || raster.isBlank) return false;
    _error = null;
    _leftApp = false;
    if (!printer.connected && !await printer.connectPrinter()) {
      // The person pressed Print, so say only what went wrong.
      _error = printer
          .takePrinterError()
          ?.replaceFirst('Connect printer failed: ', '');
      _emit();
      return false;
    }
    if (_leftApp) {
      // Coming back later to a label printing by itself would be a surprise.
      _error = 'You left the app before this printed. Press Print again.';
      _emit();
      return false;
    }
    return print(raster);
  }

  Future<bool> print(StudioRaster raster) async {
    final journal = _journal;
    if (journal == null || journal.pending || busy) return false;
    _working = true;
    _error = null;
    _emit();
    try {
      final printed = await printer.printStudioRaster(
        raster,
        beforeTransmit: journal.begin,
        onUncertain: (reason) => _error = reason,
      );
      if (printed) {
        await journal.clear();
      } else {
        final failure = printer.takePrinterError();
        _error ??= failure;
      }
      return printed;
    } catch (_) {
      _error = 'The label printed, but the phone could not save that.';
      return false;
    } finally {
      _working = false;
      _emit();
    }
  }

  /// The person looked and answered. Either answer unlocks printing; neither
  /// prints anything.
  Future<void> resolve() async {
    if (_working) return;
    try {
      await _journal?.clear();
    } catch (_) {
      _error = 'The phone could not save your answer. Try again.';
    }
    _emit();
  }

  /// Starting on a label puts an old failure behind it, unless printing is off.
  void clearError() {
    if (!ready || busy) return;
    _error = null;
    _emit();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _leftApp = true;
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    printer.removeListener(_emit);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
