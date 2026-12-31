extends RefCounted
## VANCE acting score: what the head, brow and eyelids do during one spoken line, worked out once from the same word
## timings as the mouth.
##
## An accent winds up a little the other way, lands on the stressed vowel of a word that matters, and settles slowly.
## There are few of them, at most about one a second, because stillness is what makes them read. Which words matter comes
## from the director's notes (data/pc_vance_direction.json); a line without notes leans on its loudest content words.
## pose() and look_at() depend only on the audio position, so an accent cannot arrive late.

## The drawings of the upper face, numbered alike on every man (tools/build_pc_vance_faces.py). 0 is the plate's own look.
const LOOKS := ["", "half", "shut", "lift", "raise", "raise half", "raise shut", "press", "knit", "knit half", "knit shut", "doubt", "doubt half",
	"doubt shut", "squint", "squint half", "squint shut", "beam", "beam half", "beam shut", "wide", "wide half", "wide shut", "left", "right"]
const PASSING := {"raise": "lift", "doubt": "lift", "wide": "lift", "knit": "press", "beam": "squint"}   # a strong look -> a lighter one on the way to it
const LIDS_OF := {"lift": "raise", "press": "knit", "left": "", "right": ""}   # looks that blink with the lids of another
const LOOK_SPACING := 0.30
const SMILES := ["proud", "happy", "excited", "warm", "relieved"]
const FROWNS := ["stern", "angry", "frustrated"]

enum { NOD, LIFT, TILT, LEAN }
const MANNERS := {"nod": NOD, "lift": LIFT, "tilt": TILT, "lean": LEAN}

const DIGITS := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
const PHRASE_GAP := 0.22
const KEY_STRENGTH := [1.0, 0.78, 0.64, 0.54, 0.48]
const BEAT_SPACING := 0.45
const BLINK_SPACING := 2.5

## How each man moves. attack and settle in seconds; nod, roll and lean in portrait units at full strength (0.01 is about
## 2.6 px on a crew portrait and 7.5 px on Wilson at 1080p); posture is the slow change of attitude between phrases and
## breath the lift of the shoulders just before he speaks.
const WHO := {
	"commander": {"attack": 0.150, "settle": 0.52, "nod": 0.0088, "roll": 0.0100, "lean": 0.010, "posture": 0.0040, "bounce": 0.00, "breath": 0.0020},
	"gunner": {"attack": 0.110, "settle": 0.36, "nod": 0.0104, "roll": 0.0090, "lean": 0.014, "posture": 0.0035, "bounce": 0.05, "breath": 0.0026},
	"driver": {"attack": 0.170, "settle": 0.60, "nod": 0.0080, "roll": 0.0150, "lean": 0.008, "posture": 0.0060, "bounce": 0.00, "breath": 0.0018},
	"loader": {"attack": 0.110, "settle": 0.40, "nod": 0.0112, "roll": 0.0110, "lean": 0.010, "posture": 0.0045, "bounce": 0.10, "breath": 0.0032},
	"wilson": {"attack": 0.300, "settle": 0.80, "nod": 0.0033, "roll": 0.0060, "lean": 0.008, "posture": 0.0032, "bounce": 0.00, "breath": 0.0010},
}


