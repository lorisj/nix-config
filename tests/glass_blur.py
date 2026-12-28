"""python3 -m unittest discover -s tests -p 'glass_*.py'"""
import importlib.util
import io
import json
from pathlib import Path
from types import SimpleNamespace, ModuleType
import sys
import unittest
from unittest.mock import patch, Mock

from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parents[1] / "modules/nixvim/glass/kitty"
spec = importlib.util.spec_from_file_location("blur", ROOT / "blur-background.py")
blur = importlib.util.module_from_spec(spec)
spec.loader.exec_module(blur)


class BackgroundBlur(unittest.TestCase):
    def setUp(self):
        self.layout = {"columns": 40, "lines": 20,
                       "panes": [{"col": 0, "row": 1, "width": 19, "height": 18},
                                 {"col": 20, "row": 1, "width": 20, "height": 18}], "holes": []}
        self.job = {"size": [420, 420], "windows": [{"rect": [10, 10, 400, 400], "layout": self.layout}]}
        self.source = Image.new("RGBA", (64, 64))
        self.source.putdata([(190, 150, 105, 140) if (x // 2 + y // 2) % 2 else (26, 31, 38, 60)
                             for y in range(64) for x in range(64)])

    def test_blurs_original_pixels_and_preserves_transparency(self):
        result = blur.composite(self.job, self.source)
        sharp = blur.tile(self.source, result.size)
        area = (40, 70, 180, 300)
        self.assertLess(ImageStat.Stat(result.crop(area)).stddev[0],
                        ImageStat.Stat(sharp.crop(area)).stddev[0] / 4)
        self.assertLess(result.getchannel("A").getextrema()[1], 255,
                        "Blur must not turn the translucent wallpaper opaque")
        mask = blur.pane_mask(self.job)
        outside = mask.point(lambda a: 255 if a == 0 else 0)
        diff = ImageChops.difference(result, sharp)
        for channel in diff.split():
            self.assertIsNone(ImageChops.multiply(channel, outside).getbbox(),
                              "Margins, gutters, and unaffected terminals must remain exact")
        self.assertEqual(result.tobytes(), blur.composite(self.job, self.source).tobytes())

    def test_rounded_panes_and_popup_cutouts_follow_geometry(self):
        self.layout["holes"] = [{"col": 4, "row": 4, "width": 8, "height": 4}]
        mask = blur.pane_mask(self.job)
        self.assertEqual(mask.getpixel((12, 32)), 0, "Rounded corner")
        self.assertEqual(mask.getpixel((205, 100)), 0, "Split gutter")
        self.assertEqual(mask.getpixel((100, 120)), 0, "Popup cutout")
        self.assertEqual(mask.getpixel((100, 250)), 255, "Editor content")
        self.assertEqual(mask.getpixel((100, 405)), 0, "Dock row")

    def test_faint_background_colors_do_not_turn_into_patches(self):
        source = Image.new("RGBA", (64, 64))
        source.putdata([(180, 160, 145, 2 + x // 8) for y in range(64) for x in range(64)])
        for result in (blur.blurred_tile(source, 6), blur.composite(self.job, source)):
            for actual, expected in zip(result.getextrema()[:3], (180, 160, 145)):
                self.assertEqual(actual, (expected, expected),
                                 "Uniform low-alpha colors must stay uniform through blur and mask blending")


class WatcherLifecycle(unittest.TestCase):
    def setUp(self):
        fdt, utils = ModuleType("kitty.fast_data_types"), ModuleType("kitty.utils")
        self.timers = []
        fdt.add_timer = lambda callback, delay, repeat: self.timers.append(callback)
        fdt.viewport_for_window = lambda os_id: (None, None, 420, 420, 10, 20)
        fdt.get_options = lambda: SimpleNamespace(window_title_bar="none")
        utils.log_error = Mock()
        self.patch = patch.dict(sys.modules, {"kitty": ModuleType("kitty"),
                                             "kitty.fast_data_types": fdt, "kitty.utils": utils})
        self.patch.start()
        spec = importlib.util.spec_from_file_location("watcher", ROOT / "watcher.py")
        self.watcher = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.watcher)
        self.window = SimpleNamespace(id=1, os_window_id=7, user_vars={}, show_title_bar=False,
            is_visible_in_layout=True, geometry=SimpleNamespace(left=10, top=10, right=410, bottom=410),
            screen=SimpleNamespace(is_using_alternate_linebuf=lambda: True))
        self.sibling = SimpleNamespace(id=2, user_vars={})
        self.manager = SimpleNamespace(os_window_id=7, active_tab=[self.window], tabs=[[self.window], [self.sibling]])
        self.boss = SimpleNamespace(os_window_map={7: self.manager}, set_background_image=Mock())
        self.layout = {"columns": 40, "lines": 20, "panes": [{"col": 0, "row": 1, "width": 40, "height": 18}], "holes": []}

    def tearDown(self):
        self.watcher.storage.cleanup()
        self.patch.stop()

    def test_only_visible_vim_layouts_blur_and_all_siblings_pause(self):
        self.watcher.layouts[1] = self.layout
        self.assertEqual(self.watcher.job_for(self.manager)["windows"][0]["rect"], [10, 10, 400, 400])
        self.watcher.mark_windows(self.manager, True)
        self.assertEqual(self.sibling.user_vars, {"glass_static_background": "1"})
        self.window.is_visible_in_layout = False
        self.assertIsNone(self.watcher.job_for(self.manager))
        self.watcher.restore(self.boss, 7, {"held": True})
        self.boss.set_background_image.assert_called_once_with(None, (7,), False, None, global_index=0)
        self.assertEqual(self.window.user_vars, {})
        self.assertEqual(self.sibling.user_vars, {})

    def test_exit_suspend_and_invalid_geometry_clear_blur(self):
        watcher = self.watcher
        watcher.on_set_user_var(self.boss, self.window, {"key": "glass_panes", "value": json.dumps(self.layout)})
        self.assertIn(1, watcher.layouts)
        watcher.on_set_user_var(self.boss, self.window, {"key": "glass_panes", "value": None})
        self.assertNotIn(1, watcher.layouts)
        watcher.on_set_user_var(self.boss, self.window, {"key": "glass_panes", "value": '{"columns":0}'})
        self.assertNotIn(1, watcher.layouts)
        watcher.layouts[1] = self.layout
        watcher.on_cmd_startstop(self.boss, self.window, {"is_start": False})
        self.assertNotIn(1, watcher.layouts)

    def test_pending_render_cannot_reapply_after_exit(self):
        watcher = self.watcher
        watcher.layouts[1] = self.layout
        process = Mock(stdin=io.BytesIO())
        process.poll.return_value = None
        with patch.object(watcher.subprocess, "Popen", return_value=process):
            watcher.update(self.boss, 7)
        completion = self.timers[-1]
        watcher.layouts.clear()
        watcher.update(self.boss, 7)
        completion(None)
        process.terminate.assert_called_once()
        self.boss.set_background_image.assert_called_once_with(None, (7,), False, None, global_index=0)
        self.assertNotIn(7, watcher.states)
        self.assertEqual(self.window.user_vars, {})


if __name__ == "__main__":
    unittest.main()
