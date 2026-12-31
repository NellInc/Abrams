"""What the portraits' drawings are asked for: mouths that open by even steps, a chin that goes with them, shut mouths that are shut,
and the same for both Wilsons."""
import json
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tests._inputs import requires

try:
    from tools import build_pc_vance_faces as tool
except ImportError:          # OpenCV and numpy draw the faces; nothing else here needs them
    tool = None

ROOT = Path(__file__).resolve().parents[1]
CATALOGS = ('local-art/pc-vance-modern-v1/catalog.json', 'local-art/pc-vance-v1/catalog.json')

MOUTHS = ('easy', 'spread', 'half', 'round')


def jaw(words):
    return float(words.split()[0].removeprefix('jaw='))


@unittest.skipUnless(tool, 'needs OpenCV and numpy')
class ChartTests(unittest.TestCase):
    def each(self):
        for pack in tool.PACKS:
            for key, mood in tool.faces(pack):
                with self.subTest(pack=pack, key=key, mood=mood or 'neutral'):
                    yield pack, key, mood, tool.chart(pack, key, mood)

    @requires(*CATALOGS)
    def test_every_face_has_every_mouth_and_only_a_smile_has_the_grin(self):
        for _, _, mood, chart in self.each():
            self.assertEqual(set(chart), set(tool.MOUTHS) - {'rest'} - (set() if mood == 'proud' else {'grin'}))

    @requires(*CATALOGS)
    def test_all_steps_of_a_mouth_come_from_one_drawing_and_the_jaw_goes_down_with_each(self):
        """Two drawings in one mouth have other teeth and other lips, and the change between them showed as a flicker."""
        for pack, key, mood, chart in self.each():
            self.assertEqual(set(tool.jaws(pack, key, mood)), {*MOUTHS, 'held'})
            for lips in MOUTHS:
                steps = [chart[f'{lips}{i}'] for i in range(9)]
                self.assertEqual(len({drawing for drawing, _ in steps}), 1, lips)
                for (_, words), (_, more) in zip(steps, steps[1:]):
                    self.assertGreater(jaw(more), jaw(words), lips)

    @requires(*CATALOGS)
    def test_every_face_has_been_measured(self):
        table = json.loads(tool.JAWS.read_text(encoding='utf-8'))
        for name, row in table.items():
            self.assertEqual(len(row['held']), 6 if name.endswith('|proud') or name == 'usual' else 5, name)
        listed = set(table) - {'usual'}
        self.assertEqual(listed, {f"{pack}|{key}|{mood or 'neutral'}" for pack in tool.PACKS for key, mood in tool.faces(pack) if (pack, key, mood) not in tool.DARK})

    def test_the_steps_are_those_the_mouths_are_planned_with(self):
        planner = (ROOT / 'godot/scripts/pc_vance_sheet.gd').read_text(encoding='utf-8')
        self.assertEqual([float(v) for v in re.search(r'const LEVELS := \[([^]]+)\]', planner).group(1).split(',')], tool.LEVELS)

    @requires(*CATALOGS)
    def test_sh_is_said_with_the_half_round_lips(self):
        """From the lips of an S it did not look rounded."""
        for _, _, _, chart in self.each(): self.assertEqual(chart['hiss_round'][0], chart['half2'][0])

    @requires(*CATALOGS)
    def test_something_brings_the_teeth_onto_the_lip_for_f_and_v(self):
        for _, _, _, chart in self.each():
            (_, bite), (_, wider) = chart['bite'], chart['bite_open']
            if bite.split()[1:] == wider.split()[1:]: self.assertLess(jaw(bite), jaw(wider))        # else the lip makes the difference; the finished sheets are measured below
            for words in (bite, wider): self.assertIn(' 20y=-', words)

    def test_new_jaws_make_uneven_steps_even(self):
        """A man whose lips part late and then all at once, and one who cannot open that far."""
        def late(v): return min(1.3, max(0.0, 0.004 * (v + 20) if v < 40 else 0.24 + 0.0145 * (v - 40)))
        def small(v): return max(0.0, 0.0058 * (v + 5))
        for name, opens, reach in (('late', late, 1.0), ('small', small, small(122))):
            row = [10, 18, 26, 34, 42, 58, 70, 87, 102]
            for _ in range(3):
                row = tool.even(row, [opens(v) for v in row], tool.LEVELS)
            with self.subTest(man=name):
                wide = [opens(v) for v in row]
                self.assertEqual(row, sorted(set(row)))
                for i, want in enumerate(tool.LEVELS):
                    self.assertAlmostEqual(wide[i], want if want <= 0.47 or reach == 1.0 else 0.47 + (want - 0.47) * (reach - 0.47) / 0.53, delta=0.06)
                self.assertEqual(row, tool.even(row, wide, tool.LEVELS))                 # and then nothing is left to change
        for name, opens in (('late', late), ('small', small)):
            jaw = -15
            for _ in range(5):
                jaw = tool.nearer(jaw, opens(jaw), tool.HELD['hiss'])
            with self.subTest(man=name, mouth='hiss'):
                self.assertAlmostEqual(opens(jaw), tool.HELD['hiss'], delta=tool.NEAR)

    @requires(*CATALOGS)
    def test_a_shut_mouth_starts_from_shut_lips(self):
        """And the one before a round mouth from that round one, so that the lips of a W are pursed before they open."""
        for pack, key, mood, chart in self.each():
            open_plate, own = (pack, key, mood) in tool.OPEN, tool.shut(pack, key, mood)
            self.assertEqual(own[0], tool.OPEN[pack, key, mood][0] if open_plate else 0)
            if not tool.thin(pack, key, mood): self.assertEqual(chart['seal'], own)
            self.assertNotIn('20y', own[1] + chart['seal'][1])             # pressing the lower lip up turned the corners down, and he looked sulky with every M
            self.assertEqual(chart['seal_round'][0], chart['round0'][0])
            self.assertLess(jaw(chart['seal_round'][1]), jaw(chart['round0'][1]))
            rest = tool.rest_of(pack, key, mood)
            self.assertIn(rest, (None, (0, 'jaw=0'), own))
            self.assertEqual(open_plate and own[0] > 0, rest == own)

    @requires(*CATALOGS)
    def test_a_thin_lip_is_not_gone_on_an_m(self):
        """White Wilson and the commander have a lower lip like a pale line. On an M they shut the lips of the sound beside it, so it stays as full as there.
        In a smile that was a pout: there they shut their own, with the lower one further forward."""
        thin = {(pack, key, mood): chart for pack, key, mood, chart in self.each() if tool.thin(pack, key, mood)}
        self.assertEqual({key.rpartition(':')[0] for _, key, _ in thin}, {'crew', 'wilson:classic', 'wilson:ega'})
        self.assertEqual((len(thin), sum(tool.smiles(key, mood) for _, key, mood in thin)), (26, 7))
        for (pack, key, mood), chart in thin.items():
            with self.subTest(pack=pack, key=key, mood=mood or 'neutral'):
                drawing, words = chart['seal']
                if mood == 'proud' or key.endswith(':5'):                                        # that pose laughs
                    own = tool.shut(pack, key, mood)
                    self.assertEqual((drawing, words.rpartition(' ')[0]), own)
                    self.assertIn(words.removeprefix(own[1]), (' 17z=-.025', ' 17z=-.040'))
                else:
                    self.assertEqual(drawing, chart['half0'][0])
                    self.assertLessEqual(jaw(words), jaw(chart['half0'][1]) - 14)                # and shut they are
        marks = tool.np.full((203, 2), 256.0)
        marks[48], marks[60], marks[84], marks[96] = (196, 300), (316, 300), (206, 296), (306, 296)      # the corners of a stern mouth hang
        marks[66], marks[102] = (256, 290), (256, 275)               # lower than the lip in the middle, of which these are the edges
        with mock.patch.object(tool, 'marks_on', lambda *_: marks): self.assertAlmostEqual(tool.lower_lip(None, None, 150), .1)

    @requires(*CATALOGS)
    def test_both_wilsons_are_drawn_alike(self):
        """The same drawings for both, moved the same way but for the jaws, which are set so that both open by the same steps.
        Only their painted smiles differ: the drawings that are clean on one man are smudged or grey-lipped on the other. And an M,
        where White Wilson's own lower lip is too thin."""
        for pack, key, mood, chart in self.each():
            if key.startswith('wilson:classic') and (pack, mood) != ('modern', 'proud'):
                other = tool.chart(pack, key.replace('classic', 'ega'), mood)
                for name in set(chart) - ({'seal'} if not tool.thin(pack, key.replace('classic', 'ega'), mood) else set()):
                    self.assertEqual(chart[name][0], other[name][0], name)
                    self.assertEqual(chart[name][1].split()[1:], other[name][1].split()[1:], name)

    @requires(*CATALOGS)
    def test_the_laughing_wilson_speaks_only_through_smiles(self):
        """Any other older mouth stands lower on that face, and brought its moustache along as a second one."""
        for pack, key, mood, chart in self.each():
            if key.endswith(':5'):
                self.assertEqual({drawing for name, (drawing, _) in chart.items() if not name.startswith(('seal', 'grin'))}, {11, 36, 37})

    @requires(*CATALOGS)
    def test_a_dark_plate_is_painted_with_the_lips_of_the_light_one(self):
        """Black Wilson's stern lips came out as dark as the opening between them, and the painter smeared the two together."""
        for pack, key, mood in tool.DARK:
            self.assertEqual(tool.chart(pack, key, mood), tool.chart(pack, key, ''))
            tinted, plain = tool.plate(pack, key, mood)[0], tool.plate(pack, key, mood)[0]
            tool.lay(plain, pack, key, mood, 7)
            with mock.patch.object(tool, 'DARK', set()): tool.lay(tinted, pack, key, mood, 7)
            lips = tool.catalog(pack)[key]['expr_lips'][mood]
            h, w = plain.shape[:2]
            spot = (slice(int((lips['cy'] + .01) * h), int((lips['cy'] + .03) * h)), slice(int((lips['cx'] - .02) * w), int((lips['cx'] + .02) * w)))
            self.assertGreater(plain[spot].mean(), 1.25 * tinted[spot].mean())

    def test_a_mouth_that_skips_a_step_or_leaves_its_chin_behind_stops_the_build(self):
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.id, sheet.g = ('modern', 'crew:loader', ''), {'e': 100.0}
        chins = {f'{lips}{i}': 17 * tool.LEVELS[i] for lips in MOUTHS for i in range(9)}
        wide = {f'{lips}{i}': tool.opened(f'{lips}{i}') for lips in MOUTHS for i in range(9)} | {name: v for name, v in tool.HELD.items() if name != 'grin'}
        sheet.follows(chins, wide, .12)
        for wrong in ({'round8': 11.0}, {'half5': 5.0}, {f'easy{i}': 12.0 for i in range(9)}):
            with self.subTest(chins=wrong), self.assertRaisesRegex(SystemExit, 'the chin does not follow'):
                sheet.follows(chins | wrong, wide, .12)
        for wrong in ({'easy4': 0.62}, {'round2': 0.1}, {f'half{i}': tool.LEVELS[i] * 0.6 for i in range(9)}):
            with self.subTest(wide=wrong), self.assertRaisesRegex(SystemExit, 'even steps'):
                sheet.follows(chins, wide | wrong, .12)
        for wrong in ({'hiss': 0.02}, {'bite': 0.01}, {'hiss_round': 0.45}):                          # the painted commander said S and F with his mouth shut
            with self.subTest(wide=wrong), self.assertRaisesRegex(SystemExit, 'do not part as they should'):
                sheet.follows(chins, wide | wrong, .12)
        with self.assertRaisesRegex(SystemExit, 'the lower lip is gone on an M'): sheet.follows(chins, wide, .049)         # the painted White Wilson, stern

    def test_the_chin_is_set_where_the_step_wants_it_and_the_lips_stay(self):
        """The painter brings the chin up with the lip when it closes an open mouth, and `seated` puts it back."""
        np, cv2 = tool.np, tool.cv2

        def picture(chin):
            """A face with a mouth at 230 and a round chin that ends at `chin`."""
            a = np.full((512, 512, 3), (70, 74, 66), np.uint8)
            cv2.ellipse(a, (256, 200), (120, chin - 200), 0, 0, 360, (200, 140, 100), -1)
            cv2.ellipse(a, (256, chin - 24), (26, 12), 0, 0, 360, (240, 190, 150), -1)
            cv2.ellipse(a, (256, 230), (50, 14), 0, 0, 360, (150, 50, 50), -1)
            return a
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.id, sheet.models, sheet.g = ('modern', 'crew:loader', ''), None, {'e': 100.0, 'lip': [256, 230], 'chin': 320}
        for name, painted in (('easy1', -8), ('easy4', 2), ('easy8', 14), ('seal', -7)):
            pictures = {'jaw=0': picture(320), 'moved': picture(320 + painted)}
            with self.subTest(mouth=name, painted=painted), mock.patch.object(sheet, 'painted', lambda _, words: pictures[words], create=True), \
                    mock.patch.object(tool, 'parted', lambda *_: (0.2, 246.0)):
                y, wide, chin = sheet.seated(name, 4, 'moved')
                self.assertAlmostEqual(chin, 100 * tool.lowered(name), delta=1.2)
                self.assertEqual(wide, 0.2)
                np.testing.assert_array_equal(y[:246], pictures['moved'][:246])              # nothing above the lip's lower edge moves
                np.testing.assert_array_equal(y[400:], pictures['moved'][400:])              # nor what lies well below the chin

    def test_the_light_on_the_chin_goes_down_with_the_lip(self):
        """An older drawing has a flat chin. The light there, and the shadow under the lip, went out with every open mouth."""
        np, cv2 = tool.np, tool.cv2
        skin, lit, dark = (200, 120, 80), (245, 190, 150), (110, 60, 40)

        def lips(end): return np.float32([[256 + 50 * np.cos(a), end - 20 + 20 * np.sin(a)] for a in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        plate = np.full((512, 512, 3), skin, np.float32)
        cv2.rectangle(plate, (226, 244), (286, 252), dark, -1)                    # right under the lip, which ends at 240
        cv2.circle(plate, (256, 290), 14, lit, -1)                                # half way down to the end of the chin at 340
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.id, sheet.g, sheet.k, sheet.d, sheet.work, sheet.models, sheet.own = ('modern', 'crew:loader', ''), {'e': 100.0, 'lip': [256, 230], 'chin': 340}, 1, 512, None, None, plate
        flat = np.full((512, 512, 3), skin, np.float32)
        with mock.patch.object(tool, 'lips_of', lambda *_: lips(240)), mock.patch.object(sheet, 'chin', lambda _: 10.0, create=True):
            half, full = (sheet.below(flat, flat, lips(280), wide) for wide in (0.0, 1.0))
        np.testing.assert_allclose(half[315, 256], lit, atol=3)                                       # half way between the lip at 280 and the chin at 350
        np.testing.assert_allclose(half[286, 256], dark, atol=12)
        self.assertGreater(full[286, 256, 0], half[286, 256, 0] + 30)                                 # the wider the mouth, the flatter the skin below it
        np.testing.assert_allclose(full[315, 256], lit, atol=3)
        np.testing.assert_allclose(half[:270], flat[:270], atol=.01)
        np.testing.assert_allclose(half[356:], flat[356:], atol=.01)
        np.testing.assert_allclose(half[:, :196], flat[:, :196], atol=.01)

    def test_teeth_are_cleaned_and_nothing_else(self):
        """Yellowish teeth, and dark specks between them where the painter had drawn a row twice."""
        np, cv2 = tool.np, tool.cv2
        skin, yellow, inside = (200, 120, 80), (214, 200, 150), (40, 20, 16)
        a = np.full((512, 512, 3), skin, np.uint8)
        cv2.ellipse(a, (256, 250), (60, 30), 0, 0, 360, inside, -1)
        for top, bottom in ((232, 246), (256, 272)):
            for x in range(216, 296, 16): cv2.rectangle(a, (x, top), (x + 13, bottom), yellow, -1)      # five teeth a row, two dark lines apart
        cv2.rectangle(a, (252, 262), (255, 265), (10, 8, 8), -1)                                       # a speck in the middle of a tooth
        cv2.rectangle(a, (150, 180), (190, 200), yellow, -1)                                           # and the same yellow on his cheek
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.g, sheet.k, sheet.d = {'e': 100.0}, 1, 512
        out = sheet.teeth(a.astype(np.float32), np.float32([[256 + 60 * np.cos(v), 250 + 30 * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 24, endpoint=False)]))
        tooth = out[240, 256]
        self.assertLess(tooth[0] - tooth[2], .65 * (yellow[0] - yellow[2]))                            # whiter
        self.assertGreater(tooth.mean(), np.mean(yellow) - 6)                                          # and as bright
        self.assertGreater(out[263, 254].mean(), 150)                                              # the speck is gone
        self.assertLess(out[248:254, 222:290, :3].mean(-1).max(), 45)                                  # the dark between the two rows is not
        self.assertLess(out[240, 246].mean(), out[240, 256].mean() - 15)                       # and there is a line between two teeth
        np.testing.assert_allclose(out[:200], a[:200], atol=1)
        np.testing.assert_allclose(out[300:], a[300:], atol=1)

    def test_a_dark_plate_gets_its_tint_on_the_lips_and_not_on_the_teeth(self):
        """Yellowish teeth count as skin, and went dark with the lips. So they are cleaned before."""
        np, cv2 = tool.np, tool.cv2
        skin, lip, tooth = (110, 50, 30), (190, 90, 80), (214, 190, 130)
        a = np.full((512, 512, 3), skin, np.uint8)
        cv2.ellipse(a, (256, 250), (80, 44), 0, 0, 360, lip, -1)
        cv2.ellipse(a, (256, 250), (60, 26), 0, 0, 360, (30, 16, 14), -1)
        cv2.rectangle(a, (216, 232), (296, 246), tooth, -1)
        marks = np.zeros((203, 2), np.float32)
        for part, n, across, down in ((slice(48, 84), 36, 80, 44), (slice(84, 108), 24, 60, 26)):
            marks[part] = [[256 + across * np.cos(v), 250 + down * np.sin(v)] for v in np.linspace(0, 2 * np.pi, n, endpoint=False)]
        nothing = np.zeros((512, 512, 3), np.float32)
        out = {}
        for id in (next(iter(tool.DARK)), ('modern', 'wilson:ega:0', '')):
            sheet = tool.Sheet.__new__(tool.Sheet)
            sheet.id, sheet.g, sheet.k, sheet.d = id, {'e': 150.0, 'lip': [256, 250], 'chin': 400}, 1, 512
            sheet.work = sheet.models = sheet.mic = None
            sheet.reds = {}
            sheet.own, sheet.stray, sheet.figure = a.astype(np.float32), nothing, np.ones((512, 512), np.float32)
            sheet.flow = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
            with mock.patch.object(tool, 'marks_on', lambda *_: marks), mock.patch.object(tool, 'lips_of', lambda *_: marks[48:84]), \
                    mock.patch.object(sheet, 'start', lambda _: (a, nothing), create=True), mock.patch.object(sheet, 'chin', lambda _: 0.0, create=True):
                out[id] = sheet.finish(a, 7, 'half0')[..., :3]                   # one without the rigid layers
        dark, light = out.values()
        self.assertLess(dark[288, 256].mean(), .8 * light[288, 256].mean())                                # the lower lip
        np.testing.assert_allclose(dark[239, 256], light[239, 256], atol=6)                                # a tooth
        self.assertGreater(dark[239, 256, 2], tooth[2] + 20)

    def test_two_painters_at_once_lose_nothing(self):
        """Each wrote down what it had read before it measured, and two outlines of lips were gone."""
        with tempfile.TemporaryDirectory() as home:
            work = Path(home)

            def slowly(models, picture):                                 # while this one measures, another painter writes down its own
                tool.remember(work / 'lips.json', 'of another', [1])
                return tool.np.full((203, 2), .5, tool.np.float32)
            with mock.patch.multiple(tool, landmarks=slowly, crop_of=lambda *_: {'c': (100, 100), 's': 100}, source=lambda *_: tool.np.zeros((200, 200, 3), tool.np.uint8)):
                tool.lips_of(work, work, 'modern', 'crew:loader', '', 4)
            self.assertEqual(set(json.loads((work / 'lips.json').read_text())), {'of another', tool.line('modern', 'crew:loader', '', 4, 'lips')})
            self.assertEqual([p.name for p in work.iterdir()], ['lips.json'])

    def test_his_lips_keep_one_colour_from_sound_to_sound(self):
        """The older drawings were painted in many lights: the commander's lips went redder with every "oo"."""
        np, cv2 = tool.np, tool.cv2
        id = ('modern', 'wilson:ega:0', '')
        marks = np.zeros((203, 2), np.float32)
        for part, n, across, down in ((slice(48, 84), 36, 80, 44), (slice(84, 108), 24, 60, 14)):
            marks[part] = [[256 + across * np.cos(v), 250 + down * np.sin(v)] for v in np.linspace(0, 2 * np.pi, n, endpoint=False)]
        drawings = sorted({d for d, _ in tool.chart(*id).values()})
        self.assertGreater(len(drawings), 2)

        def picture(drawing, thick=44):
            a = np.full((512, 512, 3), (110, 60, 40), np.uint8)
            cv2.ellipse(a, (256, 250), (80, thick), 0, 0, 360, (190, 70, 60) if drawing == drawings[-1] else (150, 90, 74), -1)
            cv2.ellipse(a, (256, 250), (60, 14), 0, 0, 360, (30, 16, 14), -1)
            return a
        nothing = np.zeros((512, 512, 3), np.float32)
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.id, sheet.g, sheet.k, sheet.d = id, {'e': 150.0, 'lip': [256, 250], 'chin': 400}, 1, 512
        sheet.work = sheet.models = sheet.mic = None
        sheet.own, sheet.stray, sheet.figure, sheet.reds = picture(0).astype(np.float32), nothing, np.ones((512, 512), np.float32), {}
        sheet.flow = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
        with mock.patch.object(tool, 'marks_on', lambda *_: marks), mock.patch.object(tool, 'lips_of', lambda *_: marks[48:84]), \
                mock.patch.object(sheet, 'start', lambda d: (picture(d), nothing), create=True), mock.patch.object(sheet, 'chin', lambda _: 0.0, create=True):
            out = {d: sheet.finish(picture(d), d, 'half0')[..., :3] for d in drawings}
        red = {d: tool.as_lab(np.float32(out[d]))[..., 1] for d in drawings}
        lips = [float(red[d][276:286, 246:266].mean()) for d in drawings]
        was = [float(tool.as_lab(np.float32(picture(d)))[276:286, 246:266, 1].mean()) for d in drawings]
        self.assertGreater(max(was) - min(was), 14)
        self.assertLess(max(lips) - min(lips), max(was) - min(was) - 7)
        np.testing.assert_allclose(out[drawings[-1]][250, 226:286], np.float32(picture(drawings[-1]))[250, 226:286], atol=4)            # what is between them stays as it is
        np.testing.assert_allclose(out[drawings[-1]][250, 60:150], np.float32(picture(drawings[-1]))[250, 60:150], atol=4)              # and so does his skin
        with self.subTest('lips too thin to say'):
            sheet.reds = {drawings[-1]: np.full(2, np.nan)}
            a = picture(0).astype(np.float32)
            with mock.patch.object(tool, 'lips_of', lambda *_: marks[48:84]), mock.patch.object(sheet, 'start', lambda d: (picture(d), nothing), create=True):
                self.assertIs(sheet.evened(a, drawings[-1], marks[48:84], marks[84:108]), a)

    def test_an_older_mouth_brings_its_lips_and_nothing_else(self):
        """Its flat chin came with it once, and the light on the man's own chin went on and off as he spoke. So did its moustache."""
        np, cv2 = tool.np, tool.cv2
        skin, lit, flat, lips = (200, 120, 80), (240, 170, 130), (170, 100, 70), (190, 70, 70)
        hair, stained = (60, 60, 58), (90, 130, 100)
        outline = [[round(256 + 60 * np.cos(a), 1), round(250 + 22 * np.sin(a), 1)] for a in np.linspace(0, 2 * np.pi, 36, endpoint=False)]

        def picture(chin, moustache, mouth):
            a = np.full((512, 512, 3), skin, np.uint8)
            cv2.circle(a, (256, 340), 34, chin, -1)
            cv2.rectangle(a, (186, 236), (326, 262), moustache, -1)
            cv2.fillPoly(a, [np.int32(outline)], mouth)
            return a
        plate, older = picture(lit, hair, skin), picture(flat, stained, lips)
        with tempfile.TemporaryDirectory() as work:
            work = Path(work)
            (work / 'crops.json').write_text(json.dumps({f'modern|{man}|neutral': {'c': [256, 256], 's': 512, 'e': 150} for man in ('crew:commander', 'crew:gunner')}))
            (work / 'lips.json').write_text(json.dumps({tool.line('modern', man, '', d, 'lips'): outline for man in ('crew:commander', 'crew:gunner') for d in (0, 6)}))
            with mock.patch.object(tool, 'source', lambda pack, key, mood, drawing=0: older if drawing else plate):
                start = {(man, d): tool.begin(work, None, 'modern', man, '', d, lambda a: a) for man in ('crew:commander', 'crew:gunner') for d in (0, 6)}
        for man in ('crew:commander', 'crew:gunner'):
            with self.subTest(man=man):
                np.testing.assert_array_equal(start[man, 0], plate)
                np.testing.assert_array_equal(start[man, 6][306:], plate[306:].astype(np.float32))       # the chin is his own
                np.testing.assert_allclose(start[man, 6][250, 256], lips, atol=1)
        for x in (190, 322):                                                                              # beside the corners of the mouth
            np.testing.assert_allclose(start['crew:commander', 6][249, x], hair, atol=4)
            self.assertGreater(np.abs(start['crew:gunner', 6][249, x] - np.float32(hair)).max(), 15)      # he has no moustache to keep

    def test_the_corners_of_his_smile_do_not_show_beside_a_narrower_mouth(self):
        """They stayed as two dark dots beside every S and every "ee" of a smiling man."""
        np, cv2 = tool.np, tool.cv2
        skin, dot, hair = (200, 130, 95), (120, 60, 50), (66, 62, 60)
        a = np.full((512, 512, 3), skin, np.uint8)
        for x in (166, 346): cv2.circle(a, (x, 250), 9, dot, -1)                                      # the corners of his smile
        cv2.ellipse(a, (256, 250), (50, 16), 0, 0, 360, (190, 70, 70), -1)                            # the narrower mouth
        a = cv2.GaussianBlur(a, (0, 0), 2).astype(np.float32)

        def lips(half): return np.float32([[256 + half * np.cos(v), 250 + 16 * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        clean = tool.beside(a, lips(90), lips(50), 150.0, 0)
        for x in (166, 346):
            np.testing.assert_allclose(clean[250, x], skin, atol=9)
        np.testing.assert_allclose(clean[226:275, 200:313], a[226:275, 200:313], atol=1.5)            # the mouth itself stays
        np.testing.assert_array_equal(clean[:180], a[:180])                                           # and so does the rest of the face
        np.testing.assert_array_equal(clean[330:], a[330:])
        np.testing.assert_array_equal(tool.beside(a, lips(52), lips(50), 150.0, 0), a)                # as wide as his own: nothing to hide
        moustache = np.zeros((512, 512), np.float32)
        moustache[:, :256] = 1
        grey = a.copy()
        grey[236:262, 150:190] = hair
        half = tool.beside(grey, lips(90), lips(50), 150.0, moustache)
        np.testing.assert_array_equal(half[:, :250], grey[:, :250])                                   # hair is dark on purpose
        np.testing.assert_allclose(half[250, 346], skin, atol=9)

    def test_the_skin_below_a_narrow_mouth_does_not_begin_in_a_ledge_beside_it(self):
        """Past the corners the plate's bare skin lay in a line right under the stubble of the drawing."""
        np = tool.np
        plate, drawing = np.full((512, 512, 3), (214, 132, 70), np.float32), np.full((512, 512, 3), (170, 125, 95), np.float32)
        lips = np.float32([[256 + 40 * np.cos(a), 220 + 20 * np.sin(a)] for a in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.id, sheet.g, sheet.k, sheet.d, sheet.work, sheet.models, sheet.own = ('modern', 'crew:loader', ''), {'e': 200.0, 'lip': [256, 230], 'chin': 360}, 1, 512, None, None, plate
        with mock.patch.object(tool, 'lips_of', lambda *_: lips), mock.patch.object(sheet, 'chin', lambda _: 0.0, create=True): out = sheet.below(drawing, drawing, lips, 0.0)
        for x in (256 - 40 - 30, 256 + 40 + 30): self.assertLess(np.abs(out[208:250, x, 0] - out[200:242, x, 0]).max(), 12)       # of 44
        np.testing.assert_allclose(out[300, 236:277], plate[300, 236:277], atol=3)                    # below the lip it is his own paint as before

    def test_a_small_round_opening_is_a_warm_dark_and_not_green(self):
        np, cv2 = tool.np, tool.cv2
        a = np.full((512, 512, 3), (190, 95, 60), np.float32)
        cv2.ellipse(a, (256, 256), (26, 14), 0, 0, 360, (22, 24, 11), -1)                             # what the painter left the driver
        a[330:350] = (28, 31, 26)                                                                    # his microphone is that colour, and stays
        opening = np.float32([[256 + 26 * np.cos(v), 256 + 14 * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 24, endpoint=False)])
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.g, sheet.d = {'e': 200.0}, 512
        out = sheet.warmed(a, opening)
        was, now = (tool.as_lab(p)[250:263, 240:273].reshape(-1, 3).mean(0) for p in (a, out))
        self.assertLess(was[1], 0)
        self.assertGreater(now[1], 4)
        self.assertLess(now[2], 7)
        self.assertAlmostEqual(float(was[0]), float(now[0]), delta=1.5)
        np.testing.assert_allclose(out[330:350], a[330:350], atol=.01)
        np.testing.assert_allclose(out[200:235], a[200:235], atol=1)

    def test_a_stubbled_lip_does_not_end_in_an_edge_beside_a_round_mouth(self):
        np, cv2 = tool.np, tool.cv2
        rough = np.random.default_rng(5).normal(0, 3, (512, 512, 1)).astype(np.float32)
        a = np.full((512, 512, 3), (205, 130, 85), np.float32)
        a[190:300, 150:360] = (165, 128, 98)                                                         # stubble, as far as his own mouth went
        a = cv2.GaussianBlur(a, (0, 0), 1.5) + rough
        cv2.ellipse(a, (256, 250), (50, 24), 0, 0, 360, (190, 70, 70), -1)

        def lips(half, high): return np.float32([[256 + half * np.cos(v), 250 + high * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        soft = tool.beside(a, lips(98, 14), lips(50, 24), 150.0, 0)

        def edge(p):
            across = p[236:264, 340:380, 0].mean(0)
            return np.abs(np.convolve(across, np.ones(5) / 5, 'valid')[4:] - np.convolve(across, np.ones(5) / 5, 'valid')[:-4]).max()
        self.assertLess(edge(soft), .7 * edge(a))
        grain = [float((p - cv2.GaussianBlur(p, (0, 0), 2))[236:264, 318:345].std()) for p in (a, soft)]
        self.assertAlmostEqual(grain[1] / grain[0], 1, delta=.15)
        np.testing.assert_array_equal(soft[:140], a[:140])

    def test_skin_painted_over_beside_a_narrower_mouth_has_strokes_and_no_edge(self):
        """A flat disc lay there, with a ring round it, and stubble that ended in a line where his own lip had been. A judge took it for a pasted mouth."""
        np, cv2 = tool.np, tool.cv2
        rough = cv2.GaussianBlur(np.random.default_rng(5).normal(0, 16, (512, 512)).astype(np.float32), (0, 0), 1.2)[..., None]
        a = np.full((512, 512, 3), (205, 130, 85), np.float32)
        a[180:250] = (178, 112, 76)                                                                  # stubble above his lip, none below it
        a = cv2.GaussianBlur(a, (0, 0), 1.5) + rough
        for x in (166, 346): cv2.circle(a, (x, 250), 9, (110, 56, 46), -1)                           # the corners of his own mouth
        cv2.ellipse(a, (256, 250), (50, 24), 0, 0, 360, (190, 70, 70), -1)

        def lips(half, high): return np.float32([[256 + half * np.cos(v), 250 + high * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        clean = tool.beside(a, lips(90, 14), lips(50, 24), 150.0, 0)
        for x in (166, 346):
            place = np.s_[242:259, x - 8:x + 9]
            fine, usual = ((p - cv2.GaussianBlur(p, (0, 0), 2)) for p in (clean, a))
            self.assertAlmostEqual(fine[place].std() / usual[300:330, 200:300].std(), 1, delta=.45)        # less is a flat disc, more is a ring round it
            down = cv2.GaussianBlur(clean, (0, 0), 3)[214:287, x - 6:x + 7, 0].mean(1)
            self.assertLess(np.abs(down[6:] - down[:-6]).max(), 11)                                   # of 27 from the stubble to the bare skin

    def test_light_flecks_on_a_pressed_lip_go_and_its_shine_stays(self):
        np, cv2 = tool.np, tool.cv2
        a = np.full((512, 512, 3), (200, 120, 80), np.float32)
        outer, inner = (np.float32([[256 + half * np.cos(v), 250 + high * np.sin(v)] for v in np.pi + np.linspace(0, 2 * np.pi, n, endpoint=False)]) for half, high, n in ((70, 26, 36), (56, 1, 24)))
        cv2.fillPoly(a, [np.int32(outer)], (150, 66, 60))
        cv2.ellipse(a, (256, 238), (26, 6), 0, 0, 360, (186, 104, 96), -1)
        a = cv2.GaussianBlur(a, (0, 0), 1.5)
        spots = [(230, 243), (262, 244), (281, 243)]
        flecked = a.copy()
        for x, y in spots: flecked[y:y + 2, x:x + 2] = (224, 168, 150)
        sheet = tool.Sheet.__new__(tool.Sheet)
        sheet.g, sheet.k, sheet.d = {'e': 150.0}, 1, 512
        out = sheet.fleckless(flecked, outer, inner)
        for x, y in spots:
            self.assertLess(np.abs(out[y:y + 2, x:x + 2] - a[y:y + 2, x:x + 2]).max(), 26)            # of 70 to 100
        np.testing.assert_allclose(out[232:240, 236:276], a[232:240, 236:276], atol=6)                 # the shine
        np.testing.assert_allclose(out[256:], a[256:], atol=.5)                                        # and the lower lip

    def test_an_older_moustache_that_hangs_lower_is_left_out(self):
        """The strip of it below his own made a brown smudge beside the smiling White Wilson's mouth."""
        np, cv2 = tool.np, tool.cv2
        skin, lips, hair = (200, 120, 80), (190, 70, 70), (60, 60, 58)
        outline = [[round(256 + 50 * np.cos(a), 1), round(270 + 16 * np.sin(a), 1)] for a in np.linspace(0, 2 * np.pi, 36, endpoint=False)]

        def picture(bottom, mouth):
            a = np.full((512, 512, 3), skin, np.uint8)
            cv2.rectangle(a, (186, 226), (326, bottom), hair, -1)
            cv2.fillPoly(a, [np.int32(outline)], mouth)
            return a
        plate, older = picture(246, skin), picture(272, lips)
        for pack, key, mood, drawing in sorted(tool.HANGING):
            with self.subTest(face=key, mood=mood or 'neutral', drawing=drawing), tempfile.TemporaryDirectory() as work:
                work = Path(work)
                (work / 'crops.json').write_text(json.dumps({f"{pack}|{key}|{mood or 'neutral'}": {'c': [256, 256], 's': 512, 'e': 150}}))
                (work / 'lips.json').write_text(json.dumps({tool.line(pack, key, mood, d, 'lips'): outline for d in (0, drawing)}))
                with mock.patch.object(tool, 'source', lambda pack, key, mood, drawing=0: older if drawing else plate):
                    left_out = tool.begin(work, None, pack, key, mood, drawing, lambda a: a)
                    with mock.patch.object(tool, 'HANGING', set()): kept = tool.begin(work, None, pack, key, mood, drawing, lambda a: a)
                for x in (196, 316):
                    np.testing.assert_allclose(left_out[262, x], skin, atol=6)
                    self.assertLess(kept[262, x].mean(), left_out[262, x].mean() - 15)
                np.testing.assert_allclose(left_out[270, 256], lips, atol=1)

    def test_hair_on_the_right_corner_is_covered_with_the_left_one(self):
        """It lay inside the lips of the older mouth itself, so that no mask of those lips could leave it out."""
        np, cv2 = tool.np, tool.cv2
        clean = np.full((512, 512, 3), (200, 130, 95), np.uint8)
        outline = np.float32([[256 + 60 * np.cos(v), 250 + 22 * np.sin(v)] for v in np.linspace(0, 2 * np.pi, 36, endpoint=False)])
        cv2.fillPoly(clean, [np.int32(outline.round())], (190, 70, 70))
        clean = cv2.GaussianBlur(clean, (0, 0), 2).astype(np.float32)
        stained = clean.copy()
        cv2.circle(stained, (312, 246), 7, (70, 66, 62), -1)
        a = tool.mirrored(stained, outline, 150.0)
        np.testing.assert_allclose(a[236:258, 302:322], clean[236:258, 302:322], atol=9)
        for part in (np.s_[:, :288], np.s_[:214], np.s_[270:], np.s_[:, 338:]): np.testing.assert_array_equal(a[part], stained[part])

    def test_a_grin_gets_brows_at_rest_in_its_own_light(self):
        import cv2
        import numpy as np
        eyes = {'eye_l': [0.35, 0.5, 0, 0], 'eye_r': [0.65, 0.5, 0, 0]}          # 120 points apart
        rng = np.random.default_rng(4)
        grain = cv2.GaussianBlur(rng.normal(size=(400, 400)), (0, 0), 1.5)[..., None] * 12
        frowning, resting = (np.clip(np.float64(skin) + grain, 0, 255).astype(np.uint8) for skin in ((176, 92, 62), (196, 132, 92)))
        cv2.line(frowning, (200, 130), (200, 172), (60, 24, 16), 6)                # a crease between his brows
        cv2.rectangle(resting, (100, 300), (300, 380), (20, 20, 20), -1)          # and something of the other plate that is no brow
        a = tool.relaxed(frowning, resting, eyes)
        crease, skin = a[136:166, 196:204].reshape(-1, 3).mean(0), frowning[136:166, 140:180].reshape(-1, 3).mean(0)
        np.testing.assert_allclose(crease, skin, atol=12)
        for part in (np.s_[:104], np.s_[184:], np.s_[:, :100], np.s_[:, 300:]): np.testing.assert_array_equal(a[part], frowning[part])

    def test_a_second_microphone_goes_before_the_mouth_is_laid_on(self):
        """The older mouths are cut out along the first one. Painted out afterwards, it took a ring of teeth with it."""
        import cv2
        import numpy as np
        (pack, key), moods = next(iter(tool.TWICE.items()))
        mood, steps = next(iter(moods.items()))
        rng = np.random.default_rng(5)
        a = np.clip(np.float64((205, 130, 80)) + cv2.GaussianBlur(rng.normal(size=(1254, 1254)), (0, 0), 1.5)[..., None] * 14, 0, 255).astype(np.uint8)
        cv2.rectangle(a, (700, 620), (900, 700), (150, 50, 40), -1)                     # his lips
        clean, mic, mask = a.copy(), np.zeros((1254, 1254), np.float32), np.zeros((1254, 1254), bool)
        cv2.rectangle(mic, (560, 720), (690, 800), 1, -1)
        for x, y in [(0, 0), *steps]:
            cv2.rectangle(a, (560 + x, 720 + y), (690 + x, 800 + y), (30, 32, 30), -1)
            mask[720 + y:801 + y, 560 + x:691 + x] = True
        neutral = clean.copy()
        neutral[mic > 0] = (30, 32, 30)

        def teeth(b, *_): b[640:680, 660:740] = (240, 236, 225)                         # as far as the first microphone, and over the second
        catalog = {key: {'expr_lips': {mood: {'cx': 800 / 1254, 'cy': 660 / 1254}}, 'eye_l': [.5, .3], 'eye_r': [.69, .3]}}
        with mock.patch.multiple(tool, plate=lambda _pack, _key, m: ((a if m else neutral).copy(), None), microphone=lambda *_: mic, catalog=lambda _: catalog, lay=teeth):
            shut, open_mouth = tool.source(pack, key, mood), tool.source(pack, key, mood, 4)
        soft = [cv2.GaussianBlur(p, (0, 0), 6)[680:860, 520:740] for p in (shut, clean)]
        np.testing.assert_allclose(*soft, atol=9)                                       # neither is left
        grain = [(np.float32(p) - cv2.GaussianBlur(np.float32(p), (0, 0), 4))[730:790, 570:680].std() for p in (shut, clean)]
        self.assertGreater(grain[0], .5 * grain[1])                                     # and there is paint in their place, not a flat patch
        far = cv2.dilate(mask.astype(np.uint8), np.ones((13, 13))) == 0
        np.testing.assert_allclose(shut[far], np.float32(clean[far]), atol=1.01)        # nothing else is touched. A ring of flat skin cut the corner of his mouth
        self.assertTrue((open_mouth[640:680, 660:740] == (240, 236, 225)).all())

    def test_a_drawing_from_an_older_mouth_is_asked_for_anew(self):
        """Those made before only its lips were kept lie in the same folder, and must not be taken for the new ones."""
        work = Path('work')
        plate, older = (tool.kept(work, tool.line('modern', 'crew:loader', '', d, 'jaw=0')) for d in (0, 24))
        first = {tool.hashlib.sha1(('v1' + tool.line('modern', 'crew:loader', '', d, 'jaw=0')).encode()).hexdigest()[:16] for d in (0, 24)}
        self.assertIn(plate.stem, first)
        self.assertNotIn(older.stem, first)

    @requires(*CATALOGS, *(c.replace('catalog', 'faces') for c in CATALOGS))
    def test_the_finished_sheets_cover_every_face(self):
        for pack in tool.PACKS:
            listed = json.loads((ROOT / tool.PACKS[pack] / 'faces.json').read_text(encoding='utf-8'))
            self.assertEqual(set(listed['faces']), {f'{key}|{mood}' for key, mood in tool.faces(pack)})
            self.assertEqual(set(listed['painter']['sha256']), set(tool.WEIGHTS))
            for name, face in listed['faces'].items():
                key, mood = name.split('|')
                with self.subTest(pack=pack, face=name):
                    self.assertEqual(face['rest'], tool.rest_of(pack, key, mood) is not None)
                    self.assertEqual(face['calm'], (pack, key, mood) in tool.CALM)
                    self.assertEqual(face['eyes'], tool.shows_eyes(key))
                    self.assertEqual(set(face['chin']), set(tool.chart(pack, key, mood)))
                    self.assertEqual(set(face['open']), set(face['chin']))
                    for held in tool.HELD:
                        if held in tool.chart(pack, key, mood):
                            self.assertAlmostEqual(face['open'][held], tool.opened(held), delta=0.08, msg=held)
                    for shut in ('seal', 'seal_round'):
                        self.assertLess(face['open'][shut], 0.05)
                    self.assertLess(face['open']['bite'], face['open']['bite_open'])
                    self.assertEqual(face['plate'], tool.digest(tool.plate_path(pack, key, mood)))

    @requires(*CATALOGS, *(c.replace('catalog', 'faces') for c in CATALOGS))
    def test_no_drawing_of_an_inked_man_brings_a_second_nose(self):
        """His moods were painted with a nose a little elsewhere, which the game hides under his neutral one. A drawing lies over both."""
        np, cv2 = tool.np, tool.cv2
        for pack, key in tool.NOSES:
            listed = json.loads((ROOT / tool.PACKS[pack] / 'faces.json').read_text(encoding='utf-8'))['faces']
            cx, cy, rx, ry = tool.NOSES[pack, key]
            for mood in ('proud', 'alarmed', 'stern'):
                face = listed[f'{key}|{mood}']
                (wide, high, _), (x, y, w, h) = face['cell'], face['mouth']
                sheet = np.asarray(tool.Image.open(ROOT / tool.PACKS[pack] / face['file']).convert('RGB')).astype(np.float32)
                kept, own = tool.shown(pack, key, mood)[0], tool.plate(pack, key, mood)[0].astype(np.float32)
                box = np.s_[round(y * len(kept)):round((y + h) * len(kept)), round(x * kept.shape[1]):round((x + w) * kept.shape[1])]
                kept, own = (cv2.resize(a[box], (wide, high), interpolation=cv2.INTER_AREA) for a in (kept, own))
                v, u = (np.mgrid[0:high, 0:wide] + .5) / np.reshape((high, wide), (2, 1, 1))
                nose = (np.hypot((x + u * w - cx) / rx, (y + v * h - cy) / ry) < .62) & (np.minimum(np.minimum(u, 1 - u), v) > .06)
                row = sheet.shape[1] // wide
                for name in ('easy0', 'easy1', 'spread0', 'half1', 'round0', 'bite', 'hiss'):        # a wide mouth pulls at the nose
                    number = tool.MOUTHS.index(name)
                    top, left = number // row * high, number % row * wide
                    drawing = sheet[top:top + high, left:left + wide][nose]
                    with self.subTest(key=key, mood=mood, mouth=name):
                        self.assertLess(np.abs(drawing - kept[nose]).mean(), .85 * np.abs(drawing - own[nose]).mean())


@unittest.skipUnless(tool, 'needs OpenCV and numpy')
class ColourTests(unittest.TestCase):
    """A man keeps his colour in every mood. Two paintings of Black Wilson had gone through a contrast filter, and his face went a quarter darker in
    one frame when he turned stern. White Wilson's never did."""
    LIGHT = (.2126, .7152, .0722)

    @requires(*CATALOGS)
    def test_no_mood_changes_the_colour_of_a_mans_skin(self):
        np = tool.np
        for pack in tool.PACKS:
            for key, entry in tool.catalog(pack).items():
                if (key, '') not in tool.faces(pack): continue
                neutral = np.asarray(tool.Image.open(tool.plate_path(pack, key, '')).convert('RGB')).astype(np.float32)
                (h, w), left, right = neutral.shape[:2], *(np.float32(entry[eye][:2]) for eye in ('eye_l', 'eye_r'))
                left, right = left * (w, h), right * (w, h)
                d, (x, y) = float(np.linalg.norm(right - left)), (left + right) / 2
                for mood in entry.get('expressions', {}):
                    now = np.asarray(tool.Image.open(tool.plate_path(pack, key, mood)).convert('RGB').resize((w, h))).astype(np.float32)
                    for part, top, bottom in (('cheeks', .15, .85), ('chin', 1.35, 1.9)):        # clear of the brows and the lips, which move
                        box = np.s_[int(y + top * d):int(y + bottom * d), int(x - .95 * d):int(x + .95 * d)]
                        skin = np.logical_and.reduce([(a[box][..., 0] > a[box][..., 2] + 18) & (a[box].max(-1) > 45) for a in (neutral, now)])
                        before, after = ((a[box][skin] @ np.float32(self.LIGHT)).mean() for a in (neutral, now))
                        with self.subTest(pack=pack, key=key, mood=mood, part=part):
                            self.assertAlmostEqual(after / before, 1, delta=.10)        # those two: .81 and .74, .88 and .83

    def head(self):
        """A bald head with glasses over a green collar, and how much of the filter lies on each point of it."""
        np, cv2 = tool.np, tool.cv2
        v, u = np.mgrid[0:600, 0:600].astype(np.float32)
        lit = np.clip(1.25 - .0017 * (u + .8 * v), .10, 1)[..., None]                       # from one side: his skin goes from bright to nearly black
        a = np.where(v[..., None] < 470, np.float32((226, 150, 112)), np.float32((96, 108, 52))) * lit
        a = a + cv2.GaussianBlur(np.random.default_rng(2).normal(size=(600, 600)), (0, 0), 1.2).astype(np.float32)[..., None] * 9
        for x in (240, 360): cv2.ellipse(a, (x, 220), (46, 34), 0, 0, 360, (12, 8, 6), 6)
        figure = (np.hypot((u - 300) / 170, (v - 260) / 235) < 1) | ((v > 470) & (np.abs(u - 300) < 260))
        a[~figure] = tool.GROUND
        much = np.where(v < 400, 1, np.clip((470 - v) / 70, 0, 1)) * (v < 470)
        return a.clip(0, 255), figure, much.astype(np.float32)

    def test_the_filter_is_read_off_and_taken_away_again(self):
        np = tool.np
        neutral, figure, much = self.head()
        filtered = neutral + (np.clip((neutral - (34, 22, 15)) / (.84, .89, .9), 0, 255) - neutral) * much[..., None]
        catalog = {'him': {'eye_l': [.4, .36], 'eye_r': [.6, .36]}}
        with tempfile.TemporaryDirectory() as folder:
            for name, a in (('plate', neutral), ('stern', filtered)):
                tool.Image.fromarray(np.dstack([a, figure * 255]).round().astype(np.uint8)).save(f'{folder}/{name}.png')
            with mock.patch.multiple(tool, painting=lambda _pack, _key, mood: Path(folder, f"{mood or 'plate'}.png"), catalog=lambda _: catalog):
                found = tool.filter_on('modern', 'him', 'stern')
            back = tool.unfiltered(np.asarray(tool.Image.open(f'{folder}/stern.png').convert('RGB')).astype(np.float32), *found)
        v, u = np.mgrid[0:600, 0:600]
        face, cloth, frame = figure & (v > 60) & (v < 380), figure & (v > 485), figure & (neutral.max(-1) < 16) & (v < 270)
        self.assertGreater(np.abs(filtered - neutral)[face].mean(), 11)                     # it did lie on him
        self.assertLess(np.abs(back - neutral)[face].mean(), 4)
        self.assertLess(back[frame].mean(), neutral[frame].mean() + 4.5)                    # what was ink is still black, and not the brown of the shade
        self.assertLess(np.abs(back - filtered)[cloth].mean(), 1)                           # and his collar is left alone

    @requires(*CATALOGS, *(c.replace('catalog', 'faces') for c in CATALOGS))
    def test_the_dark_in_his_open_mouth_never_was_under_it(self):
        """Lightened with his skin, it turned brown, and an open mouth was hard to see."""
        np = tool.np
        for pack, key, mood in tool.FILTERED:
            face = json.loads((tool.PACKS[pack] / 'faces.json').read_text(encoding='utf-8'))['faces'][f'{key}|{mood}']
            (w, h, _), number = face['cell'], tool.MOUTHS.index('easy8')
            x, y = number % tool.COLUMNS * w, number // tool.COLUMNS * h
            cell = np.asarray(tool.Image.open(tool.PACKS[pack] / face['file']).convert('RGB').crop((x, y, x + w, y + h))).astype(np.float32) @ np.float32(self.LIGHT)
            with self.subTest(mood=mood):
                self.assertLess(np.percentile(cell[int(.25 * h):int(.60 * h), int(.35 * w):int(.65 * w)], 10), 24)       # 19 on his neutral face


@unittest.skipUnless(tool, 'needs OpenCV and numpy')
class LayerTests(unittest.TestCase):
    """What is behind the lips: the same teeth and the same tongue in every open mouth of a man. The painter stretched them into a white slab,
    or lost them, and a judge who did not know which was which preferred the older drawings of the driver and the loader for that."""
    SKIN, LIPS, DARK, TONGUE, TOOTH, SHINE = (200, 120, 80), (170, 78, 70), (30, 16, 16), (104, 58, 54), (222, 216, 202), (240, 222, 206)

    @staticmethod
    def oval(x, half, top, bottom, n):
        """The model's order: from the left corner over the top, so that a quarter of the points is the middle of the upper lip."""
        np = tool.np
        return np.float32([[x + half * np.cos(v), (top + bottom) / 2 + (bottom - top) / 2 * np.sin(v)] for v in np.pi + np.linspace(0, 2 * np.pi, n, endpoint=False)])

    def fill(self, a, outline, colour): tool.cv2.fillPoly(a, [tool.np.round(outline).astype(tool.np.int32)], colour)

    def test_every_open_mouth_gets_them(self):
        open_mouths = {f'{lips}{i}' for lips in MOUTHS for i in range(9)} | {'bite', 'bite_open', 'hiss', 'hiss_wide', 'hiss_round', 'grin'}
        self.assertEqual({name for name in open_mouths if not tool.bares(name)}, {'half0', 'round0', 'round1', 'round2'})     # small round ones: the painter's own are good
        self.assertEqual({name for name in open_mouths if not tool.bares(name, True)}, {'half0', 'round0'})      # on a dark plate nobody would see the small round ones
        for name in ('rest', 'seal', 'seal_round'): self.assertIsNone(tool.bares(name, True), name)

    def test_a_man_has_his_own_and_the_driver_the_gunners(self):
        """The microphone hides half of the driver's mouth."""
        for pack in tool.PACKS:
            for key in ('crew:commander', 'crew:driver', 'crew:gunner', 'crew:loader', 'wilson:classic:0', 'wilson:ega:4'):
                self.assertEqual(tool.complete(pack, key)[0], 'crew:gunner' if key == 'crew:driver' else key)

    def test_the_opening_goes_down_to_the_lower_teeth_and_not_onto_the_lip(self):
        """The model's line runs above a low row of teeth, and a light on the lip is as pale as a tooth."""
        np, cv2 = tool.np, tool.cv2
        e, lips = 300., self.oval(350, 170, 210, 430, 36)

        def picture(teeth_below, shine):
            a = np.full((560, 700, 3), self.SKIN, np.uint8)
            self.fill(a, lips, self.LIPS)
            self.fill(a, inside, self.DARK)
            self.fill(a, self.oval(350, 80, 300, 380, 36), self.TONGUE)
            rows = np.zeros(a.shape[:2], np.uint8)
            cv2.rectangle(rows, (270, 240), (430, 278), 1, -1)
            if teeth_below: cv2.rectangle(rows, (290, 346), (410, 380), 1, -1)
            mouth = np.zeros_like(rows)
            self.fill(mouth, inside, 1)
            a[(rows & mouth) > 0] = self.TOOTH
            if shine: cv2.ellipse(a, (350, 398), (40, 7), 0, 0, 360, self.SHINE, -1)
            return cv2.GaussianBlur(a, (0, 0), 1.5).astype(np.float32)
        inside = self.oval(350, 140, 240, 376, 24)
        for name, high in (('the line is right', 376), ('it runs through the teeth', 356), ('it runs above them', 316)):
            for shine in (False, True):
                with self.subTest(line=name, light_on_the_lip=shine):
                    hole, tooth = tool.between(picture(True, shine), self.oval(350, 140, 240, high, 24), lips, e)
                    column = np.flatnonzero(hole[:, 350])
                    self.assertAlmostEqual(column[0], 240, delta=7)
                    self.assertAlmostEqual(column[-1], 376, delta=7)
                    self.assertTrue(tooth[360, 350] and tooth[255, 350])
                    self.assertFalse(hole[398, 320:380].any())
                    self.assertFalse(tooth[318, 350])                      # that is dark

    def test_the_shadow_under_a_lip_is_no_row_of_teeth(self):
        """Black Wilson's was taken for one, and a black slot ran from his "oo" down through the lower lip."""
        np, cv2 = tool.np, tool.cv2
        e, lips, inside = 300., self.oval(350, 130, 200, 420, 36), self.oval(350, 75, 262, 318, 24)
        a = np.full((560, 700, 3), self.SKIN, np.uint8)
        self.fill(a, lips, (112, 60, 54))
        self.fill(a, inside, (14, 8, 8))
        cv2.ellipse(a, (350, 408), (48, 12), 0, 0, 360, (104, 98, 94), -1)
        hole, _ = tool.between(cv2.GaussianBlur(a, (0, 0), 1.5).astype(np.float32), inside, lips, e)
        self.assertTrue(hole[290, 350])
        self.assertLess(np.flatnonzero(hole.any(1))[-1], 330)

    def test_lips_that_hardly_part_have_one_opening(self):
        """Of the F of a smiling man three scraps were left, with a scrap of teeth in each."""
        np, cv2 = tool.np, tool.cv2
        e, lips, inside = 300., self.oval(350, 190, 250, 370, 36), self.oval(350, 150, 296, 307, 24)
        a = np.full((560, 700, 3), self.SKIN, np.uint8)
        self.fill(a, lips, self.LIPS)
        self.fill(a, inside, self.DARK)
        for x in (290, 345, 400): cv2.ellipse(a, (x, 301), (20, 7), 0, 0, 360, self.TOOTH, -1)
        hole, _ = tool.between(cv2.GaussianBlur(a, (0, 0), 1.2).astype(np.float32), inside, lips, e)
        self.assertEqual(cv2.connectedComponents(hole)[0], 2)                   # the ground and one opening
        across = np.flatnonzero(hole.any(0))
        self.assertGreater(across[-1] - across[0], 130)
        self.assertTrue(across[0] < 350 < across[-1])

    def test_a_row_of_teeth_goes_on_into_the_corners(self):
        """In the older drawings it breaks off there, or has a gap like a broken tooth. A judge who did not know whose it was named both."""
        np, cv2 = tool.np, tool.cv2
        crop, marks = {'c': (256, 256), 's': tool.CROP, 'e': 200., 'lip': (256, 300)}, np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(256, 110, 244, 372, 36), self.oval(256, 92, 266, 352, 24)
        a, mouth, parts = np.full((512, 512, 3), self.SKIN, np.uint8), np.zeros((512, 512), np.uint8), np.zeros((512, 512, 3), np.uint8)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(mouth, marks[84:108], 1)
        parts[:] = self.DARK
        for x in range(196, 316, 20): cv2.rectangle(parts, (x + 1, 258), (x + 18, 290), self.TOOTH, -1)
        cv2.rectangle(parts, (297, 262), (303, 292), self.DARK, -1)                    # the gap
        cv2.rectangle(parts, (216, 338), (296, 354), self.TOOTH, -1)
        a = cv2.GaussianBlur(np.where(mouth[..., None] > 0, parts, a), (0, 0), .8)
        with mock.patch.object(tool, 'source', return_value=a), mock.patch.object(tool, 'marks_on', return_value=marks):
            his = tool.Inside(mock.Mock(k=1., g=crop, id=('modern', 'a man', ''), mic=None), 'a man', 0, 0)
        teeth, cover, lip, edge = his.upper
        at = int(edge[his.middle] - .12 * his.e)                                     # higher than the shortest side tooth
        self.assertGreater(cover[at].min(), .99)                                    # from one end of the picture to the other
        light = tool.blur(teeth[at].mean(-1)[None], 12)[0]
        e, middle = int(his.e), his.middle
        self.assertGreater(light[middle - int(.12 * e):middle + int(.12 * e)].min(), .7 * light[middle])
        for side in (-1, 1):
            steps = [light[middle + side * int(v * e)] for v in (.05, .25, .35, .45)]
            self.assertEqual(steps, sorted(steps, reverse=True))                  # each deeper in the shade of the cheek
            self.assertLess(steps[-1], .55 * light[middle])
        self.assertGreater(teeth[at, middle - int(.45 * e):middle + int(.45 * e)].mean(-1).min(), 20)      # and no gap

    def test_the_teeth_are_drawn_one_by_one(self):
        """Copied out of an older drawing they ran together into a pale band, and a judge who did not know whose it was named that first."""
        np = tool.np
        for pack in tool.PACKS:
            his = tool.Inside.__new__(tool.Inside)
            his.middle, his.e, his.h, his.sheet = 300, 300., 100, mock.Mock(id=(pack, 'a man', ''))
            for upper in (True, False):
                teeth, cover = his.crowns(np.full(600, 150.), upper)
                at = 150 - 12 if upper else 150 + 12
                row = tool.as_lab(teeth)[at, :, 0]
                lines = [x for x in range(2, 598) if row[x] == row[x - 2:x + 3].min() and row[x] < tool.blur(row[None], 12)[0, x] - 6]
                ends = np.cumsum([wide for wide, _, _ in tool.TEETH[upper]])[:4] * his.e
                for x in (0, *ends, *-ends): self.assertLess(min(abs(line - 300 - x) for line in lines), 2.1)
                self.assertLess(cover[150 + (10 if upper else -10)].max(), .01)                     # and none hangs over the end of the row

    def test_every_tooth_is_in_the_same_light_and_the_row_turns_round_in_one(self):
        """A brown side tooth was in every mouth of a man, and twice. And where the mirror stood in a gap there was a ring."""
        np, cv2 = tool.np, tool.cv2
        crop, marks = {'c': (256, 256), 's': tool.CROP, 'e': 200., 'lip': (256, 300)}, np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(256, 110, 244, 372, 36), self.oval(256, 92, 266, 352, 24)
        a, mouth, parts = np.full((512, 512, 3), self.SKIN, np.uint8), np.zeros((512, 512), np.uint8), np.zeros((512, 512, 3), np.uint8)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(mouth, marks[84:108], 1)
        parts[:] = self.DARK
        for x in range(196, 316, 20): cv2.rectangle(parts, (x + 1, 258), (x + 18, 290), (150, 126, 100) if x == 276 else self.TOOTH, -1)      # the third from the middle is brown
        cv2.rectangle(parts, (291, 262), (297, 292), self.DARK, -1)                                                      # and behind it is a gap, at FRONT
        cv2.rectangle(parts, (216, 338), (296, 354), self.TOOTH, -1)
        a = cv2.GaussianBlur(np.where(mouth[..., None] > 0, parts, a), (0, 0), .8)
        with mock.patch.object(tool, 'source', return_value=a), mock.patch.object(tool, 'marks_on', return_value=marks):
            his = tool.Inside(mock.Mock(k=1., g=crop, id=('modern', 'a man', ''), mic=None), 'a man', 0, 0)
        teeth, _, _, edge = his.upper
        e, middle, row = int(his.e), his.middle, tool.as_lab(teeth)[int(edge[his.middle] - .06 * his.e)]
        shade = 1 - .85 * tool.smooth(.12 * e, .48 * e, np.abs(np.arange(len(row)) - middle))
        light = tool.as_lab(np.full((1, len(row), 3), 200., np.float32) * shade[None, :, None].astype(np.float32))[0, :, 0]
        own = row[:, 0] / light                                    # without the shade of the cheeks
        brown, white = (np.median(own[middle + int(a * e):middle + int(b * e)]) for a, b in ((.115, .165), (.02, .08)))
        self.assertAlmostEqual(brown / white, 1, delta=.08)
        self.assertLess(abs(np.median(row[middle + int(.115 * e):middle + int(.165 * e), 2]) - np.median(row[middle + int(.02 * e):middle + int(.08 * e), 2])), 6)
        dark = own[middle + int(.10 * e):middle + int(.36 * e)] < .8 * white
        runs = np.diff(np.flatnonzero(np.diff(np.r_[0, dark, 0])))[::2]
        self.assertLess(max(runs, default=0), .05 * e)              # no gap between two teeth, and none twice as wide by the mirror

    def test_a_shorter_side_tooth_leaves_no_notch(self):
        """The row turned round in it, so that the same short tooth stood there twice, and every S had a nick in its teeth."""
        np, cv2 = tool.np, tool.cv2
        crop, marks = {'c': (256, 256), 's': tool.CROP, 'e': 200., 'lip': (256, 300)}, np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(256, 110, 244, 372, 36), self.oval(256, 92, 266, 352, 24)
        a, mouth, parts = np.full((512, 512, 3), self.SKIN, np.uint8), np.zeros((512, 512), np.uint8), np.zeros((512, 512, 3), np.uint8)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(mouth, marks[84:108], 1)
        parts[:] = self.DARK
        for x in range(196, 316, 20): cv2.rectangle(parts, (x + 1, 258), (x + 18, 283 if x == 276 else 290), self.TOOTH, -1)
        cv2.rectangle(parts, (216, 338), (296, 354), self.TOOTH, -1)
        a = cv2.GaussianBlur(np.where(mouth[..., None] > 0, parts, a), (0, 0), .8)
        with mock.patch.object(tool, 'source', return_value=a), mock.patch.object(tool, 'marks_on', return_value=marks):
            his = tool.Inside(mock.Mock(k=1., g=crop, id=('modern', 'a man', ''), mic=None), 'a man', 0, 0)
        teeth, cover, _, edge = his.upper
        e, middle = int(his.e), his.middle
        part = edge[middle - int(.4 * e):middle + int(.4 * e)]
        smooth = tool.blur(np.pad(part, 200, mode='edge')[None], .08 * e)[0, 200:-200]
        self.assertLess(np.abs(part - smooth).max(), .014 * e)                     # the short tooth was .035 shorter
        near = np.arange(middle + int(.11 * e), middle + int(.19 * e))
        shade = 1 - .85 * tool.smooth(.12 * e, .48 * e, np.abs(near - middle))
        paint = np.array([teeth[int(edge[x] - .02 * e), x].mean() for x in near]) / shade
        self.assertGreater(np.median(paint), .8 * teeth[int(edge[middle] - .05 * e), middle + int(.05 * e)].mean())      # and it is tooth down to that line

    def test_no_second_row_stands_above_the_teeth_of_an_f(self):
        """The model's line ran through the painter's teeth, and those above it stayed where the rigid ones came below."""
        np, cv2 = tool.np, tool.cv2
        e, lips, inside = 300., self.oval(350, 170, 268, 356, 36), self.oval(350, 130, 283, 307, 24)
        a = np.full((560, 700, 3), self.SKIN, np.uint8)
        self.fill(a, lips, (150, 70, 62))
        self.fill(a, self.oval(350, 130, 266, 307, 24), self.DARK)
        self.fill(a, self.oval(350, 100, 268, 298, 24), self.TOOTH)
        a = cv2.GaussianBlur(a, (0, 0), 1.2).astype(np.float32)
        for x in range(262, 440, 22): a[205:266, x:x + 4] = self.TOOTH                                       # and white hair of his moustache, that touches them
        without, _ = tool.between(a, inside, lips, e)
        hole, _ = tool.between(a, inside, lips, e, bite=True)
        self.assertGreater(np.flatnonzero(without[:, 351])[0], 275)
        for x in (300, 351, 400):
            self.assertAlmostEqual(np.flatnonzero(hole[:, x])[0], 268 + 8 * ((x - 350) / 60) ** 2, delta=5)
        self.assertLess(np.flatnonzero(hole[:, 351])[-1], 312)

    def test_the_opening_of_an_f_tapers_into_the_corners(self):
        """The lower lip is drawn in under the teeth in one long curve. A step in it cut the row off."""
        np, e = tool.np, 300.
        inner, x = self.oval(350, 130, 280, 304, 24), np.arange(700)
        y, shape = np.arange(560)[:, None], 1 - ((x - 350) / 130) ** 2
        hole = ((y >= 292 - 10 * shape) & (y < 292 + (16 - 9 * (x > 400)) * shape) & (abs(x - 350) < 118)).astype(np.uint8)       # to the right the lower lip was found too high
        out = tool.lipped(hole, inner, e, True)
        across = np.flatnonzero(out.any(0))
        tall, foot = out.sum(0).astype(int), 560 - out[::-1].argmax(0)
        self.assertLess(across[0], 232)
        self.assertGreater(across[-1], 468)
        self.assertLess(max(tall[across[3]], tall[across[-4]]), 6)
        self.assertAlmostEqual(tall[350], 26, delta=3)
        self.assertLess(np.abs(np.diff(foot[across].astype(int))).max(), 2)

    def test_a_narrow_opening_runs_into_the_corners_without_a_step(self):
        """On dark lips its thin ends were lost and the teeth ended like a cut block; and a light on the lower lip was taken for one of them."""
        np, cv2, e = tool.np, tool.cv2, 300.
        inner = self.oval(350, 130, 280, 300, 24)
        x = np.arange(700)
        with self.subTest('cut off, and spilt over the lip'):
            hole = np.zeros((560, 700), np.uint8)
            hole[280:302, 300:400] = 1                                          # a block in the middle
            hole[300:322, 370:392] = 1                                          # and the light
            out = tool.lipped(hole, inner, e)
            across = np.flatnonzero(out.any(0))
            self.assertLess(across[0], 240)
            self.assertGreater(across[-1], 460)
            tall = out.sum(0)[across]
            self.assertLess(max(tall[len(tall) // 50], tall[-len(tall) // 50 - 1]), .4 * tall.max())
            foot = 560 - out[::-1].argmax(0)
            self.assertLess(foot[across].max(), 306)
            self.assertLess(np.abs(np.diff(foot[across].astype(int))).max(), 4)
            self.assertAlmostEqual(out[:, 350].sum(), 22, delta=4)             # and as far open as it was
        with self.subTest('a light under the teeth makes no wide one of it'):
            hole = cv2.fillPoly(np.zeros((560, 700), np.uint8), [np.round(self.oval(350, 130, 260, 320, 60)).astype(np.int32)], 1)
            hole[315:352, 330:385] = 1
            out = tool.lipped(hole, self.oval(350, 130, 260, 320, 24), e)
            self.assertLess((560 - out[::-1].argmax(0))[out.any(0)].max(), 330)
            self.assertAlmostEqual(out[:, 300].sum(), hole[:, 300].sum(), delta=6)
        wide = cv2.fillPoly(np.zeros((560, 700), np.uint8), [np.round(self.oval(350, 130, 240, 380, 60)).astype(np.int32)], 1)
        with self.subTest('wide open'):
            self.assertLess(np.count_nonzero(tool.lipped(wide, inner, e) != wide), .005 * wide.sum())
        with self.subTest('wide open, with a step under the lower teeth'):
            stepped, foot = wide.copy(), 560 - wide[::-1].argmax(0)
            for x in range(350, 400): stepped[foot[x]:foot[x] + 7, x] = 1
            out = tool.lipped(stepped, inner, e)
            self.assertLess(np.abs(np.diff((560 - out[::-1].argmax(0))[260:440].astype(int))).max(), 4)
            np.testing.assert_array_equal(out.argmax(0), stepped.argmax(0))                      # the upper lip as it was
        with self.subTest('shut'): self.assertFalse(tool.lipped(np.zeros((560, 700), np.uint8), inner, e).any())

    def test_a_line_loses_its_jumps(self):
        np = tool.np
        line, seen = np.float32([100 + .1 * x for x in range(400)]), np.ones(400, bool)
        jagged = line.copy()
        jagged[150:170] += 40
        seen[300:330] = False
        jagged[300:330] = 0
        np.testing.assert_allclose(tool.steady(jagged, seen, 30)[40:360], line[40:360], atol=3)

    def layers(self):
        """A man with a row of teeth 27 high above and one 24 high below, in a picture three times the size of his mouth."""
        np = tool.np
        his, size = tool.Inside.__new__(tool.Inside), (450, 600)
        his.k, his.x, his.y, his.w, his.h, his.e, his.middle, his.sheet = 1, 0, 0, 200, 150, 300., 300, mock.Mock(id=('modern', 'a man', ''))
        y, x = np.mgrid[0:size[0], 0:size[1]].astype(np.float32)
        white = np.where((x % 40 < 3)[..., None], np.float32((150, 140, 130)), np.float32(self.TOOTH))
        across = np.clip((130 - abs(x - 300)) / 4 + .5, 0, 1)
        his.upper = his.wide = white, across * (y < 127), 100., np.full(size[1], 127.)
        his.lower = white * .9, across * (y > 276), 300., np.full(size[1], 276.)
        his.dark, his.start, his.end = np.float32((20, 13, 11)), 133., 272.
        his.tongue = np.where(((y > 200) & (abs(x - 300) < 100))[..., None], np.float32(self.TONGUE), his.dark)
        return his

    def mouth(self, height, name):
        """That mouth, open by so much, with the painter's slab for teeth, before and after; and the column in its middle."""
        np, cv2 = tool.np, tool.cv2
        top, a, marks = 60, np.full((150, 200, 3), self.SKIN, np.uint8), np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(100, 62, top - 14, top + height + 18, 36), self.oval(100, 50, top, top + height, 24)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(a, marks[84:108], self.DARK)
        slab = np.zeros(a.shape[:2], np.uint8)
        cv2.rectangle(slab, (60, top), (140, top + int(height * .55)), 1, -1)
        mouth = np.zeros_like(slab)
        self.fill(mouth, marks[84:108], 1)
        a[(slab & mouth) > 0] = self.TOOTH
        a = cv2.GaussianBlur(a, (0, 0), .6).astype(np.float32)
        out = self.layers().lay(a, marks, name)
        return a, out, out[:, 96:105].mean((1, 2)), top

    def test_teeth_hang_from_the_lip_and_do_not_grow_with_the_mouth(self):
        np, bared = tool.np, []
        for name, height in (('easy4', 34), ('easy6', 46), ('easy8', 58)):
            with self.subTest(mouth=name):
                before, after, column, top = self.mouth(height, name)
                pale = np.flatnonzero(column > 120)
                pale = pale[(pale > top + 1) & (pale < top + height - 1)]
                gap = np.flatnonzero(np.diff(pale) > 1)
                self.assertEqual(len(gap), 1)                                  # two rows, and the mouth between them
                upper, lower = pale[:gap[0] + 1], pale[gap[0] + 1:]
                self.assertAlmostEqual(upper[0], top + 2, delta=2)
                self.assertAlmostEqual(lower[-1], top + height - 2, delta=2)
                bared.append((len(upper), len(lower)))
                self.assertLess(column[upper[-1] + 3], 60)                     # dark, right behind the upper ones
                np.testing.assert_allclose(after[:top - 6], before[:top - 6], atol=.01)
                np.testing.assert_allclose(after[top + height + 6:], before[top + height + 6:], atol=.01)
        for row in zip(*bared): self.assertLessEqual(max(row) - min(row), 1)

    def test_teeth_the_painter_left_on_the_lip_are_painted_over(self):
        """They lay outside the opening, beside the rigid ones, and White Wilson's ran down into his lower lip."""
        np, cv2 = tool.np, tool.cv2
        top, height, a, marks = 60, 20, np.full((150, 200, 3), self.SKIN, np.uint8), np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(100, 62, top - 14, top + height + 26, 36), self.oval(100, 50, top, top + height, 24)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(a, marks[84:108], self.DARK)
        cv2.rectangle(a, (70, top + 3), (130, top + 10), self.TOOTH, -1)
        cv2.rectangle(a, (96, top + 8), (110, top + height + 8), self.TOOTH, -1)                    # and this one goes too far down
        a = cv2.GaussianBlur(a, (0, 0), .6).astype(np.float32)
        out = self.layers().lay(a, marks, 'easy2')
        spilt = np.s_[top + height + 4:top + height + 7, 99:108]
        self.assertGreater(a[spilt].mean(), 190)
        np.testing.assert_allclose(out[spilt].mean((0, 1)), self.LIPS, atol=34)
        np.testing.assert_allclose(out[top + height + 14:], a[top + height + 14:], atol=.01)

    def test_nothing_pale_is_left_beside_the_tongue(self):
        """The rest of a side tooth was cut out with it, and a white speck stood at the end of White Wilson's lower teeth."""
        np, cv2 = tool.np, tool.cv2
        crop, marks = {'c': (256, 256), 's': tool.CROP, 'e': 200., 'lip': (256, 300)}, np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(256, 110, 244, 372, 36), self.oval(256, 92, 266, 352, 24)
        a, mouth, parts = np.full((512, 512, 3), self.SKIN, np.uint8), np.zeros((512, 512), np.uint8), np.zeros((512, 512, 3), np.uint8)
        self.fill(a, marks[48:84], self.LIPS)
        self.fill(mouth, marks[84:108], 1)
        parts[:] = self.DARK
        cv2.ellipse(parts, (256, 330), (60, 22), 0, 0, 360, self.TONGUE, -1)
        for x in range(196, 316, 20): cv2.rectangle(parts, (x + 1, 258), (x + 18, 290), self.TOOTH, -1)
        cv2.rectangle(parts, (222, 340), (290, 354), self.TOOTH, -1)
        cv2.rectangle(parts, (214, 318), (224, 330), (118, 114, 108), -1)               # what is left of it
        a = cv2.GaussianBlur(np.where(mouth[..., None] > 0, parts, a), (0, 0), .8)
        with mock.patch.object(tool, 'source', return_value=a), mock.patch.object(tool, 'marks_on', return_value=marks):
            his = tool.Inside(mock.Mock(k=1., g=crop, id=('modern', 'a man', ''), mic=None), 'a man', 0, 0)
        x, y = his.points(np.float32([[219, 324]]))[0].astype(int)
        u, v = his.points(np.float32([[256, 326]]))[0].astype(int)
        self.assertLess(his.tongue[y - 6:y + 7, x - 6:x + 7].mean(), 45)
        self.assertGreater(his.tongue[v - 6:v + 7, u - 6:u + 7].mean(), 60)              # the tongue itself is as light as ever

    def test_the_rows_meet_in_an_s_with_a_line_between_them(self):
        _, _, column, top = self.mouth(13, 'hiss')
        inside = column[top + 2:top + 11]
        line = int(inside.argmin())
        self.assertTrue(0 < line < len(inside) - 1)
        self.assertLess(inside[line], inside[:line].max() - 25)
        self.assertLess(inside[line], inside[line + 1:].max() - 25)

    def test_the_upper_teeth_rest_on_the_lower_lip_in_an_f(self):
        np = tool.np
        _, _, column, top = self.mouth(8, 'bite')
        self.assertGreater(column[top + 3:top + 7].min(), 130)                   # tooth all the way down
        self.assertGreater(column[top + 7:top + 14].min(), 3 * np.mean(self.DARK))        # and nothing dark before the lip but the line where they touch
        _, after, _, _ = self.mouth(8, 'bite')
        for x in (74, 82, 100, 118, 126): self.assertGreater(after[top + 3:top + 12, x - 1:x + 2].mean(-1).min(), 60, x)      # all along, not only in the middle

    def test_between_lips_that_hardly_part_the_teeth_stand_free(self):
        """Where the front teeth touched the lower lip there was a black spot to each side of them."""
        _, _, column, top = self.mouth(9, 'easy1')
        self.assertGreater(column[top + 2:top + 5].max(), 90)
        self.assertLess(column[top + 5:top + 9].min(), .62 * column[top + 2:top + 5].max())

    def test_no_tongue_is_a_shadow(self):
        """White Wilson's was dark brown in his older drawings, and Black Wilson's pink."""
        np, cv2 = tool.np, tool.cv2
        crop, marks = {'c': (256, 256), 's': tool.CROP, 'e': 200., 'lip': (256, 300)}, np.zeros((203, 2), np.float32)
        marks[48:84], marks[84:108] = self.oval(256, 100, 252, 368, 36), self.oval(256, 80, 270, 350, 24)
        light = lambda colour: float(tool.as_lab(np.float32(colour)[None, None])[0, 0, 0])
        for colour, wanted in (((160, 86, 80), light((160, 86, 80))), ((78, 46, 42), tool.TONGUE)):
            with self.subTest(tongue=colour):
                a, mouth, parts = np.full((512, 512, 3), self.SKIN, np.uint8), np.zeros((512, 512), np.uint8), np.zeros((512, 512, 3), np.uint8)
                self.fill(a, marks[48:84], self.LIPS)
                self.fill(mouth, marks[84:108], 1)
                parts[:] = self.DARK
                cv2.ellipse(parts, (256, 335), (52, 30), 0, 0, 360, colour, -1)
                cv2.rectangle(parts, (206, 262), (306, 288), self.TOOTH, -1)
                cv2.rectangle(parts, (216, 334), (296, 352), self.TOOTH, -1)
                a = cv2.GaussianBlur(np.where(mouth[..., None] > 0, parts, a), (0, 0), .8)
                sheet = mock.Mock(k=1., g=crop, id=('modern', 'a man', ''), mic=None)
                with mock.patch.object(tool, 'source', return_value=a), mock.patch.object(tool, 'marks_on', return_value=marks):
                    his = tool.Inside(sheet, 'a man', 0, 0)
                part = tool.as_lab(his.tongue)[int(his.start):int(his.end), his.middle - 60:his.middle + 60, 0]
                self.assertAlmostEqual(np.percentile(part, 97), wanted, delta=5)
                self.assertLess(np.percentile(part, 5), 14)                    # and the dark above it stays dark

    def test_the_rows_meet_in_an_sh_too(self):
        """It had no teeth of its own, and what the painter left there was a dark hole or a smear."""
        _, _, column, top = self.mouth(13, 'hiss_round')
        inside = column[top + 2:top + 11]
        self.assertTrue(0 < int(inside.argmin()) < len(inside) - 1)
        self.assertGreater(inside.max(), 110)

    def test_a_round_mouth_opens_in_a_round(self):
        """The painter leaves the corners of the pucker he started from, and "oh" looked like a slot."""
        np = tool.np
        his, a = self.layers(), np.full((450, 600, 3), self.LIPS, np.float32)
        slot = np.zeros((450, 600), np.uint8)
        tool.cv2.ellipse(slot, (300, 225), (70, 60), 0, 0, 360, 1, -1)
        slot[219:231, 170:430] = 1                                                 # the corners
        a[slot > 0] = self.DARK
        out, rounded = his.pressed(a, slot)
        self.assertFalse(rounded[:, :215].any() or rounded[:, 385:].any())
        self.assertGreater(rounded[225, 240:360].mean(), .95)
        self.assertGreater(out[225, 190].mean(), 1.5 * np.mean(self.DARK))       # lips again, with a crease


if __name__ == '__main__':
    unittest.main()