## phones: [phone, start, end, word]; words: the text split on spaces; note: the director's entry for the line, or {}.
static func score(phones: Array, energy: Array, words: PackedStringArray, note: Dictionary, light_words: Array, seed_text: String) -> Dictionary:
	if not _quotes(note, words):                             # the same report in other words: its mood holds, but he leans on what he says
		note = note.duplicate()
		for part in ["key", "blink_after", "turns", "brow_word"]: note.erase(part)
	var spans := {}                                          # word -> [start, end, stressed vowel start, loudness]
	var phrases: Array = []                                  # [start, end]
	var quiet := 0.0                                         # the end of his last sound, be it a word or a laugh
	for p in phones:
		var w := int(p[3])
		var a := float(p[1])
		var b := float(p[2])
		if str(p[0]) != "-": quiet = b
		if w < 0: continue
		if phrases.is_empty() or a - float(phrases[-1][1]) >= PHRASE_GAP: phrases.append([a, b])
		else: phrases[-1][1] = b
		if not spans.has(w): spans[w] = [a, b, -1.0, 0.0]
		var s: Array = spans[w]
		s[1] = b
		if str(p[0]).ends_with("1") and float(s[2]) < 0.0: s[2] = a
		if not energy.is_empty():
			for i in range(clampi(int(a * 25.0), 0, energy.size() - 1), clampi(int(b * 25.0), 0, energy.size() - 1) + 1):
				s[3] = maxf(float(s[3]), float(energy[i]))
	for w in spans:
		if float(spans[w][2]) < 0.0: spans[w][2] = float(spans[w][0]) + 0.03

	var keys: Array = []
	for w in note.get("key", []):
		if spans.has(_word(w)): keys.append(_word(w))
	if keys.is_empty(): keys = _loudest_words(spans, phrases, words, light_words)
	var strength := {}
	for i in keys.size(): strength[keys[i]] = float(KEY_STRENGTH[mini(i, KEY_STRENGTH.size() - 1)])

	var manner := str(note.get("manner", "nod"))
	var beats: Array = []                                    # [time, strength, kind, side]
	if manner != "still":
		for i in keys.size():
			var t := float(spans[keys[i]][2]) + 0.03
			var crowded := false
			for other in beats: crowded = crowded or absf(t - float(other[0])) < BEAT_SPACING
			if crowded: continue
			beats.append([t, strength[keys[i]], int(MANNERS.get(manner, NOD)) if i == 0 else NOD, _side(seed_text, keys[i])])

	var attitude: Array = []                                 # [from, roll side]
	for i in phrases.size(): attitude.append([float(phrases[i][0]), _side(seed_text, 100 + i / 2) * (1.0 if i % 2 == 0 else -0.35)])

	var blinks: Array = []
	var after: Array = note.get("blink_after", []) if note.has("blink_after") else _phrase_ends(phrases, spans)
	for w in after:
		if not spans.has(_word(w)): continue
		var t := float(spans[_word(w)][1]) + 0.04
		if blinks.is_empty() or t - float(blinks[-1]) >= BLINK_SPACING: blinks.append(t)

	var turns: Array = []
	for turn in note.get("turns", []):
		if spans.has(_word(turn.word)): turns.append([maxf(0.0, float(spans[_word(turn.word)][0]) - 0.08), str(turn.emotion)])
	var closing := str(turns[-1][1]) if not turns.is_empty() else str(note.get("emotion", ""))

	# The upper face. First what the director asked for, then a smile that outlasts the words, then small answers to the voice
	# and the mouth where there is room: brows tick on an accent, cheeks and lids tighten on a broad "ee", eyes widen on a shout.
	var looks: Array = []                                    # [on, off, look]
	var kind := str(note.get("brow", "none"))
	if kind != "none" and not spans.is_empty():
		var bw := _word(note.get("brow_word", keys[0] if not keys.is_empty() else 0))
		if not spans.has(bw): bw = keys[0] if not keys.is_empty() else spans.keys()[0]
		var on := float(spans[bw][2]) - 0.10                 # brows lead the head
		var off := on + 1.0
		for ph in phrases:
			if float(ph[0]) <= float(spans[bw][0]) and float(ph[1]) >= float(spans[bw][0]): off = maxf(off, float(ph[1]) + 0.20)
		looks.append([on, off, "beam" if kind == "smile" else kind])
	var finish := 1.0e9                                      # when a man who is pleased stops talking and just smiles
	if closing in SMILES and not phrases.is_empty():
		finish = quiet + (0.45 if energy.is_empty() else 0.10)   # a caption may still be typing
		if not looks.is_empty() and float(looks[0][1]) > finish - LOOK_SPACING: looks[0][1] = 1.0e9
		else: looks.append([finish, 1.0e9, "beam"])
	for p in phones:                                         # a laugh belongs to no word: it is in his eyes before it is heard, and a while after
		if str(p[0]) != "-" and int(p[3]) < 0: _beam(looks, float(p[1]) - 0.10, float(p[2]) + 0.35)
	for beat in beats: _answer(looks, float(beat[0]) - 0.13, 0.36, "press" if _mood_at(turns, note, float(beat[0])) in FROWNS else "lift")
	for p in phones:
		var sound := str(p[0])
		var a := float(p[1])
		var d := float(p[2]) - a
		if not sound.ends_with("1") or d < 0.09: continue
		var loud := float(spans[int(p[3])][3]) / maxf(12.0, float(energy.max())) if spans.has(int(p[3])) and not energy.is_empty() else 0.0
		if sound in ["IY1", "EY1", "AE1"] and loud > 0.7: _answer(looks, a - 0.04, d + 0.12, "squint")
		elif sound in ["AA1", "AO1", "AW1", "AY1"] and loud > 0.9 and _mood_at(turns, note, a) in ["angry", "excited", "anxious", "worried"]:
			_answer(looks, a - 0.08, d + 0.20, "knit" if _mood_at(turns, note, a) == "angry" else "wide")
	var grin := finish < 1.0e8 and (closing in ["happy", "excited"] or words[-1].ends_with("!"))
	return {"beats": beats, "blinks": blinks, "looks": looks, "finish": finish, "grin": grin, "turns": turns, "attitude": attitude, "keys": strength, "phrases": phrases}


