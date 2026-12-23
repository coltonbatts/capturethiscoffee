// Bluetooth printing and durable physical-print recovery.
//
// Build 9 moved authentication, days, selected-board loading, and board caches
// into SessionController and WorkspaceController. This controller consumes the
// workspace's shared ProductionBoard → PrinterQueue projection; it does not own
// account or navigation state.
//
// The split line is confirmation. This class never shows a dialog and never
// takes a BuildContext. The screen obtains explicit retry confirmation; the
// controller still enforces recovery state, workspace identity and exclusivity.
// That keeps every destructive operation testable without
// pumping a widget, and it keeps confirmation copy next to its trigger.
//
// Translation notes from the State it replaces:
//   * `setState(...)` became a mutation followed by `notifyListeners()`.
//   * `if (!mounted) return` became `if (_disposed) return`. The checks are not
//     defensive noise — every one of them guards an await that can outlive the
//     thing that started it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:niim_blue_flutter/niim_blue_flutter.dart';

import 'board_cache.dart';
import 'ctc_api.dart';
import 'label_content.dart';
import 'label_painter.dart';
import 'label_template.dart';
import 'print_recovery.dart';
import 'printer_transport.dart';
import 'production_board.dart';
import 'production_session.dart';
import 'session_store.dart';
import 'studio/studio_raster.dart';
import 'widgets/print_deck.dart';
import 'widgets/roster_section.dart';
import 'workspace_controller.dart';

// M2_H @ 300 DPI. The library metadata reports a 567-dot printhead for model
// 4608, while the server PNG is 591x354 with safe margins for 50x30mm stock.
const int kPrintheadWidth = 567;
const int kDensity = 3;
const int kLabelType = 1;
const int kMinimumTextSideInkPixels = 300;
const _printOperationTimeout = Duration(seconds: 60);
typedef CtcApiFactory = CtcApi Function(ProductionSession session);

enum PrinterStatus {
  disconnected,
  connecting,
  connected,
  printing,
  error,
}

/// Thrown when paper came out but the server did not record it. Distinct from a
/// print failure because the operator must not reprint.
class PrintSyncPendingException implements Exception {
  const PrintSyncPendingException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _LabelPrintSize {
  const _LabelPrintSize(this.width, this.height);

  final int width;
  final int height;
}

class PrinterController extends ChangeNotifier with WidgetsBindingObserver {
  PrinterController({
    SessionRepository? sessionRepository,
    PrintRecoveryRepository? printRecoveryRepository,
    BoardCacheRepository? boardCacheRepository,
    CtcApiFactory? apiFactory,
    WorkspaceController? workspaceController,
    OrderMutationOutbox? mutationOutbox,
    PrinterTransport? transport,
    Duration printOperationTimeout = _printOperationTimeout,
  })  : _operationTimeout = printOperationTimeout,
        _printRecoveryRepository =
            printRecoveryRepository ?? PreferencesPrintRecoveryRepository(),
        _mutationOutbox = mutationOutbox,
        _workspace = workspaceController ??
            WorkspaceController(
              legacySessionRepository:
                  sessionRepository ?? KeychainSessionRepository(),
              legacyCacheRepository:
                  boardCacheRepository ?? PreferencesBoardCacheRepository(),
              legacyApiFactory: apiFactory ?? CtcApi.new,
              legacyTestMode: sessionRepository != null ||
                  boardCacheRepository != null ||
                  apiFactory != null,
            ),
        _ownsWorkspace = workspaceController == null {
    _transport = transport ?? NiimbotPrinterTransport(log: _logLine);
  }

  late final PrinterTransport _transport;
  final Duration _operationTimeout;
  final PrintRecoveryRepository _printRecoveryRepository;
  final OrderMutationOutbox? _mutationOutbox;
  final WorkspaceController _workspace;
  final bool _ownsWorkspace;

  final List<String> _log = [];

  PrintRecoveryLedger? _printRecoveryLedger;
  bool _disposed = false;
  RosterFilter _rosterFilter = RosterFilter.toPrint;

  /// Bumped once per label that physically printed; drives the deck's stamp.
  int _printSuccessToken = 0;
  String _rosterQuery = '';
  String _loggedQueueSignature = '';
  bool _connected = false;
  bool _busy = false;
  bool _transportPending = false;
  int _pendingDisconnects = 0;
  PrinterStatus _printerStatus = PrinterStatus.disconnected;
  String? _operatorError;
  String? _connectedDeviceName;

