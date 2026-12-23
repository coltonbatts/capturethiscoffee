import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';
import 'printer_validation.dart';
import 'prompt_reply_client.dart';

/// Only this boundary may send Bluetooth packets. No recovery or sync logic.
abstract interface class PrinterTransport {
  set onDisconnect(void Function()? callback);
  Future<String?> connect();
  Future<void> verifyConnection();
  Future<void> disconnect();
  Future<void> printPage(PrintPage page);
}

/// Searches for the whole [timeout] and returns every NIIMBOT it heard.
typedef PrinterSearch = Future<List<BluetoothDevice>> Function(
    {Duration timeout});

class NiimbotPrinterTransport implements PrinterTransport {
  final NiimbotBluetoothClient _client;
  String? _connectedDeviceName;
  int _epoch = 0;
  @override
  void Function()? onDisconnect;
  NiimbotPrinterTransport(
      {NiimbotBluetoothClient? client,
      PrinterSearch? search,
      void Function(String)? log})
      : _client = client ?? PromptReplyClient(),
        _search = search ?? _listPrinters,
        _logger = log;
  final PrinterSearch _search;
  final void Function(String)? _logger;
  void _logLine(String message) => _logger?.call(message);

  /// Long enough to hear every printer nearby, so a second one is noticed.
  static const _quickSearch = Duration(seconds: 4);

  /// Only when the first search hears nothing, such as a printer still waking.
  static const _longSearch = Duration(seconds: 8);
  static const kDensity = 3;
  static const kLabelType = 1;
  @override
  Future<String?> connect() async {
    _logLine('Scanning for the NIIMBOT M2_H…');
    _logLine('(Force-quit the official NIIMBOT app first!)');
    final devices = await _findPrinters();
    if (devices.isEmpty) {
      throw Exception(
        'No NIIMBOT printer found. Wake the M2_H and force-quit the official NIIMBOT app.',
      );
    }
    if (devices.length > 1) {
      final names = devices
          .map((device) => device.platformName)
          .where((name) => name.isNotEmpty)
          .join(', ');
      throw Exception(
        'Multiple NIIMBOT printers are nearby${names.isEmpty ? '' : ' ($names)'}. '
        'Power off the others so this app cannot select the wrong printer.',
      );
    }
    final scannedName = devices.single.platformName;
    if (!looksLikeM2HDeviceName(scannedName)) {
      throw Exception(
        'Found ${scannedName.isEmpty ? 'an unnamed NIIMBOT' : scannedName}, not an M2_H. '
        'This release supports only the NIIMBOT M2_H.',
      );
    }
    // Without this the library searches again for ten seconds and takes the
    // first printer it hears, which may not be the one just checked.
    if (!_client.isConnected()) _client.setDevice(devices.single);
    try {
      final connection = await _client.connect();
      _connectedDeviceName = connection.deviceName ?? scannedName;
    } catch (error) {
      _connectedDeviceName = null;
      // The library leaves a half-made connection open, and a connected printer
      // can't be found again.
      if (!_client.isConnected()) {
        try {
          await devices.single.disconnect().timeout(const Duration(seconds: 5));
        } catch (_) {
          // Nothing was open.
        }
      }
      throw Exception('Printer not connected. $error');
    }
    _client.setOnDisconnect(() {
      _epoch++;
      onDisconnect?.call();

      _connectedDeviceName = null;
    });
    try {
      await _verifyModelDetection();
    } catch (_) {
      try {
        await _client.disconnect();
      } catch (_) {
        // Preserve the model-validation error shown to the operator.
      }
      _connectedDeviceName = null;
      rethrow;
    }
    if (_connectedDeviceName == null) {
      throw StateError('Printer disconnected during connection.');
    }
    return _connectedDeviceName;
  }

  static Future<List<BluetoothDevice>> _listPrinters(
          {Duration timeout = _quickSearch}) async =>
      heardNow(await NiimbotBluetoothClient.listDevices(timeout: timeout),
          FlutterBluePlus.lastScanResults.map((result) => result.device));

  /// The library's list can still hold printers from an earlier search, which
  /// may be off by now. Keeps only those in the [latest] results.
  @visibleForTesting
  static List<BluetoothDevice> heardNow(
      List<BluetoothDevice> listed, Iterable<BluetoothDevice> latest) {
    final ids = {for (final device in latest) device.remoteId};
    return [
      for (final device in listed)
        if (ids.contains(device.remoteId)) device
    ];
  }

