import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../widgets/admin_exit_dialog.dart';

/// Resolves where a system back press inside the Admin shell should go.
/// Returns `null` when already at `/dashboard` (home page), triggering exit confirmation.
@visibleForTesting
String? resolveAdminBackRoute(String location) {
  final path = Uri.tryParse(location)?.path ?? location;
  if (path.startsWith('/requests/')) return '/requests';
  if (path.startsWith('/notices/')) return '/notices';
  if (path != '/dashboard' && path.isNotEmpty) return '/dashboard';
  return null;
}

class AdminBackHandler {
  static Future<void> handleBack({
    required BuildContext context,
    required String location,
  }) async {
    // 1. Pop any open modal/dialog on the root navigator first.
    final rootNav = Navigator.maybeOf(context, rootNavigator: true);
    if (rootNav != null && rootNav.canPop()) {
      rootNav.pop();
      return;
    }

    // 2. Pop any nested pushed route on the local navigator if present.
    final localNav = Navigator.maybeOf(context);
    if (localNav != null && localNav.canPop()) {
      localNav.pop();
      return;
    }

    // 3. Navigate back to section root or Dashboard home page instead of closing.
    final target = resolveAdminBackRoute(location);
    if (target != null) {
      try {
        if (context.mounted) {
          context.go(target);
        }
      } catch (_) {}
      return;
    }

    // 4. On Dashboard home page -> confirm before exiting app.
    if (!context.mounted) return;
    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const AdminExitConfirmationDialog(),
    );
    if (shouldExit == true) {
      await SystemNavigator.pop();
    }
  }
}
