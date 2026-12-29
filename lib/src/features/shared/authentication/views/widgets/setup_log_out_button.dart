import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../../core/routing/app_router.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/utils/app_logger.dart';
import '../../../../../core/widgets/snackbar_utils.dart';
import '../../controllers/session_actions.dart';

/// App bar action that lets someone who signed up with the wrong email (or
/// just wants out) leave before their account is set up. Asks first.
class SetupLogOutButton extends ConsumerStatefulWidget {
  /// Shows only the icon, for app bars that are short on room.
  final bool iconOnly;

  /// False while the screen is saving.
  final bool enabled;

  /// Tells the screen when signing out starts, and when it has failed, so it
  /// can block its own actions meanwhile.
  final ValueChanged<bool> onBusyChanged;

  const SetupLogOutButton({
    super.key,
    this.iconOnly = false,
    this.enabled = true,
    required this.onBusyChanged,
  });

  @override
  ConsumerState<SetupLogOutButton> createState() => _SetupLogOutButtonState();
}

class _SetupLogOutButtonState extends ConsumerState<SetupLogOutButton> {
  static const _label = 'Log out';

  bool _isSigningOut = false;

  void _setSigningOut(bool value) {
    setState(() => _isSigningOut = value);
    widget.onBusyChanged(value);
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You can sign in again any time to finish setting up your account.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive, foregroundColor: Colors.white),
            child: const Text(_label),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _setSigningOut(true);
    try {
      await ref.read(sessionActionsProvider).signOut();
      if (mounted) context.go(AppRoute.splash.path);
    } catch (e, st) {
      AppLogger.e('Sign out during account setup failed', tag: 'AccountSetup', error: e, stackTrace: st);
      if (mounted) {
        _setSigningOut(false);
        context.showAppSnackBar("Couldn't log you out. Please try again.", isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.enabled && !_isSigningOut ? _confirmLogout : null;
    final icon = _isSigningOut
        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(Icons.logout_rounded, size: widget.iconOnly ? 20 : 18);

    if (widget.iconOnly) {
      return IconButton(onPressed: onPressed, tooltip: _label, icon: icon);
    }
    return TextButton.icon(
      onPressed: onPressed,
      icon: icon,
      label: const Text(_label),
      style: TextButton.styleFrom(foregroundColor: context.colorScheme.onSurface),
    );
  }
}
