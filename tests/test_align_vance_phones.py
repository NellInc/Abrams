"""The phone timings behind the portraits' mouths and acting: the tool that makes them, and the tables in the repository."""
import contextlib
import hashlib
import io
import json
import tempfile
import unittest
import wave
from pathlib import Path
from unittest import mock

from tests._inputs import requires
from tools import align_vance_phones as tool

try:
    import numpy as np
except ImportError:
    np = None

ROOT = Path(__file__).resolve().parents[1]
LINES = 'local-art/pc-vance-v1/speech_timings.json'
CMU = {'got': ['G AA1 T'], 'you': ['Y UW1'], 'just': ['JH AH1 S T'], 'the': ['DH AH0'], 'base': ['B EY1 S']}


class WordTests(unittest.TestCase):
    def test_printed_words_become_spoken_words_that_keep_their_place(self):
        self.assertEqual(tool.tokens("A T-80 at 113, don’t stop - 05!"), [
            ['A', 0], ['T', 1], ['eighty', 1], ['at', 2], ['one', 3], ['one', 3], ['three', 3],
            ["don't", 4], ['stop', 5], ['zero', 7], ['five', 7]])

    def test_initials_plurals_and_possessives(self):
        self.assertEqual(tool.ways('FSTs', {}), ['EH1 F EH1 S T IY1 Z'])
        self.assertEqual(tool.ways("base's", CMU), ['B EY1 S IH0 Z'])
        self.assertEqual([tool.plural(p) for p in ('K AE1 T', 'D AO1 G', 'M AE1 CH')], ['K AE1 T S', 'D AO1 G Z', 'M AE1 CH IH0 Z'])

    def test_words_may_run_together_as_they_do_in_speech(self):
        got, you = tool.slots_for(['got', 'you'], CMU)
        self.assertIn('G AA1 CH', got)
        self.assertIn('UW1', you)
        self.assertIn('JH AH1 S', tool.slots_for(['just', 'the'], CMU)[0])
        self.assertEqual(tool.slots_for(['just'], CMU), [['JH AH1 S T']])

    def test_a_laugh_is_heard_between_the_words(self):
        with mock.patch.dict(tool.LAUGHS, {'a': [0, 2, 2, 3]}):
            self.assertEqual(tool.said_words('a', 'Well...good work!'), [
                ['ha', -1], ['Well', 0], ['good', 0], ['ha', -1], ['ha', -1], ['work', 1], ['ha', -1]])
        self.assertEqual(tool.said_words('b', 'Well...good work!'), [['Well', 0], ['good', 0], ['work', 1]])

    def test_a_word_nobody_can_say_stops_the_run(self):
        with self.assertRaisesRegex(SystemExit, 'zzyzx'):
            tool.slots_for(['zzyzx'], CMU)


