import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../cubit/app_version_cubit.dart';
import '../pages/update_required_page.dart';
import '../../../../ui/ui.dart';

/// "A newer build is out · Update ✕"; the content of the update snack.
class UpdateSnackMessage extends StatelessWidget {
  const UpdateSnackMessage({
    required this.onUpdate,
    required this.onDismiss,
    super.key,
  });

  final VoidCallback onUpdate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return PpForgeMessage(
      message: l.appUpdateAvailable,
      actions: [
        PpForgeMessageAction(
          label: l.appUpdateAvailableAction,
          onPressed: onUpdate,
        ),
      ],
      onClose: onDismiss,
    );
  }
}

/// Keeps the update snack on the SnackStack in line with the version check
/// (it draws nothing itself): bottom with the other snacks, never a top
/// banner (owner 2026-12-03). It stays until Update or ✕; ✕ keeps it away
/// for a day, and settings still has the update row.
class UpdateSnack extends StatefulWidget {
  const UpdateSnack({super.key});

  static const stackKey = 'update';

  @override
  State<UpdateSnack> createState() => _UpdateSnackState();
}

class _UpdateSnackState extends State<UpdateSnack> {
  SnackStack? _stack;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stack = SnackStack.of(ScaffoldMessenger.of(context));
    if (_stack != stack) {
      _stack?.clearSticky(UpdateSnack.stackKey);
      _stack = stack;
    }
  }

  void _sync(AppVersionCubit? cubit) {
    final stack = _stack;
    if (stack == null) return;
    // After the frame: the stack's view must not rebuild during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _stack != stack) return;
      final state = cubit?.state;
      if (cubit == null || state == null || !state.showBanner) {
        stack.clearSticky(UpdateSnack.stackKey);
        return;
      }
      stack.setSticky(
        UpdateSnack.stackKey,
        (context) => UpdateSnackMessage(
          onUpdate: () => openAppDownload(context, state.info.downloadUrl),
          onDismiss: cubit.dismissBanner,
        ),
      );
    });
  }

  @override
  void dispose() {
    _stack?.clearSticky(UpdateSnack.stackKey, show: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<AppVersionCubit?>();
    _sync(cubit);
    return const SizedBox.shrink();
  }
}