## A smile, as one with the smiles just before and after it.
static func _beam(looks: Array, on: float, off: float) -> void:
	for i in range(looks.size() - 1, -1, -1):
		var l: Array = looks[i]
		if str(l[2]) != "beam" or on > float(l[1]) + LOOK_SPACING or off < float(l[0]) - LOOK_SPACING: continue
		on = minf(on, float(l[0]))
		off = maxf(off, float(l[1]))
		looks.remove_at(i)
	looks.append([on, off, "beam"])


## One more look, if nothing else is on the face around that time.
static func _answer(looks: Array, on: float, length: float, kind: String) -> void:
	for l in looks:
		if on < float(l[1]) + LOOK_SPACING and on + length > float(l[0]) - LOOK_SPACING: return
	looks.append([on, on + length, kind])


static func _mood_at(turns: Array, note: Dictionary, t: float) -> String:
	var mood := str(note.get("emotion", ""))
	for turn in turns:
		if float(turn[0]) <= t: mood = str(turn[1])
	return mood


## The look the line asks for at time t.
static func look_at(looks: Array, t: float) -> String:
	for l in looks:
		if t >= float(l[0]) and t < float(l[1]): return str(l[2])
	return ""


## The next drawing on the way from one look to another. A strong look is reached, and left, through a lighter one.
static func toward(shown: String, want: String) -> String:
	if shown == want: return want
	var by := str(PASSING.get(shown, PASSING.get(want, want)))
	return want if by == shown else by


## The number of a look with its lids "", "half" or "shut".
static func look_number(look: String, lid: String = "") -> int:
	return maxi(0, LOOKS.find(look if lid.is_empty() else (str(LIDS_OF.get(look, look)) + " " + lid).strip_edges()))


