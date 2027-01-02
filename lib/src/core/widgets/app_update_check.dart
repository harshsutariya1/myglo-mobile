import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/shorebird_update_service.dart';
import '../theme/app_theme.dart';
import 'app_update_banner.dart';
import 'snackbar_utils.dart';

/// What the "Check for updates" row in the client and provider settings
/// shows. Runs the same flow as the home screens' [AppUpdateBanner].
class AppUpdateRowModel {
  const AppUpdateRowModel({required this.title, required this.subtitle, this.badge, this.busy = false});

  factory AppUpdateRowModel.of(ShorebirdUpdateState state) {
    final patch = state.currentPatch;
    return AppUpdateRowModel(
      title: switch (state.phase) {
        ShorebirdUpdatePhase.readyToRestart || ShorebirdUpdatePhase.restarting => 'Restart to update',
        ShorebirdUpdatePhase.available => 'Download update',
        ShorebirdUpdatePhase.downloading => 'Downloading update',
        ShorebirdUpdatePhase.idle => 'Check for updates',
      },
      subtitle: switch (state.phase) {
        ShorebirdUpdatePhase.downloading => 'Downloading…',
        ShorebirdUpdatePhase.restarting => 'Restarting…',
        _ when state.isChecking => 'Checking…',
        _ => patch == null ? 'No patches installed' : 'Current patch: $patch',
      },
      badge: switch (state.phase) {
        ShorebirdUpdatePhase.readyToRestart => (label: 'Ready', color: AppTheme.success),
        ShorebirdUpdatePhase.available => (label: 'New', color: AppTheme.warning),
        _ => null,
      },
      busy: state.isBusy,
    );
  }

  final String title;
  final String subtitle;
  final ({String label, Color color})? badge;

  /// A check, download or restart is running: show progress and ignore taps.
  final bool busy;
}

/// Runs the update row's next step: restarts into a downloaded patch,
/// otherwise checks for one (which downloads it), and says how it went.
Future<void> checkForAppUpdate(BuildContext context, WidgetRef ref) async {
  final service = ref.read(shorebirdUpdateServiceProvider.notifier);
  final phase = ref.read(shorebirdUpdateServiceProvider).phase;
  if (phase == ShorebirdUpdatePhase.readyToRestart) {
    await restartIntoUpdate(context, ref);
    return;
  }
  if (!service.isAvailable) {
    context.showAppSnackBar("You're on the latest version");
    return;
  }
  // A check downloads any patch it finds; after a failed download, retry it.
  final ShorebirdUpdateState result;
  if (phase == ShorebirdUpdatePhase.available) {
    await service.downloadUpdate();
    if (!context.mounted) return;
    result = ref.read(shorebirdUpdateServiceProvider);
  } else {
    result = await service.checkForUpdate(force: true);
  }
  if (!context.mounted) return;
  switch (result.phase) {
    case ShorebirdUpdatePhase.readyToRestart:
      context.showAppSnackBar('Update downloaded. Tap "Restart to update" to finish.');
    case ShorebirdUpdatePhase.available:
      context.showAppSnackBar("Couldn't download the update. Please try again.", isError: true);
    case ShorebirdUpdatePhase.idle when result.error == ShorebirdUpdateError.checkFailed:
      context.showAppSnackBar("Couldn't check for updates. Please try again.", isError: true);
    case ShorebirdUpdatePhase.idle || ShorebirdUpdatePhase.downloading || ShorebirdUpdatePhase.restarting:
      context.showAppSnackBar("You're on the latest version");
  }
}
