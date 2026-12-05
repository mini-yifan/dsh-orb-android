// One-time transition on this release so both fresh installs and upgrades
// default new local chats to the Computer Use preset (`orb-phone`), while any
// subsequent user choice in Agent 预设 or engine settings stays untouched.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/connection_state.dart';
import '../state/features_state.dart';
import '../state/hosts_state.dart';
import 'orb_session.dart';

class DefaultOrbPresetController extends Notifier<bool> {
  static const preferenceKey = 'orb_phone_default_preset_v1';

  bool? _migrated;
  bool _userCustomized = false;
  Future<void>? _pendingLoad;
  Future<void>? _inFlight;
  HostConnection? _inFlightConn;
  HostConnection? _subscribedConn;
  StreamSubscription<HostEvent>? _readySub;

  @override
  bool build() {
    ref.onDispose(_cancelSub);
    ref.listen<AsyncValue<HostConnection?>>(localConnectionProvider, (_, next) {
      _onConnection(next.value);
    }, fireImmediately: true);
    return false;
  }

  void _cancelSub() {
    unawaited(_readySub?.cancel());
    _readySub = null;
    _subscribedConn = null;
  }

  void _onConnection(HostConnection? conn) {
    if (!identical(_subscribedConn, conn)) {
      _cancelSub();
      if (conn != null && conn.isLocal) {
        _subscribedConn = conn;
        _readySub = conn.client.hostEvents.listen((event) {
          if (event is HostReadyEvent && ref.mounted && identical(ref.read(localConnectionProvider).value, conn)) {
            unawaited(_ensureFor(conn));
          }
        });
      }
    }
    if (conn != null && conn.isLocal) {
      unawaited(_ensureFor(conn));
    }
  }

  Future<bool> _isMigrated() async {
    if (_migrated case final known?) return known;
    await (_pendingLoad ??= _loadFlag());
    return _migrated ?? false;
  }

  Future<void> _loadFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(preferenceKey) ?? false) _migrated = true;
    } catch (_) {
      // No preferences backend in isolated tests.
    } finally {
      _pendingLoad = null;
    }
  }

  Future<void> _persistMigrated() async {
    _migrated = true;
    if (ref.mounted) state = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(preferenceKey, true);
    } catch (_) {
      // Best-effort persistence outside platform storage.
    }
  }

  /// Marks this transition finished once the user picks a default preset on
  /// this phone, preventing a slower startup migration from overwriting it.
  Future<void> markCustomized() async {
    _userCustomized = true;
    await _persistMigrated();
  }

  Future<void> _ensureFor(HostConnection conn) async {
    if (!conn.isLocal || _userCustomized || await _isMigrated()) {
      if (ref.mounted && (_migrated ?? false) && !state) state = true;
      return;
    }
    if (!ref.mounted || !identical(ref.read(localConnectionProvider).value, conn)) return;
    if (_inFlight != null && identical(_inFlightConn, conn)) return _inFlight;
    final generation = conn.client.mux.generation;
    late final Future<void> run;
    run = () async {
      try {
        final presets = await conn.client.listAgentPresets();
        if (!ref.mounted ||
            _userCustomized ||
            !identical(ref.read(localConnectionProvider).value, conn) ||
            !identical(conn.client.mux.generation, generation)) {
          return;
        }
        final orb = presets.where((p) => p.id == orbPhonePreset).firstOrNull;
        if (orb == null || orb.broken != null) return;
        if (!orb.isDefault) {
          await conn.client.setDefaultAgentPreset(orbPhonePreset);
          if (!ref.mounted ||
              _userCustomized ||
              !identical(ref.read(localConnectionProvider).value, conn) ||
              !identical(conn.client.mux.generation, generation)) {
            return;
          }
          if (ref.read(activeHostProvider) == HostRef.local) {
            ref.invalidate(agentPresetsProvider);
          }
        }
        await _persistMigrated();
      } catch (_) {
        // Transient RPC error while starting up; HostReadyEvent or reconnect retries.
      } finally {
        if (identical(_inFlight, run)) {
          _inFlight = null;
          _inFlightConn = null;
        }
      }
    }();
    _inFlight = run;
    _inFlightConn = conn;
    return run;
  }
}

final defaultOrbPresetProvider = NotifierProvider<DefaultOrbPresetController, bool>(DefaultOrbPresetController.new);
