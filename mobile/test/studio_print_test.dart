import 'dart:async';
import 'dart:typed_data';

import 'package:ctc_printer/board_cache.dart';
import 'package:ctc_printer/print_recovery.dart';
import 'package:ctc_printer/printer_controller.dart';
import 'package:ctc_printer/printer_transport.dart';
import 'package:ctc_printer/session_store.dart';
import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_print_controller.dart';
import 'package:ctc_printer/studio/studio_print_journal.dart';
import 'package:ctc_printer/studio/studio_raster.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:niim_blue_flutter/niim_blue_flutter.dart';

class FakeTransport implements PrinterTransport {
  @override
  void Function()? onDisconnect;
  final pages = <PrintPage>[];
  final started = Completer<void>();
  Completer<void>? completion;
  bool fail = false;
  Object failure = StateError('Bluetooth write failed');
  void Function()? onPrint;

  Completer<void>? connecting;

  @override
  Future<String?> connect() async {
    await connecting?.future;
    return 'M2_H';
  }

  @override
  Future<void> disconnect() async => onDisconnect?.call();
  @override
  Future<void> verifyConnection() async {}
  @override
  Future<void> printPage(PrintPage page) async {
    pages.add(page);
    onPrint?.call();
    if (!started.isCompleted) started.complete();
    if (fail) throw failure;
    await completion?.future;
  }
}

class FakeJournalStore implements StudioPrintJournalStore {
  bool pending = false;
  bool failWrites = false;

  @override
  Future<bool> read() async => pending;
  @override
  Future<void> write(bool value) async {
    if (failWrites) throw StateError('storage full');
    pending = value;
  }
}

Future<PrinterController> printerWith(FakeTransport transport,
    {bool connect = true,
    Duration timeout = const Duration(seconds: 2)}) async {
  final printer = PrinterController(
    sessionRepository: MemorySessionRepository(),
    printRecoveryRepository: MemoryPrintRecoveryRepository(),
    boardCacheRepository: MemoryBoardCacheRepository(),
    transport: transport,
    printOperationTimeout: timeout,
  );
  addTearDown(printer.dispose);
  await printer.start();
  if (connect) await printer.connectPrinter();
  return printer;
}

