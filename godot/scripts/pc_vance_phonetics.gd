extends RefCounted
class_name PCVancePhonetics
## Words to speech sounds, as they are said and not as they are spelled, for captions that have no recording. The word list has
## all that the game's people say, in the pronunciation its actors use, and how long each sound lasts when they say it
## (tools/align_vance_phones.py words, from the CMU Pronouncing Dictionary and the recordings). Spelling rules are only for a
## word it lacks, such as the player's own name. Recorded lines don't come through here: theirs are aligned to the sound.

const WORDS := "res://data/pc_vance_words.json"
const ONES := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
	"fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
const TENS := ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
const LETTERS := ["EY1", "B IY1", "S IY1", "D IY1", "IY1", "EH1 F", "JH IY1", "EY1 CH", "AY1", "JH EY1", "K EY1", "EH1 L", "EH1 M", "EH1 N",
	"OW1", "P IY1", "K Y UW1", "AA1 R", "EH1 S", "T IY1", "Y UW1", "V IY1", "D AH1 B AH0 L Y UW0", "EH1 K S", "W AY1", "Z IY1"]
const HISSES := ["S", "Z", "SH", "ZH", "CH", "JH"]
const VOICELESS := ["P", "T", "K", "F", "TH"]
const TAILS := {"'s": "Z", "s": "Z", "'ve": "V", "'re": "R", "'ll": "AH0 L", "n't": "N T", "'d": "D", "ed": "D", "d": "D", "ing": "IH0 NG"}
## The commonest spellings of each sound, longest first. A vowel gets its stress afterwards.
const SPELLINGS := [["tion", "SH AH N"], ["sion", "ZH AH N"], ["ture", "CH ER"], ["igh", "AY"], ["gh", ""], ["tch", "CH"], ["dge", "JH"], ["sh", "SH"],
	["ch", "CH"], ["th", "TH"], ["ph", "F"], ["wh", "W"], ["wr", "R"], ["kn", "N"], ["ck", "K"], ["qu", "K W"], ["ng", "NG"], ["ee", "IY"],
	["ea", "IY"], ["oo", "UW"], ["ou", "AW"], ["ow", "OW"], ["oi", "OY"], ["oy", "OY"], ["ai", "EY"], ["ay", "EY"], ["au", "AO"],
	["aw", "AO"], ["oa", "OW"], ["ie", "IY"], ["er", "ER"], ["ir", "ER"], ["ur", "ER"], ["ar", "AA R"], ["or", "AO R"], ["a", "AE"],
	["b", "B"], ["c", "K"], ["d", "D"], ["e", "EH"], ["f", "F"], ["g", "G"], ["h", "HH"], ["i", "IH"], ["j", "JH"], ["k", "K"],
	["l", "L"], ["m", "M"], ["n", "N"], ["o", "AA"], ["p", "P"], ["q", "K"], ["r", "R"], ["s", "S"], ["t", "T"], ["u", "AH"], ["v", "V"],
	["w", "W"], ["x", "K S"], ["y", "IY"], ["z", "Z"]]
const LONG := {"a": "EY", "e": "IY", "i": "AY", "o": "OW", "u": "UW"}   # before a consonant and a silent e: "Dale"

static var data := _load()


static func _load() -> Dictionary:
	var found = JSON.parse_string(FileAccess.get_file_as_string(WORDS))
	return found if found is Dictionary else {"words": {}, "seconds": {}, "light": []}


## Words nobody leans on.
static func light() -> Array:
	return data.light


## How long a sound lasts at a natural pace.
static func seconds(phone: String) -> float:
	return float(data.seconds.get(phone, 0.09))


## One printed word, with whatever stands round it: "M113," or "don't!". Vowels bear their stress, 1 or 0.
static func word_to_phones(word: String) -> Array:
	var bare := ""
	for c in word.replace("\u2019", "'"):
		if c == "'" or c.is_valid_int() or c.to_lower() != c.to_upper(): bare += c
	bare = bare.lstrip("'").rstrip("'")
	var out: Array = []
	var run := ""
	for i in bare.length():
		run += bare[i]
		if i < bare.length() - 1 and bare[i].is_valid_int() == bare[i + 1].is_valid_int(): continue
		if run[0].is_valid_int():
			for name in _number(run): out.append_array(_said(name))
		else: out.append_array(_said(run))
		run = ""
	return out


## "72" is seventy-two; a bearing or a long number is read out figure by figure.
static func _number(figures: String) -> Array:
	if figures.length() > 2 or (figures.length() == 2 and figures[0] == "0"): return Array(figures.split("")).map(func(f): return ONES[int(f)])
	var n := int(figures)
	if n < 20: return [ONES[n]]
	return [TENS[n / 10]] if n % 10 == 0 else [TENS[n / 10], ONES[n % 10]]


static func _said(part: String) -> Array:
	var word := part.to_lower()
	if data.words.has(word): return Array(str(data.words[word]).split(" "))
	for tail: String in TAILS:
		var stem := word.trim_suffix(tail)
		if stem == word or stem.length() < 2 or not data.words.has(stem) and not (tail.begins_with("'") or tail == "n't"): continue
		var out := _said(stem)
		var last := str(out[-1])
		if tail in ["'s", "s"] and last in HISSES or tail in ["ed", "d"] and last in ["T", "D"]: out.append("IH0")
		out.append_array(["S"] if tail in ["'s", "s"] and last in VOICELESS else (["T"] if tail in ["ed", "d"] and last in VOICELESS + ["S", "SH", "CH"] else Array(str(TAILS[tail]).split(" "))))
		return out
	word = word.replace("'", "")
	var vowels := false
	for c in word: vowels = vowels or c in "aeiouy"
	if not vowels and word.length() > 1:                     # initials
		var out: Array = []
		for c in word: if c >= "a" and c <= "z": out.append_array(Array(str(LETTERS[c.unicode_at(0) - 97]).split(" ")))
		return out
	return _spelled(word)


static func _spelled(word: String) -> Array:
	var out: Array = []
	var stressed := false
	var i := 0
	while i < word.length():
		var c := word[i]
		var next := word[i + 1] if i + 1 < word.length() else ""
		var sounds := ""
		var used := 1
		if c == next and not c in "aeiou": sounds = ""        # one sound for a double letter
		elif c == "e" and i == word.length() - 1 and word.length() > 2: sounds = ""
		elif LONG.has(c) and i == word.length() - 3 and not next in "aeiouwxy" and word.ends_with("e"): sounds = LONG[c]
		elif c == "o" and i == word.length() - 1: sounds = "OW"
		elif c == "y" and i == 0: sounds = "Y"
		elif c in "cg" and not next.is_empty() and next in "eiy": sounds = "S" if c == "c" else "JH"
		else:
			for spelling in SPELLINGS:
				if word.substr(i).begins_with(spelling[0]):
					sounds = spelling[1]
					used = str(spelling[0]).length()
					break
		for sound in sounds.split(" ", false):
			if sound.length() == 2 and sound[0] in "AEIOU":
				out.append(sound + ("0" if stressed else "1"))
				stressed = true
			else: out.append(sound)
		i += used
	return out
