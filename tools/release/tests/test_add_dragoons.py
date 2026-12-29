"""Unit tests for tools/release/add_dragoons.py and build_player_v030.py validation."""
import hashlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

RELEASE_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RELEASE_DIR))
import add_dragoons
import build_player_v030
import whats_new


def sha(data):
    return hashlib.sha256(data).hexdigest()


def make_glb(tag):
    chunk = json.dumps({'asset': {'version': '2.0', 'extras': {'tag': tag}}}).encode('utf-8')
    pad = (-len(chunk)) % 4
    chunk += b' ' * pad
    total = 12 + 8 + len(chunk)
    return b'glTF' + (2).to_bytes(4, 'little') + total.to_bytes(4, 'little') + len(chunk).to_bytes(4, 'little') + b'JSON' + chunk


def write_dragoon_package(root, form, rev='r1', body_tag=None, scenes_pack=4100,
                          bad_glb_sha=False, local_path=False, rig_bytes=None, extra_file=None):
    folder = root / f'{form}-{rev}' / f'{form}-dragoon'
    folder.mkdir(parents=True, exist_ok=True)
    glb = make_glb(body_tag or f'{form}-{rev}')
    rig = rig_bytes if rig_bytes is not None else json.dumps({'mode': 'live_rig_v1', 'native_parts': 30, 'scale': 1300}).encode('utf-8')
    glb_hash = ('0' * 64) if bad_glb_sha else sha(glb)
    label = f'C:\\private\\{form}' if local_path else f'{form.title()} Dragoon'
    actor = {
        'schema': 'lod-hd-actor-v2',
        'id': f'{form}_dragoon_{rev}',
        'label': label,
        'domain': 'battle',
        'target': {
            'dragoon': form,
            'native_parts': 30,
            'native_fingerprint': 'a' * 64,
            'native_model_sha256': 'b' * 64,
        },
        'mesh': {
            'glb': 'body.glb',
            'glb_sha256': glb_hash,
            'pbr': True,
            'backface_culling': False,
        },
        'driver': {
            'tier': 'live_rig',
            'rig_file': 'rig.json',
            'rig_sha256': sha(rig),
        },
    }
    scenes = {
        'scenes': [{
            'package': scenes_pack,
            'file': 0,
            'sha256': 'c' * 64,
            'fingerprint': 'd' * 64,
        }]
    }
    (folder / 'body.glb').write_bytes(glb)
    (folder / 'rig.json').write_bytes(rig)
    (folder / 'actor.json').write_text(json.dumps(actor, indent=2) + '\n', encoding='utf-8', newline='\n')
    (folder / 'dragoon-scenes.json').write_text(json.dumps(scenes, indent=2) + '\n', encoding='utf-8', newline='\n')
    if extra_file is not None:
        (folder / extra_file).write_text('stray', encoding='utf-8')
    return folder


