// The way into shoot day coffee. This is the routing the whole app used to open
// with, moved behind the label maker and otherwise unchanged.

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../session_controller.dart';
import '../widgets/brand_mark.dart';
import 'configuration_screen.dart';
import 'days_screen.dart';
import 'help_sheet.dart';
import 'home_screen.dart';
import 'link_screen.dart';
import 'sign_in_screen.dart';

class CoffeeRoot extends StatelessWidget {
  const CoffeeRoot({super.key});

  static const route = '/coffee';

  /// Coffee screens that go "back to the start" mean this one, not the label
  /// maker underneath it.
  static bool isRoot(Route<dynamic> candidate) =>
      candidate.settings.name == route || candidate.isFirst;

  @override
  Widget build(BuildContext context) {
    final runtime = PrinterScope.runtimeOf(context);
    final session = runtime.session;
    final workspace = runtime.workspace;

    if (runtime.showLegacy) {
      if (workspace.loadingLegacy) return const _OpeningScreen();
      if (workspace.legacySession == null) {
        return LinkScreen(
          onShowHelp: () => showQuickStart(context),
          onBackToSignIn: runtime.legacyOnly ? null : runtime.leaveLegacy,
        );
      }
      return const HomeScreen();
    }

    if (session.status == SessionStatus.restoring) {
      return const _OpeningScreen();
    }
    if (!runtime.isConfigured) return const ConfigurationScreen();
    if (!session.isSignedIn) return const SignInScreen();
    if (workspace.hasSelectedBoard) return const HomeScreen();
    return const DaysScreen();
  }
}

class _OpeningScreen extends StatelessWidget {
  const _OpeningScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: BrandPulse(size: 76, semanticLabel: 'Opening Capture This'),
        ),
      );
}
