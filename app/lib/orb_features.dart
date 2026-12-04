/// Feature flags controlling which upstream DSH Go modules are surfaced in DSH Orb.
///
/// Modules kept gated as `false` remain present in the codebase so future
/// upstream syncs stay conflict-minimal while Tier-1 releases stay focused.
abstract final class OrbFeatures {
  /// Tavern mode and work/tavern startup/drawer mode switcher.
  static const bool tavern = false;

  /// Theme workshop, custom theme packs, and theme reveal host.
  static const bool workshop = false;

  /// Speech / TTS read-aloud and voice call controls.
  static const bool speech = false;

  /// Feel haptics and UI sound effects.
  static const bool feel = false;

  /// Whale animated launch splash overlay.
  static const bool whaleLaunch = false;

  /// Month-1 app store review / star prompt.
  static const bool month1StarPrompt = false;

  /// Full companion management drawer row and floating companion overlay option.
  static const bool companionFullAndFloat = false;

  /// Video wallpaper and launch audio customization.
  static const bool videoWallpaper = false;

  /// AI-generated custom pet maker entry.
  static const bool aiPetMaker = false;
}