## Offset of the whole drawing at time t: x, y (down is positive), roll, push-in.
static func pose(line: Dictionary, t: float, who: Dictionary) -> Vector4:
	var out := Vector4.ZERO
	var nod := float(who.nod)
	var roll := float(who.roll)
	for beat in line.beats:
		var dt := t - float(beat[0])
		var kind := int(beat[2])
		var slow := 2.2 if kind == TILT or kind == LEAN else 1.0
		var attack := float(who.attack) * slow
		var settle := float(who.settle) * slow
		if dt < -2.4 * attack or dt > settle + 0.4 * slow: continue
		var s := float(beat[1])
		var side := float(beat[3])
		var c := s * _beat(dt, attack, settle, float(who.bounce), slow)
		var late := s * _beat(dt - 0.05, attack, settle, 0.0, slow)   # the tilt trails the drop, so the path is an arc
		match kind:
			NOD: out += Vector4(late * side * nod * 0.16, c * nod, late * side * roll * 0.22, maxf(0.0, late) * float(who.lean) * 0.22)
			LIFT: out += Vector4(late * side * nod * 0.14, -c * nod * 0.85, late * side * roll * 0.30, 0.0)
			TILT: out += Vector4(late * side * nod * 0.30, c * nod * 0.25, c * side * roll, 0.0)
			LEAN: out += Vector4(0.0, late * nod * 0.40, late * side * roll * 0.12, c * float(who.lean))
	# A slow change of attitude with each phrase, so the hold between accents is alive.
	var from := 0.0
	var to := 0.0
	var since := 1.0
	for a in line.attitude:
		if t < float(a[0]) - 0.15: break
		from = to
		to = float(a[1])
		since = (t - float(a[0]) + 0.15) / 0.80
	out.z += lerpf(from, to, _ease(since)) * float(who.posture)
	# A breath before the first phrase and after any real pause.
	var silent_from := -1.0
	for p in line.phrases:
		var start := float(p[0])
		if start - silent_from >= 0.34:
			if t > start - 0.20 and t <= start - 0.03: out.y -= float(who.breath) * _ease((t - start + 0.20) / 0.17)
			elif t > start - 0.03 and t < start + 0.27: out.y -= float(who.breath) * (1.0 - _ease((t - start + 0.03) / 0.30))
		silent_from = float(p[1])
	return out


## One accent: wind up the other way, strike, hold a moment, settle slowly. 1 is reached at dt = 0.
static func _beat(dt: float, attack: float, settle: float, bounce: float, slow: float) -> float:
	const WIND_UP := -0.28
	if dt < -attack: return WIND_UP * _ease((dt + 2.4 * attack) / (1.4 * attack))
	if dt < 0.0: return lerpf(WIND_UP, 1.0, _ease((dt + attack) / attack))
	var hold := 0.09 * slow * slow
	if dt < hold: return 1.0
	var u := clampf((dt - hold) / settle, 0.0, 1.0)
	return 1.0 - _ease(u) - bounce * sin(PI * u) * u


## A word in the notes is written "5:five", so a person can read them; the number is what counts.
static func _word(mark: Variant) -> int:
	return str(mark).get_slice(":", 0).to_int()


## Whether a note was written for these words. One note stands for all 360 bearings, so any digit will do for another.
static func _quotes(note: Dictionary, words: PackedStringArray) -> bool:
	for mark in note.get("key", []):
		var at := _word(mark)
		var meant := _bare(str(mark).get_slice(":", 1))
		var said := _bare(words[at]) if at < words.size() else ""
		if said != meant and not (said in DIGITS and meant in DIGITS): return false
	return true


static func _bare(word: String) -> String:
	return word.to_lower().lstrip(".,;:!?\"'(").rstrip(".,;:!?\"')")


static func _ease(u: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _side(text: String, n: int) -> float:
	return 1.0 if (text + str(n)).hash() % 2 == 0 else -1.0


## Without notes: the loudest content word of each phrase, and another when the phrase runs long.
static func _loudest_words(spans: Dictionary, phrases: Array, words: PackedStringArray, light_words: Array) -> Array:
	var ranked: Array = []
	for w in spans:
		var text := words[w].to_lower().lstrip("\"'(").rstrip(".,!?;:\"')") if int(w) < words.size() else ""
		if text in light_words: continue
		ranked.append([float(spans[w][3]) + 60.0 * (float(spans[w][1]) - float(spans[w][0])), w])
	ranked.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var out: Array = []
	for item in ranked:
		var at := float(spans[item[1]][2])
		var free := true
		for w in out:
			var other := float(spans[w][2])
			var same := phrases.any(func(p): return at >= float(p[0]) and at <= float(p[1]) and other >= float(p[0]) and other <= float(p[1]))
			if absf(at - other) < (1.3 if same else 0.7): free = false
		if free: out.append(item[1])
	return out


static func _phrase_ends(phrases: Array, spans: Dictionary) -> Array:
	var out: Array = []
	for p in phrases:
		for w in spans:
			if absf(float(spans[w][1]) - float(p[1])) < 0.001: out.append(w); break
	return out
