import 'dart:async';
import 'dart:typed_data';

import 'package:niim_blue_flutter/niim_blue_flutter.dart';

/// Listens for the printer's answer before sending, instead of after.
///
/// niim_blue_flutter 1.0.1 waits for iOS to report a message as sent and only
/// then starts listening. The M2_H often answers first, by about a millisecond.
/// The library misses that answer and abandons a print the printer accepted.
/// Everything else, including what is sent and when it times out, is unchanged.
/// Nothing is ever resent.
class PromptReplyClient extends NiimbotBluetoothClient {
  Future<void> _last = Future<void>.value();

  @override
  Future<NiimbotPacket> sendPacketWaitResponse(
    NiimbotPacket packet, [
    int timeoutMs = 1000,
  ]) {
    // One message at a time, as in the library.
    final result = _last.then((_) => _exchange(packet, timeoutMs));
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<NiimbotPacket> _exchange(NiimbotPacket packet, int timeoutMs) async {
    if (packet.oneWay) {
      await sendPacket(packet, force: true);
      return NiimbotPacket(
          command: ResponseCommandId.inInvalid, data: Uint8List(0));
    }

    final expected = packet.validResponseIds;
    final answer = Completer<NiimbotPacket>();
    final listening = onPacketReceived.listen((reply) {
      if (answer.isCompleted) return;
      final id = reply.command;
      // iOS also echoes our own message back; that is never the answer.
      if (id is! ResponseCommandId) return;
      if (expected.isEmpty ||
          expected.contains(id) ||
          id == ResponseCommandId.inPrintError ||
          id == ResponseCommandId.inNotSupported) {
        answer.complete(reply);
      }
    });
    try {
      await sendPacket(packet, force: true);
      final reply = await answer.future.timeout(
        Duration(milliseconds: timeoutMs),
        onTimeout: () {
          final ids = expected
              .map((id) => '0x${id.value.toRadixString(16)}')
              .join(', ');
          throw Exception('Timeout waiting response (waited for $ids)');
        },
      );
      if (reply.command == ResponseCommandId.inNotSupported) {
        throw PrintError('Feature not supported', 0);
      }
      if (reply.command == ResponseCommandId.inPrintError) {
        if (reply.data.length != 1) {
          throw Exception('Invalid print error packet length');
        }
        throw PrintError('Print error ${reply.data[0]}', reply.data[0]);
      }
      return reply;
    } finally {
      await listening.cancel();
    }
  }
}