class AddDragoonsTest(unittest.TestCase):
    def test_five_then_seven_and_idempotent_rerun(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            src = base / 'src'
            actors = base / 'actors'
            catalog_path = base / 'release-catalog-v1.json'
            catalog_path.write_text(json.dumps({'schema': 'sc-hd-release-catalog-v1', 'assets': {}, 'state_files': {}}, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')

            five = ['dart', 'lavitz', 'albert', 'rose', 'miranda']
            five_dirs = [write_dragoon_package(src, form, 'r1', scenes_pack=4100 + i) for i, form in enumerate(five)]
            pkgs, statuses = add_dragoons.add_dragoons(actors, five_dirs, catalog_path)
            self.assertEqual(len(pkgs), 5)
            self.assertTrue(all(status == 'updated' for status in statuses.values()))
            catalog = json.loads(catalog_path.read_bytes())
            self.assertEqual(catalog['hd_actors'], [f'assets/actors/{f}-dragoon' for f in sorted(five)])
            self.assertEqual(len(catalog['assets']), 20)

            # Re-running with the same five is a clean no-op.
            before_bytes = catalog_path.read_bytes()
            _, rerun_statuses = add_dragoons.add_dragoons(actors, five_dirs, catalog_path)
            self.assertTrue(all(status == 'unchanged' for status in rerun_statuses.values()))
            self.assertEqual(catalog_path.read_bytes(), before_bytes)

            # Adding Shana and Meru brings the set to seven in one command.
            shana_dir = write_dragoon_package(src, 'shana', 'r4', scenes_pack=4200)
            meru_dir = write_dragoon_package(src, 'meru', 'r4', scenes_pack=4201)
            pkgs7, statuses7 = add_dragoons.add_dragoons(actors, five_dirs + [shana_dir, meru_dir], catalog_path)
            self.assertEqual(len(pkgs7), 7)
            self.assertEqual(statuses7['shana'], 'updated')
            self.assertEqual(statuses7['meru'], 'updated')
            self.assertEqual(statuses7['dart'], 'unchanged')

            # Updating Shana's wing panel replaces only Shana cleanly.
            shana_v2 = write_dragoon_package(src, 'shana', 'r5', body_tag='shana-wings', scenes_pack=4200)
            _, statuses_wing = add_dragoons.add_dragoons(actors, five_dirs + [shana_v2, meru_dir], catalog_path)
            self.assertEqual(statuses_wing['shana'], 'updated')
            self.assertEqual(statuses_wing['meru'], 'unchanged')
            catalog7 = json.loads(catalog_path.read_bytes())
            build_player_v030.validate_hd_actors(catalog7, actors, allow_partial_dragoons=False)

    def test_rejects_wrong_hash_duplicate_character_and_local_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            src = base / 'src'
            actors = base / 'actors'
            catalog_path = base / 'release-catalog-v1.json'
            catalog_path.write_text(json.dumps({'schema': 'sc-hd-release-catalog-v1', 'assets': {}, 'state_files': {}}, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')

            bad_hash = write_dragoon_package(src, 'dart', 'bad', bad_glb_sha=True)
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [bad_hash], catalog_path)

            m2 = write_dragoon_package(src, 'miranda', 'r2')
            m3 = write_dragoon_package(src, 'miranda', 'r3')
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [m2, m3], catalog_path)

            leaked = write_dragoon_package(src, 'rose', 'leak', local_path=True)
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [leaked], catalog_path)

    def test_rejects_extra_file_damaged_rig_excluded_form_and_dropped_dragoon(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            src = base / 'src'
            actors = base / 'actors'
            catalog_path = base / 'release-catalog-v1.json'
            catalog_path.write_text(json.dumps({'schema': 'sc-hd-release-catalog-v1', 'assets': {}, 'state_files': {}}, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')

            extra = write_dragoon_package(src, 'dart', 'extra', extra_file='stray.glb')
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [extra], catalog_path)

            bad_rig_json = write_dragoon_package(src, 'dart', 'badrig1', rig_bytes=b'{not valid json')
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [bad_rig_json], catalog_path)

            wrong_rig_mode = write_dragoon_package(
                src, 'dart', 'badrig2', rig_bytes=json.dumps({'mode': 'flat_parts_v1', 'native_parts': 30}).encode('utf-8'))
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [wrong_rig_mode], catalog_path)

            for excluded in ('kongol', 'haschel', 'divine'):
                excluded_dir = write_dragoon_package(src, excluded, 'r1')
                with self.assertRaises(SystemExit):
                    add_dragoons.add_dragoons(actors, [excluded_dir], catalog_path)

            five = ['dart', 'lavitz', 'albert', 'rose', 'miranda']
            five_dirs = [write_dragoon_package(src, form, 'r1', scenes_pack=4100 + i) for i, form in enumerate(five)]
            add_dragoons.add_dragoons(actors, five_dirs, catalog_path)
            before_bytes = catalog_path.read_bytes()

            # Dropping a Dragoon already in the catalog is refused unless replace_set=True.
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, five_dirs[:4], catalog_path)
            self.assertEqual(catalog_path.read_bytes(), before_bytes)

            pkgs4, _ = add_dragoons.add_dragoons(actors, five_dirs[:4], catalog_path, replace_set=True)
            self.assertEqual(len(pkgs4), 4)
            catalog4 = json.loads(catalog_path.read_bytes())
            self.assertNotIn('assets/actors/miranda-dragoon', catalog4['hd_actors'])

    def test_catalog_and_folders_left_whole_after_failure(self):
        def snapshot(root):
            return {
                str(p.relative_to(root)): (p.read_bytes() if p.is_file() else None)
                for p in sorted(root.rglob('*'))
            }

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            src = base / 'src'
            actors = base / 'actors'
            catalog_dir = base / 'catalog'
            catalog_dir.mkdir()
            catalog_path = catalog_dir / 'release-catalog-v1.json'
            catalog_path.write_text(json.dumps({'schema': 'sc-hd-release-catalog-v1', 'assets': {}, 'state_files': {}}, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')

            dart_v1 = write_dragoon_package(src, 'dart', 'r1', body_tag='dart-v1', scenes_pack=4100)
            rose_v1 = write_dragoon_package(src, 'rose', 'r1', body_tag='rose-v1', scenes_pack=4101)
            add_dragoons.add_dragoons(actors, [dart_v1, rose_v1], catalog_path)
            before_actors = snapshot(actors)
            before_catalog_dir = snapshot(catalog_dir)

            # A bad second package must not mutate the first package folder or the catalog.
            dart_v2 = write_dragoon_package(src, 'dart', 'r2', body_tag='dart-v2', scenes_pack=4100)
            rose_v2 = write_dragoon_package(src, 'rose', 'r2', body_tag='rose-v2', scenes_pack=4101)
            meru_v1 = write_dragoon_package(src, 'meru', 'r1', body_tag='meru-v1', scenes_pack=4102)
            rose_bad = write_dragoon_package(src, 'rose', 'bad', bad_glb_sha=True, scenes_pack=4101)
            with self.assertRaises(SystemExit):
                add_dragoons.add_dragoons(actors, [dart_v2, rose_bad], catalog_path)
            self.assertEqual(snapshot(actors), before_actors)
            self.assertEqual(snapshot(catalog_dir), before_catalog_dir)

            # A failure while moving a staged folder in must restore every actor folder and leave the catalog intact.
            real_rename = Path.rename

            def fail_move_in(path_self, target):
                if path_self.name.startswith('.rose-dragoon-') and Path(target).name == 'rose-dragoon':
                    raise OSError('simulated move-in failure')
                return real_rename(path_self, target)

            with mock.patch.object(Path, 'rename', fail_move_in):
                with self.assertRaises(OSError):
                    add_dragoons.add_dragoons(actors, [dart_v2, meru_v1, rose_v2], catalog_path)
            self.assertEqual(snapshot(actors), before_actors)
            self.assertEqual(snapshot(catalog_dir), before_catalog_dir)

            # A failure during atomic catalog replacement must roll back every actor folder and clean up temp files.
            with mock.patch.object(add_dragoons.os, 'replace', side_effect=OSError('disk full')):
                with self.assertRaises(OSError):
                    add_dragoons.add_dragoons(actors, [dart_v2, meru_v1, rose_v2], catalog_path)
            self.assertEqual(snapshot(actors), before_actors)
            self.assertEqual(snapshot(catalog_dir), before_catalog_dir)

    def test_v030_validation_and_whats_new(self):
        news = whats_new.read(RELEASE_DIR / 'whats-new.json', '0.3.2-beta', ['en'])
        self.assertEqual(news[0]['version'], '0.3.2-beta')
        self.assertEqual(news[1]['version'], '0.3.1-beta')
        self.assertEqual(news[2]['version'], '0.3.0-beta')
        catalog = {'assets': {'assets/p001/a.bin': 'a' * 64}, 'state_files': {'gfx/a.vsh': 'b' * 64}}
        rows = {
            'runtime/assets/p001/a.bin': {},
            'state/gfx/a.vsh': {},
            'state/.hd-state-v1': {},
            'runtime/lod-game-abc.jar': {},
        }
        build_player_v030.check_unlisted_rows(rows, catalog, 'lod-game-abc.jar')
        with self.assertRaises(SystemExit):
            build_player_v030.check_unlisted_rows({**rows, 'runtime/assets/p999/extra.bin': {}}, catalog, 'lod-game-abc.jar')
        with self.assertRaises(SystemExit):
            build_player_v030.check_unlisted_rows({**rows, 'state/extra.txt': {}}, catalog, 'lod-game-abc.jar')

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            # Duplicate files matching one promoted asset must stop the build.
            ai_models = base / 'ai_models'
            dup1 = ai_models / 'HeroA' / 'runtime-rig-v5' / 'bind.json'
            dup2 = ai_models / 'HeroB' / 'runtime-rig-v5' / 'bind.json'
            dup1.parent.mkdir(parents=True)
            dup2.parent.mkdir(parents=True)
            dup1.write_bytes(b'{"same":true}')
            dup2.write_bytes(b'{"same":true}')
            promoted_index = build_player_v030.index_promoted_files(ai_models)
            with self.assertRaises(SystemExit):
                build_player_v030.resolve_promoted_file(promoted_index, 'assets/p218/runtime-rig-v5/bind.json', sha(b'{"same":true}'))

            # Extra file on disk inside a synced actor folder must fail validate_hd_actors.
            src = base / 'src'
            actors = base / 'actors'
            catalog_path = base / 'release-catalog-v1.json'
            catalog_path.write_text(json.dumps({'schema': 'sc-hd-release-catalog-v1', 'assets': {}, 'state_files': {}}, indent=2) + '\n',
                                    encoding='utf-8', newline='\n')
            five = ['dart', 'lavitz', 'albert', 'rose', 'miranda']
            five_dirs = [write_dragoon_package(src, form, 'r1', scenes_pack=4100 + i) for i, form in enumerate(five)]
            add_dragoons.add_dragoons(actors, five_dirs, catalog_path)
            cat = json.loads(catalog_path.read_bytes())
            build_player_v030.validate_hd_actors(cat, actors, allow_partial_dragoons=True)
            (actors / 'dart-dragoon' / 'extra.glb').write_bytes(b'stray')
            with self.assertRaises(SystemExit):
                build_player_v030.validate_hd_actors(cat, actors, allow_partial_dragoons=True)


if __name__ == '__main__':
    unittest.main()
