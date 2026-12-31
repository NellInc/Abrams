# VANCE living portraits

The four men of the crew in their in-battle popup, and Colonel Wilson behind his desk, speak their recorded lines with
drawn mouths, brows, blinks and gestures. The original game still decides who appears and what is said; its coverage masks,
dialogue boxes and timing are untouched, with one exception Nell decided: Wilson's page waits until he has finished. Reduced
Motion shows the plain paintings again, bit for bit (`vance_enabled = false`).

The rules are those of hand-drawn animation. Twenty-four times a second a portrait shows **whole drawings**: one of the lower
face, from the cheeks to the chin, and at most one of the upper face, brows, eyes and cheekbones together, over a face painted in
one mood (its *plate*). Nothing is warped or cross-faded while the game runs. The mouth is written on an exposure sheet **before
the line plays**, from the sounds in the recording.

| File | Work |
|---|---|
| `godot/scripts/pc_vance_sheet.gd` | plans every mouth drawing of a line |
| `godot/scripts/pc_vance_acting.gd` | decides where in the line the head, the brow and the lids act |
| `godot/scripts/pc_vance_engine.gd` | loads the art, picks the plate, keeps time, adds breath, hull motion and hits |
| `godot/scripts/pc_vance_portrait.gdshaderinc` | lays the drawings on the plate and the crewman in his station |
| `godot/scripts/pc_vance_phonetics.gd` | gives the sounds of words that have no recording |
| `godot/scripts/pc_vance_page.gd` | has the page decode the pictures in the browser edition |
| `godot/data/pc_vance_phones.json` | every sound of all 864 recordings, with its length |
| `godot/data/pc_vance_words.json` | how each word of the captions is said |
| `godot/data/pc_vance_direction.json` | the director's notes: how each line is acted |
| `tools/build_pc_vance_faces.py` | painted the drawings; `chart()` says what each one is |
| `tools/pc_vance_jaws.json` | how far the jaw is moved for each of them, set by measurement |

`pc_portrait_art.gd` shows the crew and `pc_frontend_art.gd` shows Wilson. `pc_audio.gd` tells both how far into the recording the
**listener** is, which is later than what the mixer reports. It also brings Wilson's lines closer together in loudness: they were recorded
14 dB apart, and "I hate communists..." was lost after a shout. Each comes six tenths of the way to the middle (`_wilson_volume_db()`), which
leaves 6 dB between the softest and the loudest, and the acting in. Of the crew's 458 recordings, fifteen lay 4 to 8 dB under the middle
one ("we are out of fuel", "Up!", and on the Calibration Range "Good hit." and "Moving."). Each is played louder (`QUIET_CALLS` in `audio.gd`),
and no other is changed.

## The mouth

Each sound is a pose, struck at the moment the mouth forms it: how far the jaw drops, and whether the lips are spread, at ease or
rounded. The frames in between ease from one pose to the next (`plan()`):

- lips meet on every M, B and P, the lower lip meets the teeth on every F and V, and the teeth meet on every S, however fast the
  speech. Each is held for two frames where there is room;
- the lips part where the burst lies in these recordings: half way through a P, four fifths through a B, at the end of an M;
- a vowel opens as far as it is loud and stressed. The widest mouths are kept for the words he leans on, and the short vowels ("bit",
  "bed", "but") keep the jaw up;
- light sounds (T, D, N, L, K) borrow the jaw and lips of the sounds around them;
- rounding (W, OO, OH, SH) starts early. A W stays round until the voice turns into the vowel, and long enough to be seen. The vowel of
  "took" and "good" is round too, and diphthongs move: "out" opens wide and closes round;
- the teeth stay on the lip through a V that runs into an S or a Z ("yourselves");
- he opens his mouth a moment before he speaks, and shuts it in a pause of a third of a second and at the end. Only a grin grows straight out
  of his last sound: lips that shut for a frame and part again would snap;
