extends RefCounted
## VANCE exposure sheet: every mouth drawing for a whole spoken line, chosen once, one per 24 fps frame.
##
## It works pose to pose, as an animator does. Each sound is a key pose at the moment the mouth forms it, the frames between
## ease from one key to the next, and playback only looks up the audio position, so the mouth cannot lag or drift. A pose is
## how far the jaw drops (0 to 1) and what the lips do (-1 spread, 0 at ease, 1 rounded). Rules it keeps:
## - lips meet on every M, B and P, the lower lip meets the teeth on every F and V, and teeth meet on an S, however fast the speech:
##   "we've been" is round, spread, teeth on the lip, lips shut, one frame each;
## - a vowel opens as far as it is loud and stressed; a quick one never gets all the way there;
## - at its widest it stays for two frames where there is room, because the eye misses one;
## - light tongue sounds (T, D, N, L, K) borrow the jaw and lips of the sounds around them;
## - he opens a moment before he speaks, and shuts his mouth in a pause and at the end.
## Phones are [name with stress digit, start, end, word index]; "-" is silence. Recorded lines use phones aligned to the
## recording (data/pc_vance_phones.json); captions without one take theirs from pc_vance_phonetics.gd.

const FPS := 24.0
const LEAD := 0.03           # frame f shows the mouth for the sound at f/24 + LEAD: a fifth of a frame ahead of the ear

## The drawings, numbered alike on every face (tools/build_pc_vance_faces.py). 0 is the mouth painted on the plate. The four
## families run from nearly shut to wide open in LEVELS steps, and the chin goes down with the lip in every one.
const LEVELS := [0.06, 0.14, 0.24, 0.35, 0.47, 0.60, 0.74, 0.88, 1.0]
enum { REST, SEAL, SEAL_ROUND, BITE, BITE_OPEN, HISS, HISS_WIDE, HISS_ROUND, EASY, SPREAD = 17, HALF_ROUND = 26, ROUND = 35, GRIN = 44, COUNT = 45 }

## vowel -> jaw, lips, at full voice. A diphthong ends in its GLIDES pose.
const VOWELS := {
	"AA": [0.95, 0.0], "AE": [0.88, -0.55], "AH": [0.55, -0.05], "AO": [0.80, 0.45], "EH": [0.56, -0.45], "ER": [0.36, 0.5],
	"IH": [0.33, -0.45], "IY": [0.26, -0.95], "UH": [0.32, 0.8], "UW": [0.24, 1.0], "AW": [0.92, -0.1], "AY": [0.94, -0.1],
	"EY": [0.58, -0.6], "OW": [0.60, 0.8], "OY": [0.62, 0.9],
}
const GLIDES := {"AW": [0.32, 0.9], "AY": [0.30, -0.7], "EY": [0.26, -0.9], "OW": [0.22, 1.0], "OY": [0.28, -0.7]}
## consonant -> jaw, lips, and how much of each is its own. The rest comes from the sounds around it. HH has no shape.
const CONSONANTS := {
	"W": [0.08, 1.0, 1.0, 1.0], "R": [0.22, 0.6, 0.55, 0.85], "Y": [0.18, -0.7, 0.5, 0.6], "L": [0.34, -0.1, 0.45, 0.15],
	"TH": [0.18, -0.1, 0.75, 0.4], "DH": [0.20, -0.1, 0.55, 0.3], "T": [0.14, -0.2, 0.45, 0.15], "D": [0.16, -0.2, 0.45, 0.15],
	"N": [0.18, -0.2, 0.45, 0.15], "K": [0.28, 0.0, 0.35, 0.1], "G": [0.28, 0.0, 0.35, 0.1], "NG": [0.28, -0.1, 0.45, 0.15],
	"S": [0.08, -0.4, 1.0, 0.55], "Z": [0.08, -0.4, 1.0, 0.55], "SH": [0.12, 0.7, 1.0, 0.9], "ZH": [0.12, 0.7, 1.0, 0.9],
	"CH": [0.12, 0.7, 1.0, 0.9], "JH": [0.12, 0.7, 1.0, 0.85],
}
const HISSES := ["S", "Z", "SH", "ZH", "CH", "JH"]
const LIP_SOUNDS := {"P": 0.55, "B": 0.80, "M": 0.94}   # the part of the sound for which the lips stay shut, as heard in the recordings
## stress digit -> share of the jaw kept in a whisper, share that follows the voice
const LOUDNESS := {"0": [0.30, 0.40], "1": [0.30, 0.56], "2": [0.32, 0.50]}
const KEY_WIDER := 0.3       # a word the actor leans on opens this much wider: only there is his mouth wide open

