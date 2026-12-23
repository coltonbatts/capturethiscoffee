// Where the operator lands, and returns to.
//
// The rule this screen must not break:
//
//   A home screen puts a tap between the operator and the print button. The
//   deck exists precisely to collapse "can I print right now?" into one place,
//   so a menu of words in front of it would undo that. The print entry
//   therefore renders the DeckBlock state machine — count, next person, and the
//   blocking reason — and is yellow only when a print would actually succeed.
//   If it ever reads just "Print labels ›", this screen has failed.
//
// The joy is carried by motion, the smiley, and the yellow. The words stay
// deadpan — that split is the web's, and it is what keeps the app from sounding
// like it is pleased with itself at 5 AM.

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../confirmations.dart';
import '../printer_controller.dart';
import '../production_board.dart';
import '../theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/motion.dart';
import '../widgets/print_deck.dart';
import '../widgets/status_banners.dart';
import '../workspace_controller.dart';
import 'about_screen.dart';

import 'collect_screen.dart';
import 'days_screen.dart';
import 'help_sheet.dart';
import 'print_screen.dart';
import 'recovery_screen.dart';
import 'roster_screen.dart';
import 'setup_roster_screen.dart';
import 'summary_screen.dart';
import '../widgets/yellow_band.dart';

export 'about_screen.dart' show templateEntryKey, testLabelActionKey;

/// Where the print entry goes, given what is blocking it.
///
/// Go where the fix is. Sending an operator to the deck to be told a second
/// time that they cannot print is a dead end — the blocking reason should name
/// the screen that can clear it.
///
/// A free function because [DeckBlock.recoveryPending] needs a connected
/// printer to occur, which no widget test can arrange.
String printEntryDestination(DeckBlock block) =>
    block == DeckBlock.recoveryPending
        ? RecoveryScreen.route
        : PrintScreen.route;

