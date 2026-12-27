#!/usr/bin/env python3
"""Resume finishing the pet-edge-tuck branch on GitHub. The source patch was
already applied by the first run; apply the fixed PetOverlay.kt patch, align
the guide version, regenerate merged ARB + l10n code and the bundled guide
with the project tools, drop the temporary bridge extension and scaffolding,
then commit and push."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / 'app'


def run(*args, cwd=ROOT):
    print('+', ' '.join(str(a) for a in args), flush=True)
    subprocess.run([str(a) for a in args], cwd=cwd, check=True)


def bump_guide_version():
    for rel in ['docs/guide/README.md', 'docs/guide/harmony/README.md']:
        p = ROOT / rel
        s = p.read_text(encoding='utf-8')
        assert '> dsh-go 0.2.1' in s, rel
        p.write_text(s.replace('> dsh-go 0.2.1', '> dsh-go 0.2.2', 1), encoding='utf-8')


def main():
    # The source patch was committed by the previous (partially failed) run.
    assert "overlayTuck" in (APP / 'lib/pets/pet_prefs.dart').read_text(encoding='utf-8')
    run('git', 'apply', 'tooling/pet_tuck_overlay.patch')
    bump_guide_version()

    run('flutter', 'pub', 'get', '--enforce-lockfile', cwd=APP)
    run(sys.executable, 'tool/l10n_merge.py', cwd=APP)
    run(sys.executable, 'app/tool/guide_sync.py')

    # The generated L10n class now has these getters; remove the bridge.
    ext = APP / 'lib/l10n/pet_tuck_l10n.dart'
    if ext.exists():
        ext.unlink()
    for rel, imp in [
        ('lib/ui/pets/overlay_settings_tile.dart', "import '../../l10n/pet_tuck_l10n.dart';\n"),
        ('lib/ui/settings/index/spots.dart', "import '../../../l10n/pet_tuck_l10n.dart';\n"),
    ]:
        p = APP / rel
        s = p.read_text(encoding='utf-8')
        assert imp in s, rel
        p.write_text(s.replace(imp, '', 1), encoding='utf-8')

    # Remove the temporary scaffolding (including this script and its workflow).
    for rel in [
        '.github/workflows/pet-tuck-apply.yml',
        '.pet-tuck-ready',
        'tooling/pet_tuck_source.patch',
        'tooling/pet_tuck_overlay.patch',
        'tooling/pet_tuck_finish.py',
        'tooling/PET_TUCK_FAILED.txt',
    ]:
        p = ROOT / rel
        if p.exists():
            p.unlink()

    run('git', 'config', 'user.name', 'github-actions[bot]')
    run('git', 'config', 'user.email', '41898282+github-actions[bot]@users.noreply.github.com')
    run('git', 'add', '-A')
    run('git', 'commit', '-m', 'feat(orb): add 贴边收起 for the floating companion')
    run('git', 'push', 'origin', 'HEAD:feat/pet-edge-tuck')
    print('PET_TUCK_APPLY_OK', flush=True)


if __name__ == '__main__':
    main()