StudioRaster patterned() {
  final ink = Uint8List(studioRasterWidth * studioRasterHeight);
  for (var i = 0; i < ink.length; i++) {
    ink[i] = (i * 7 + i ~/ studioRasterWidth) % 3 == 0 ? 1 : 0;
  }
  return StudioRaster(ink);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rendering', () {
    test('typed text becomes centered pure black and white', () async {
      final render = await renderStudioLabel([const StudioText('Jamie')]);
      expect(render.problem, isNull);
      expect(render.raster.isBlank, isFalse);
      expect(render.raster.ink.every((dot) => dot == 0 || dot == 1), isTrue);

      final ink = render.raster.ink;
      var left = studioRasterWidth, right = 0;
      var top = studioRasterHeight, bottom = 0;
      for (var y = 0; y < studioRasterHeight; y++) {
        for (var x = 0; x < studioRasterWidth; x++) {
          if (ink[y * studioRasterWidth + x] == 0) continue;
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
      expect(left, greaterThanOrEqualTo(studioMargin - 2));
      expect(right, lessThan(studioRasterWidth - studioMargin + 2));
      expect((left + right) / 2, closeTo(studioRasterWidth / 2, 12));
      expect((top + bottom) / 2, closeTo(studioRasterHeight / 2, 30));
    });

    test('longer text shrinks and still fits', () async {
      const long = StudioText(
          'Alexandria Montgomery-Whitfield, iced oat latte with extra vanilla');
      expect((await renderStudioLabel([long])).problem, isNull);
      expect(studioTextSize(long),
          lessThan(studioTextSize(const StudioText('Jamie'))!));
    });

    test('a word that cannot fit is reported, never silently broken', () async {
      final render = await renderStudioLabel([StudioText('W' * 80)]);
      expect(render.problem, StudioProblem.tooLong);
    });

    test('empty text is blank', () async {
      expect(
          (await renderStudioLabel([const StudioText('  \n ')])).raster.isBlank,
          isTrue);
    });

    test('the preview PNG is exactly the printed dots', () async {
      final raster = patterned();
      final decoded = img.decodePng(raster.toPng())!;
      expect(decoded.width, studioRasterWidth);
      expect(decoded.height, studioRasterHeight);
      var different = 0;
      for (var y = 0; y < studioRasterHeight; y++) {
        for (var x = 0; x < studioRasterWidth; x++) {
          final black = decoded.getPixel(x, y).r == 0;
          if (black != (raster.ink[y * studioRasterWidth + x] == 1)) {
            different++;
          }
        }
      }
      expect(different, 0);
    });
  });

  group('printing', () {
    test('every dot reaches the printer page unchanged, once', () async {
      final transport = FakeTransport();
      final store = FakeJournalStore();
      bool? pendingAtTransmit;
      transport.onPrint = () => pendingAtTransmit = store.pending;
      final studio = StudioPrintController(await printerWith(transport), store);
      await studio.start();
      final raster = patterned();

      expect(await studio.print(raster), isTrue);

      expect(transport.pages, hasLength(1));
      final page = transport.pages.single;
      expect(page.width, studioRasterWidth);
      expect(page.height, studioRasterHeight);
      expect(page.pixels.expand((row) => row).toList(), raster.ink.toList());
      expect(pendingAtTransmit, isTrue);
      expect(store.pending, isFalse);
      expect(studio.needsAnswer, isFalse);
    });

    test('blank or disconnected sends nothing and leaves no question',
        () async {
      final transport = FakeTransport();
      final store = FakeJournalStore();
      final studio = StudioPrintController(
          await printerWith(transport, connect: false), store);
      await studio.start();
      expect(await studio.print(patterned()), isFalse);
      expect(
          await studio.print(
              StudioRaster(Uint8List(studioRasterWidth * studioRasterHeight))),
          isFalse);
      expect(transport.pages, isEmpty);
      expect(studio.needsAnswer, isFalse);
    });

    test('full storage stops the print before anything is sent', () async {
      final transport = FakeTransport();
      final store = FakeJournalStore()..failWrites = true;
      final studio = StudioPrintController(await printerWith(transport), store);
      await studio.start();
      expect(await studio.print(patterned()), isFalse);
      expect(transport.pages, isEmpty);
      expect(studio.needsAnswer, isFalse);
    });

    test('a failed print asks first and never retries by itself', () async {
      final transport = FakeTransport()..fail = true;
      final printer = await printerWith(transport);
      final store = FakeJournalStore();
      final studio = StudioPrintController(printer, store);
      await studio.start();

      expect(await studio.print(patterned()), isFalse);
      expect(studio.needsAnswer, isTrue);
      expect(printer.connected, isFalse);

      transport.fail = false;
      await printer.connectPrinter();
      expect(await studio.print(patterned()), isFalse);
      expect(transport.pages, hasLength(1));

      await studio.resolve();
      expect(studio.needsAnswer, isFalse);
      expect(await studio.print(patterned()), isTrue);
      expect(transport.pages, hasLength(2));
    });

    test('the printer reason is kept, even after answering', () async {
      final transport = FakeTransport()
        ..fail = true
        ..failure = PrintError('Print error 2', 2);
      final printer = await printerWith(transport);
      final studio = StudioPrintController(printer, FakeJournalStore());
      await studio.start();

      expect(await studio.print(patterned()), isFalse);
      expect(studio.error, 'The printer says: No paper.');
      expect(printer.log.join('\n'), contains('reasonId: 2'));
      await studio.resolve();
      expect(studio.error, 'The printer says: No paper.');

      transport.fail = false;
      await printer.connectPrinter();
      expect(await studio.print(patterned()), isTrue);
      expect(studio.error, isNull);
    });

    test('a printer that never answers leaves the question open', () async {
      final transport = FakeTransport()..completion = Completer<void>();
      final store = FakeJournalStore();
      final studio = StudioPrintController(
          await printerWith(transport,
              timeout: const Duration(milliseconds: 20)),
          store);
      await studio.start();
      expect(await studio.print(patterned()), isFalse);
      expect(studio.needsAnswer, isTrue);
      transport.completion!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(studio.needsAnswer, isTrue);
    });

    test('closing the app mid-print asks on the next launch', () async {
      final store = FakeJournalStore()..pending = true;
      final transport = FakeTransport();
      final studio = StudioPrintController(await printerWith(transport), store);
      await studio.start();
      expect(studio.needsAnswer, isTrue);
      expect(await studio.print(patterned()), isFalse);
      expect(transport.pages, isEmpty);
    });

    test('a double tap prints one label', () async {
      final transport = FakeTransport()..completion = Completer<void>();
      final studio = StudioPrintController(
          await printerWith(transport), FakeJournalStore());
      await studio.start();
      final first = studio.print(patterned());
      final second = studio.print(patterned());
      expect(await second, isFalse);
      await transport.started.future;
      transport.completion!.complete();
      expect(await first, isTrue);
      expect(transport.pages, hasLength(1));
      expect(studio.needsAnswer, isFalse);
    });

    test('leaving the app while connecting never prints on return', () async {
      final transport = FakeTransport()..connecting = Completer<void>();
      final store = FakeJournalStore();
      final studio = StudioPrintController(
          await printerWith(transport, connect: false), store);
      addTearDown(studio.dispose);
      await studio.start();
      final result = studio.connectAndPrint(patterned());
      final binding = TestWidgetsFlutterBinding.instance;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      transport.connecting!.complete();
      expect(await result, isFalse);
      expect(transport.pages, isEmpty);
      expect(studio.needsAnswer, isFalse);
      expect(studio.error, contains('Press Print again'));

      transport.connecting = null;
      expect(await studio.connectAndPrint(patterned()), isTrue);
      expect(transport.pages, hasLength(1));
    });

    test('unreadable history blocks printing', () async {
      final transport = FakeTransport();
      final studio = StudioPrintController(
          await printerWith(transport), _UnreadableStore());
      await studio.start();
      expect(await studio.print(patterned()), isFalse);
      expect(transport.pages, isEmpty);
      expect(studio.error, isNotNull);
    });
  });
}

class _UnreadableStore extends FakeJournalStore {
  @override
  Future<bool> read() async => throw StateError('unreadable');
}
