import 'dart:async';
import 'package:ctc_printer/printer_transport.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';

class Client extends NiimbotBluetoothClient {
  late Task task;
  int heartbeats = 0;
  @override
  void stopHeartbeat() {}
  @override
  void startHeartbeat() {
    heartbeats++;
  }

  @override
  void setPacketInterval(int interval) {}
  @override
  Future<void> disconnect() async {}
  @override
  AbstractPrintTask? createPrintTask([PrintOptions? options]) {
    expect(options!.totalPages, 1);
    expect(options.density, 3);
    expect(options.labelType!.value, 1);
    return task;
  }
}

/// Connects without Bluetooth, and says which printer it was told to use.
class ConnectingClient extends Client {
  String? used;
  bool fails = false;
  @override
  Future<ConnectionInfo> connect() async {
    used = getDevice()?.remoteId.str;
    if (fails) throw Exception('NIIMBOT service not found');
    return ConnectionInfo(
        deviceName: getDevice()?.platformName, result: ConnectResult.connected);
  }

  @override
  Future<PrinterInfo> fetchPrinterInfo() async => getPrinterInfo();
}

class Printer extends BluetoothDevice {
  Printer(String id, [this.platformName = 'M2_H-TEST'])
      : super(remoteId: DeviceIdentifier(id));
  @override
  final String platformName;
  int closed = 0;
  @override
  Future<void> disconnect(
      {int timeout = 35, bool queue = true, int androidDelay = 2000}) async {
    closed++;
  }
}

class Task extends B1PrintTask {
  Task(Client client) : super(client.abstraction);
  final phases = <String>[];
  String? fail;
  String? pause;
  final reached = Completer<void>();
  final release = Completer<void>();
  Future<void> phase(String name) async {
    phases.add(name);
    if (name == pause) {
      reached.complete();
      await release.future;
    }
    if (name == fail) throw StateError('failure at $name');
  }

  @override
  Future<void> printInit() => phase('init');
  @override
  Future<void> printPage(EncodedImage image, [int quantity = 1]) {
    expect(quantity, 1);
    return phase('page');
  }

  @override
  Future<void> waitForFinished() => phase('finish');
}

void main() {
  group('finding the printer', () {
    late ConnectingClient client;
    late List<int> searches;
    NiimbotPrinterTransport hearing(List<List<BluetoothDevice>> heard) {
      client = ConnectingClient();
      searches = [];
      return NiimbotPrinterTransport(
          client: client,
          search: ({Duration timeout = Duration.zero}) async {
            searches.add(timeout.inSeconds);
            return heard[searches.length - 1];
          });
    }

    test('searches once and connects to the printer it checked', () async {
      final transport = hearing([
        [Printer('A')]
      ]);
      expect(await transport.connect(), 'M2_H-TEST');
      expect(searches, [4]);
      expect(client.used, 'A');
    });

    test('keeps looking for a printer that is slow to wake', () async {
      final transport = hearing([
        [],
        [Printer('A')]
      ]);
      await transport.connect();
      expect(searches, [4, 8]);
      expect(client.used, 'A');
    });

    test('refuses to choose between two printers, or take another model',
        () async {
      for (final heard in [
        [Printer('A'), Printer('B')],
        [Printer('A', 'D11-TEST')],
      ]) {
        await expectLater(hearing([heard]).connect(), throwsException);
        expect(client.used, isNull);
      }
    });

    test('ignores a printer that only an earlier search heard', () {
      expect(
          NiimbotPrinterTransport.heardNow(
                  [Printer('A'), Printer('B')], [Printer('B')])
              .map((printer) => printer.remoteId.str),
          ['B']);
    });

    test('closes a half-made connection, so it can be found again', () async {
      final printer = Printer('A');
      final transport = hearing([
        [printer]
      ]);
      client.fails = true;
      await expectLater(transport.connect(), throwsException);
      expect(printer.closed, 1);
    });

    test('says when Bluetooth is off', () async {
      final transport = NiimbotPrinterTransport(
          client: Client(),
          search: ({Duration timeout = Duration.zero}) =>
              throw Exception('Bluetooth is not powered on'));
      await expectLater(transport.connect(),
          throwsA(predicate((e) => '$e'.contains('Turn it on'))));
    });
  });

  for (final phase in ['init', 'page', 'finish']) {
    test('failure at $phase never repeats a phase', () async {
      final client = Client();
      client.task = Task(client)..fail = phase;
      final transport = NiimbotPrinterTransport(client: client);
      await expectLater(
          transport.printPage(PrintPage(10, 10)), throwsStateError);
      expect(
          client.task.phases,
          ['init', 'page', 'finish']
              .take(['init', 'page', 'finish'].indexOf(phase) + 1));
    });
    test('disconnect during $phase blocks late continuation and heartbeat',
        () async {
      final client = Client();
      client.task = Task(client)..pause = phase;
      final transport = NiimbotPrinterTransport(client: client);
      final operation = transport.printPage(PrintPage(10, 10));
      final assertion = expectLater(operation, throwsStateError);
      await client.task.reached.future;
      await transport.disconnect();
      client.task.release.complete();
      await assertion;
      expect(client.task.phases.last, phase);
      expect(client.heartbeats, 0);
    });
  }
}
