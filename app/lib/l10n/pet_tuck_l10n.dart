// 「贴边收起」 row strings for the floating companion's settings.
//
// These six messages are added to lib/l10n/parts (bots_*, search_*) in the
// same change. The generated L10n class in lib/l10n/gen could not be rebuilt
// where the change was prepared, so this extension supplies the same getters
// until `python3 app/tool/l10n_merge.py` is run. Once generated, the instance
// getters on L10n take precedence over this extension and it can be deleted.

import 'gen/app_localizations.dart';

extension PetTuckL10n on L10n {
  bool get _zh => localeName.startsWith('zh');

  String get botsPetEdgeTuck => _zh ? '贴边收起' : 'Tuck at the edge';

  String get botsPetEdgeTuckIdle => _zh ? '静置 30 秒' : 'After 30 s idle';

  String get botsPetEdgeTuckEdge => _zh ? '贴边即收' : 'Tuck on drop';

  String get botsPetEdgeTuckNever => _zh ? '不自动' : 'Never automatic';

  String get botsPetEdgeTuckHint => _zh
      ? '静置 30 秒会自己收起半边；贴边即收在拖到屏幕边缘松手时立刻收起；不自动时仍可甩到边上，或长按选「收到边上」'
      : 'After 30 s idle she tucks halfway by herself. Tuck on drop tucks her right away when you drag her to a screen edge and let go. Never automatic still lets you fling her to the edge or pick “Tuck” from the long-press wheel';

  String get searchKwPetOverlayTuck => _zh
      ? '贴边,收起,自动收起,贴边即收,不自动,收到边上'
      : 'tuck,edge,auto tuck,collapse,edge tuck';
}