- a laugh opens it as well, though no text says it. Wilson laughs in eight lines, before, between or after his sentences. `LAUGHS` in
  `tools/align_vance_phones.py` says after how many words, and the sound says when and which vowel;
- the whole line is settled at once (`_choose()`). Of all the ways to go through the poses in order, it takes the one that costs least.
  A pose shown away from its time costs something, one left out more, and lips that never meet or a mouth that springs open for a single
  frame the most. So where sounds come faster than film frames each still gets its own, a little early or late. The first four sounds of
  "We've been hit" take a sixth of a second, and that is four frames: round lips, spread lips, teeth on the lip, lips shut. Where the
  frames fall badly the W keeps the frame of the "ee", which is the shortest;
- each picture leads its sound by a fifth of a film frame, and `_heard_position()` in `pc_audio.gd` counts the time until the screen shows it.

Playback only looks up the position in the recording. The mouth therefore cannot lag, chatter or drift, a line always looks the
same, and it stops when the voice stops.

**Said, not spelled.** The recordings carry sounds, not letters: "zero four eight" is `Z IH R OW F AO R EY T`, whatever its
spelling. A caption that has no recording is spoken at reading pace as the game types it, and what has been shown is never
changed. Its words are looked up in `pc_vance_words.json`: 738 words, said as these actors say them wherever they said the word in
a recording, and as the CMU Pronouncing Dictionary has it elsewhere. Only a word in neither is sounded out from its letters.

