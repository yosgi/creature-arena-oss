#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class PackageTests(unittest.TestCase):
    def test_version_and_asset_urls_follow_the_build(self):
        packager = Path(__file__).with_name("package.py")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "web"
            source.mkdir()
            (source / "index.html").write_text(
                '<html><head><meta name="viewport" content="width=device-width"></head>'
                '<body><canvas id="canvas"></canvas><script src="index.js"></script></body></html>'
            )
            (source / "index.js").write_text("old engine")
            (source / "index.wasm").write_bytes(b"old wasm")
            (source / "index.pck").write_bytes(b"old pack")

            def package(commit, folder, notes):
                output = root / folder
                subprocess.run(
                    [sys.executable, str(packager), str(source), str(output)],
                    env={**os.environ, "ARENA_SOURCE_COMMIT": commit, "ARENA_RELEASE_NOTES_COMMIT": notes},
                    check=True, capture_output=True, text=True,
                )
                return output

            old = package("a" * 40, "old", "")
            (source / "index.js").write_text("new engine")
            (source / "index.pck").write_bytes(b"new pack")
            new = package("b" * 40, "new", "b" * 40)
            old_html = (old / "index.html").read_text()
            new_html = (new / "index.html").read_text()
            self.assertNotEqual(re.search(r'index\.[a-f0-9]+\.js', old_html)[0],
                                re.search(r'index\.[a-f0-9]+\.js', new_html)[0])
            self.assertNotEqual(next((old / "parts").glob("*.pck.*")).name,
                                next((new / "parts").glob("*.pck.*")).name)
            self.assertEqual(next((old / "parts").glob("*.wasm.*")).name,
                             next((new / "parts").glob("*.wasm.*")).name)
            self.assertIn("/version.json\n  Cache-Control: no-store", (new / "_headers").read_text())
            self.assertEqual(json.loads((old / "version.json").read_text())["notes"], {})
            release = json.loads((new / "version.json").read_text())
            self.assertEqual(release["source_commit"], "b" * 40)
            self.assertTrue(release["notes"]["zh"])
            self.assertIn('"source_commit": "' + "b" * 40 + '"', next(new.glob("web-updates.*.js")).read_text())
            gallery = new / "move-gallery"
            forms = json.loads((gallery / "moves.json").read_text())
            roster = json.loads((packager.parents[2] / "data" / "adventure_roster.json").read_text())
            self.assertEqual(len(forms), len(roster))
            effects = json.loads((gallery / "effects.json").read_text())
            for form in forms:
                for move in form["moves"]:
                    # A second clip of a move, such as its counter, shares the move's description.
                    description = effects[form["id"]][move.get("effect_id", move["id"])]
                    self.assertTrue(description["name"] and description["english"])
                    for language in ("name", "english"):
                        details = description["details"][language]
                        for section in ("damage", "visuals"):
                            self.assertTrue(details[section], (form["id"], move["id"], language, section))
                            for label, value in details[section]:
                                self.assertTrue(label and value, (form["id"], move["id"], language, section))
            self.assertTrue((gallery / "index.html").is_file())
            for form in forms:
                expected_kinds = ["ultimate", "basic", "skill", "skill" if form["id"] == "ditto" else "adventure"]
                primary = {move["id"]: move for move in form["moves"] if not move.get("scenario")}
                self.assertEqual([move["kind"] for move in primary.values()], expected_kinds)
                self.assertEqual([move.get("slot", -1) for move in primary.values()], [-1, 0, 1, 2])
                for move in form["moves"]:
                    original = primary[move.get("effect_id", move["id"])]
                    self.assertEqual((move["kind"], move.get("slot")), (original["kind"], original.get("slot")))
                for move in form["moves"]:
                    # Recorded clips show restricted sprites, so they are generated locally and never committed.
                    if (gallery / "clips").is_dir():
                        self.assertTrue((gallery / move["still"]).is_file())
                        self.assertTrue((gallery / move["animation"]).is_file())
            self.assertIn("/move-gallery/clips/*\n  Cache-Control: public", (new / "_headers").read_text())

            jab = effects["hitmonchan"]["adventure_alternating_jabs"]["details"]["name"]
            self.assertEqual(dict(jab["damage"])["逐段倍率"], "28% / 28% / 28% / 36%")
            rock = effects["rhydon"]["adventure_rolling_boulder"]["details"]["english"]
            self.assertEqual(dict(rock["damage"])["Successive hits on one target"], "63.8% / 36.08% / 25.52% / 19.8% / 17.6%")
            heal = effects["meganium"]["johto_meganium_synthesis@meganium"]["details"]["name"]
            self.assertEqual(dict(heal["damage"])["每段回复最大生命"], "2.1%")
            self.assertEqual(dict(heal["damage"])["各段倍率"], "55% / 55% / 55% / 55%")
            reflect = effects["meganium"]["johto_chikorita_reflect"]["details"]["name"]
            self.assertFalse(reflect["show_formula_note"])
            self.assertEqual(dict(reflect["damage"])["同一弹道的反弹上限"], "3")
            ice = effects["lapras"]["canon_ice_beam@lapras"]["details"]["name"]
            self.assertEqual(dict(ice["damage"])["后续判定次数"], "4")
            self.assertEqual(dict(ice["damage"])["后续各段倍率"], "24% / 24% / 24% / 24%")


if __name__ == "__main__":
    unittest.main()
