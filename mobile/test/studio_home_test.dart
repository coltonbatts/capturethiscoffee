import 'dart:async';

import 'package:ctc_printer/auth_repository.dart';
import 'package:ctc_printer/authenticated_workspace_cache.dart';
import 'package:ctc_printer/board_cache.dart';
import 'package:ctc_printer/label_template.dart';
import 'package:ctc_printer/main.dart';
import 'package:ctc_printer/print_recovery.dart';
import 'package:ctc_printer/production_board.dart';
import 'package:ctc_printer/screens/configuration_screen.dart';
import 'package:ctc_printer/screens/coffee_root.dart';
import 'package:ctc_printer/screens/days_screen.dart';
import 'package:ctc_printer/screens/home_screen.dart';
import 'package:ctc_printer/screens/sign_in_screen.dart';
import 'package:ctc_printer/session_store.dart';
import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_home_screen.dart';
import 'package:ctc_printer/studio/studio_store.dart';
import 'package:ctc_printer/supabase_config.dart';
import 'package:ctc_printer/workspace_models.dart';
import 'package:ctc_printer/workspace_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart' show PrintError;

import 'studio_print_test.dart' show FakeJournalStore, FakeTransport;
import 'support/board_fixture.dart';
import 'support/coffee_entry.dart';

const _configured = SupabaseConfiguration(
  url: 'https://fictional.supabase.co',
  anonKey: 'fictional-public-anon-key-for-tests-only',
);
const _user =
    AuthSession(userId: 'user-a', email: 'a@example.com', isExpired: false);
const _day = DaySummary(
  id: 'day-a',
  name: 'Fictional Day',
  clientName: 'Northstar Fictional',
  shootDate: null,
  status: 'active',
  total: 1,
  captured: 1,
  skipped: 0,
  printed: 0,
);
final _board = boardFixture(
  productionId: 'day-a',
  name: 'Fictional Day',
  status: 'active',
  roster: [
    boardEntry(
        orderId: 'order-1',
        personName: 'Jamie Example',
        drink: 'Tea',
        group: 'Crew'),
  ],
);

PrinterApp _app({
  SupabaseConfiguration configuration = _configured,
  AuthRepository? auth,
  WorkspaceRepository? workspace,
  PrintRecoveryRepository? recovery,
  bool dayRestored = false,
  StudioStore? store,
  FakeTransport? transport,
  FakeJournalStore? journal,
}) =>
    PrinterApp(
      configuration: configuration,
      authRepository: auth ?? MemoryAuthRepository(),
      workspaceRepository: workspace ??
          MemoryWorkspaceRepository(days: [_day], boards: {'day-a': _board}),
      authenticatedBoardCacheRepository:
          MemoryAuthenticatedBoardCacheRepository(),
      selectedDayRepository:
          MemorySelectedDayRepository(dayRestored ? {'user-a': 'day-a'} : {}),
      sessionRepository: MemorySessionRepository(),
      boardCacheRepository: MemoryBoardCacheRepository(),
      printRecoveryRepository: recovery ?? MemoryPrintRecoveryRepository(),
      legacyTestMode: false,
      studioStore: store ?? MemoryStudioStore(),
      studioJournalStore: journal ?? FakeJournalStore(),
      printerTransport: transport ?? FakeTransport(),
    );

/// Label drawing and fake Bluetooth use real async work.
Future<void> _work(WidgetTester tester) async {
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _menu(WidgetTester tester, String id, String action) async {
  final menu = find.byKey(Key('label-menu-$id'));
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

/// A phone-sized screen, so what a person can reach is what a test can tap.
void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.reset);
}

