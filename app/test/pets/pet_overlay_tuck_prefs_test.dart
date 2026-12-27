import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> loaded(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(petPrefsProvider).loaded, isTrue);
    return container;
  }

  test('贴边收起 defaults to 静置 30 秒; old or unknown values stay on it', () async {
    for (final values in <Map<String, Object>>[{}, {PetPrefsController.keys.tuck: 'future-mode'}]) {
      final c = await loaded(values);
      expect(c.read(petPrefsProvider).overlayTuck, PetOverlayTuck.idle);
    }
  });

  test('a chosen tuck mode survives preference reload', () async {
    final c = await loaded({});
    final controller = c.read(petPrefsProvider.notifier);
    await controller.setOverlayTuck(PetOverlayTuck.edge);
    final persisted = await SharedPreferences.getInstance();
    final second = await loaded({PetPrefsController.keys.tuck: persisted.getString(PetPrefsController.keys.tuck)!});
    expect(second.read(petPrefsProvider).overlayTuck, PetOverlayTuck.edge);
    await controller.setOverlayTuck(PetOverlayTuck.never);
    expect((await SharedPreferences.getInstance()).getString(PetPrefsController.keys.tuck), 'never');
  });
}
