import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../secrets/secret_store.dart';

export 'link_status.dart' show HostLinkStatus, HostLinkPhase, HostLinkStep, HostLinkError, HostLinkErrorKind;

/// Only the on-device DSH engine is managed here; cross-device collaboration
/// runs exclusively through `dsh-mesh` (`/.dsh-mesh/v1`).
enum HostKind { local }

/// Identifies the host. Always resolves to [HostRef.local] in this build.
class HostRef {
  const HostRef._(this.kind, this.id) : name = null;

  static const local = HostRef._(HostKind.local, 'local');

  final HostKind kind;
  final String id;
  final String? name;

  bool get isLocal => true;

  String encode() => jsonEncode({'kind': kind.name, 'id': id});

  static HostRef decode(String? raw) => local;

  @override
  bool operator ==(Object other) => other is HostRef && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => 'HostRef(${kind.name}:$id)';
}

/// Chat-header label for the local engine connection.
String hostLabel(HostKind kind, String? name) => appL10n.commonThisPhone;

/// Keystore-backed in the app; tests override with [MemorySecretStore].
final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

/// Always selects the on-device host. Methods are kept as no-ops so callers
/// that pass a [HostRef] stay minimal and easy to reason about.
class ActiveHostController extends Notifier<HostRef> {
  static const prefsKey = 'active_host';

  @override
  HostRef build() => HostRef.local;

  Future<void> get ready async {}

  void select(HostRef host) {
    state = HostRef.local;
  }

  Future<void> forget(bool Function(HostRef host) predicate) async {}
}

final activeHostProvider = NotifierProvider<ActiveHostController, HostRef>(ActiveHostController.new);

typedef UrlOpener = Future<bool> Function(Uri url);

final urlOpenerProvider = Provider<UrlOpener>(
  (ref) => (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);
