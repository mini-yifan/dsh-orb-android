import 'package:dsh_app/launch/launch_import.dart';
import 'package:dsh_app/orb_features.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/wallpaper/wallpaper_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OrbFeatures disables all non-Tier-1 modules', () {
    expect(OrbFeatures.tavern, isFalse);
    expect(OrbFeatures.workshop, isFalse);
    expect(OrbFeatures.speech, isFalse);
    expect(OrbFeatures.feel, isFalse);
    expect(OrbFeatures.whaleLaunch, isFalse);
    expect(OrbFeatures.month1StarPrompt, isFalse);
    expect(OrbFeatures.companionFullAndFloat, isFalse);
    expect(OrbFeatures.videoWallpaper, isFalse);
    expect(OrbFeatures.aiPetMaker, isFalse);
  });

  test('video wallpaper and video launch imports are gated off', () {
    expect(WallpaperImport.videosHere, isFalse);
    expect(LaunchImport().videos, isFalse);
  });

  test('SettingsIndex omits gated non-Tier-1 spots', () {
    final ids = SettingsIndex.spots.map((s) => s.id).toSet();
    expect(ids, isNot(contains(Spots.workshop.id)));
    expect(ids, isNot(contains(Spots.petMake.id)));
    expect(ids, isNot(contains(Spots.feelHaptics.id)));
    expect(ids, isNot(contains(Spots.feelStreamHaptics.id)));
    expect(ids, isNot(contains(Spots.feelSounds.id)));
    expect(ids, isNot(contains(Spots.feelLaunchSound.id)));
    expect(ids, isNot(contains(Spots.petOverlayShows.id)));
    expect(ids, isNot(contains(Spots.petOverlayFraming.id)));
    expect(ids, isNot(contains(Spots.petOverlayTuck.id)));
    expect(SettingsIndex.spot(SettingsPageId.voiceReading.name), isNull);
  });
}