  Future<List<BluetoothDevice>> _findPrinters() async {
    try {
      final found = await _search(timeout: _quickSearch);
      return found.isNotEmpty ? found : await _search(timeout: _longSearch);
    } catch (error) {
      if (!'$error'.contains('Bluetooth is not powered on')) rethrow;
      throw Exception(
          FlutterBluePlus.adapterStateNow == BluetoothAdapterState.unauthorized
              ? 'Bluetooth is off for Capture This. Turn it on in your '
                  'phone’s Settings, under Apps, Capture This.'
              : 'Bluetooth is off. Turn it on, then try again.');
    }
  }

  Future<void> _verifyModelDetection() async {
    final epoch = _epoch;
    var meta = _client.getModelMetadata();
    for (var attempt = 1; meta == null && attempt <= 2; attempt += 1) {
      _logLine('Printer model not detected; retrying info fetch ($attempt)…');
      try {
        await _client.fetchPrinterInfo();
      } catch (error) {
        _logLine('Info fetch failed: $error');
      }
      if (epoch != _epoch) {
        throw StateError('Printer disconnected during verification.');
      }
      meta = _client.getModelMetadata();
    }
    final info = _client.getPrinterInfo();
    if (meta == null) {
      if (!looksLikeM2HDeviceName(_connectedDeviceName)) {
        throw Exception(
          'Could not verify this printer as an M2_H. Disconnecting for safety.',
        );
      }
      _logLine(
        'Model ID unavailable, but the only scanned device identifies as '
        '${_connectedDeviceName ?? 'M2_H'}. Using the M2_H print task.',
      );
    } else {
      if (!isSupportedM2H(
        modelId: info.modelId,
        deviceName: _connectedDeviceName,
      )) {
        throw Exception(
          'Detected ${meta.model} (modelId ${info.modelId}), not M2_H. '
          'This release supports only model $niimbotM2HModelId.',
        );
      }
      _logLine('Detected ${meta.model} (modelId ${info.modelId}).');
    }
  }

  @override
  Future<void> verifyConnection() async {
    final epoch = _epoch;
    await _client.fetchPrinterInfo();
    if (epoch != _epoch) {
      throw StateError('Printer disconnected during verification.');
    }
    await _verifyModelDetection();
  }

  @override
  Future<void> disconnect() {
    ++_epoch; // Invalidate synchronously, before teardown can await.
    return _client.disconnect();
  }

  /// The library merges identical rows into one message, but a message can only
  /// count to 255. A longer run wraps around and most of it never prints.
  static EncodedImage _withCountableRuns(EncodedImage image) => EncodedImage(
        cols: image.cols,
        rows: image.rows,
        rowsData: [
          for (final run in image.rowsData)
            for (var done = 0; done < run.repeat; done += 255)
              ImageRow(
                dataType: run.dataType,
                rowNumber: run.rowNumber + done,
                repeat: math.min(255, run.repeat - done),
                blackPixelsCount: run.blackPixelsCount,
                rowData: run.rowData,
              ),
        ],
      );

  @override
  Future<void> printPage(PrintPage page) async {
    final epoch = _epoch;
    void check() {
      if (epoch != _epoch) throw StateError('Print transport was invalidated.');
    }

    check();
    _client.stopHeartbeat();
    _client.setPacketInterval(15);
    try {
      await (() async {
        final encoded = _withCountableRuns(page.toEncodedImage());
        final options = PrintOptions(
          totalPages: 1,
          density: kDensity,
          labelType: LabelType.fromValue(kLabelType),
        );
        var task = _client.createPrintTask(options);
        if (task == null) {
          if (!looksLikeM2HDeviceName(_connectedDeviceName)) {
            throw Exception('Printer model is not verified as M2_H.');
          }
          _logLine('Using the M2_H (B1) print task for the verified device.');
          task = B1PrintTask(_client.abstraction, options);
        }
        await task.printInit();
        check();
        await task.printPage(encoded, 1);
        check();
        await task.waitForFinished();
        check();
      })();
    } finally {
      if (epoch == _epoch) _client.startHeartbeat();
    }
  }
}