/// Handles for the home destinations.
///
/// Keys rather than text finders because every one of these labels is dynamic —
/// the print entry reads "3 labels to print" or "Print labels" depending on the
/// queue, and a test that matched on that would be asserting the wrong thing.
const rosterEntryKey = Key('home-roster-entry');
const setupEntryKey = Key('home-setup-entry');
const collectEntryKey = Key('home-collect-entry');
const recoveryEntryKey = Key('home-recovery-entry');
const printEntryKey = Key('home-print-entry');
const printerEntryKey = Key('home-printer-entry');
const summaryEntryKey = Key('home-summary-entry');

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final runtime = PrinterScope.runtimeOf(context);
    final controller = PrinterScope.of(context);
    final recoveries = controller.currentRecoveryRecords;
    final progress = productionBoardProgress(runtime.workspace.board);
    final boardController = runtime.board;

    // Everything printed, nothing outstanding. The one moment the app gets to
    // be pleased with itself.
    final finished = progress.total > 0 &&
        progress.needsOrder == 0 &&
        controller.pendingLabels.isEmpty &&
        recoveries.isEmpty &&
        !boardController.hasPendingMutations;

    var step = 0;

    return Scaffold(
      appBar: AppBar(
        title: const BrandAppBarTitle(detail: 'Shoot day coffee'),
        actions: [
          if (runtime.workspace.mode == WorkspaceMode.authenticated)
            IconButton(
              onPressed: () =>
                  Navigator.of(context).pushNamed(DaysScreen.route),
              icon: const Icon(Icons.calendar_today_outlined),
              tooltip: 'Switch day',
            ),
          IconButton(
            onPressed: controller.busy ? null : () => controller.refreshBoard(),
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh queue',
          ),
          IconButton(
            onPressed: () => showQuickStart(context),
            icon: const Icon(Icons.help_outline),
            tooltip: 'How to use Capture This',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (controller.busy) const LinearProgressIndicator(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  if (!controller.busy) await controller.refreshBoard();
                },
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    _Hero(controller: controller, finished: finished),
                    if (controller.operatorError != null)
                      _notice(OperatorErrorBanner(controller: controller)),
                    if (controller.boardUnavailableReason != null)
                      _notice(BoardUnavailableNotice(controller: controller))
                    else if (controller.boardIsStale)
                      _notice(StaleBoardNotice(controller: controller)),
                    if (runtime.workspace.mode == WorkspaceMode.authenticated)
                      CascadeIn(
                        delay: CascadeIn.step(step++),
                        child: _MenuRow(
                          key: collectEntryKey,
                          title: 'Orders',
                          detail: _collectDetail(
                            progress,
                            boardController.pendingMutationCount,
                            boardController.conflictCount,
                          ),
                          trailing: boardController.conflictCount > 0
                              ? const Icon(
                                  Icons.warning_amber_rounded,
                                  color: CaptureColors.danger,
                                )
                              : null,
                          onTap: () => Navigator.of(context)
                              .pushNamed(CollectScreen.route),
                        ),
                      ),
                    CascadeIn(
                      delay: CascadeIn.step(step++),
                      child: _PrintEntry(controller: controller),
                    ),
                    CascadeIn(
                      delay: CascadeIn.step(step++),
                      child: _PrinterEntry(controller: controller),
                    ),
                    CascadeIn(
                      delay: CascadeIn.step(step++),
                      child: _MenuRow(
                        key: rosterEntryKey,
                        title: 'Roster',
                        detail: _rosterDetail(controller),
                        onTap: () =>
                            Navigator.of(context).pushNamed(RosterScreen.route),
                      ),
                    ),
                    if (runtime.workspace.mode == WorkspaceMode.authenticated)
                      CascadeIn(
                        delay: CascadeIn.step(step++),
                        child: _MenuRow(
                          key: summaryEntryKey,
                          title: 'Wrap up',
                          detail: _summaryDetail(progress),
                          onTap: () => Navigator.of(context)
                              .pushNamed(SummaryScreen.route),
                        ),
                      ),
                    if (recoveries.isNotEmpty)
                      CascadeIn(
                        delay: CascadeIn.step(step++),
                        child: _MenuRow(
                          key: recoveryEntryKey,
                          title: 'Labels that need a check',
                          detail:
                              '${recoveries.length} ${recoveries.length == 1 ? 'label needs' : 'labels need'} a check',
                          trailing: const Icon(
                            Icons.report_problem_outlined,
                            color: CaptureColors.danger,
                          ),
                          onTap: () => Navigator.of(context)
                              .pushNamed(RecoveryScreen.route),
                        ),
                      ),
                    if (runtime.workspace.mode == WorkspaceMode.authenticated &&
                        runtime.workspace.selectedDayId != null)
                      CascadeIn(
                        delay: CascadeIn.step(step++),
                        child: _MenuRow(
                          key: setupEntryKey,
                          title: 'Set up',
                          detail: 'People, groups, order, and day details',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SetupRosterScreen(
                                productionId: runtime.workspace.selectedDayId!,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    CascadeIn(
                      delay: CascadeIn.step(step++),
                      child: _FooterActions(controller: controller),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice(Widget child) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: child,
      );

  String _rosterDetail(PrinterController controller) {
    final total = controller.totalCount;
    if (total == 0) return 'Nobody on this production yet';
    final pending = controller.pendingLabels.length;
    final people = '$total ${total == 1 ? 'person' : 'people'}';
    if (pending == 0) return '$people · every label printed';
    return '$people · $pending to print';
  }

  String _collectDetail(
    BoardProgress progress,
    int pending,
    int conflicts,
  ) {
    if (conflicts > 0) {
      return '$conflicts ${conflicts == 1 ? 'conflict needs' : 'conflicts need'} review';
    }
    final base =
        '${progress.decided} of ${progress.total} decided · ${progress.needsOrder} need orders';
    return pending == 0 ? base : '$base · $pending pending';
  }

  String _summaryDetail(BoardProgress progress) {
    final unprinted = progress.captured - progress.printed;
    if (progress.needsOrder > 0) {
      return '${progress.needsOrder} still waiting for a decision';
    }
    if (unprinted > 0) {
      return '$unprinted captured ${unprinted == 1 ? 'label' : 'labels'} not printed';
    }
    return 'Grouped order, by person, and wrap up';
  }
}

/// The day, and how fresh it is.
class _Hero extends StatelessWidget {
  const _Hero({required this.controller, required this.finished});

  final PrinterController controller;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final queue = controller.queue;
    final client = queue?.clientName.trim() ?? '';

    return YellowBand(
      children: [
        if (finished) ...[
          const Center(
            child: ArrivingBrandMark(
                size: 108, semanticLabel: 'Every label printed'),
          ),
          const SizedBox(height: 18),
        ],
        CascadeIn(
          delay: const Duration(milliseconds: 190),
          child: Headline(
            finished
                ? 'That’s the day.'
                : (queue?.productionName ?? 'Production loading'),
          ),
        ),
        const SizedBox(height: 10),
        CascadeIn(
          delay: const Duration(milliseconds: 270),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (finished)
                Text('All labels printed', style: CaptureType.eyebrow),
              Text(
                [
                  if (!finished && client.isNotEmpty) client,
                  controller.syncStatusLabel,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The deck's own answer, as a row.
///
/// Everything here derives from [PrinterController.deckBlock] so home and the
/// deck can never disagree about whether printing is possible.
class _PrintEntry extends StatelessWidget {
  const _PrintEntry({required this.controller});

  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final pending = controller.pendingLabels;
    final block = controller.deckBlock;
    final canPrint = block == DeckBlock.none && pending.isNotEmpty;

    final String detail;
    if (controller.isPrinting) {
      detail = 'Printing — keep the app open';
    } else {
      detail = switch (block) {
        DeckBlock.disconnected => 'Printer not connected',
        DeckBlock.unavailable => 'This day is closed',
        DeckBlock.productionInactive => 'Production is not active',
        DeckBlock.recoveryPending => 'Labels that need a check',
        DeckBlock.none => pending.isEmpty
            ? 'Nothing to print'
            : 'Next: ${pending.first.personName}',
      };
    }

    final count = pending.length;
    final headline = count == 0
        ? 'Print labels'
        : '$count ${count == 1 ? 'label' : 'labels'} to print';

    return _MenuRow(
      materialKey: printEntryKey,
      title: headline,
      detail: detail,
      // Black and yellow only when a print would actually succeed. A main
      // action that can't do anything teaches the operator to distrust it.
      primary: canPrint,
      onTap: () =>
          Navigator.of(context).pushNamed(printEntryDestination(block)),
    );
  }
}

/// Connect, disconnect, and — finally — a visible connecting state.
///
/// `PrinterStatus.connecting` has been set on every scan since the app shipped
/// and rendered nowhere, so the operator got a bare progress bar and no idea
/// what it was waiting for.
class _PrinterEntry extends StatelessWidget {
  const _PrinterEntry({required this.controller});

  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final connecting = controller.printerStatus == PrinterStatus.connecting;
    final connected = controller.connected;

    final String detail;
    if (connecting) {
      detail = 'Looking for the M2_H…';
    } else if (connected) {
      detail = controller.connectedDeviceName ?? 'Connected';
    } else {
      detail = 'Not connected';
    }

    return _MenuRow(
      key: printerEntryKey,
      title: 'Printer',
      detail: detail,
      trailing: connecting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              connected ? 'Disconnect' : 'Connect',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(decoration: TextDecoration.underline),
            ),
      onTap: controller.busy
          ? null
          : () => connected
              ? controller.disconnectPrinter()
              : controller.connectPrinter(),
    );
  }
}

class _FooterActions extends StatelessWidget {
  const _FooterActions({required this.controller});

  final PrinterController controller;

  @override
  Widget build(BuildContext context) {
    final runtime = PrinterScope.runtimeOf(context);
    final authenticated = runtime.workspace.mode == WorkspaceMode.authenticated;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!authenticated) ...[
          TextButton(
            onPressed: controller.busy
                ? null
                : () async {
                    if (!await confirmChangeProduction(context, controller)) {
                      return;
                    }
                    await controller.clearSession();
                  },
            child: const Text('Change production'),
          ),
          Text('·', style: Theme.of(context).textTheme.bodySmall),
        ],
        TextButton(
          onPressed: () => Navigator.of(context).pushNamed(AboutScreen.route),
          child: const Text('About'),
        ),
        if (authenticated) ...[
          Text('·', style: Theme.of(context).textTheme.bodySmall),
          TextButton(
            onPressed: runtime.session.busy ? null : runtime.signOut,
            child: const Text('Sign out'),
          ),
        ],
      ],
    );
  }
}

/// One destination: a full-width row with a thin black rule under it.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    this.materialKey,
    required this.title,
    required this.detail,
    required this.onTap,
    this.trailing,
    this.primary = false,
  });

  final Key? materialKey;
  final String title;
  final String detail;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// The one thing to do next: black, with yellow lettering.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final ink = primary ? CaptureColors.yellow : CaptureColors.ink;

    return Pressable(
      child: Material(
        key: materialKey,
        color: primary ? CaptureColors.ink : CaptureColors.surface,
        shape: const Border(bottom: BorderSide(color: CaptureColors.rule)),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          textScaler: Headline.scalerOf(context),
                          style: CaptureType.rowTitle.copyWith(color: ink),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: ink),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  trailing ?? Icon(Icons.arrow_forward, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