void main() {
  group('the app opens on the label maker', () {
    final cases = <String, (PrinterApp Function(), Type)>{
      'signed out': (_app, SignInScreen),
      'without coffee settings': (
        () => _app(
            configuration: const SupabaseConfiguration(url: '', anonKey: '')),
        ConfigurationScreen
      ),
      'signed in': (
        () => _app(auth: MemoryAuthRepository(restoredSession: _user)),
        DaysScreen
      ),
      'with a coffee day restored': (
        () => _app(
            auth: MemoryAuthRepository(restoredSession: _user),
            dayRestored: true),
        HomeScreen
      ),
      'offline': (
        () => _app(
              auth: MemoryAuthRepository(restoredSession: _user),
              workspace: MemoryWorkspaceRepository(
                fetchDaysFailure: const WorkspaceRepositoryException(
                  'Could not reach the workspace.',
                  kind: WorkspaceFailureKind.unreachable,
                ),
              ),
            ),
        DaysScreen
      ),
    };
    for (final MapEntry(key: name, value: (build, coffee)) in cases.entries) {
      testWidgets('$name, with coffee one tap away and a way back',
          (tester) async {
        _phone(tester);
        await tester.pumpWidget(build());
        await tester.pumpAndSettle();
        expect(find.byType(StudioHomeScreen), findsOneWidget);
        expect(find.byKey(const Key('new-label')), findsOneWidget);
        expect(find.text('Could not reach the workspace.'), findsNothing);

        await openCoffee(tester);
        await tester.pumpAndSettle();
        expect(find.byType(coffee), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(StudioHomeScreen), findsOneWidget);
        expect(find.byType(CoffeeRoot), findsNothing);
      });
    }
  });

  testWidgets('signing out of coffee stays on the coffee side', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(
        auth: MemoryAuthRepository(restoredSession: _user), dayRestored: true));
    await tester.pumpAndSettle();
    await openCoffee(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch day'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('an unresolved coffee label shows on the front screen',
      (tester) async {
    _phone(tester);
    Future<void> open(List<PrintRecoveryRecord> records) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_app(
        auth: MemoryAuthRepository(restoredSession: _user),
        dayRestored: true,
        recovery: MemoryPrintRecoveryRepository(records),
      ));
      await tester.pumpAndSettle();
    }

    await open(const []);
    expect(find.text('A coffee label needs a check'), findsNothing);
    await open([
      PrintRecoveryRecord(
        apiBase: 'user:user-a',
        productionId: 'day-a',
        orderId: 'order-1',
        personName: 'Jamie Example',
        drink: 'Tea',
        createdAt: DateTime.utc(2026, 12, 23),
        state: PrintRecoveryState.uncertain,
      ),
    ]);
    expect(find.text('A coffee label needs a check'), findsOneWidget);
  });

  testWidgets('a new label saves itself, reopens, and is never saved empty',
      (tester) async {
    _phone(tester);
    final store = MemoryStudioStore();
    await tester.pumpWidget(_app(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('new-label')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect((await store.list()).labels, isEmpty);

    await tester.tap(find.byKey(const Key('new-label')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('label-text')), 'Jamie');
    // Leaving straight away must not lose the last keystrokes.
    await tester.pageBack();
    await tester.pumpAndSettle();
    final saved = (await store.list()).labels.single;
    expect(saved.text, 'Jamie');

    // Its name opens it, not only its picture.
    await tester.ensureVisible(find.text('Jamie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jamie'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('label-text')))
            .controller!
            .text,
        'Jamie');
    await tester.enterText(find.byKey(const Key('label-text')), 'Jamie P');
    await tester.pump(const Duration(seconds: 1));
    final again = (await store.list()).labels.single;
    expect(again.id, saved.id);
    expect(again.text, 'Jamie P');
  });

  testWidgets('leaving the app saves what was just typed', (tester) async {
    _phone(tester);
    final store = MemoryStudioStore();
    await tester.pumpWidget(_app(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-label')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('label-text')), 'Kit');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect((await store.list()).labels.single.text, 'Kit');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('rename, duplicate and delete from the front screen',
      (tester) async {
    _phone(tester);
    final label = StudioDocument.text('Oat milk');
    final store = MemoryStudioStore([label]);
    await tester.pumpWidget(_app(store: store));
    await tester.pumpAndSettle();

    await _menu(tester, label.id, 'Rename');
    await tester.enterText(find.byKey(const Key('rename-field')), 'Fridge');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Fridge'), findsOneWidget);

    await _menu(tester, label.id, 'Duplicate');
    expect(find.text('Fridge copy'), findsOneWidget);

    await _menu(tester, label.id, 'Delete');
    expect(find.text('Delete “Fridge”?'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect((await store.list()).labels, hasLength(2));
    await _menu(tester, label.id, 'Delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect((await store.list()).labels.single.title, 'Fridge copy');
  });

  testWidgets('labels that cannot be opened are mentioned, not hidden',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(
        store: MemoryStudioStore([
      StudioDocument.text('Good')
    ], const [
      StudioUnreadable('bad', fromNewerApp: false),
    ])));
    await tester.pumpAndSettle();
    expect(find.text('Good'), findsWidgets);
    expect(find.textContaining('1 label can’t be opened'), findsOneWidget);
  });

  testWidgets('a print left hanging is asked about on the front screen',
      (tester) async {
    _phone(tester);
    final journal = FakeJournalStore()..pending = true;
    await tester.pumpWidget(_app(journal: journal));
    await tester.pumpAndSettle();
    expect(find.text('Did your last label come out?'), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(find.text('Did your last label come out?'), findsNothing);
    expect(journal.pending, isFalse);
  });

  testWidgets('a slow coffee refresh never blocks printing a label',
      (tester) async {
    _phone(tester);
    final transport = FakeTransport();
    await tester.pumpWidget(_app(
      auth: MemoryAuthRepository(restoredSession: _user),
      workspace: _StuckWorkspace(),
      dayRestored: true,
      transport: transport,
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byKey(const Key('new-label')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byKey(const Key('label-text')), 'Jamie');
    await _work(tester);
    expect(find.text('Print'), findsOneWidget);
    await tester.tap(find.byKey(const Key('print-label')));
    await _work(tester);
    expect(transport.pages, hasLength(1));
  });

  testWidgets('a failed label never shows up as a coffee problem',
      (tester) async {
    _phone(tester);
    final transport = FakeTransport()
      ..fail = true
      ..failure = PrintError('Print error 1', 1);
    await tester.pumpWidget(_app(
      auth: MemoryAuthRepository(restoredSession: _user),
      dayRestored: true,
      transport: transport,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-label')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('label-text')), 'Jamie');
    await _work(tester);
    await tester.tap(find.byKey(const Key('print-label')));
    await _work(tester);
    expect(find.text('The printer says: Cover is open.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await openCoffee(tester);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.textContaining('Cover is open'), findsNothing);
  });

  testWidgets('small phone and large text keep the front screen usable',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(_app(
        journal: FakeJournalStore()..pending = true,
        store: MemoryStudioStore([
          for (var i = 0; i < 6; i++)
            StudioDocument.text('Alexandria Montgomery-Whitfield $i'),
        ])));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('open-coffee')), findsOneWidget);
  });
}

class _StuckWorkspace extends MemoryWorkspaceRepository {
  @override
  Future<List<DaySummary>> fetchDays() => Completer<List<DaySummary>>().future;
  @override
  Future<ProductionBoard> fetchBoard(String productionId,
          {LabelTemplateVersion? lastKnownGoodTemplate}) =>
      Completer<ProductionBoard>().future;
}
