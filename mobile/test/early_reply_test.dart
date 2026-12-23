// The printer can answer before iOS reports our own message as sent. The library
// starts listening only afterwards, so it misses that answer and gives up on a
// print the printer had accepted. Seen on a real M2_H, 2026-12-23.

import 'dart:typed_data';

import 'package:ctc_printer/prompt_reply_client.dart';
import 'package:ctc_printer/printer_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';

const _answers = {
  0x21: (0x31, [1]),
  0x23: (0x33, [1]),
  0x01: (0x02, [1]),
  0x03: (0x04, [1]),
  0x13: (0x14, [1, 0]),
  0xe3: (0xe4, [1]),
  0xa3: (0xb3, [0, 1, 100, 100, 0, 0, 0, 1, 0, 0]),
};

enum _Reply { early, late, never, error }

class _FakePrinter extends PromptReplyClient {
  _FakePrinter(this.reply) {
    info.modelId = 4608;
    info.protocolVersion = 4;
  }

  _Reply reply;
  bool failSend = false;
  final sent = <int>[];

  /// First row and row count of every image message.
  final runs = <(int, int)>[];

  @override
  bool isConnected() => true;

  @override
  Future<void> sendRaw(Uint8List data, {bool force = false}) async {
    if (failSend) throw StateError('write failed');
    final command = data[2];
    sent.add(command);
    // Blank rows, few dots, and full rows keep their count in different places.
    final count = {0x84: 6, 0x83: 9, 0x85: 9}[command];
    if (count != null) runs.add((data[4] << 8 | data[5], data[count]));
    final answer = _answers[command];
    if (answer == null) return;
    final (id, body) =
        reply == _Reply.error ? (0xdb, [2]) : (answer.$1, answer.$2);
    final bytes = NiimbotPacket(
      command: ResponseCommandId.fromValue(id),
      data: Uint8List.fromList(body),
    ).toBytes();
    switch (reply) {
      case _Reply.early || _Reply.error:
        processRawPacket(bytes);
        await Future<void>.delayed(const Duration(milliseconds: 2));
      case _Reply.late:
        Future<void>.delayed(
            const Duration(milliseconds: 5), () => processRawPacket(bytes));
      case _Reply.never:
        break;
    }
  }
}

PrintPage _page([int from = 100, int to = 120]) => PrintPage(567, 340)
  ..addPixelData(ImageOptions(
    x: 0,
    y: 0,
    align: HAlignment.left,
    vAlign: VAlignment.top,
    data: Uint8List(567 * 340)..fillRange(567 * from, 567 * to, 1),
    imageWidth: 567,
    imageHeight: 340,
  ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final reply in [_Reply.early, _Reply.late]) {
    test('a whole label prints once when every answer comes ${reply.name}',
        () async {
      final printer = _FakePrinter(reply);
      final transport = NiimbotPrinterTransport(client: printer);
      await transport.printPage(_page());
      printer.stopHeartbeat();
      // One start, one page: nothing was resent.
      for (final once in [0x21, 0x23, 0x01, 0x03, 0x13, 0xe3]) {
        expect(printer.sent.where((id) => id == once), hasLength(1));
      }
    });
  }

  // One message can only count to 255 rows, and a label has 340.
  for (final (name, from, to) in [
    ('a line of type at the top', 10, 50),
    ('a line of type at the bottom', 300, 330),
    ('a solid black label', 0, 340),
  ]) {
    test('$name reaches the printer with every row', () async {
      final printer = _FakePrinter(_Reply.early);
      await NiimbotPrinterTransport(client: printer).printPage(_page(from, to));
      printer.stopHeartbeat();
      var next = 0;
      for (final (row, count) in printer.runs) {
        expect(row, next);
        next += count;
      }
      expect(next, 340);
    });
  }

  test('a printer that never answers still times out, without resending',
      () async {
    final printer = _FakePrinter(_Reply.never);
    await expectLater(
      printer.sendPacketWaitResponse(PacketGenerator.setLabelType(1), 50),
      throwsA(predicate((error) => '$error'.contains('0x33'))),
    );
    expect(printer.sent, [0x23]);
  });

  test('a problem the printer reports early is still reported', () async {
    final printer = _FakePrinter(_Reply.error);
    await expectLater(
      printer.sendPacketWaitResponse(PacketGenerator.setLabelType(1), 50),
      throwsA(isA<PrintError>().having((e) => e.reasonId, 'reason', 2)),
    );
  });

  test('a failed send is reported and the next message still works', () async {
    final printer = _FakePrinter(_Reply.early)..failSend = true;
    await expectLater(
      printer.sendPacketWaitResponse(PacketGenerator.setLabelType(1), 50),
      throwsStateError,
    );
    printer.failSend = false;
    final answer =
        await printer.sendPacketWaitResponse(PacketGenerator.setLabelType(1));
    expect(answer.command, ResponseCommandId.inSetLabelType);
  });

  test('messages go one at a time, each with its own answer', () async {
    final printer = _FakePrinter(_Reply.late);
    final answers = await Future.wait([
      printer.sendPacketWaitResponse(PacketGenerator.setDensity(3)),
      printer.sendPacketWaitResponse(PacketGenerator.setLabelType(1)),
    ]);
    expect(answers.map((packet) => packet.command),
        [ResponseCommandId.inSetDensity, ResponseCommandId.inSetLabelType]);
  });
}
