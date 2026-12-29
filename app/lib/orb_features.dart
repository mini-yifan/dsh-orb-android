/// Feature flags controlling which optional upstream modules are surfaced in DSH Orb.
abstract final class OrbFeatures {
  /// Speech / TTS read-aloud and voice call controls.
  static const bool speech = false;

  /// Feel haptics and UI sound effects.
  static const bool feel = false;
}