  // ---------------------------------------------------------------- lifecycle

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _workspace.addListener(_handleWorkspaceChanged);
    final mutationOutbox = _mutationOutbox;
    try {
      if (mutationOutbox == null) {
        _printRecoveryLedger =
            await PrintRecoveryLedger.load(_printRecoveryRepository);
      } else {
        await mutationOutbox.start();
        _printRecoveryLedger = SharedPrintRecoveryLedger(mutationOutbox);
      }
    } catch (error) {
      _operatorError =
          'Print recovery storage is unavailable. Printing is blocked. $error';
    }
    if (_ownsWorkspace) {
      await _workspace.start();
    }
    await _reconcileServerConfirmedRecovery();
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _workspace.removeListener(_handleWorkspaceChanged);
    if (_ownsWorkspace) _workspace.dispose();
    unawaited(_transport.disconnect().catchError((Object _) {}));
    super.dispose();
  }

  /// Only notifies while the controller is alive. Every mutation below routes
  /// through here rather than calling `notifyListeners` directly, because most
  /// of them land after an await that can outlive the screen that began it.
  void _emit() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _connected = false;
      unawaited(_disconnectAfterAmbiguousPrint());
    }
    if (state == AppLifecycleState.resumed) {
      if (_connected && !_busy) {
        unawaited(
            _run('Verify printer connection', _verifyConnectionAfterResume));
      }
    }
  }

  // ------------------------------------------------------------------ getters

  List<String> get log => List.unmodifiable(_log);
  ProductionSession? get session => _workspace.legacySession;
  WorkspaceController get workspace => _workspace;
  PrinterQueue? get queue => _workspace.queue;
  PrintRecoveryLedger? get printRecoveryLedger => _printRecoveryLedger;
  bool get connected => _connected;
  String? get connectedDeviceName => _connectedDeviceName;
  bool get busy => _busy || _workspace.busy;

  /// The printer itself is in use. Unlike [busy], a coffee refresh doesn't count.
  bool get printerBusy => _busy;
  bool get loadingSession => _workspace.loadingLegacy;
  PrinterStatus get printerStatus => _printerStatus;
  String? get operatorError => _operatorError ?? _workspace.error;
  bool get servingCachedBoard => _workspace.servingCachedBoard;
  DateTime? get lastSyncedAt => _workspace.lastSyncedAt;
  int get printSuccessToken => _printSuccessToken;
  RosterFilter get rosterFilter => _rosterFilter;
  String get rosterQuery => _rosterQuery;
  bool get isPrinting => _printerStatus == PrinterStatus.printing;

  LabelTemplateVersion? get selectedLabelTemplate => queue?.labelTemplate;

  String get labelTemplateIdentity {
    final template = selectedLabelTemplate;
    return template == null
        ? 'Grid 01 · v1'
        : '${template.name} · v${template.version}';
  }

  String get labelTemplateStatus {
    if (servingCachedBoard) return 'Cached last-known-good version';
    return switch (selectedLabelTemplate?.resolution) {
      LabelTemplateResolution.current => 'Current published version',
      LabelTemplateResolution.historicalFallback =>
        'Bundled historical fallback',
      LabelTemplateResolution.cachedFallback =>
        'Cached last-known-good version',
      LabelTemplateResolution.unavailableFallback =>
        'Template service unavailable · using safe fallback',
      LabelTemplateResolution.incompatibleFallback =>
        'Incompatible remote version · using safe fallback',
      null => 'Bundled Grid 01 fallback',
    };
  }

  LabelContent get fictionalTestLabelContent {
    final currentQueue = queue;
    return LabelContent.fromQueue(
      orderId: 'manual',
      personName: 'Fictional Test',
      drink: 'Iced oat latte',
      group: 'Setup',
      productionName: currentQueue?.productionName ?? 'Printer setup',
      clientName: currentQueue?.clientName ?? 'Capture This',
      template: currentQueue?.labelTemplate,
    );
  }

  /// Produces the exact bitmap used by the no-facts test-label action.
  ///
  /// Public for deterministic release tests. Rendering never touches the
  /// recovery ledger, outbox, order rows, or `label_printed`.
  Future<Uint8List> renderFictionalTestLabel() =>
      renderLabelPng(fictionalTestLabelContent);

  int get printedCount =>
      queue?.labels.where((label) => label.labelPrinted).length ?? 0;

  int get totalCount => queue?.labels.length ?? 0;

  List<QueueLabel> get pendingLabels {
    final labels = queue?.labels ?? [];
    return labels
        .where(
          (label) =>
              !label.labelPrinted &&
              _printRecoveryLedger?[label.orderId] == null,
        )
        .toList();
  }

  List<PrintRecoveryRecord> get currentRecoveryRecords {
    final scopeKey = _workspace.scopeKey;
    final productionId = _workspace.productionId;
    final ledger = _printRecoveryLedger;
    if (scopeKey == null || productionId == null || ledger == null) {
      return const [];
    }
    return ledger.forScope(
      scopeKey: scopeKey,
      productionId: productionId,
    );
  }

  List<QueueLabel> get visibleLabels {
    final labels = queue?.labels ?? [];
    final knownOrderIds = labels.map((label) => label.orderId).toSet();
    final recoveryOnlyLabels = currentRecoveryRecords
        .where((record) => !knownOrderIds.contains(record.orderId))
        .map(
          (record) => QueueLabel(
            orderId: record.orderId,
            personName: record.personName,
            drink: record.drink,
            group: '',
            status: '',
            labelPrinted: false,
          ),
        );
    final combined = [...labels, ...recoveryOnlyLabels];
    final byFilter = switch (_rosterFilter) {
      RosterFilter.toPrint => combined.where((label) => !label.labelPrinted),
      RosterFilter.printed => combined.where((label) => label.labelPrinted),
      RosterFilter.all => combined,
    };

    final query = _rosterQuery.trim().toLowerCase();
    if (query.isEmpty) return byFilter.toList();

    // Name and drink both, so "oat" finds the drink and "priya" finds the
    // person. Group is deliberately excluded: searching "camera" would return
    // a department rather than the individual the operator is looking at.
    return byFilter
        .where((label) =>
            label.personName.toLowerCase().contains(query) ||
            label.drink.toLowerCase().contains(query))
        .toList();
  }

  /// How many rows each filter would show, ignoring the search query.
  ///
  /// Ignoring the query is the point: the counts sit on the filter chips, and a
  /// chip that changed its number as you typed would be answering a different
  /// question than the one it is labelled with.
  Map<RosterFilter, int> get rosterCounts {
    final labels = queue?.labels ?? const <QueueLabel>[];
    final printed = labels.where((label) => label.labelPrinted).length;
    final recoveryOnly = currentRecoveryRecords
        .where(
            (record) => !labels.any((label) => label.orderId == record.orderId))
        .length;
    final total = labels.length + recoveryOnly;
    return {
      RosterFilter.toPrint: total - printed,
      RosterFilter.printed: printed,
      RosterFilter.all: total,
    };
  }

  /// Why printing is unavailable, in the order the operator must resolve it.
  ///
  /// Ordering matters: a disconnected printer is the most common and most
  /// fixable cause, so it is reported before a paused production. Recovery
  /// outranks neither — it only blocks once the queue's own top item is the one
  /// awaiting a physical check.
  DeckBlock get deckBlock {
    if (!_connected) return DeckBlock.disconnected;
    // Ahead of the cached status, which is exactly the value not to trust here:
    // a completed production still says `active` in a cache written while it
    // was running.
    if (_workspace.boardUnavailableReason != null) {
      return DeckBlock.unavailable;
    }
    if (queue?.isProductionActive != true) {
      return DeckBlock.productionInactive;
    }
    if (pendingLabels.isEmpty && currentRecoveryRecords.isNotEmpty) {
      return DeckBlock.recoveryPending;
    }
    return DeckBlock.none;
  }

  /// Why the server refused this production, or null while it is readable.
  String? get boardUnavailableReason => _workspace.boardUnavailableReason;

  /// The label the deck is showing — the first pending one.
  QueueLabel? get deckLabel =>
      pendingLabels.isEmpty ? null : pendingLabels.first;

  LabelContent? get deckContent {
    final item = deckLabel;
    final currentQueue = queue;
    if (item == null || currentQueue == null) return null;
    return LabelContent.fromQueue(
      orderId: item.orderId,
      personName: item.personName,
      drink: item.drink,
      group: item.group,
      productionName: currentQueue.productionName,
      clientName: currentQueue.clientName,
      template: currentQueue.labelTemplate,
    );
  }

  String? get productionStatusLabel {
    return _workspace.productionStatusLabel;
  }

  /// The line under the queue metrics. Never says "synced" about stale data.
  String get syncStatusLabel {
    return _workspace.syncStatusLabel;
  }

  /// A board older than this is called out loudly rather than in small print.
  static const staleBoardThreshold = WorkspaceController.staleBoardThreshold;

  bool get boardIsStale {
    // "Working offline" would be a lie about a production the server has
    // refused — that gets its own, louder notice.
    return _workspace.boardIsStale;
  }

  /// How old the board on screen is, in words — "12 min ago". Null when nothing
  /// has ever synced, which is a different sentence, not an age of zero.
  String? get boardAgeLabel {
    return _workspace.boardAgeLabel;
  }

  PrintRecoveryRecord? recoveryFor(String orderId) =>
      _printRecoveryLedger?[orderId];

  // ------------------------------------------------------------- UI selection

  void setRosterFilter(RosterFilter filter) {
    if (_rosterFilter == filter) return;
    _rosterFilter = filter;
    _emit();
  }

  void setRosterQuery(String query) {
    if (_rosterQuery == query) return;
    _rosterQuery = query;
    _emit();
  }

  /// Hands a printer failure to the label maker, so it shows there and not
  /// later as a coffee problem. Coffee errors stay where they are.
  String? takePrinterError() {
    final error = _operatorError;
    if (error == null) return null;
    _operatorError = null;
    if (_printerStatus == PrinterStatus.error) {
      _printerStatus =
          _connected ? PrinterStatus.connected : PrinterStatus.disconnected;
    }
    _emit();
    return error;
  }

  void dismissError() {
    if (_operatorError == null && _workspace.error == null) {
      return;
    }
    _operatorError = null;
    _workspace.dismissError();
    // Dismissing the message also clears the error *state*, otherwise the
    // printer stays latched in `error` with nothing on screen explaining why
    // and the deck refuses to print.
    if (_printerStatus == PrinterStatus.error) {
      _printerStatus =
          _connected ? PrinterStatus.connected : PrinterStatus.disconnected;
    }
    _emit();
  }

  // ----------------------------------------------------------- workspace bridge

  /// Unconditional. The screen decides whether to ask first — see
  /// [currentRecoveryRecords], which is what makes the question worth asking.
  Future<void> clearSession() async {
    await _workspace.clearLegacySession();
    _operatorError = null;
    _emit();
  }

  Future<bool> linkProduction(String url) =>
      _workspace.linkLegacyProduction(url);

  Future<void> refreshBoard({bool silent = false}) =>
      _workspace.refreshBoard(silent: silent);

  void _handleWorkspaceChanged() {
    if (_disposed) return;
    final currentQueue = queue;
    if (currentQueue != null) {
      final signature = currentQueue.labels
          .map((label) =>
              '${label.orderId}|${label.drink}|${label.status}|${label.labelPrinted}')
          .join('\n');
      if (signature != _loggedQueueSignature) {
        _loggedQueueSignature = signature;
        final pending =
            currentQueue.labels.where((label) => !label.labelPrinted).length;
        _logLine(
          'Queue: ${currentQueue.labels.length} labels, $pending to print for '
          '${currentQueue.productionName}'
          '${_workspace.servingCachedBoard ? ' (cached)' : ''}.',
        );
      }
    } else {
      _loggedQueueSignature = '';
    }
    unawaited(_reconcileServerConfirmedRecovery());
    _emit();
  }

  Future<void> _reconcileServerConfirmedRecovery() async {
    final currentQueue = queue;
    if (_busy || _workspace.servingCachedBoard || currentQueue == null) return;
    final serverConfirmed = currentQueue.labels
        .where(
          (label) =>
              _printRecoveryLedger?[label.orderId]?.apiBase ==
                  _workspace.scopeKey &&
              _printRecoveryLedger?[label.orderId]?.productionId ==
                  _workspace.productionId &&
              _printRecoveryLedger?[label.orderId]?.state ==
                  PrintRecoveryState.printedNeedsSync &&
              label.labelPrinted &&
              (_workspace.mode != WorkspaceMode.authenticated ||
                  _workspace.authenticatedBoard
                      .isPrintServerConfirmed(label.orderId)),
        )
        .map((label) => label.orderId)
        .toList();
    if (serverConfirmed.isEmpty) return;
    try {
      await _printRecoveryLedger?.clearServerConfirmed(serverConfirmed);
    } catch (error) {
      _operatorError =
          'Recovery cleanup failed. Stored print evidence retained: $error';
    }
    _emit();
  }

  // ----------------------------------------------------------------- printer

  Future<bool> connectPrinter() => _run('Connect printer', () async {
        if (_transportPending || _pendingDisconnects > 0) {
          throw StateError(
              'Previous printer operation is still stopping. Do not retry.');
        }
        _transport.onDisconnect = () {
          _connected = false;
          _connectedDeviceName = null;
          _printerStatus = PrinterStatus.disconnected;
          _emit();
        };
        _printerStatus = PrinterStatus.connecting;
        _connectedDeviceName = await _transport.connect();
        if (_disposed) {
          await _transport.disconnect();
          return;
        }
        unawaited(HapticFeedback.mediumImpact());
        _connected = true;
        _printerStatus = PrinterStatus.connected;
        _emit();
      }, affectsPrinter: true);

  Future<bool> disconnectPrinter() => _run('Disconnect printer', () async {
        await _transport.disconnect();
        _connected = false;
        _connectedDeviceName = null;
        _printerStatus = PrinterStatus.disconnected;
        _emit();
      }, affectsPrinter: true);

  Future<void> _verifyConnectionAfterResume() async {
    try {
      await _transport.verifyConnection().timeout(const Duration(seconds: 8));
      if (_disposed) return;
      _connected = true;
      _printerStatus = PrinterStatus.connected;
      _emit();
      _logLine('Printer connection verified after app resume.');
    } catch (_) {
      try {
        await _transport.disconnect();
      } catch (_) {
        // The local UI still needs to return to a safe disconnected state.
      }
      if (_disposed) return;
      _connected = false;
      _connectedDeviceName = null;
      _printerStatus = PrinterStatus.disconnected;
      _operatorError =
          'Printer connection was lost while the app was in the background. Reconnect before printing.';
      _emit();
      _logLine('Printer must reconnect after app resume.');
    }
  }

  Future<void> _printPage(PrintPage page) async {
    if (_disposed || !_connected) throw StateError('Printer disconnected.');
    _transportPending = true;
    final operation = _transport.printPage(page).whenComplete(() {
      _transportPending = false;
    });
    await operation.timeout(_operationTimeout);
    if (_disposed || !_connected) {
      throw StateError('Print outcome is uncertain.');
    }
  }

  // ------------------------------------------------------------------ printing

  Future<bool> printLabel(QueueLabel item) => _run(
        item.labelPrinted
            ? 'Reprint ${item.personName}'
            : 'Print ${item.personName}',
        () => _printOneLabel(item),
        affectsPrinter: true,
      );

  Future<bool> printFictionalTestLabel() => _run(
        'Print fictional test label',
        _printFictionalTestLabel,
        affectsPrinter: true,
      );

  Future<void> _printFictionalTestLabel() async {
    if (!_connected) {
      throw Exception('Printer not connected. Connect the M2_H first.');
    }
    _printerStatus = PrinterStatus.printing;
    _emit();

    final bytes = await renderFictionalTestLabel();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw Exception('Could not decode the fictional test label.');
    }
    final printSize = _printSizeFor(decoded);
    final page = PrintPage(printSize.width, printSize.height);
    page.addImageFromBuffer(ImageFromBufferOptions(
      buffer: bytes,
      x: printSize.width ~/ 2,
      y: printSize.height ~/ 2,
      width: printSize.width,
      height: printSize.height,
      align: HAlignment.center,
      vAlign: VAlignment.middle,
      threshold: 128,
    ));

    try {
      await _printPage(page);
    } catch (error) {
      await _disconnectAfterAmbiguousPrint();
      throw Exception(
        'The fictional test-label outcome is uncertain. Inspect the printer '
        'and reconnect before trying another label. ${_errorText(error)}',
      );
    }

    unawaited(HapticFeedback.heavyImpact());
    _printerStatus = PrinterStatus.connected;
    _emit();
    _logLine(
      'Fictional test label printed with $labelTemplateIdentity. '
      'No order or printed fact changed.',
    );
  }

  /// Prints one finished label-maker label. It shares the lock, timeout and
  /// teardown used for coffee labels and touches no order or coffee recovery.
  ///
  /// [beforeTransmit] must durably record the attempt; if it throws, nothing is
  /// sent.
  Future<bool> printStudioRaster(
    StudioRaster raster, {
    required Future<void> Function() beforeTransmit,
    void Function(String reason)? onUncertain,
  }) =>
      _run('Print label', () async {
        if (raster.isBlank) throw Exception('This label is empty.');
        if (!_connected) throw Exception('Connect the printer first.');
        final page = PrintPage(studioRasterWidth, studioRasterHeight);
        // No width or height: passing either would let the library rescale.
        page.addPixelData(ImageOptions(
          x: 0,
          y: 0,
          align: HAlignment.left,
          vAlign: VAlignment.top,
          data: raster.ink,
          imageWidth: studioRasterWidth,
          imageHeight: studioRasterHeight,
        ));
        _printerStatus = PrinterStatus.printing;
        _emit();
        await beforeTransmit();
        try {
          await _printPage(page);
        } catch (error) {
          await _disconnectAfterAmbiguousPrint();
          unawaited(_hapticUncertain());
          final reason = _studioFailureReason(error);
          _logLine('Label outcome uncertain: $error');
          onUncertain?.call(reason);
          throw Exception(reason);
        }
        unawaited(HapticFeedback.heavyImpact());
        _printerStatus = PrinterStatus.connected;
        _emit();
      }, affectsPrinter: true);

  String _studioFailureReason(Object error) {
    if (error is PrintError) {
      final known = PrinterErrorCode.fromValue(error.reasonId)?.description;
      return 'The printer says: ${known ?? error.message}.';
    }
    if (error is TimeoutException) return 'The printer stopped answering.';
    return 'The printer stopped partway. (${_errorText(error)})';
  }

  Future<void> _printOneLabel(QueueLabel item,
      {bool confirmedRetry = false}) async {
    // Checked before the cached status, which cannot be trusted once the server
    // has refused the production: a day marked complete still reads `active` in
    // a cache written while it was running.
    final unavailable = _workspace.boardUnavailableReason;
    if (unavailable != null) {
      throw Exception(
        'This production is no longer available. $unavailable Refresh, and ask '
        'the coordinator if it should still be open.',
      );
    }
    if (queue?.isProductionActive != true) {
      throw Exception(
        'Printing is paused until the coordinator marks this production Active. Refresh after its status changes.',
      );
    }
    if (!_connected) {
      throw Exception('Printer not connected. Tap Connect printer first.');
    }
    final currentQueue = queue;
    if (currentQueue == null || _workspace.productionId == null) {
      throw Exception('Select a day before printing.');
    }
    final matches =
        currentQueue.labels.where((label) => label.orderId == item.orderId);
    if (matches.isEmpty ||
        (!confirmedRetry && !item.labelPrinted && matches.first.labelPrinted)) {
      throw StateError(
          'This label changed. Refresh the selected day before printing.');
    }
    if (_printRecoveryLedger == null) {
      throw Exception(
        'Print recovery storage is unavailable. Restart the app before printing.',
      );
    }
    if (_printRecoveryLedger?[item.orderId] != null) {
      throw Exception(
        'This label has an unresolved print outcome. Open Labels that need a check instead of reprinting.',
      );
    }

    final workspaceGeneration = _workspace.generation;
    final printScope = _workspace.scopeKey;
    final printProduction = _workspace.productionId;
    void checkScope() {
      if (_disposed ||
          workspaceGeneration != _workspace.generation ||
          printScope != _workspace.scopeKey ||
          printProduction != _workspace.productionId) {
        throw StateError('Workspace changed. Print recovery retained.');
      }
    }

    _printerStatus = PrinterStatus.printing;
    _emit();

    // Rendered on device, not fetched. Downloading one PNG per label made
    // printing impossible without a signal, even for orders captured hours
    // earlier — see docs/offline-first-ios-handoff.md.
    _logLine('Rendering label for ${item.personName}…');
    late final Uint8List bytes;
    try {
      bytes = await renderLabelPng(
        LabelContent.fromQueue(
          orderId: item.orderId,
          personName: item.personName,
          drink: item.drink,
          group: item.group,
          productionName: currentQueue.productionName,
          clientName: currentQueue.clientName,
          template: currentQueue.labelTemplate,
        ),
      );
    } catch (error) {
      _printerStatus = PrinterStatus.error;
      _emit();
      throw Exception(
        'Could not render the label for ${item.personName}. ${_errorText(error)}',
      );
    }

    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      _printerStatus = PrinterStatus.error;
      _emit();
      throw Exception(
        'Could not decode the rendered label for ${item.personName}.',
      );
    }
    final printSize = _printSizeFor(decoded);
    final textSideInk = _countTextSideInk(decoded);
    _logLine(
      'PNG ${decoded.width}x${decoded.height}; '
      'print ${printSize.width}x${printSize.height}; '
      'text-side ink $textSideInk.',
    );

    final page = PrintPage(printSize.width, printSize.height);
    page.addImageFromBuffer(ImageFromBufferOptions(
      buffer: bytes,
      x: printSize.width ~/ 2,
      y: printSize.height ~/ 2,
      width: printSize.width,
      height: printSize.height,
      align: HAlignment.center,
      vAlign: VAlignment.middle,
      threshold: 128,
    ));
    if (textSideInk < kMinimumTextSideInkPixels) {
      _logLine(
        'PNG text area looks blank; adding emergency name/drink overlay.',
      );
      await _addEmergencyTextOverlay(page, item, printSize);
    }

    // Persist uncertainty before the first physical packet. If the process is
    // killed mid-task, the operator must inspect the printer rather than being
    // offered a duplicate-safe-looking retry.
    void checkEligibility() {
      checkScope();
      if (_workspace.boardUnavailableReason != null ||
          queue?.isProductionActive != true) {
        throw StateError('Day is no longer available for printing.');
      }
    }

    checkEligibility();
    await _recordPrintRecovery(item, PrintRecoveryState.uncertain);
    checkEligibility();

    try {
      await _printPage(page);
    } catch (error) {
      await _disconnectAfterAmbiguousPrint();
      unawaited(_hapticUncertain());
      _printerStatus = PrinterStatus.error;
      _emit();
      throw Exception(
        'The print outcome for ${item.personName} is uncertain. Check the physical printer, then choose “Label printed — sync only” or “Nothing printed — retry.” ${_errorText(error)}',
      );
    }

    _printerStatus =
        _connected ? PrinterStatus.connected : PrinterStatus.disconnected;
    try {
      await _printRecoveryLedger!.markPhysicalPrintConfirmed(item.orderId);
    } catch (error) {
      throw PrintSyncPendingException(
          'Printer completed, but confirmation could not be saved. Do not reprint. '
          'Inspect the label and use “Label printed — sync only”. $error');
    }
    // Paper is out. The thump lands with the printer's own, so a print is
    // confirmed in the hand as well as on the screen — which matters on a set
    // loud enough that neither is audible.
    unawaited(HapticFeedback.heavyImpact());
    _printerStatus = PrinterStatus.connected;
    _printSuccessToken += 1;
    _emit();

    _logLine('Marking label_printed…');
    try {
      checkScope();
      await _workspace.markLabelPrinted(item.orderId,
          expectedScopeKey: printScope, expectedProductionId: printProduction);
    } catch (error) {
      throw PrintSyncPendingException(
        'Printed ${item.personName}, but the workspace did not sync. Do not reprint. Tap “Sync only” on this label. ${_errorText(error)}',
      );
    }

    await _printRecoveryLedger?.clear(item.orderId);
    await refreshBoard(silent: true);
  }

  /// Two beats, not one. An uncertain print is the state the operator must not
  /// mistake for success, so it must not feel like success either.
  Future<void> _hapticUncertain() async {
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 140));
    await HapticFeedback.heavyImpact();
  }

  Future<void> _disconnectAfterAmbiguousPrint() async {
    _connected = false;
    _connectedDeviceName = null;
    _pendingDisconnects++;
    try {
      await _transport.disconnect().whenComplete(() {
        _pendingDisconnects--;
      }).timeout(const Duration(seconds: 8));
    } catch (_) {
      // The UI must require a clean reconnect even if teardown also fails.
    }
    if (_disposed) return;
    _connected = false;
    _connectedDeviceName = null;
    _printerStatus = PrinterStatus.error;
    _emit();
  }

  // ------------------------------------------------------------------ recovery

  Future<void> _recordPrintRecovery(
    QueueLabel item,
    PrintRecoveryState state,
  ) async {
    final scopeKey = _workspace.scopeKey;
    final productionId = _workspace.productionId;
    final ledger = _printRecoveryLedger;
    if (scopeKey == null || productionId == null || ledger == null) {
      throw StateError('Print recovery storage is unavailable.');
    }
    try {
      await ledger.record(PrintRecoveryRecord(
        apiBase: scopeKey,
        productionId: productionId,
        orderId: item.orderId,
        personName: item.personName,
        drink: item.drink,
        createdAt: DateTime.now(),
        state: state,
      ));
    } catch (error) {
      _logLine('Could not persist print recovery: ${error.runtimeType}.');
      rethrow;
    } finally {
      _emit();
    }
  }

  Future<bool> syncPrintedLabel(QueueLabel item) => _run(
        'Sync ${item.personName}',
        () async {
          final recovery = _printRecoveryLedger?[item.orderId];
          _requireCurrentRecovery(recovery);
          if (_workspace.productionId == null || recovery == null) {
            throw Exception('No pending printed-status sync for this label.');
          }
          if (recovery.state == PrintRecoveryState.uncertain) {
            throw Exception(
                'Confirm whether the physical label printed first.');
          }
          await _workspace.markLabelPrinted(item.orderId,
              expectedScopeKey: recovery.apiBase,
              expectedProductionId: recovery.productionId);
          await _printRecoveryLedger?.clear(item.orderId);
          _emit();
          await refreshBoard(silent: true);
        },
      );

  Future<void> confirmUncertainLabelPrinted(QueueLabel item) async {
    await _run('Confirm printed label', () async {
      final ledger = _printRecoveryLedger;
      final recovery = ledger?[item.orderId];
      _requireCurrentRecovery(recovery);
      await ledger!.markPhysicalPrintConfirmed(item.orderId);
      await _workspace.markLabelPrinted(item.orderId,
          expectedScopeKey: recovery!.apiBase,
          expectedProductionId: recovery.productionId);
      await ledger.clear(item.orderId);
      await refreshBoard(silent: true);
    });
  }

  void _requireCurrentRecovery(PrintRecoveryRecord? recovery) {
    if (recovery == null ||
        recovery.apiBase != _workspace.scopeKey ||
        recovery.productionId != _workspace.productionId) {
      throw StateError('No recovery record for the selected workspace.');
    }
  }

  /// The screen must first obtain explicit confirmation that nothing printed.
  Future<void> retryUncertainPrint(QueueLabel item) async {
    await _run('Retry unprinted label', () async {
      final ledger = _printRecoveryLedger;
      final recovery = ledger?[item.orderId];
      _requireCurrentRecovery(recovery);
      if (recovery!.state != PrintRecoveryState.uncertain) {
        throw StateError('A confirmed print can only be synced.');
      }
      if (!_connected) throw StateError('Reconnect before retrying.');
      await ledger!.clear(item.orderId);
      _requireCurrentRecovery(recovery);
      await _printOneLabel(item, confirmedRetry: true);
    }, affectsPrinter: true);
  }

  // ------------------------------------------------------------------ imaging

  _LabelPrintSize _printSizeFor(img.Image decoded) {
    final width =
        decoded.width > kPrintheadWidth ? kPrintheadWidth : decoded.width;
    final height = (decoded.height * width / decoded.width).round();
    return _LabelPrintSize(width, height);
  }

  int _countTextSideInk(img.Image decoded) {
    final startX = (decoded.width * 0.44).round();
    var count = 0;

    for (var y = 0; y < decoded.height; y += 1) {
      for (var x = startX; x < decoded.width; x += 1) {
        final pixel = decoded.getPixel(x, y);
        if (pixel.a.toInt() == 0) continue;

        final luminance =
            (pixel.r.toInt() + pixel.g.toInt() + pixel.b.toInt()) ~/ 3;
        if (luminance < 180) count += 1;
      }
    }

    return count;
  }

  Future<void> _addEmergencyTextOverlay(
    PrintPage page,
    QueueLabel item,
    _LabelPrintSize printSize,
  ) async {
    final name = item.personName.trim().toUpperCase();
    final drink = item.drink.trim();
    final textX = (printSize.width * 0.46).round();

    if (name.isNotEmpty) {
      await page.addText(
        name,
        TextOptions(
          x: textX,
          y: (printSize.height * 0.26).round(),
          fontSize: _emergencyNameFontSize(name),
          fontWeight: FontWeight.w900,
        ),
      );
    }

    if (drink.isNotEmpty) {
      await page.addText(
        drink,
        TextOptions(
          x: textX,
          y: (printSize.height * 0.66).round(),
          fontSize: 26,
          fontWeight: FontWeight.w700,
        ),
      );
    }
  }

  int _emergencyNameFontSize(String value) {
    final length = value.replaceAll(RegExp(r'\s+'), ' ').trim().length;
    if (length <= 10) return 58;
    if (length <= 20) return 46;
    if (length <= 24) return 38;
    return 30;
  }

  // ------------------------------------------------------------------ plumbing

  void _logLine(String message) {
    if (_disposed) return;
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    _log.insert(0, '[$stamp] $message');
    _emit();
    // ignore: avoid_print
    print('[printer] $message');
  }

  Future<bool> _run(
    String label,
    Future<void> Function() action, {
    bool affectsPrinter = false,
  }) async {
    if (_busy || _disposed) return false;
    _busy = true;
    _operatorError = null;
    if (_printerStatus == PrinterStatus.error) {
      _printerStatus =
          _connected ? PrinterStatus.connected : PrinterStatus.disconnected;
    }
    _emit();
    _logLine('--- $label ---');
    try {
      await action();
      _logLine('$label: OK');
      return true;
    } catch (error, stack) {
      final message = '$label failed: ${_errorText(error)}';
      if (!_disposed) {
        _operatorError = message;
        if (affectsPrinter && error is! PrintSyncPendingException) {
          _printerStatus = PrinterStatus.error;
        }
        _emit();
      }
      _logLine('$label FAILED: ${_errorText(error)}');
      _logLine(stack.toString().split('\n').take(3).join(' | '));
      return false;
    } finally {
      _busy = false;
      _emit();
    }
  }

  String _errorText(Object error) {
    final text = error.toString();
    if (text.startsWith('Exception: ')) {
      return text.substring('Exception: '.length);
    }
    return text;
  }
}
