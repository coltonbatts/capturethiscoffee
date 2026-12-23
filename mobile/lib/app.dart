import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app_runtime.dart';
import 'app_scope.dart';
import 'authenticated_workspace_cache.dart';
import 'auth_repository.dart';
import 'board_cache.dart';
import 'print_recovery.dart';
import 'printer_controller.dart';
import 'printer_transport.dart';
import 'setup_controller.dart';
import 'setup_repository.dart';
import 'screens/about_screen.dart';
import 'screens/coffee_root.dart';
import 'screens/collect_screen.dart';
import 'screens/days_screen.dart';
import 'screens/people_screen.dart';
import 'screens/print_screen.dart';
import 'screens/recovery_screen.dart';
import 'screens/roster_screen.dart';
import 'screens/summary_screen.dart';
import 'session_controller.dart';
import 'session_store.dart';
import 'studio/studio_fonts.dart';
import 'studio/studio_home_screen.dart';
import 'studio/studio_library.dart';
import 'studio/studio_print_controller.dart';
import 'studio/studio_print_journal.dart';
import 'studio/studio_store.dart';
import 'supabase_bootstrap.dart';
import 'supabase_config.dart';
import 'theme.dart';
import 'workspace_controller.dart';
import 'workspace_repository.dart';

class PrinterApp extends StatefulWidget {
  const PrinterApp({
    super.key,
    this.productionDependencies,
    this.configuration,
    this.authRepository,
    this.workspaceRepository,
    this.setupRepository,
    this.authenticatedBoardCacheRepository,
    this.selectedDayRepository,
    this.sessionRepository,
    this.printRecoveryRepository,
    this.orderMutationOutboxRepository,
    this.boardCacheRepository,
    this.apiFactory,
    this.legacyTestMode,
    this.studioStore,
    this.studioJournalStore,
    this.printerTransport,
  });

  final ProductionSupabaseDependencies? productionDependencies;
  final SupabaseConfiguration? configuration;
  final AuthRepository? authRepository;
  final WorkspaceRepository? workspaceRepository;
  final SetupRepository? setupRepository;
  final AuthenticatedBoardCacheRepository? authenticatedBoardCacheRepository;
  final SelectedDayRepository? selectedDayRepository;

  // Build 8 legacy-link dependencies. Existing tests inject these and retain
  // the exact former root behavior.
  final SessionRepository? sessionRepository;
  final PrintRecoveryRepository? printRecoveryRepository;
  final OrderMutationOutboxRepository? orderMutationOutboxRepository;
  final BoardCacheRepository? boardCacheRepository;
  final CtcApiFactory? apiFactory;
  final bool? legacyTestMode;

  final StudioStore? studioStore;
  final StudioPrintJournalStore? studioJournalStore;
  final PrinterTransport? printerTransport;

  @override
  State<PrinterApp> createState() => _PrinterAppState();
}

class _PrinterAppState extends State<PrinterApp> {
  late final AppRuntime _runtime;
  late final StudioPrintController _studio;
  late final StudioLibrary _library;

  @override
  void initState() {
    super.initState();
    final production = widget.productionDependencies;
    final configuration = widget.configuration ??
        production?.configuration ??
        const SupabaseConfiguration(url: '', anonKey: '');
    final authRepository = widget.authRepository ??
        production?.authRepository ??
        MemoryAuthRepository();
    final workspaceRepository =
        widget.workspaceRepository ?? production?.workspaceRepository;
    final setupRepository = widget.setupRepository ??
        production?.setupRepository ??
        MemorySetupRepository();
    final legacyTestMode = widget.legacyTestMode ??
        (widget.sessionRepository != null ||
            widget.boardCacheRepository != null ||
            widget.apiFactory != null);
    final mutationOutbox = OrderMutationOutbox(
      widget.orderMutationOutboxRepository ??
          (production != null
              ? PreferencesOrderMutationOutboxRepository()
              : MemoryOrderMutationOutboxRepository()),
    );

    final workspace = WorkspaceController(
      repository: workspaceRepository,
      mutationOutbox: mutationOutbox,
      authenticatedCacheRepository: widget.authenticatedBoardCacheRepository,
      selectedDayRepository: widget.selectedDayRepository,
      legacySessionRepository: widget.sessionRepository,
      legacyCacheRepository: widget.boardCacheRepository,
      legacyApiFactory: widget.apiFactory,
      legacyTestMode: legacyTestMode,
    );
    final printer = PrinterController(
      workspaceController: workspace,
      printRecoveryRepository: widget.printRecoveryRepository,
      mutationOutbox:
          widget.printRecoveryRepository == null ? mutationOutbox : null,
      transport: widget.printerTransport,
    );
    _runtime = AppRuntime(
      configuration: configuration,
      session: SessionController(authRepository),
      setup: SetupController(setupRepository),
      workspace: workspace,
      printer: printer,
    );
    _studio = StudioPrintController(
      printer,
      widget.studioJournalStore ??
          (production != null
              ? PreferencesStudioPrintJournalStore()
              : MemoryStudioPrintJournalStore()),
    );
    registerFontLicenses();
    _library = StudioLibrary(widget.studioStore ??
        (production != null
            ? FileStudioStore(getApplicationDocumentsDirectory)
            : MemoryStudioStore()));
    // Not chained to the coffee side: labels must work even if it never loads.
    unawaited(_studio.start());
    unawaited(_library.load());
    unawaited(_runtime.start());
  }

  @override
  void dispose() {
    _studio.dispose();
    _library.dispose();
    _runtime.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PrinterScope(
      runtime: _runtime,
      child: MaterialApp(
        title: 'Capture This',
        debugShowCheckedModeBanner: false,
        theme: buildCaptureTheme(),
        builder: captureFieldLabels,
        home: RootScreen(studio: _studio, library: _library),
        routes: {
          CoffeeRoot.route: (_) => const CoffeeRoot(),
          DaysScreen.route: (_) => const DaysScreen(popAfterSelection: true),
          PeopleScreen.route: (_) => const PeopleScreen(),
          CollectScreen.route: (_) => const CollectScreen(),
          PrintScreen.route: (_) => const PrintScreen(),
          RosterScreen.route: (_) => const RosterScreen(),
          RecoveryScreen.route: (_) => const RecoveryScreen(),
          SummaryScreen.route: (_) => const SummaryScreen(),
          AboutScreen.route: (_) => const AboutScreen(),
        },
      ),
    );
  }
}

/// Always the label maker, whatever the coffee side is doing: signed out,
/// offline, still loading or not set up at all.
class RootScreen extends StatelessWidget {
  const RootScreen({super.key, required this.studio, required this.library});

  final StudioPrintController studio;
  final StudioLibrary library;

  @override
  Widget build(BuildContext context) => StudioHomeScreen(
        studio: studio,
        library: library,
        coffeeNeedsCheck:
            PrinterScope.of(context).currentRecoveryRecords.isNotEmpty,
        onOpenCoffee: () => Navigator.of(context).pushNamed(CoffeeRoot.route),
      );
}
