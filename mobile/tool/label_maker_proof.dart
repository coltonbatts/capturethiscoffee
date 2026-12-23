// The whole app, plus a recording of every print, for testing on a real iPhone
// and M2_H. Not a release entrypoint. Take SUPABASE_URL and SUPABASE_ANON_KEY as
// Dart defines, exactly like the release build.
//
//   flutter build ios --release --no-pub -t tool/label_maker_proof.dart
//
// The recording stays on the phone in tmp/label-trace.log. It holds packet
// order and timing, never what a label says.

import 'dart:io';

import 'package:ctc_printer/app.dart';
import 'package:ctc_printer/printer_transport.dart';
import 'package:ctc_printer/prompt_reply_client.dart';
import 'package:ctc_printer/supabase_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = PromptReplyClient();
  _trace(client);
  runApp(PrinterApp(
    productionDependencies: await initializeProductionSupabase(),
    printerTransport:
        _RecordedTransport(NiimbotPrinterTransport(client: client)),
  ));
}

class _RecordedTransport implements PrinterTransport {
  _RecordedTransport(this._inner);

  final PrinterTransport _inner;

  Future<T> _record<T>(String name, Future<T> Function() action) async {
    _write('$name: start');
    try {
      final result = await action();
      _write('$name: ok');
      return result;
    } catch (error) {
      _write('$name: FAILED $error');
      rethrow;
    }
  }

  @override
  set onDisconnect(void Function()? callback) => _inner.onDisconnect = callback;
  @override
  Future<String?> connect() => _record('connect', _inner.connect);
  @override
  Future<void> verifyConnection() => _record('verify', _inner.verifyConnection);
  @override
  Future<void> disconnect() => _record('disconnect', _inner.disconnect);
  @override
  Future<void> printPage(PrintPage page) =>
      _record('print', () => _inner.printPage(page));
}

final _file = File('${Directory.systemTemp.path}/label-trace.log');
final _clock = Stopwatch()..start();

void _write(String line) {
  try {
    _file.writeAsStringSync(
        '${_clock.elapsedMilliseconds.toString().padLeft(7)} $line\n',
        mode: FileMode.append,
        flush: true);
  } catch (_) {
    // Recording must never affect a print.
  }
}

void _trace(NiimbotBluetoothClient client) {
  _write('==== launch ${DateTime.now().toIso8601String()}');
  var rows = 0;
  void flushRows() {
    if (rows > 0) _write('sent $rows image packets');
    rows = 0;
  }

  client.onPacketSent.listen((packet) {
    // Image rows are the label itself: count them, never record them.
    if (packet.oneWay) {
      rows++;
      return;
    }
    flushRows();
    _write('sent ${packet.command} ${Utils.bytesToHex(packet.data)}');
  });
  client.onPacketReceived.listen((packet) {
    // This library also reports our own requests here.
    if (packet.command is RequestCommandId) return;
    flushRows();
    _write('got  ${packet.command} ${Utils.bytesToHex(packet.data)}');
  });
  client.onDisconnected.listen((_) {
    flushRows();
    _write('disconnected');
  });
}