**The same report in other words.** Many calls of the crew have several takes since 27 December 2026 ("Keep inside our sector." for "We cannot
leave the assigned area"). Each take brings its own text, loudness and sounds from the lists in `godot/assets/audio`, so the mouth says what is heard and not the
line on file. The director's note still gives its mood; which words he leans on is found anew, unless he says the noted ones (`_quotes()`).

## The face

A face in a mood has 44 drawings of its mouth, 45 where he smiles, and up to 25 of its brows and eyes. All were painted offline by
moving a few key points of that face, so the parts move together as they do on a man:

- **The jaw opens the mouth.** The chin goes down in step with the lips, to 17 hundredths of the distance between his eyes at the
  widest (`seated()`). `build` stops if a step parts the lips and leaves the chin behind.
- **Even steps.** Each mouth (at ease, spread, half round, round) opens in nine steps, and all nine come from one drawing: the same
  lips, only further apart. The lips of every man part by the same steps, measured on the drawings, so that none springs open between
  one frame and the next. F, S, SH and the grin have drawings of their own, and there too the lips part alike on every man.
- **Teeth and tongue do not move with the lips.** They lie behind them, the same ones in every open mouth of a man. The upper teeth hang
  from the upper lip, the lower ones stand on the lower lip, the tongue lies behind those, and as the jaw goes down only more of it
  shows (`Inside`). Every tooth is drawn by itself, in its natural width: round from side to side, with a fine line to the next. The rows go on
  into the corners in the shade of the cheeks, and each ends in one gentle arc. In an S, an SH or an "ee" the two rows meet, with a fine
  line between them. In an F or a V the upper teeth rest on the lower lip all along.
- **Cheeks.** They draw in on a round mouth and lift in a smile.
- **A smile reaches the eyes.** `beam` raises the cheeks and narrows the eyes; `squint` is the lighter one that a loud "ee" brings
  and that leads into and out of a smile. A man who is pleased goes on smiling, eyes and all, when he has said it; a delighted one
  shows his teeth. A laugh is in his eyes a tenth of a second before it is heard, and where it follows his last word the grin waits for it.
- **Every look has its own blink**: lids are drawn half shut and shut for each, so a raised brow stays raised through one.

White and Black Wilson are drawn from the same starting drawings, moved the same way, and open by the same steps, with teeth and
tongue in the same light, and the tests hold them to it. Only their painted smiles start from different drawings: what is clean on the one is
smudged or grey-lipped on the other.

## The acting

An accent winds up a little the other way, lands on the stressed vowel of a word that matters, and settles slowly. There is
at most about one a second, because stillness makes them read. `WHO` gives each man his own weight: the gunner and loader are quick,
the driver tilts, the commander is spare, Wilson is slow and heavy. Brows lead the head by 0.1 s. A new plate comes in behind a
blink. The commander's glasses are black, so he never blinks; the driver's eyes show faintly through his, and he does.

`pc_vance_direction.json` holds 295 notes. Each names the feeling, the words leaned on, the manner (`nod`, `lift`, `tilt`,
`lean`, `still`), the brow, and turns of feeling within a line ("Even though ... **Good** job Soldier!"). Words are written as
`number:word`, counted from 0. The 360 bearing calls share one note and Wilson's two voices share theirs. A line without a note
leans on its loudest words. Where a note is silent about the upper face, small answers to the voice fill in: a brow ticks on an accent,
lids tighten on a broad "ee", eyes widen on a shout.

In the tank a crewman also sways with the suspension above 2 mph, and takes one heavy jolt from a hit or his own gun. Limits
kept by the test, in portrait units: a crewman's shift and roll together reach at least 0.0018 and at most 0.06 in a spoken line,
and stay under 0.0045 parked and silent; Wilson never moves more than 0.0014 between two film frames.

## In the running game

**Wilson's voice.** The crew speak when the original asks for their words. Nobody asks for Wilson's, so the portrait reads his
page: `set_office_dialogue()` recognises the original's letters, `_wilson_visible_dialogue()` puts the lines in reading order,
and `pc_audio.gd` plays the recording of exactly those words. The page appears complete and the voice starts with it. It ends with
the page, and when the game is muted (fast forward, the cover, an unfocused window if that option is on). The original reports its
own sound as off on every frame outside a battle; that is not meant for him.

**His page waits for him** (Nell, 26 December 2026). The original turns his pages by itself, N to N+1 seconds after they appear; N is
in `BRIEF.EXE` and `END.EXE`. On 78 of his 199 speaking pages that came before his last word, and on 98 with the Black Wilson's slower
voice. `_page_waits()` in `pc_bridge_viewer.gd` now asks for no further frame just before the page's time is up, until he has
finished; the original itself is not changed. Any key turns the page at once, as ever. Where his voice is off or no recording plays,
the original's own time stands, and no recording holds the game longer than it lasts. The page's time stands in the note of its line (`page`).

**From behind his hands** (Nell, 26 December 2026). On 25 pages of the debriefings and one of the briefings he hides his face. He now
says those lines too ("What the hell were you doing out there?"), and his hands muffle him (`hands_bus`, a low-pass at 1800 Hz).

**Two clocks.** The original hands over sixty frames a second, and each one builds the office anew. The drawings change
twenty-four times a second. A frame that brings nothing new must leave every value of the shader as it was, or a drawing goes out
until its next change.

**Menus.** A menu, or another window in front, stops neither the original nor its voices, so the portraits go on as well. The
original's own pause stops both, and then the picture holds.

All three were wrong until 25 December 2026, and only playing the real game showed it. His lines were read from the bottom up, so a
page of two or more lines matched no recording, and the silent frames stopped the others after 0.02 to 0.04 s: he had never been
heard on any of his 199 speaking pages. His arm flickered on the way from one pose to the next. Behind a menu a mouth stood open
while the voice went on.

**Played through on 31 December 2026**, in the original with ordinary keys: a briefing with each Wilson, a battle and its debriefing.
Every picture drawn while a man spoke was written down, 3,257 of them. All showed the mouth planned for that instant of the voice, but
for 48 with Wilson's hands still before it, and 15 within 4 ms of a change of drawing. Ten pages were left alone: nine had to wait, 0.7 to 5.7 s,
and each went 0.6 to 2.0 s after his last word. A key took a page away after 49 and 113 ms. In the battle the loader came up by himself,
"We've been hit! Bearing 043". The original called none of the other three men in these runs, and none of the debriefing pages was one
on which Wilson hides his face; those are seen in the window check only.

## The art

Two sets, both local only: `local-art/pc-vance-v1` (inked; Genesis Upscaled) and `local-art/pc-vance-modern-v1` (painted; Modern
and Tactical, the default view). Per portrait: plates for the moods, a map (red depth, green face, alpha figure), and for the crew
their station. Wilson adds 8 x 9 arm drawings for the way between two poses, two frames each, and seven full pictures of his hands
going to his face, two frames each on the way up and one on the way down, so that his mouth is free when he speaks.

The drawings of a face in a mood are one sheet, `faces/<portrait>_<mood>.webp`. `faces.json` lists them: where a drawing lies on its
plate, the checksums of sheet and plate, whether his eyes show, how far the lips are apart and the chin is down in every drawing, and the
painter's own record (its code, its weights and their checksums). 22 sheets for the painted set and 40 for the inked one, 20 MB and 43 MB. A sheet
takes about 20 MB on the graphics card for a crewman and 30 for Wilson; ten are kept.

How `tools/build_pc_vance_faces.py` made them:

1. `starts()` names, for each mouth, the older drawing to start from: one whose lips stay clean on that face from nearly shut to wide
   open. `chart()` adds the key points to move. Shut lips are only pressed a little, because more turns their corners down and makes him look
   sulky on every M. The commander and White Wilson are painted with a lower lip like a pale line, and on an M it was gone, between two
   sounds that show it. They shut the half-round lips of the sound beside it instead, a little wider and with the lower one forward, and so
   does Black Wilson on three inked faces (`thin()`). Those lips made a pout of a smile, so a smiling man shuts his own and pushes the lower
   one further forward. Only the lips of the older drawing are laid on the plate (`begin()`). Its flat chin and its moustache used to
   come with it: the light on his chin went on and off as he spoke, and the laughing Wilson grew a second moustache. Where the older mouth is
   narrower than his own, the corners of his smile are painted over with the tones and the brushwork of the skin around them
   (`beside()`, `brushwork()`). They stayed beside every S as two dark dots.
2. LivePortrait, a painter model, moves those points on the face and paints it again.
3. `level` measures how far the lips of each painting are apart and sets the jaws in `pc_vance_jaws.json` anew, until every man opens
   by the same steps.
4. `build` finishes each painting and packs the sheet. It sets the chin, and carries the plate's own brushwork back along the way the
   paint moved, so that paint stays paint and ink stays ink. Below the lower lip it lays the plate's own paint again, the shadow under
   the lip and the light on the chin, pressed together between the lowered lip and the lowered chin (`below()`). That fades out past the
   corners of the mouth, where bare skin began in a ledge under the stubble. It stops if a step is skipped, an S is shut, an M has
   no lower lip or a chin does not follow.
5. Behind the lips it lays the teeth and the tongue (`Inside`). The painter stretches teeth into a white slab as the jaw goes down, or loses them,
   and no older drawing has a whole row that stays whole in another mouth. So the teeth are drawn one by one (`crowns()`, `TEETH`). One older drawing
   of the man, which shows both rows and the tongue, gives the tongue itself and says where the rows lie. The driver has the gunner's, because
   the microphone hides half of his own.
   `between()` finds the opening: from the landmark model's line, and where that runs through the teeth, from the paint. A narrow one is then
   drawn as two lips leave it, between two smooth lines that meet in the corners, and in a wide one the lower lip is a smooth line
   (`lipped()`). Without that the teeth of an S on Black Wilson's dark lips ended like a cut block, and a light on the lip became a tooth. A round
   one is made round (`pressed()`), and the smallest ones, which keep the painter's inside, get the same warm dark (`warmed()`): it was
   black on one man and nearly green on another. What the painter left of its own teeth beside the opening is painted over with the lips (`covered()`).
6. The older drawings were painted in many lights, and a man's lips went redder with every "oo". `evened()` brings each near his usual colour.

**A man keeps his colour.** The painted Black Wilson's stern and proud faces had been through a contrast filter. His cheeks went a quarter
darker and his jaw a third, in a single frame, whenever his mood turned; every other man's cheeks stay within 4%. `build` reads the
filter off against his neutral plate, colour by colour, and takes it away from the plate and from every drawing (`FILTERED`, `filter_on()`,
`unfiltered()`). What is black on the neutral plate stays as black, and the inside of his mouth, which was never under the filter, is left
alone. The filtered paintings are kept in `paintings/`, because the mouths are painted from them. A test holds the skin of every face, in every
mood and both sets, within a tenth of its neutral tone.

In that stern painting his lips are as dark as the gap between them, and the painter smeared the two together. So it is painted with the lips
of his neutral face, which take the painting's tone. His painted smile had knitted brows, which made it a threat; it wears the relaxed brow of
the inked set (`CALM`). Some older mouths of the painted Wilsons have a tuft of moustache on the right
corner of the lips, so that corner is the left one, mirrored (`HANGING`). The inked driver's mood plates show his microphone twice, a little
apart. The second one is painted over with the brushwork of the skin beside it (`TWICE`, `repainted()`).

The older drawings are the atlases of 16 x 16 mouths in `atlases/*_comic_atlas.png`. They are no longer shown or shipped, but they are
what the painter starts from, and where the tongues come from. They were made with `tools/generate_comic_visemes.py`,
`generate_anime_inbetweens.py`, `generate_crew_acting_cels.py`, `generate_v22_subtle_frames.py`, `generate_wilson_arm_frames.py`,
`build_comic_atlases.py` and `build_pc_vance_assets.py`. Folders ending in `_raw`, and `neural/`, are authoring intermediates and
are not shipped.

What the plates lack is made good at run time:

- **One face for the painted Wilson.** Most of his other poses were painted with glowing lip corners, an open mouth or no smile.
  Every pose wears the first pose's face and drawings, placed by `HEADS`.
- **Holes in the face masks.** A mask leaves out glasses and microphones, which are dark. It had left out nostrils, brow ends and
  the line of a nose as well, and there specks of the neutral picture showed in every mood. `_close_holes()` fills each gap that
  does not reach past the edge of the face, as glasses and microphones do.
- **Noses of the inked crew.** Their mood plates have those specks painted in, beside a nose of their own, so a second line ran
  round the nostrils. Each man keeps his whole neutral nose in every mood (`NOSES`). The driver stays neutral along his
  glasses, headset and microphone too, which were painted a little elsewhere (`STRAY_EDGES`).
- **A mark beside the painted commander's smile.** `_mend()` paints skin over pale hairs and an orange spark there (`MENDS`).
- **The cut-out.** The blue the crew were painted on is removed between the driver's cables, under the loader's jaw and at the
  outline. The shadow behind a man is one soft one; it used to be two hard copies of his outline.

Pictures load ahead of time on a worker thread (`prepare()`), one set at a time, handing the graphics card at most one picture a frame.

**In the browser** there is no worker thread. `pc_vance_page.gd` hands each picture to the page's own `ImageDecoder`, a slice of a few
milliseconds a frame, and gets the same picture back, to within one step of brightness as it is laid on. The face masks are decoded by the game, because
their values must stay exact, and so is everything where a browser lacks the decoder: one picture a call, with a rest after it. Wilson's voice
is a smaller copy there, Ogg Vorbis at 20 MB instead of 113 (`local-audio/pc-wilson-voices-web-v1`, made and compared line by line by
`tools/build_wilson_web_voices.py`; run it again when a line is recorded again). It plays as a stream. The rest of the browser's sounds play as
browser "samples", and no bus effect reaches those, so nothing would muffle him behind his hands.

## A face is painted again

A sheet belongs to its plate: change the plate and its drawings must be painted again.

```sh
python3 -m tools.build_pc_vance_faces list --work WORK                    # what is wanted
python3 -m tools.build_pc_vance_faces paint --work WORK --models MODELS   # needs torch and onnxruntime; about five drawings a second on a T4 graphics card with three painters side by side, one in five seconds on a processor
python3 -m tools.build_pc_vance_faces level --work WORK --models MODELS   # sets the jaws; then paint again until nothing changes
python3 -m tools.build_pc_vance_faces build --work WORK --models MODELS --out OUT
```

`MODELS` and the licences are described at the top of the tool. A painting is kept under the hash of what was asked for, so a change to the
chart repaints only what it changes.

## A line is recorded again

`tests/test_align_vance_phones.py` fails while a clip and its timings differ, or while a word of a caption is missing from the word list. Then:

```sh
python3 -m tools.align_vance_phones jobs --out jobs.json                        # needs CMUdict
python3 -m tools.align_vance_phones align --jobs jobs.json --out phones.jsonl   # needs torch and transformers
python3 -m tools.align_vance_phones merge --jobs jobs.json --phones phones.jsonl
python3 -m tools.align_vance_phones words                                       # how the captions are said
```

The timings come from Charsiu (`charsiu/en_w2v2_fc_10ms`, MIT licence), pinned by revision, choosing among the allowed
pronunciations every 10 ms. It hears a W until the vowel after it stands, and by then the lips have long parted: the mouth stayed round up to
0.12 s into Wilson's "what", "one" and "work". So `merge` ends every W where the sound has turned half way into the vowel (`turns()`). Its other
boundaries were compared with pictures of the sound and hold to within a film frame. `tools/align_vance_words.py` still makes `speech_timings.json`: the texts, durations and loudness.

## Evidence

Two versions on all 864 recordings: the one from before 25 December, which Nell still preferred in some ways, and this one. A landmark model that
knows nothing of either measured the drawings each of them shows, a hundred times a second.

| | earlier | now |
|---|---|---|
| the mouth opens with the voice (correlation, at the best shift) | 0.48 | 0.59 |
| the picture against the voice | 40 ms behind | 10 ms behind |
| lips meet on M, B and P | 37.0% | 99.8% |
| mouth shut in pauses over a third of a second | 77.4% | 100% |
| how far the lips part on a stressed vowel, in hundredths of the distance between his eyes | 16 | 24 |
| how far the chin travels, in the same measure | 0 | 19 |
| lines in which the mouth springs open for a single frame | 7.6% | 0.6% |
| drawings a second while he speaks | 8.2 | 13.5 |

- The mouth opens with the voice better than before in 75% of the lines. By man: the crew 0.55 before and 0.66 now, White Wilson 0.41 and 0.53,
  Black Wilson 0.40 and 0.53. The two Wilsons are now each other's equal.
- **Every sound gets its drawing.** Of all M, B, P, F, V and W in the recordings none is left out. In the middle of the sound the lips are shut on
  99% of the M and P and on 97% of the B, and the teeth are on the lip on every F but one and on 90% of the V. Most of the others are the "v" and
  "b" of "We've been", which last 20 to 40 ms: they are shown up to a frame early or late. All 1,000 W are round in the frame that shows their middle.
- **Lips part at the burst.** Measured in 3,553 recorded sounds: in the middle case they open after 58% of a P, 79% of a B, 87% of an M, 92% of an F
  and 95% of a V. The plan keeps the lips together for 55% of a P, 80% of a B and 94% of an M, and the teeth on the lip to the end of an F or V.
- **An M keeps its lower lip.** On the 26 faces that got a new M it was 0.04 to 0.13 of the distance between the eyes high, in the middle, and is
  0.08 to 0.18 now: higher on every one, by a tenth at least. The other faces have 0.10 to 0.16. The lips are as shut as before.
- **After a W** the mouth passes half open when the voice does: 3 ms before it in the middle case for White Wilson, together with it for Black Wilson,
  10 ms before it for the crew. As Charsiu timed them it came 27 and 28 ms late for the Wilsons, and 60 ms or more in every sixth W; that is one in fifty now.
- **Flashes.** In 5 of the 864 lines the lips part or close for a single frame, on a short vowel between two sounds that need them shut or round.
  It was 66 lines before.
- **Blind comparisons.** Five times a fresh Claude (Opus) saw the same moments of both versions, one above the other, without knowing which was which:

| Round | Strips | The new one fits the sounds better | The new one is drawn better | The earlier one is drawn better |
|---|---|---|---|---|
| 1 | 24 | 24 | 22 | 0 |
| 2 | 24 | 24 | 17 | 7 |
| 3 | 29 | 29 | 25 | 3 |
| 4 | 29 | 29 | 24 | 4 |
| 5 | 28 | 28 | 28 | 0 |

  Rounds 2, 3 and 4 sent the drawings back: for teeth like one white slab or smeared into the lip, for a notch in a lip, for a seam beside a round
  mouth. In round 5 none of that was named any more. It named a W that was not round, which is mended since, and a soft shadow under two microphones.

- **The films** in `artifacts/vance-portraits-20261231/` show fifteen lines, cut at 24 pictures a second, and were measured in the finished files. From
  the first sound of a line to the last the mouth follows the voice with a correlation of 0.50, against 0.32 in the earlier version, and is within
  10 ms of it. In three of the thirteen lines with a mouth in view the earlier one follows the loudness a little more closely (both "What are you...
  an idiot?" and Black Wilson's "Your career is over").

- **The browser edition** was measured in Chromium, hidden, with the game's own scripts. The game's idea of what is heard ran 13 ms ahead of the
  sound that left the page, steadily in four lines, and a picture is on the screen about 17 ms after it is computed, so mouth and voice meet. Behind his
  hands his voice loses 21 dB above 4 kHz. Loading a crewman, two moods of his, Wilson's first pose, his neutral drawings and his arm took 2.6 s in 158 steps:
  6 ms in the middle case and 30 ms at most, where a single picture used to hold the page for up to 290 ms. Without the page's decoder the longest was 118 ms.

Limits:

- Nobody has listened to a whole campaign yet. That Wilson says the right words on the right page was checked for every page from the
  recordings' texts, and by playing one briefing.
- The whole browser edition has been seen starting to its cover with all of this in it. His briefing and a battle have not been seen there yet: what is
  measured above comes from the real engine, his voice and the packs in a small page.
- Breaths between his sentences leave his mouth shut. The loudest is less than a fifth as loud as his speech.
- In the crew's call "moving" the mouth shuts 40 ms early, while the word dies away.
- The driver rests with his lips a little apart when he is alarmed, because that is how his plate is painted.
- The landmark model cannot read lips on the filtered painting of Black Wilson's stern face, so those mouths open by the measurements of his neutral one.
- The crew's other takes were timed elsewhere, and their W ends as Charsiu hears it: 10 ms late in the middle case, a film frame at the most in 95 of 100.
- The drawings were chosen and checked by eye, at the size they have on screen and larger, by Claude and not by an animator.

## Verification

```sh
./tools/godot.sh --headless --quit-after 300 --script res://tests/test_pc_vance_portraits.gd
./tools/godot.sh --script res://tests/test_pc_vance_portraits.gd -- --native --output artifacts/<new folder>
python3 -m unittest tests.test_align_vance_phones tests.test_build_pc_vance_faces -v
```

Working if: the first prints `0 errors` for both sets of drawings, the second does the same and leaves its pictures in the folder, and the third passes with nothing
skipped. The Python tests of the drawings need OpenCV and numpy.
