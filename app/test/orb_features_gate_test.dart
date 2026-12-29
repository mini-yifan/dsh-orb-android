import 'package:dsh_app/orb_features.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OrbFeatures keeps optional non-core modules gated off', () {
    expect(OrbFeatures.speech, isFalse);
    expect(OrbFeatures.feel, isFalse);
  });

  test('SettingsIndex omits gated optional spots', () {
    final ids = SettingsIndex.spots.map((s) => s.id).toSet();
    expect(ids, isNot(contains(Spots.feelHaptics.id)));
    expect(ids, isNot(contains(Spots.feelStreamHaptics.id)));
    expect(ids, isNot(contains(Spots.feelSounds.id)));
    expect(ids, isNot(contains(Spots.feelLaunchSound.id)));
    expect(SettingsIndex.spot(SettingsPageId.voiceReading.name), isNull);
  });
}