class TimingTests(unittest.TestCase):
    SEGS = [['SIL', 0, 6, -1], ['B', 6, 10, 0], ['AH1', 10, 20, 0], ['M', 20, 25, 0], ['T', 25, 32, 1], ['SIL', 32, 40, -1]]
    WORDS = [['bum', 0], ['t', 0]]

    @unittest.skipUnless(np, 'needs numpy')
    def test_alignment_finds_the_pronunciation_and_its_boundaries(self):
        vocab = {'[SIL]': 0, 'B': 1, 'AH': 2, 'M': 3, 'UW': 4}
        logp, loud, at = np.full((30, 5), -6.0), np.full(30, 0.5), 0
        for phone, frames in (('[SIL]', 6), ('B', 4), ('AH', 10), ('M', 5), ('[SIL]', 5)):
            logp[at:at + frames, vocab[phone]] = -0.1
            if phone == '[SIL]':
                loud[at:at + frames] = 0.0
            at += frames
        found = tool.align_one(logp, loud, [['B UW1 M', 'B AH1 M']], vocab)
        self.assertEqual(found['segs'], self.SEGS[:4] + [['SIL', 25, 30, -1]])

    def test_a_consonant_held_into_silence_ends_with_its_sound(self):
        loud = [0.5] * 29 + [0.0] * 11
        trimmed = tool.trim(self.SEGS, loud)
        self.assertEqual(trimmed[4:], [['T', 25, 29, 1], ['SIL', 29, 40, -1]])
        self.assertEqual(trimmed[:4], self.SEGS[:4])

    @unittest.skipUnless(np, 'needs numpy')
    def test_a_w_ends_where_the_sound_turns_into_the_vowel(self):
        t = np.arange(tool.RATE // 2) / tool.RATE
        parted = np.clip((t - 0.16) / 0.08, 0, 1)                             # the lips part from 0.16 to 0.24 s
        tones = ((300 + 400 * parted, 1.0), (650 + 550 * parted, 0.3 + 0.4 * parted), (2300 + 200 * parted, 0.05 + 0.2 * parted))
        sound = sum(np.sin(2 * np.pi * 110 * k * t) * sum(g / (1 + ((110 * k - f) / 80) ** 2) for f, g in tones) for k in range(1, 40))
        voice = 0.1 * sound * (t > 0.06)
        heard = [['SIL', 0, 4, -1], ['W', 4, 28, 0], ['AH1', 28, 46, 0], ['N', 46, 50, 0]]
        ended = tool.part_lips(heard, voice)
        self.assertAlmostEqual(ended[1][2], 20, delta=2)
        self.assertEqual(ended, [heard[0], ['W', 4, ended[1][2], 0], ['AH1', ended[1][2], 46, 0], heard[3]])
        self.assertEqual(heard[1][2], 28)
        early = [heard[0], ['W', 4, 16, 0], ['AH1', 16, 46, 0], heard[3]]
        self.assertEqual(tool.part_lips(early, voice), early)                 # never later than it was heard
        other = [heard[0], ['R', 4, 28, 0], *heard[2:]]
        self.assertEqual(tool.part_lips(other, voice), other)

    def test_faults_are_named(self):
        self.assertEqual(tool.problems(self.SEGS, self.WORDS, 40), [])
        self.assertEqual(tool.problems(self.SEGS, self.WORDS, 50), ['ends at frame 40 of 50'])
        self.assertEqual(tool.problems(self.SEGS, self.WORDS[:1], 40), ['2 words timed of 1'])
        self.assertIn('gap or overlap at frame 10', tool.problems(self.SEGS[:2] + self.SEGS[3:], self.WORDS, 40))
        self.assertIn('unknown phone QQ', tool.problems([['QQ', 0, 40, 0]], self.WORDS[:1], 40))

    def test_a_track_numbers_printed_words_and_not_spoken_ones(self):
        self.assertEqual(tool.encode(self.SEGS, self.WORDS), '-:6 0|B:4 AH1:10 M:5 T:7 -:8')
        self.assertEqual(tool.encode(self.SEGS, [['bum', 0], ['t', 1]]), '-:6 0|B:4 AH1:10 M:5 1|T:7 -:8')


class TableTests(unittest.TestCase):
    """The mouths follow these tables, so they must belong to the recordings and the words that are in use."""

    @classmethod
    def setUpClass(cls):
        cls.cues = json.loads(tool.OUTPUT.read_text(encoding='utf-8'))['cues']

    def check_recordings(self, cues):
        for cue in cues:
            with self.subTest(cue=cue):
                raw, entry = tool.wav_for(cue).read_bytes(), self.cues[cue]
                self.assertEqual(hashlib.sha256(raw).hexdigest()[:16], entry['wav'], 'recorded again: run tools/align_vance_phones.py')
                with wave.open(str(tool.wav_for(cue)), 'rb') as clip:
                    frames = clip.getnframes() * 100 / clip.getframerate()
                parts = [part.split('|')[-1].split(':') for part in entry['phones'].split()]
                self.assertAlmostEqual(sum(int(length) for _, length in parts), frames, delta=1.01)
                self.assertLessEqual({phone.rstrip('012') for phone, _ in parts}, tool.PHONES | {'-'})
                self.assertGreater(min(int(length) for _, length in parts), 0)

    def test_crew_tracks_fit_their_recordings(self):
        crew = [cue for cue in self.cues if not cue.startswith(('wilson_classic_', 'wilson_ega_'))]
        self.assertEqual(len(crew), 458)
        self.check_recordings(crew)

    @requires('local-audio/pc-wilson-voices-v1')
    def test_wilson_tracks_fit_their_recordings(self):
        wilson = [cue for cue in self.cues if cue.startswith(('wilson_classic_', 'wilson_ega_'))]
        self.assertEqual(len(wilson), 406)
        self.check_recordings(wilson)

    @unittest.skipUnless(np, 'needs numpy')
    @requires('local-audio/pc-wilson-voices-v1')
    def test_lips_leave_a_w_with_the_voice(self):
        """The classifier hears a W until the vowel stands: the mouth stayed round up to 0.12 s into "what", "one" and "work"."""
        late = []
        for cue in list(self.cues)[::4]:
            segs, at = [], 0
            for part in self.cues[cue]['phones'].split():
                phone, length = part.split('|')[-1].split(':')
                segs.append(['SIL' if phone == '-' else phone, at, at + int(length), 0])
                at += int(length)
            pcm = tool.read_pcm(tool.wav_for(cue))
            late += [(old[2] - new[2], cue) for old, new in zip(segs, tool.part_lips(segs, pcm)) if old[0] == 'W']
        self.assertGreater(len(late), 200)
        self.assertLessEqual(sum(frames > 3 for frames, _ in late), 0.02 * len(late), sorted(late)[-5:])

    @unittest.skipUnless(np, 'needs numpy')
    @requires('local-audio/pc-wilson-voices-v1')
    def test_nobody_laughs_with_his_mouth_shut(self):
        """A laugh between two sentences stands in no text, so it was timed as silence. The quietest of them is a quarter as loud as speech, a breath
        less than a fifth. Only one other sound is as loud: the B of "butt", which White Wilson holds behind shut lips."""
        unseen = []
        for cue, entry in self.cues.items():
            pcm, at = tool.read_pcm(tool.wav_for(cue)), 0
            level = tool.loudness(pcm, len(pcm) // tool.HOP)
            for part in entry['phones'].split():
                phone, length = part.split('|')[-1].split(':')
                inside = level[at:at + int(length)][4:-3]       # a sound rings on after its end, and the next one leads in
                if phone == '-' and any(min(inside[i:i + 5]) > 0.21 for i in range(len(inside) - 4)):
                    unseen.append((cue, at / 100))
                at += int(length)
        self.assertEqual([cue for cue, _ in unseen], ['wilson_classic_084'], unseen)

    @requires(LINES)
    def test_every_line_is_timed_word_for_word(self):
        lines = json.loads((ROOT / LINES).read_text(encoding='utf-8'))['cues']
        self.assertEqual(set(lines), set(self.cues))
        for cue, line in lines.items():
            with self.subTest(cue=cue):
                places = [at for _, at in tool.said_words(cue, line['text'])]
                printed = [at for i, at in enumerate(places) if not i or at != places[i - 1]]
                timed = [int(part.split('|')[0]) for part in self.cues[cue]['phones'].split() if '|' in part]
                self.assertEqual(timed, printed)

    @requires(LINES)
    def test_director_notes_quote_the_line_they_belong_to(self):
        notes = json.loads((ROOT / 'godot/data/pc_vance_direction.json').read_text(encoding='utf-8'))['lines']
        lines = json.loads((ROOT / LINES).read_text(encoding='utf-8'))['cues']
        used = set()
        for cue, line in lines.items():
            name = 'wilson_' + cue.split('_')[2] if cue.startswith(('wilson_classic_', 'wilson_ega_')) else cue
            if name not in notes:
                name = next((n for n in notes if n.endswith('*') and cue.startswith(n[:-1])), None)
            if name is None:
                continue
            used.add(name)
            printed, note = line['text'].split(' '), notes[name]
            places = note['key'] + note.get('blink_after', []) + [turn['word'] for turn in note.get('turns', [])]
            for place in places + ([note['brow_word']] if 'brow_word' in note else []):
                at, word = place.split(':', 1)
                with self.subTest(cue=cue, place=place):
                    said = printed[int(at)]
                    # The bearing calls share one note, whose digits stand for any others.
                    self.assertTrue(said == word or (name.endswith('*') and {said, word} <= set(tool.ONES)), said)
        self.assertEqual(used, set(notes))


class WordListTests(unittest.TestCase):
    """What the mouth does with a caption nobody recorded: words as they are said, not as they are spelled."""

    @classmethod
    def setUpClass(cls):
        cls.table = json.loads(tool.WORDS.read_text(encoding='utf-8'))

    def test_words_that_are_not_said_as_they_are_spelled(self):
        said = self.table['words']
        for word, phones in {'one': 'W AH1 N', 'enough': 'IH0 N AH1 F', 'know': 'N OW1', 'could': 'K UH1 D', 'colonel': 'K ER1 N AH0 L',
                             'sabot': 'S EY1 B OW0', 'bomb': 'B AA1 M', 'eight': 'EY1 T', 'hind': 'HH AY1 N D'}.items():
            with self.subTest(word=word):
                self.assertEqual(said[word], phones)
        self.assertLessEqual({p.rstrip('012') for phones in said.values() for p in phones.split()}, tool.PHONES)
        self.assertLessEqual(set(self.table['light']), set(said))
        self.assertTrue(all(0.02 < seconds < 0.4 for seconds in self.table['seconds'].values()))

    @requires(LINES)
    def test_every_word_ever_recorded_is_listed(self):
        lines = json.loads((ROOT / LINES).read_text(encoding='utf-8'))['cues'].values()
        self.assertEqual({w.lower() for line in lines for w, _ in tool.tokens(line['text'])} - set(self.table['words']), set())

    @requires(LINES)
    @unittest.skipUnless(tool.CMUDICT.is_file(), 'needs the CMU Pronouncing Dictionary')
    def test_the_list_is_the_one_the_tool_writes(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            made = Path(folder) / 'words.json'
            self.assertEqual(tool.main(['words', '--output', str(made)]), 0)
            self.assertEqual(made.read_text(encoding='utf-8'), tool.WORDS.read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
