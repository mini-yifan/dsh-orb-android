import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/plugins_state.dart' show installedPluginsProvider;
import '../../state/ui_mode_state.dart';
import 'local_web_screen.dart';
import 'web_target.dart';

/// Where DSH Web can be opened from (local engine only).
sealed class DshWebAccess {
  const DshWebAccess();
}

final class LocalDshWeb extends DshWebAccess {
  const LocalDshWeb();
}

final class NoDshWeb extends DshWebAccess {
  const NoDshWeb(this.reason);
  final String reason;
}

final dshWebAccessProvider = Provider.autoDispose<DshWebAccess>((ref) => const LocalDshWeb());

class DshWebOpenScope extends InheritedWidget {
  const DshWebOpenScope({super.key, required this.onOpen, required super.child});

  final void Function(DshWebTarget target) onOpen;

  static DshWebOpenScope? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<DshWebOpenScope>();

  @override
  bool updateShouldNotify(DshWebOpenScope oldWidget) => false;
}

/// Opens the local engine's official DSH Web, landing on [target].
void openDshWeb(BuildContext context, WidgetRef ref, {DshWebTarget target = const DshWebTarget()}) {
  if (DshWebOpenScope.maybeOf(context) case final scope?) {
    scope.onOpen(target);
    return;
  }
  if (target.pluginItem.isNotEmpty) target = target.withPluginNames(ref.read(installedPluginsProvider).value);
  if (ref.read(uiModeProvider).web) {
    ref.read(webOpenProvider.notifier).request(target);
    return;
  }
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LocalWebScreen(target: target)));
}
