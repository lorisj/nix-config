"""python3 -m unittest discover -s tests -p 'glass_panes.py'"""
import base64
import importlib.util
from pathlib import Path
import re
import unittest
import zlib

source = Path(__file__).resolve().parents[1] / "modules/nixvim/glass/render-panes.py"
spec = importlib.util.spec_from_file_location("panes", source)
panes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(panes)


class PaneMaterials(unittest.TestCase):
    def setUp(self):
        self.layout = {
            "columns": 80, "lines": 24, "image_id": 18374623,
            "panes": [{"col": 0, "row": 1, "width": 39, "height": 22},
                      {"col": 40, "row": 1, "width": 40, "height": 22}],
            "holes": [],
        }

    def test_round_corners_transparency_and_open_gutters(self):
        width, _, rgba = panes.raster(self.layout)
        alpha = lambda x, y: rgba[(y * width + x) * 4 + 3]
        self.assertEqual(alpha(4, 23), 0, "Rounded corner must expose Kitty's background")
        self.assertTrue(70 < alpha(80, 80) < 100, "Material must stay mostly transparent")
        self.assertEqual(alpha(395, 80), 0, "Split gutter must expose Kitty's background")
        self.assertEqual(alpha(80, 470), 0, "Statusline must be outside pane material")
        self.assertGreater(alpha(80, 22), alpha(80, 40), "Top rim should define the edge")
        self.assertGreater(alpha(389, 80), 70, "Material must cover the last text cell instead of cutting into it")

    def test_plain_tint_stays_uniform_and_keeps_the_background_visible(self):
        width, _, rgba = panes.raster(self.layout)
        self.assertEqual(rgba, panes.raster(self.layout)[2], "Redrawing must not change the tint")
        pixels = [tuple(rgba[(y * width + x) * 4:(y * width + x) * 4 + 4])
                  for y in range(50, 350, 50) for x in range(50, 150)]
        self.assertEqual(len(set(pixels)), 1, "The pane interior must be a plain tint without grain or gradients")
        self.assertTrue(all(.25 < p[3] / 255 < .40 for p in pixels),
                        "Most of the blurred background must show through the static surface")
        changed = dict(self.layout, panes=[self.layout["panes"][0],
                       {"col": 45, "row": 1, "width": 35, "height": 22}])
        _, _, resized = panes.raster(changed)
        for y in range(40, 440):
            start = (y * width + 40) * 4
            end = (y * width + 350) * 4
            self.assertEqual(rgba[start:end], resized[start:end],
                             "Resizing another pane must not change this pane's tint")

    def test_popup_hole(self):
        self.layout["holes"] = [{"col": 4, "row": 4, "width": 20, "height": 8}]
        width, _, rgba = panes.raster(self.layout)
        self.assertEqual(rgba[(100 * width + 80) * 4 + 3], 0)

    def test_protocol_payload_and_ownership(self):
        encoded = panes.encode(self.layout, (10, 20))
        self.assertTrue(encoded.startswith("\x1b7\x1b[1;1H"))
        self.assertTrue(encoded.endswith("\x1b8"))
        self.assertIn("a=d,d=I,i=18374623,q=2", encoded)
        self.assertNotIn("d=A", encoded, "Never clear another plugin's images")
        self.assertIn("z=-1,C=1,q=2", encoded)
        chunks = re.findall(r"\x1b_G([^;]*);([^\x1b]*)\x1b\\", encoded)[1:]
        payload = "".join(data for _, data in chunks)
        self.assertTrue(all(len(data) <= 4096 for _, data in chunks))
        self.assertIn("m=0", chunks[-1][0])
        self.assertEqual(zlib.decompress(base64.b64decode(payload)), panes.raster(self.layout)[2])


if __name__ == "__main__":
    unittest.main()