const PAUSES := {",": 0.14, ";": 0.16, ":": 0.16, ".": 0.40, "!": 0.40, "?": 0.40}   # after a sentence the lips have time to meet

enum { FREE, AT_REST, HISSING, PURSED, BITING, SHUT }    # what a key pose is, from least to most insistent
enum { FROM, TO, JAW, LIPS, OWN_JAW, OWN_LIPS, KIND }    # the fields of a key pose

## What a pose is worth, by kind: the cost of leaving it out, and of showing something else during its own time. A frame shown away from
## its pose's time costs that distance in frames, squared. _choose() looks for the cheapest line.
const WORTH := [[0.25, 0.5], [0.4, 0.6], [4.0, 1.2], [6.0, 2.0], [9.0, 1.6], [30.0, 1.6]]
const WORTH_JAW := 4.4       # a vowel is missed more the wider it opens
const WORTH_LIPS := 2.5      # and the stronger the shape of its lips
const GLIMPSE := 40.0        # a mouth that stands out by GLIMPSE_FROM from the ones before and after it, and is gone after a frame, is a flash
const GLIMPSE_FROM := 0.10
const BRIEF := 1.5           # lips or teeth that touch for one frame only are easily missed
const LATE := 2.0            # lips that shut late look worse than lips that shut early
const ON_THE_WAY := 0.3      # a pose says more than a frame between two
const WINDOW := 4.0 / FPS    # no pose is looked for further from its time than this


static func frame_at(position: float) -> int:
	return maxi(0, int(floorf(position * FPS + 0.001)))


## How far a drawing opens, 0 to 1.
static func openness(drawing: int) -> float:
	if drawing >= EASY and drawing < GRIN: return LEVELS[(drawing - EASY) % LEVELS.size()]
	return [0.0, 0.0, 0.0, 0.10, 0.18, 0.08, 0.10, 0.12][drawing] if drawing < EASY else 0.12


## "-:27 0|W:7 IY1:4 V:2 1|B:4 -:24" -> [[phone, start, end, word], ...]
static func parse_track(track: String, frame_seconds: float = 0.01) -> Array:
	var out: Array = []
	var t := 0
	var word := -1
	for item in track.split(" ", false):
		var token := item
		var bar := token.find("|")
		if bar >= 0:
			word = int(token.substr(0, bar))
			token = token.substr(bar + 1)
		var colon := token.rfind(":")
		if colon <= 0: return []
		var n := int(token.substr(colon + 1))
		if n <= 0: return []
		var phone := token.substr(0, colon)
		out.append([phone, float(t) * frame_seconds, float(t + n) * frame_seconds, -1 if phone == "-" else word])
		t += n
	return out


## Words with no recording, at a speaking pace from `from`, squeezed or stretched a little so they end by `until`.
static func text_phones(words: PackedStringArray, first: int, from: float, until: float, phonetics) -> Array:
	var items: Array = []                                    # [phone, seconds, word]
	var spoken := 0.0
	var rests := 0.0
	for w in range(first, words.size()):
		for phone: String in phonetics.word_to_phones(words[w]):
			items.append([phone, phonetics.seconds(phone), w])
			spoken += float(items[-1][1])
		var rest := float(PAUSES.get(words[w].rstrip("\"')").right(1), 0.0))
		if rest > 0.0 and w < words.size() - 1:
			items.append(["-", rest, -1])
			rests += rest
	var pace := clampf((until - from - rests) / maxf(0.01, spoken), 0.72, 1.35)
	var out: Array = []
	var t := from
	for item in items:
		var d := float(item[1]) * (1.0 if item[0] == "-" else pace)
		out.append([item[0], t, t + d, item[2]])
		t += d
	return out


## Loudness relative to this line's own strong syllables, 25 values a second.
static func _loudness(energy: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if energy.is_empty(): return out
	var sorted := energy.duplicate()
	sorted.sort()
	var top := maxf(12.0, float(sorted[int(0.92 * float(sorted.size() - 1))]))
	out.resize(energy.size())
	for i in energy.size(): out[i] = minf(1.15, float(energy[i]) / top)
	return out


static func _loudest(track: PackedFloat64Array, from: float, to: float) -> float:
	if track.is_empty(): return 0.85
	var best := 0.0
	for i in ceili((to + 1.0e-6 - from) / 0.02):
		var x := clampf((from + float(i) * 0.02) * 25.0 - 0.5, 0.0, float(track.size() - 1))
		var k := mini(int(x), track.size() - 2)
		best = maxf(best, track[0] if k < 0 else track[k] + (track[k + 1] - track[k]) * (x - float(k)))
	return best


## The line as key poses, in the order they are struck.
static func _key_poses(phones: Array, loud: PackedFloat64Array, keyed: Dictionary) -> Array:
	var names := PackedStringArray()                         # without the stress digit
	for p in phones: names.append(str(p[0]).rstrip("012"))
	var out: Array = []
	for i in phones.size():
		var q := names[i]
		var a := float(phones[i][1])
		var b := float(phones[i][2])
		var d := b - a
		if q == "-":
			var opens := i < phones.size() - 1 and not LIP_SOUNDS.has(names[i + 1])   # then he opens his mouth to speak
			if i == 0:
				if d > 0.16: out.append([a - 1.0, b - 0.15, 0.0, 0.0, 1.0, 1.0, AT_REST])
				if d > 0.10 and opens: out.append([b - 0.05, b - 0.05, 0.10, 0.0, 1.0, 0.2, FREE])
			elif i == phones.size() - 1: out.append([a + 0.13, b + 1.0, 0.0, 0.0, 1.0, 1.0, AT_REST])
			elif d > 0.32:
				out.append([a + 0.12, b - 0.14, 0.0, 0.0, 1.0, 1.0, AT_REST])
				if opens: out.append([b - 0.05, b - 0.05, 0.14, 0.0, 1.0, 0.2, FREE])
			elif d > 0.07: out.append([(a + b) / 2.0, (a + b) / 2.0, 0.09, 0.0, 0.85, 0.3, FREE])
		elif LIP_SOUNDS.has(q):
			out.append([a - 0.005, maxf(a + 0.0375, a + d * float(LIP_SOUNDS[q]) + 0.009), 0.0, 0.0, 1.0, 0.0, SHUT])
		elif q == "F" or q == "V":
			var hissed := i < phones.size() - 1 and names[i + 1] in ["S", "Z"]   # "yourselves": the teeth stay on the lip until the hiss
			out.append([a - 0.005, maxf(a + 0.0375, b + (0.005 if hissed else -0.005)), 0.10, 0.0, 0.55, 0.0, BITING])
		elif VOWELS.has(q):
			var stress := str(phones[i][0]).right(1)
			var share: Array = LOUDNESS.get(stress, LOUDNESS["2"])
			var voice := float(share[0]) + float(share[1]) * _loudest(loud, a, b)
			if stress == "1": voice *= 1.0 + KEY_WIDER * float(keyed.get(int(phones[i][3]), 0.0))
			voice *= minf(1.0, 0.62 + d / 0.21)
			var jaw := minf(1.0, maxf(float(VOWELS[q][0]) * voice, 0.17))
			var lips := float(VOWELS[q][1])
			if GLIDES.has(q) and d > 0.06:
				var m := a + minf(0.30 * d, 0.07) - 0.01
				out.append([m, maxf(m, a + 0.42 * d), jaw, lips, 1.0, 1.0, FREE])
				var end := a + 0.92 * d
				out.append([end, end, maxf(float(GLIDES[q][0]) * minf(1.0, 0.6 + 0.5 * voice), 0.12), float(GLIDES[q][1]), 0.9, minf(1.0, d / 0.12), FREE])
			else:
				var m := a + minf(0.38 * d, 0.075) - 0.01
				var whole := stress != "0" or q in ["IY", "UW", "OW"]
				out.append([m, maxf(m, a + (0.62 if d < 0.2 else 0.5) * d), jaw, lips if whole else lips * 0.6, 1.0, 0.9, FREE])
				if d > 0.24: out.append([b - 0.03, b - 0.03, jaw * 0.72, lips, 0.8, 0.8, FREE])
		elif CONSONANTS.has(q):
			var c: Array = CONSONANTS[q]
			var from := (a + b) / 2.0
			var to := from
			if q in HISSES:
				from = minf(a + 0.02, from - 0.0213)
				to = maxf(to + 0.0213, b - 0.025)
				out.append([from, to, c[0], c[1], c[2], float(c[3]) * minf(1.0, 0.4 + d / 0.09), HISSING])
			elif q == "W":
				to = b - 0.005                               # round until the voice turns into the vowel, and long enough to be seen
				out.append([minf(a + minf(0.45 * d, 0.05), to - 0.05), to, c[0], c[1], c[2], c[3], PURSED])
			else: out.append([from, to, c[0], c[1], float(c[2]) * minf(1.0, 0.35 + d / 0.09), float(c[3]) * minf(1.0, 0.4 + d / 0.09), FREE])
	_borrow(out, JAW, OWN_JAW)
	_borrow(out, LIPS, OWN_LIPS)
	return out


## What a light sound doesn't own, it takes from the strong ones before and after it.
static func _borrow(poses: Array, field: int, own: int) -> void:
	var strong: Array = poses.filter(func(p): return float(p[own]) >= 0.8)
	if strong.is_empty(): return
	var next := 0
	for p in poses:
		if float(p[own]) >= 0.8: continue
		var t := (float(p[FROM]) + float(p[TO])) / 2.0
		while next < strong.size() and float(strong[next][FROM]) < t: next += 1
		var near := float(strong[mini(next, strong.size() - 1)][field])
		if next > 0:
			var before: Array = strong[next - 1]
			var gone := t - float(before[TO])
			if next == strong.size() or gone <= 0.0: near = float(before[field])
			else: near = lerpf(float(before[field]), near, gone / maxf(1.0e-6, float(strong[next][FROM]) - float(before[TO])))
		p[field] = lerpf(near, float(p[field]), float(p[own]))


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


## Which drawing shows a pose.
static func _drawing(jaw: float, lips: float, kind: int) -> int:
	match kind:
		AT_REST: return REST
		SHUT: return SEAL_ROUND if lips > 0.45 else SEAL
		BITING: return BITE_OPEN if jaw > 0.26 else BITE
		HISSING: return HISS_ROUND if lips > 0.3 else (HISS_WIDE if lips < -0.55 else HISS)
	if jaw < 0.03: return REST
	return _nearest(jaw) + (ROUND if lips > 0.76 else (HALF_ROUND if lips > 0.24 else (EASY if lips > -0.5 else SPREAD)))


static func _nearest(jaw: float) -> int:
	var step := 0
	for i in LEVELS.size():
		if absf(jaw - float(LEVELS[i])) < absf(jaw - float(LEVELS[step])): step = i
	return step


static func _family(drawing: int) -> int:
	return (drawing - EASY) / LEVELS.size() if drawing >= EASY and drawing < GRIN else -1


## The whole line. `keyed` is word -> how much the actor leans on it. With `held` (the drawings already shown, one per frame),
## planning continues from there and never changes them: a caption that is still typing out uses this.
static func plan(phones: Array, energy: Array, duration: float, keyed: Dictionary = {}, held: PackedInt32Array = PackedInt32Array()) -> PackedInt32Array:
	var n := maxi(1, int(duration * FPS + 0.999))
	var out := PackedInt32Array()
	out.resize(n)
	var start := mini(held.size(), n)
	for f in start: out[f] = held[f]
	if phones.is_empty(): return out
	# A caption's words don't say so, but nothing is spoken before the first of them or after the last.
	var line := phones.duplicate()
	if line[0][0] != "-": line.push_front(["-", 0.0, line[0][1], -1])
	if line[-1][0] != "-": line.append(["-", line[-1][2], maxf(duration, float(line[-1][2])), -1])
	var poses := _key_poses(line, _loudness(energy), keyed)
	if poses.is_empty(): return out
	var way := _choose(poses, n, start)
	for f in range(start, n):
		var p: Array = poses[way[f - start] / 3]
		if way[f - start] % 3 < 2 or way[f - start] / 3 == poses.size() - 1:
			out[f] = _drawing(float(p[JAW]), float(p[LIPS]), int(p[KIND]))
			continue
		var next: Array = poses[way[f - start] / 3 + 1]
		var x := clampf((float(f) / FPS + LEAD - float(p[TO])) / maxf(1.0e-6, float(next[FROM]) - float(p[TO])), 0.0, 1.0)
		var e := _ease(x)
		var rounding := absf(float(next[LIPS])) > absf(float(p[LIPS]))   # then the lips get there before the jaw
		out[f] = _drawing(lerpf(float(p[JAW]), float(next[JAW]), e), lerpf(float(p[LIPS]), float(next[LIPS]), _ease(minf(1.0, x * 1.3)) if rounding else e), FREE)
	for f in range(maxi(1, start), n - 1):                   # a mouth that has only one frame opens less far in it
		while _family(out[f]) >= 0 and openness(out[f]) - maxf(openness(out[f - 1]), openness(out[f + 1])) > 0.30: out[f] -= 1
	for f in range(maxi(1, start), n - 1):                   # lips that change and change back keep the shape of the lips around them, except for a W
		var around := _family(out[f - 1])
		var pursed := way[f - start] % 3 < 2 and int(poses[way[f - start] / 3][KIND]) == PURSED
		if not pursed and _family(out[f]) >= 0 and around >= 0 and around == _family(out[f + 1]): out[f] = EASY + around * LEVELS.size() + (out[f] - EASY) % LEVELS.size()
	return out


## Which pose each frame shows: three times its place in the line, + 1 when it is held, + 2 on the way from it to the next. Of all the ways
## to go through the poses in order, this is the one that costs least over the whole line (see WORTH). So where sounds come faster than
## frames each still gets its own, a little early or late, and only the slightest is left out.
static func _choose(poses: Array, n: int, start: int) -> PackedInt32Array:
	var count := poses.size()
	var from := PackedFloat64Array()
	var to := PackedFloat64Array()
	var kind := PackedInt32Array()
	var wide := PackedFloat64Array()
	for p in poses:
		from.append(p[FROM])
		to.append(p[TO])
		kind.append(p[KIND])
		wide.append(openness(_drawing(float(p[JAW]), float(p[LIPS]), int(p[KIND]))))
	var first := 0                                           # the ones before it are over already, so nobody misses them
	while first < count - 1 and to[first] < (float(start) - 0.5) / FPS + LEAD: first += 1
	var missed := PackedFloat64Array([0.0])                  # what it costs to leave out every pose up to here
	var once := PackedFloat64Array()                         # what it costs to show this one for a single frame
	for i in count:
		var p: Array = poses[i]
		var own := WORTH_JAW * float(p[JAW]) + WORTH_LIPS * absf(float(p[LIPS])) if kind[i] == FREE and float(p[OWN_JAW]) >= 0.95 else 0.0
		missed.append(missed[i] + (0.0 if i < first else float(WORTH[kind[i]][0]) + own))
		var before := wide[i - 1] if i > 0 else 0.0
		var after := wide[i + 1] if i < count - 1 else 0.0
		once.append((BRIEF if kind[i] >= HISSING else 0.0) + GLIMPSE * maxf(0.0, maxf(wide[i] - maxf(before, after), minf(before, after) - wide[i]) - GLIMPSE_FROM))
	# cost[3 i + s]: the cheapest way to this frame that ends there. back[]: where that way was a frame earlier.
	var cost := PackedFloat64Array()
	cost.resize(3 * count)
	cost.fill(INF)
	var back := PackedInt32Array()
	back.resize(3 * count * (n - start))
	var low := maxi(0, first - 1)                            # the poses near enough to look at: low to high
	var high := low - 1
	for f in range(start, n):
		var t := float(f) / FPS + LEAD
		var row := 3 * count * (f - start)
		var i := low
		while low < count - 1 and to[low] < t - WINDOW and from[low + 1] < t - WINDOW: low += 1
		high = maxi(high, low)
		while high < count - 1 and from[high + 1] <= t + WINDOW: high += 1
		var hidden := 0.0
		for k in range(low, high + 1):
			if from[k] <= t and t <= to[k]: hidden += float(WORTH[kind[k]][1])
		var past := 0.0 if f == start else INF               # the cheapest way to have every pose before this one behind
		var past_at := -1
		while i <= high:
			var at := 3 * i
			var fresh := cost[at] + once[i]
			var held := cost[at + 1]
			var going := cost[at + 2]
			var least := fresh                               # the cheapest way off this pose
			var least_at := at
			if held < least:
				least = held
				least_at = at + 1
			if going < least:
				least = going
				least_at = at + 2
			if i < low:
				cost[at] = INF
				cost[at + 1] = INF
				cost[at + 2] = INF
			else:
				var far := maxf(maxf(from[i] - t, t - to[i]), 0.0) * FPS
				var on := far * far * (LATE if kind[i] >= PURSED and t > to[i] else 1.0) + hidden - (float(WORTH[kind[i]][1]) if far == 0.0 else 0.0)
				var off := maxf(maxf(to[i] - t, t - (from[i + 1] if i < count - 1 else INF)), 0.0) * FPS
				back[row + at + 1] = at if cost[at] <= held else at + 1
				cost[at + 1] = minf(cost[at], held) + on
				cost[at] = past + missed[i] + on
				back[row + at] = past_at
				var skipped := past + missed[i + 1] < least
				cost[at + 2] = (past + missed[i + 1] if skipped else least) + off * off + hidden + ON_THE_WAY
				back[row + at + 2] = past_at if skipped else least_at
			if least - missed[i + 1] < past:
				past = least - missed[i + 1]
				past_at = least_at
			i += 1
	var end := 3 * low
	var total := INF
	for i in range(low, high + 1):
		for s in 3:
			var c := cost[3 * i + s] + (once[i] if s == 0 else 0.0) - missed[i + 1]
			if c < total:
				total = c
				end = 3 * i + s
	var way := PackedInt32Array()
	way.resize(n - start)
	for f in range(n - 1, start - 1, -1):
		way[f - start] = end
		end = back[3 * count * (f - start) + end]
	return way
