extends RefCounted
class_name PCVancePhonetics
## VANCE v26.3 ("Alyx Cinema") 44-phoneme G2P, monotone Viterbi cue aligner,
## Cohen & Massaro (1993) asymmetric dominance coarticulation, Bell-Berti &
## Harris anticipatory rounding/spreading, and clause-level whole-face prosody.
## Pure GDScript port of AI Guardians' vance_phonetics.rpy for M1 Abrams.

# 10-DOF anatomical targets per ARPAbet phoneme:
# [jaw, width, pucker, upper_lift, tuck, press, teeth_clench, t_alv, t_interd, t_pal]
const PHONEME_TARGETS := {
	"SIL": [0.00,  0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"P":   [0.00,  0.02, 0.00, 0.00, 0.00, 0.96, 0.00, 0.00, 0.00, 0.00],
	"B":   [0.00,  0.02, 0.00, 0.00, 0.00, 0.92, 0.00, 0.00, 0.00, 0.00],
	"M":   [0.00,  0.02, 0.00, 0.00, 0.00, 0.90, 0.00, 0.00, 0.00, 0.00],
	"F":   [0.14,  0.04, 0.00, 0.38, 0.88, 0.00, 0.10, 0.00, 0.00, 0.00],
	"V":   [0.14,  0.04, 0.00, 0.34, 0.76, 0.00, 0.08, 0.00, 0.00, 0.00],
	"TH":  [0.24,  0.14, 0.00, 0.36, 0.00, 0.00, 0.20, 0.15, 0.92, 0.00],
	"DH":  [0.22,  0.12, 0.00, 0.30, 0.00, 0.00, 0.18, 0.15, 0.80, 0.00],
	"T":   [0.24,  0.14, 0.00, 0.26, 0.00, 0.00, 0.24, 0.80, 0.00, 0.00],
	"D":   [0.26,  0.12, 0.00, 0.24, 0.00, 0.00, 0.22, 0.78, 0.00, 0.00],
	"N":   [0.28,  0.10, 0.00, 0.22, 0.00, 0.00, 0.16, 0.84, 0.00, 0.00],
	"L":   [0.38,  0.10, 0.00, 0.28, 0.00, 0.00, 0.06, 0.96, 0.00, 0.00],
	"S":   [0.19,  0.19, 0.00, 0.21, 0.00, 0.00, 0.40, 0.20, 0.00, 0.00],
	"Z":   [0.20,  0.17, 0.00, 0.20, 0.00, 0.00, 0.36, 0.20, 0.00, 0.00],
	"SH":  [0.22, -0.06, 0.28, 0.26, 0.00, 0.00, 0.42, 0.15, 0.00, 0.86],
	"ZH":  [0.22, -0.05, 0.24, 0.24, 0.00, 0.00, 0.38, 0.15, 0.00, 0.84],
	"CH":  [0.24, -0.05, 0.30, 0.28, 0.00, 0.00, 0.44, 0.25, 0.00, 0.88],
	"JH":  [0.25, -0.04, 0.26, 0.24, 0.00, 0.00, 0.38, 0.25, 0.00, 0.84],
	"PAL": [0.26,  0.26, 0.00, 0.28, 0.00, 0.00, 0.22, 0.38, 0.00, 0.92],
	"Y":   [0.24,  0.38, 0.00, 0.30, 0.00, 0.00, 0.18, 0.10, 0.00, 0.90],
	"R":   [0.30, -0.04, 0.16, 0.18, 0.00, 0.00, 0.04, 0.48, 0.00, 0.12],
	"W":   [0.20, -0.26, 0.64, 0.10, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"K":   [0.36,  0.04, 0.00, 0.20, 0.00, 0.00, 0.08, 0.00, 0.00, 0.30],
	"G":   [0.36,  0.04, 0.00, 0.20, 0.00, 0.00, 0.08, 0.00, 0.00, 0.30],
	"NG":  [0.38,  0.02, 0.00, 0.18, 0.00, 0.00, 0.04, 0.00, 0.00, 0.34],
	"HH":  [0.42,  0.04, 0.00, 0.20, 0.00, 0.00, 0.02, 0.00, 0.00, 0.00],
	"IY":  [0.28,  0.46, 0.00, 0.36, 0.00, 0.00, 0.18, 0.00, 0.00, 0.68],
	"IH":  [0.38,  0.26, 0.00, 0.30, 0.00, 0.00, 0.10, 0.00, 0.00, 0.36],
	"EH":  [0.58,  0.26, 0.00, 0.38, 0.00, 0.00, 0.04, 0.00, 0.00, 0.20],
	"AE":  [0.78,  0.32, 0.00, 0.44, 0.00, 0.00, 0.00, 0.00, 0.00, 0.10],
	"AA":  [0.96,  0.04, 0.00, 0.44, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"AH":  [0.60,  0.06, 0.00, 0.28, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"ER":  [0.42, -0.03, 0.12, 0.20, 0.00, 0.00, 0.02, 0.32, 0.00, 0.16],
	"AO":  [0.74, -0.08, 0.22, 0.28, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"OW":  [0.54, -0.18, 0.44, 0.18, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"UH":  [0.40, -0.10, 0.24, 0.16, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
	"UW":  [0.30, -0.24, 0.62, 0.12, 0.00, 0.00, 0.00, 0.00, 0.00, 0.00],
}

const CLASS_DOM := {
	"BILABIAL":   [4.2, 1.4, 2.00, 2.4, 1.8, 6.4, 2.6, 0.4],
	"LABIODENT":  [2.6, 1.4, 1.80, 2.8, 5.6, 2.6, 1.3, 0.4],
	"INTERDENT":  [2.1, 1.4, 1.60, 1.7, 2.2, 2.1, 1.3, 5.0],
	"ALVEOLAR":   [1.6, 1.2, 1.40, 1.1, 1.7, 1.9, 1.2, 4.2],
	"SIBILANT":   [2.6, 2.0, 1.60, 2.0, 2.2, 2.2, 3.2, 1.8],
	"PAL_SIB":    [2.4, 1.8, 1.60, 2.2, 2.3, 2.3, 2.6, 3.6],
	"PALATAL":    [1.8, 2.6, 1.50, 1.8, 1.6, 1.8, 1.4, 4.4],
	"RHOTIC":     [1.3, 1.2, 1.20, 1.0, 1.4, 1.6, 0.9, 2.3],
	"ROUND_GL":   [2.2, 2.2, 2.20, 1.2, 2.0, 2.2, 1.8, 0.6],
	"VELAR":      [1.1, 1.0, 1.20, 0.6, 1.2, 1.4, 0.7, 1.2],
	"VOWEL_OPEN": [4.6, 2.2, 2.40, 2.6, 2.4, 2.8, 2.6, 1.4],
	"VOWEL_FR":   [3.4, 3.4, 2.40, 2.6, 2.4, 2.6, 2.0, 2.6],
	"VOWEL_RND":  [3.6, 2.4, 2.40, 1.8, 2.4, 2.6, 2.4, 1.2],
	"SIL":        [1.8, 1.6, 1.80, 1.4, 1.8, 1.8, 1.8, 1.6],
}

const PHONE_CLASS := {
	"SIL": "SIL",
	"P": "BILABIAL", "B": "BILABIAL", "M": "BILABIAL",
	"F": "LABIODENT", "V": "LABIODENT",
	"TH": "INTERDENT", "DH": "INTERDENT",
	"T": "ALVEOLAR", "D": "ALVEOLAR", "N": "ALVEOLAR", "L": "ALVEOLAR",
	"S": "SIBILANT", "Z": "SIBILANT",
	"SH": "PAL_SIB", "ZH": "PAL_SIB", "CH": "PAL_SIB", "JH": "PAL_SIB",
	"PAL": "PALATAL", "Y": "PALATAL",
	"R": "RHOTIC", "W": "ROUND_GL",
	"K": "VELAR", "G": "VELAR", "NG": "VELAR", "HH": "VELAR",
	"IY": "VOWEL_FR", "IH": "VOWEL_FR", "EH": "VOWEL_FR", "AE": "VOWEL_OPEN",
	"AA": "VOWEL_OPEN", "AH": "VOWEL_OPEN", "ER": "RHOTIC",
	"AO": "VOWEL_RND", "OW": "VOWEL_RND", "UH": "VOWEL_RND", "UW": "VOWEL_RND",
}

const PHONE_DUR := {
	"SIL": 1.0,
	"P": 0.65, "B": 0.65, "M": 0.85,
	"F": 0.95, "V": 0.85,
	"TH": 0.95, "DH": 0.70,
	"T": 0.65, "D": 0.65, "N": 0.80, "L": 0.85,
	"S": 1.15, "Z": 1.00,
	"SH": 1.15, "ZH": 1.00, "CH": 1.05, "JH": 0.95,
	"PAL": 0.85, "Y": 0.75, "R": 0.85, "W": 0.85,
	"K": 0.68, "G": 0.68, "NG": 0.85, "HH": 0.60,
	"IY": 1.45, "IH": 1.10, "EH": 1.25, "AE": 1.45,
	"AA": 1.55, "AH": 1.05, "ER": 1.35,
	"AO": 1.50, "OW": 1.45, "UH": 1.10, "UW": 1.45,
}

const CONSTRICTION_KIND := {
	"S": 1, "Z": 1, "SH": 2, "ZH": 2, "CH": 2, "JH": 2,
	"TH": 3, "DH": 3, "T": 4, "D": 4, "N": 4, "L": 5,
}

const TRANSPARENT_RND := ["S", "Z", "T", "D", "N", "L", "K", "G", "NG", "R", "HH", "TH", "DH"]
const TRANSPARENT_SPR := ["S", "Z", "T", "D", "N", "L", "K", "G", "NG", "HH", "TH", "DH"]
const ROUNDED_TRIGGERS := ["UW", "OW", "W"]
const SPREAD_TRIGGERS := ["IY", "EH", "IH", "Y", "PAL"]
const SIBILANT_END := ["S", "Z", "SH", "ZH", "CH", "JH"]
const VOICELESS_END := ["P", "T", "K", "F", "TH"]

const EMIT_BY_CLASS := {
	"BILABIAL":   {"A": 3.4, "B": -1.2, "C": -1.6, "D": -2.4, "E": -1.8, "F": -1.4, "G": -0.4, "H": -1.4},
	"LABIODENT":  {"A": -0.4, "B": 0.4, "C": -0.6, "D": -1.8, "E": -1.2, "F": -1.0, "G": 3.3, "H": -0.8},
	"INTERDENT":  {"A": -1.0, "B": 1.4, "C": 1.1, "D": -0.8, "E": -0.8, "F": -1.0, "G": 1.0, "H": 1.4},
	"ALVEOLAR":   {"A": -0.8, "B": 1.6, "C": 0.9, "D": -0.6, "E": -0.4, "F": -0.8, "G": 0.3, "H": 1.8},
	"SIBILANT":   {"A": -1.2, "B": 2.4, "C": 0.8, "D": -1.2, "E": -0.8, "F": -0.6, "G": 1.4, "H": 0.2},
	"PAL_SIB":    {"A": -1.2, "B": 1.8, "C": 0.8, "D": -1.0, "E": 0.4, "F": 0.8, "G": 0.8, "H": 0.4},
	"PALATAL":    {"A": -1.2, "B": 1.6, "C": 1.6, "D": -0.4, "E": -0.4, "F": -0.6, "G": 0.2, "H": 0.8},
	"RHOTIC":     {"A": -0.8, "B": 0.4, "C": 1.0, "D": 0.2, "E": 1.4, "F": 0.8, "G": 0.0, "H": 1.6},
	"ROUND_GL":   {"A": -0.6, "B": -0.8, "C": -0.2, "D": -0.4, "E": 1.4, "F": 3.0, "G": -0.8, "H": -0.4},
	"VELAR":      {"A": -0.6, "B": 1.2, "C": 1.2, "D": 0.2, "E": 0.2, "F": -0.2, "G": 0.0, "H": 0.6},
	"VOWEL_OPEN": {"A": -2.2, "B": -0.6, "C": 1.8, "D": 3.0, "E": 1.2, "F": -0.8, "G": -1.4, "H": 0.4},
	"VOWEL_FR":   {"A": -1.8, "B": 1.2, "C": 2.6, "D": 1.0, "E": 0.0, "F": -1.2, "G": -0.8, "H": 0.6},
	"VOWEL_RND":  {"A": -1.8, "B": -1.0, "C": 0.4, "D": 1.0, "E": 2.5, "F": 2.8, "G": -1.2, "H": 0.0},
	"SIL":        {"A": 0.5, "B": -1.0, "C": -1.0, "D": -1.5, "E": -1.0, "F": -1.0, "G": -1.0, "H": -1.0},
}

# Core English + Abrams military / tactical / briefing dictionary
const WORD_DICT := {
	"a": ["AH"], "an": ["AE", "N"], "the": ["DH", "AH"], "this": ["DH", "IH", "S"],
	"that": ["DH", "AE", "T"], "that's": ["DH", "AE", "T", "S"], "these": ["DH", "IY", "Z"],
	"those": ["DH", "OW", "UW", "Z"], "they": ["DH", "EH", "IY"], "they're": ["DH", "EH", "R"],
	"them": ["DH", "EH", "M"], "their": ["DH", "EH", "R"], "there": ["DH", "EH", "R"],
	"then": ["DH", "EH", "N"], "with": ["W", "IH", "TH"], "without": ["W", "IH", "TH", "AA", "UW", "T"],
	"three": ["TH", "R", "IY"], "both": ["B", "OW", "UW", "TH"], "through": ["TH", "R", "UW"],
	"i": ["AA", "IY"], "i'm": ["AA", "IY", "M"], "we": ["W", "IY"], "we're": ["W", "IY", "R"],
	"we've": ["W", "IY", "V"], "our": ["AA", "UW", "R"], "you": ["Y", "UW"], "you're": ["Y", "AO", "R"],
	"your": ["Y", "AO", "R"], "he": ["HH", "IY"], "him": ["HH", "IH", "M"], "his": ["HH", "IH", "Z"],
	"it": ["IH", "T"], "it's": ["IH", "T", "S"], "is": ["IH", "Z"], "are": ["AA", "R"],
	"was": ["W", "AH", "Z"], "were": ["W", "ER"], "be": ["B", "IY"], "been": ["B", "IH", "N"],
	"have": ["HH", "AE", "V"], "has": ["HH", "AE", "Z"], "do": ["D", "UW"], "don't": ["D", "OW", "UW", "N", "T"],
	"can": ["K", "AE", "N"], "can't": ["K", "AE", "N", "T"], "cannot": ["K", "AE", "N", "AA", "T"],
	"must": ["M", "AH", "S", "T"], "will": ["W", "IH", "L"], "won't": ["W", "OW", "UW", "N", "T"],
	"to": ["T", "UW"], "too": ["T", "UW"], "two": ["T", "UW"], "of": ["AH", "V"], "off": ["AO", "F"],
	"for": ["F", "AO", "R"], "from": ["F", "R", "AH", "M"], "in": ["IH", "N"], "on": ["AA", "N"],
	"at": ["AE", "T"], "and": ["AE", "N", "D"], "but": ["B", "AH", "T"], "if": ["IH", "F"],
	"not": ["N", "AA", "T"], "no": ["N", "OW", "UW"], "all": ["AO", "L"], "out": ["AA", "UW", "T"],
	"up": ["AH", "P"], "down": ["D", "AA", "UW", "N"], "way": ["W", "EH", "IY"], "good": ["G", "UH", "D"],
	"bad": ["B", "AE", "D"], "really": ["R", "IY", "L", "IY"], "getting": ["G", "EH", "T", "IH", "NG"],
	"still": ["S", "T", "IH", "L"], "left": ["L", "EH", "F", "T"], "right": ["R", "AA", "IY", "T"],
	"rear": ["R", "IH", "R"], "go": ["G", "OW", "UW"], "gonna": ["G", "AH", "N", "AH"],
	"lets": ["L", "EH", "T", "S"], "let's": ["L", "EH", "T", "S"], "sir": ["S", "ER"],
	# Digits & military NATO/bearing vocabulary
	"zero": ["Z", "IH", "R", "OW", "UW"], "one": ["W", "AH", "N"], "four": ["F", "AO", "R"],
	"five": ["F", "AA", "IY", "V"], "six": ["S", "IH", "K", "S"], "seven": ["S", "EH", "V", "AH", "N"],
	"eight": ["EH", "IY", "T"], "nine": ["N", "AA", "IY", "N"], "niner": ["N", "AA", "IY", "N", "ER"],
	"bearing": ["B", "EH", "R", "IH", "NG"], "heading": ["HH", "EH", "D", "IH", "NG"],
	"abrams": ["EH", "IY", "B", "R", "AH", "M", "Z"], "m": ["EH", "M"], "t": ["T", "IY"],
	"crew": ["K", "R", "UW"], "ready": ["R", "EH", "D", "IY"], "range": ["R", "EH", "IY", "N", "JH"],
	"clear": ["K", "L", "IH", "R"], "move": ["M", "UW", "V"], "moving": ["M", "UW", "V", "IH", "NG"],
	"target": ["T", "AA", "R", "G", "IH", "T"], "acquired": ["AH", "K", "W", "AA", "IY", "ER", "D"],
	"hit": ["HH", "IH", "T"], "cease": ["S", "IY", "S"], "fire": ["F", "AA", "IY", "ER"],
	"complete": ["K", "AH", "M", "P", "L", "IY", "T"], "completely": ["K", "AH", "M", "P", "L", "IY", "T", "L", "IY"],
	"smoke": ["S", "M", "OW", "UW", "K"], "rounds": ["R", "AA", "UW", "N", "D", "Z"],
	"remaining": ["R", "IH", "M", "EH", "IY", "N", "IH", "NG"],
	"damaged": ["D", "AE", "M", "IH", "JH", "D"], "destroyed": ["D", "IH", "S", "T", "R", "AO", "IY", "D"],
	"destroy": ["D", "IH", "S", "T", "R", "AO", "IY"], "killed": ["K", "IH", "L", "D"],
	"main": ["M", "EH", "IY", "N"], "gun": ["G", "AH", "N"], "coax": ["K", "OW", "UW", "AE", "K", "S"],
	"machine": ["M", "AH", "SH", "IY", "N"], "halon": ["HH", "EH", "IY", "L", "AA", "N"],
	"turret": ["T", "ER", "IH", "T"], "motors": ["M", "OW", "UW", "T", "ER", "Z"],
	"ballistic": ["B", "AH", "L", "IH", "S", "T", "IH", "K"], "computer": ["K", "AH", "M", "P", "PAL", "UW", "T", "ER"],
	"radio": ["R", "EH", "IY", "D", "IY", "OW", "UW"], "equipment": ["IH", "K", "W", "IH", "P", "M", "AH", "N", "T"],
	"tread": ["T", "R", "EH", "D"], "engine": ["EH", "N", "JH", "IH", "N"],
	"overheating": ["OW", "UW", "V", "ER", "HH", "IY", "T", "IH", "NG"],
	"fuel": ["F", "PAL", "UW", "AH", "L"], "assigned": ["AH", "S", "AA", "IY", "N", "D"],
	"area": ["EH", "R", "IY", "AH"], "leave": ["L", "IY", "V"],
	"amphibious": ["AE", "M", "F", "IH", "B", "IY", "AH", "S"],
	"slope": ["S", "L", "OW", "UW", "P"], "steep": ["S", "T", "IY", "P"],
	"dischargers": ["D", "IH", "S", "CH", "AA", "R", "JH", "ER", "Z"],
	"inoperable": ["IH", "N", "AA", "P", "ER", "AH", "B", "AH", "L"],
	"mortars": ["M", "AO", "R", "T", "ER", "Z"], "convoy": ["K", "AA", "N", "V", "AO", "IY"],
	"bridge": ["B", "R", "IH", "JH"], "intact": ["IH", "N", "T", "AE", "K", "T"],
	"road": ["R", "OW", "UW", "D"], "base": ["B", "EH", "IY", "S"], "bases": ["B", "EH", "IY", "S", "IH", "Z"],
	"com": ["K", "AA", "M"], "station": ["S", "T", "EH", "IY", "SH", "AH", "N"],
	"comstation": ["K", "AA", "M", "S", "T", "EH", "IY", "SH", "AH", "N"],
	"goals": ["G", "OW", "UW", "L", "Z"], "achieved": ["AH", "CH", "IY", "V", "D"],
	"fst": ["EH", "F", "EH", "S", "T", "IY"], "bmp": ["B", "IY", "EH", "M", "P", "IY"],
	"zsu": ["Z", "IY", "EH", "S", "Y", "UW"], "brdm": ["B", "IY", "AA", "R", "D", "IY", "EH", "M"],
	"hind": ["HH", "AA", "IY", "N", "D"], "colonel": ["K", "ER", "N", "AH", "L"],
	"wilson": ["W", "IH", "L", "S", "AH", "N"], "commander": ["K", "AH", "M", "AE", "N", "D", "ER"],
	"driver": ["D", "R", "AA", "IY", "V", "ER"], "gunner": ["G", "AH", "N", "ER"],
	"loader": ["L", "OW", "UW", "D", "ER"], "sabot": ["S", "EH", "IY", "B", "OW", "UW"],
	"heat": ["HH", "IY", "T"], "soviet": ["S", "OW", "UW", "V", "IY", "EH", "T"],
	"tank": ["T", "AE", "NG", "K"], "tanks": ["T", "AE", "NG", "K", "S"],
	"enemy": ["EH", "N", "AH", "M", "IY"], "mission": ["M", "IH", "SH", "AH", "N"],
	"orders": ["AO", "R", "D", "ER", "Z"], "soldier": ["S", "OW", "UW", "L", "JH", "ER"],
	"sergeant": ["S", "AA", "R", "JH", "AH", "N", "T"], "lieutenant": ["L", "UW", "T", "EH", "N", "AH", "N", "T"],
	"speed": ["S", "P", "IY", "D"], "normal": ["N", "AO", "R", "M", "AH", "L"],
	"fast": ["F", "AE", "S", "T"], "slow": ["S", "L", "OW", "UW"],
}

const FUNCTION_WORDS := [
	"a", "an", "the", "of", "to", "in", "on", "at", "by", "for", "from", "with",
	"as", "and", "or", "is", "are", "was", "were", "be", "been", "it", "its", "this",
	"that", "we", "our", "you", "your", "he", "him", "his", "they", "them", "their",
]
const CONTRAST_PIVOTS := ["but", "however", "actually", "wait", "listen", "though", "still", "yet"]
const NEGATION_WORDS := ["no", "not", "never", "don't", "can't", "cannot", "won't", "stop", "inoperable"]
const WH_WORDS := ["who", "what", "where", "when", "why", "how", "which"]
const WARM_CUES := ["good", "great", "clear", "congratulations", "excellent", "well", "proud", "safe", "achieved", "victory", "welcome"]
const SERIOUS_CUES := ["hit", "damaged", "destroyed", "overheating", "danger", "alarm", "loss", "failed", "inoperable", "lost", "enemy", "dead", "killed", "bad"]

const ZERO_PERF := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

var _timeline_cache: Dictionary = {}
var _gesture_cache: Dictionary = {}


static func _emit_score(phone: String, cue_shape: String) -> float:
	if phone == "L" and cue_shape == "H": return 3.4
	if (phone == "AA" or phone == "AE") and cue_shape == "D": return 3.3
	if phone == "AO" and cue_shape in ["D", "E", "F"]: return 2.4
	if phone in ["UW", "OW", "W"] and cue_shape == "F": return 3.4
	if phone in ["IY", "EH"] and cue_shape == "C": return 2.9
	var cls: String = PHONE_CLASS.get(phone, "VOWEL_OPEN")
	var row: Dictionary = EMIT_BY_CLASS.get(cls, EMIT_BY_CLASS["VOWEL_OPEN"])
	return float(row.get(cue_shape, 0.0))


static func _append_plural_s(phones: Array) -> Array:
	if phones.is_empty(): return ["S"]
	var last: String = phones[phones.size() - 1]
	if last in SIBILANT_END: return phones + ["IH", "Z"]
	if last in VOICELESS_END: return phones + ["S"]
	return phones + ["Z"]


static func _append_past_ed(phones: Array) -> Array:
	if phones.is_empty(): return ["D"]
	var last: String = phones[phones.size() - 1]
	if last == "T" or last == "D": return phones + ["IH", "D"]
	if last in ["P", "K", "F", "S", "SH", "CH", "TH"]: return phones + ["T"]
	return phones + ["D"]


static func word_to_phones(word: String) -> Array:
	var w := word.to_lower().replace("\u2019", "'").strip_edges()
	while w.begins_with("'"): w = w.substr(1)
	while w.ends_with("'"): w = w.substr(0, w.length() - 1)
	if w.is_empty(): return []
	if WORD_DICT.has(w): return WORD_DICT[w].duplicate()

	# Expand numeric bearing strings ("048", "215") and alphanumeric military designations ("M113", "T80", "M1A1", "BMP2")
	var has_digit := false
	for ci in w.length():
		if w[ci] >= "0" and w[ci] <= "9":
			has_digit = true
			break
	if has_digit:
		var digit_map := {
			"0": ["Z", "IH", "R", "OW", "UW"], "1": ["W", "AH", "N"], "2": ["T", "UW"],
			"3": ["TH", "R", "IY"], "4": ["F", "AO", "R"], "5": ["F", "AA", "IY", "V"],
			"6": ["S", "IH", "K", "S"], "7": ["S", "EH", "V", "AH", "N"],
			"8": ["EH", "IY", "T"], "9": ["N", "AA", "IY", "N"],
		}
		var letter_map := {
			"a": ["EH", "IY"], "b": ["B", "IY"], "c": ["S", "IY"], "d": ["D", "IY"],
			"e": ["IY"], "f": ["EH", "F"], "g": ["JH", "IY"], "h": ["EH", "IY", "CH"],
			"i": ["AA", "IY"], "j": ["JH", "EH", "IY"], "k": ["K", "EH", "IY"], "l": ["EH", "L"],
			"m": ["EH", "M"], "n": ["EH", "N"], "o": ["OW", "UW"], "p": ["P", "IY"],
			"q": ["K", "Y", "UW"], "r": ["AA", "R"], "s": ["EH", "S"], "t": ["T", "IY"],
			"u": ["Y", "UW"], "v": ["V", "IY"], "w": ["D", "AH", "B", "AH", "L", "Y", "UW"],
			"x": ["EH", "K", "S"], "y": ["W", "AA", "IY"], "z": ["Z", "IY"],
		}
		var exp_phones: Array = []
		var alpha_run := ""
		for ci in w.length():
			var c := w[ci]
			if digit_map.has(c):
				if not alpha_run.is_empty():
					if WORD_DICT.has(alpha_run):
						exp_phones.append_array(WORD_DICT[alpha_run])
					else:
						for ai in alpha_run.length():
							if letter_map.has(alpha_run[ai]):
								exp_phones.append_array(letter_map[alpha_run[ai]])
					alpha_run = ""
				exp_phones.append_array(digit_map[c])
			elif c >= "a" and c <= "z":
				alpha_run += c
		if not alpha_run.is_empty():
			if WORD_DICT.has(alpha_run):
				exp_phones.append_array(WORD_DICT[alpha_run])
			else:
				for ai in alpha_run.length():
					if letter_map.has(alpha_run[ai]):
						exp_phones.append_array(letter_map[alpha_run[ai]])
		if not exp_phones.is_empty():
			return exp_phones

	if "'" in w:
		if w.ends_with("'s") and w.length() > 2:
			return _append_plural_s(word_to_phones(w.substr(0, w.length() - 2)))
		if w.ends_with("'ve") and w.length() > 3:
			return word_to_phones(w.substr(0, w.length() - 3)) + ["V"]
		if w.ends_with("'re") and w.length() > 3:
			return word_to_phones(w.substr(0, w.length() - 3)) + ["R"]
		if w.ends_with("'ll") and w.length() > 3:
			return word_to_phones(w.substr(0, w.length() - 3)) + ["AH", "L"]
		if w.ends_with("n't") and w.length() > 3:
			return word_to_phones(w.substr(0, w.length() - 3)) + ["AH", "N", "T"]
		w = w.replace("'", "")
		if WORD_DICT.has(w): return WORD_DICT[w].duplicate()

	var lw := w.length()
	if lw >= 4:
		if w.ends_with("s") and not w.ends_with("ss") and WORD_DICT.has(w.substr(0, lw - 1)):
			return _append_plural_s(WORD_DICT[w.substr(0, lw - 1)].duplicate())
		if w.ends_with("ed") and lw >= 5:
			if WORD_DICT.has(w.substr(0, lw - 1)): return _append_past_ed(WORD_DICT[w.substr(0, lw - 1)].duplicate())
			if WORD_DICT.has(w.substr(0, lw - 2)): return _append_past_ed(WORD_DICT[w.substr(0, lw - 2)].duplicate())
		if w.ends_with("ing") and lw >= 6:
			if WORD_DICT.has(w.substr(0, lw - 3)): return WORD_DICT[w.substr(0, lw - 3)].duplicate() + ["IH", "NG"]
			if WORD_DICT.has(w.substr(0, lw - 3) + "e"): return WORD_DICT[w.substr(0, lw - 3) + "e"].duplicate() + ["IH", "NG"]

	# Rule-based English letter-to-sound fallback
	var phones: Array = []
	var i := 0
	var n := w.length()
	while i < n:
		var rem := w.substr(i)
		if rem.begins_with("tion"): phones.append_array(["SH", "AH", "N"]); i += 4; continue
		if rem.begins_with("sion"): phones.append_array(["ZH", "AH", "N"]); i += 4; continue
		if rem.begins_with("ture"): phones.append_array(["CH", "ER"]); i += 4; continue
		if rem.begins_with("igh"): phones.append_array(["AA", "IY"]); i += 3; continue
		if rem.begins_with("tch"): phones.append("CH"); i += 3; continue
		if rem.begins_with("dge"): phones.append("JH"); i += 3; continue
		if rem == "ing" and i >= 2: phones.append_array(["IH", "NG"]); i += 3; continue
		if rem.begins_with("sh"): phones.append("SH"); i += 2; continue
		if rem.begins_with("ch"): phones.append("CH"); i += 2; continue
		if rem.begins_with("th"): phones.append("DH" if (i > 0 and i + 2 < n and w[i + 2] == "e") else "TH"); i += 2; continue
		if rem.begins_with("ph"): phones.append("F"); i += 2; continue
		if rem.begins_with("wh"): phones.append("HH" if (i + 2 < n and w[i + 2] == "o") else "W"); i += 2; continue
		if rem.begins_with("ng"):
			if i + 2 < n and w[i + 2] in "eiy": phones.append_array(["N", "JH"])
			else: phones.append("NG")
			i += 2; continue
		if rem.begins_with("ck"): phones.append("K"); i += 2; continue
		if rem.begins_with("qu"): phones.append_array(["K", "W"]); i += 2; continue
		if rem.begins_with("ee") or rem.begins_with("ea"): phones.append("IY"); i += 2; continue
		if rem.begins_with("oo"): phones.append("UW"); i += 2; continue
		if rem.begins_with("ou"): phones.append_array(["AA", "UW"]); i += 2; continue
		if rem.begins_with("ow"): phones.append_array(["OW", "UW"]); i += 2; continue
		if rem.begins_with("oi") or rem.begins_with("oy"): phones.append_array(["AO", "IY"]); i += 2; continue
		if rem.begins_with("ai") or rem.begins_with("ay"): phones.append_array(["EH", "IY"]); i += 2; continue
		if rem.begins_with("au") or rem.begins_with("aw"): phones.append("AO"); i += 2; continue
		if rem.begins_with("oa"): phones.append_array(["OW", "UW"]); i += 2; continue
		if rem.begins_with("er") or rem.begins_with("ir") or rem.begins_with("ur"):
			if i + 2 == n or w[i + 2] not in "aeiou": phones.append("ER"); i += 2; continue
		if rem.begins_with("ar") and (i + 2 == n or w[i + 2] not in "aeiou"): phones.append_array(["AA", "R"]); i += 2; continue
		if rem.begins_with("or") and (i + 2 == n or w[i + 2] not in "aeiou"): phones.append_array(["AO", "R"]); i += 2; continue
		var ch := w[i]
		var nxt := w[i + 1] if i + 1 < n else ""
		if ch == nxt and ch not in "aeiou": i += 1; continue
		var silent_e := false
		if not nxt.is_empty() and nxt not in "aeiou" and i + 2 < n and w[i + 2] == "e":
			if i + 3 == n or (i + 4 == n and w[i + 3] in "sd"): silent_e = true
		match ch:
			"a": phones.append_array(["EH", "IY"] if silent_e else ["AE"])
			"e":
				if i == n - 1 and n > 2: pass
				elif i == n - 1: phones.append("IY")
				else: phones.append("EH")
			"i": phones.append_array(["AA", "IY"] if silent_e else ["IH"])
			"o": phones.append_array(["OW", "UW"] if (silent_e or (i == n - 1 and n > 2)) else ["AA"])
			"u": phones.append_array(["UW"] if silent_e else ["AH"])
			"y": phones.append("Y" if i == 0 else ("IY" if i == n - 1 else "IH"))
			"c": phones.append("S" if (not nxt.is_empty() and nxt in "eiy") else "K")
			"g": phones.append("JH" if (not nxt.is_empty() and nxt in "eiy") else "G")
			"x": phones.append_array(["K", "S"])
			"j": phones.append("JH")
			"q": phones.append("K")
			"h":
				if i == 0 or w[i - 1] in "aeiou": phones.append("HH")
			"s":
				if i == n - 1 and n >= 3 and w[i - 1] not in "sui" and not phones.is_empty() and phones[phones.size() - 1] not in ["P", "T", "K", "F", "TH", "S", "SH", "CH"]:
					phones.append("Z")
				else:
					phones.append("S")
			"p", "b", "m", "f", "v", "t", "d", "n", "l", "z", "r", "w", "k":
				phones.append(ch.to_upper())
		i += 1
	return phones if not phones.is_empty() else ["AH"]


static func _tokenize(text: String) -> Array:
	var tokens: Array = []
	var cur := ""
	for i in text.length():
		var c := text[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "'":
			cur += c
		else:
			if not cur.is_empty():
				tokens.append(cur)
				cur = ""
			if c in ".!?;:,":
				tokens.append(c)
	if not cur.is_empty():
		tokens.append(cur)
	return tokens


static func text_to_prosodic_phones(text: String) -> Array:
	var tokens := _tokenize(text)
	if tokens.is_empty(): return []
	var clauses: Array = []
	var cur_words: Array = []
	for tok: String in tokens:
		if tok in [".", "!", "?", ";", ":"]:
			if not cur_words.is_empty():
				clauses.append([cur_words, tok])
				cur_words = []
		elif tok == ",":
			if not cur_words.is_empty():
				cur_words[cur_words.size() - 1][2] = true
		else:
			var lw := tok.to_lower().strip_edges()
			while lw.begins_with("'"): lw = lw.substr(1)
			while lw.ends_with("'"): lw = lw.substr(0, lw.length() - 1)
			if not lw.is_empty():
				cur_words.append([tok, lw, false])
	if not cur_words.is_empty():
		clauses.append([cur_words, "."])

	var items: Array = []
	for clause in clauses:
		var c_words: Array = clause[0]
		var end_punc: String = clause[1]
		var n_cw := c_words.size()
		if n_cw == 0: continue
		var is_q := (end_punc == "?")
		var is_ex := (end_punc == "!")
		var first_lw: String = c_words[0][1]
		var is_wh_q := is_q and (first_lw in WH_WORDS)

		var warm_hits := 0
		var ser_hits := 0
		for w_entry in c_words:
			if w_entry[1] in WARM_CUES: warm_hits += 1
			if w_entry[1] in SERIOUS_CUES: ser_hits += 1
		var clause_warm := 0.0
		if warm_hits > ser_hits: clause_warm = minf(0.32, 0.16 + 0.08 * float(warm_hits - ser_hits))
		elif ser_hits > warm_hits: clause_warm = -minf(0.24, 0.11 + 0.06 * float(ser_hits - warm_hits))

		var prev_pivot := false
		for wi in n_cw:
			var raw_tok: String = c_words[wi][0]
			var lw: String = c_words[wi][1]
			var is_comma: bool = c_words[wi][2]
			var is_func := lw in FUNCTION_WORDS
			var is_pivot := lw in CONTRAST_PIVOTS
			var is_neg := lw in NEGATION_WORDS
			var is_warm_w := lw in WARM_CUES
			var is_ser_w := lw in SERIOUS_CUES
			var is_caps := raw_tok.length() >= 2 and raw_tok == raw_tok.to_upper()
			var c_pos := float(wi) / maxf(1.0, float(n_cw - 1)) if n_cw > 1 else 1.0
			var wp := word_to_phones(raw_tok)
			if wp.is_empty(): continue

			var first_v := -1
			for pi in wp.size():
				if str(PHONE_CLASS.get(wp[pi], "")).begins_with("VOWEL"):
					first_v = pi
					break

			var base_st := 1.04
			if is_neg or is_pivot or is_caps: base_st = 1.16 if (is_ex or is_caps) else 1.09
			elif is_func: base_st = 0.74
			elif is_ex: base_st = 1.14
			if prev_pivot and not is_func: base_st = minf(1.20, base_st + 0.08)

			var brow_b := 0.0
			if is_q:
				if is_wh_q:
					brow_b = 0.62 if (wi <= 1 and lw in WH_WORDS) else (0.24 + 0.22 * (1.0 - c_pos))
				else:
					brow_b = 0.16 + 0.70 * maxf(0.0, (c_pos - 0.42) / 0.58)
			elif is_ex:
				brow_b = -0.28 if (is_neg or ser_hits > warm_hits) else 0.36
			if is_pivot: brow_b = maxf(brow_b, 0.44)
			if is_neg: brow_b = -0.34 if (is_ex or is_caps or lw in ["never", "no", "stop", "cannot"]) else -0.24
			elif is_ser_w and not is_q and not is_pivot: brow_b = minf(brow_b, -0.12)

			var warm_b := clause_warm
			if is_warm_w: warm_b = maxf(warm_b, 0.42)
			elif is_neg or is_ser_w: warm_b = minf(warm_b, -0.20)

			var is_clause_last := (wi == n_cw - 1) and (n_cw >= 2)
			var n_wp := wp.size()
			for pi in n_wp:
				var st_val := (base_st + 0.14) if ((not is_func or is_neg or is_pivot) and pi == first_v) else base_st
				var taper := 1.0
				if is_clause_last and pi >= maxi(0, n_wp - 2):
					taper = 0.84 if pi == n_wp - 1 else 0.93
				elif is_comma and pi == n_wp - 1:
					taper = 0.90
				items.append([wp[pi], st_val, brow_b, warm_b, taper])
			prev_pivot = is_pivot

	# Cross-word palatalization
	var out: Array = []
	var i := 0
	while i < items.size():
		var cur: Array = items[i]
		var ph: String = cur[0]
		var nxt: String = items[i + 1][0] if i + 1 < items.size() else ""
		if ph == "T" and nxt == "Y": out.append(["CH", maxf(cur[1], items[i + 1][1]), cur[2], cur[3], cur[4]]); i += 2; continue
		if ph == "D" and nxt == "Y": out.append(["JH", maxf(cur[1], items[i + 1][1]), cur[2], cur[3], cur[4]]); i += 2; continue
		if ph == "S" and nxt == "Y": out.append(["SH", maxf(cur[1], items[i + 1][1]), cur[2], cur[3], cur[4]]); i += 2; continue
		if ph == "Z" and nxt == "Y": out.append(["ZH", maxf(cur[1], items[i + 1][1]), cur[2], cur[3], cur[4]]); i += 2; continue
		out.append(cur)
		i += 1
	return out


static func _viterbi_align_island(slice_items: Array, island_cues: Array) -> Array:
	var n_ph := slice_items.size()
	var n_c := island_cues.size()
	if n_ph == 0: return []
	if n_c <= 1:
		var t0 := float(island_cues[0][0]) if n_c == 1 else 0.0
		var t1 := float(island_cues[0][1]) if n_c == 1 else 0.1
		var dur := maxf(0.02, t1 - t0)
		var sw := 0.0
		for it in slice_items: sw += float(PHONE_DUR.get(it[0], 1.0))
		sw = maxf(sw, 1.0)
		var cur := t0
		var out_single: Array = []
		for it in slice_items:
			var d_ph := dur * (float(PHONE_DUR.get(it[0], 1.0)) / sw)
			out_single.append([cur + 0.5 * d_ph, maxf(0.032, d_ph), it[0], it[1], it[2], it[3], it[4]])
			cur += d_ph
		return out_single

	var ph_w: PackedFloat32Array = PackedFloat32Array()
	ph_w.resize(n_ph)
	var tot_pw := 0.0
	for i in n_ph:
		var w := float(PHONE_DUR.get(slice_items[i][0], 1.0))
		ph_w[i] = w
		tot_pw += w
	tot_pw = maxf(tot_pw, 1.0)
	var ph_frac: PackedFloat32Array = PackedFloat32Array()
	ph_frac.resize(n_ph)
	var acc := 0.0
	for i in n_ph:
		ph_frac[i] = (acc + 0.5 * ph_w[i]) / tot_pw
		acc += ph_w[i]

	var t_start := float(island_cues[0][0])
	var t_end := float(island_cues[n_c - 1][1])
	var span := maxf(0.02, t_end - t_start)
	var cue_frac: PackedFloat32Array = PackedFloat32Array()
	cue_frac.resize(n_c)
	for j in n_c:
		cue_frac[j] = ((0.5 * (float(island_cues[j][0]) + float(island_cues[j][1]))) - t_start) / span

	var dp_prev: PackedFloat32Array = PackedFloat32Array()
	dp_prev.resize(n_c)
	var back: Array = []
	for i in n_ph:
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(n_c)
		back.append(row)

	var p0: String = slice_items[0][0]
	for j in n_c:
		var drift := ph_frac[0] - cue_frac[j]
		dp_prev[j] = _emit_score(p0, str(island_cues[j][2])) - 8.5 * drift * drift

	for i in range(1, n_ph):
		var pi: String = slice_items[i][0]
		var pf := ph_frac[i]
		var dp_cur: PackedFloat32Array = PackedFloat32Array()
		dp_cur.resize(n_c)
		var b_row: PackedInt32Array = back[i]
		var best_val := -1e9
		var best_k := 0
		for j in n_c:
			if dp_prev[j] > best_val:
				best_val = dp_prev[j]
				best_k = j
			var jump := j - best_k
			var jump_pen := 0.0 if jump <= 1 else (0.35 * float(jump - 1))
			var drift := pf - cue_frac[j]
			var em := _emit_score(pi, str(island_cues[j][2]))
			dp_cur[j] = best_val + em - 8.5 * drift * drift - jump_pen
			b_row[j] = best_k
		dp_prev = dp_cur

	var best_j := 0
	var best_score := dp_prev[0]
	for j in range(1, n_c):
		if dp_prev[j] > best_score:
			best_score = dp_prev[j]
			best_j = j

	var assign: PackedInt32Array = PackedInt32Array()
	assign.resize(n_ph)
	assign[n_ph - 1] = best_j
	for i in range(n_ph - 1, 0, -1):
		best_j = back[i][best_j]
		assign[i - 1] = best_j

	var out: Array = []
	var idx := 0
	while idx < n_ph:
		var j := assign[idx]
		var k := idx + 1
		while k < n_ph and assign[k] == j:
			k += 1
		var c0 := float(island_cues[j][0])
		var c1 := float(island_cues[j][1])
		var c_dur := maxf(0.024, c1 - c0)
		var gw := 0.0
		for m in range(idx, k): gw += ph_w[m]
		gw = maxf(gw, 1.0)
		var cur := c0
		for m in range(idx, k):
			var it: Array = slice_items[m]
			var d_ph := c_dur * (ph_w[m] / gw)
			out.append([cur + 0.5 * d_ph, maxf(0.030, d_ph), it[0], it[1], it[2], it[3], it[4]])
			cur += d_ph
		idx = k
	return out


static func _rms_peak_in_span(energy: Array, t0: float, t1: float) -> Vector2:
	var n := energy.size()
	if n < 2 or t1 <= t0 + 0.06:
		return Vector2(-1.0, 0.0)
	var i0 := clampi(int(floor((t0 + 0.02) * 25.0)), 0, n - 1)
	var i1 := clampi(int(ceil((t1 - 0.02) * 25.0)), i0, n - 1)
	var best_i := -1
	var best_e := -1.0
	for idx in range(i0, i1 + 1):
		var ev := float(energy[idx])
		if ev > best_e:
			best_e = ev
			best_i = idx
	if best_i < 0 or best_e < 20.0:
		return Vector2(-1.0, 0.0)
	return Vector2(clampf((float(best_i) + 0.5) / 25.0, t0 + 0.03, t1 - 0.03), best_e)


static func _sib_peak_in_span(sib: Array, t0: float, t1: float) -> Vector2:
	var n := sib.size()
	if n < 2 or t1 <= t0 + 0.05:
		return Vector2(-1.0, 0.0)
	var i0 := clampi(int(floor(t0 * 25.0)), 0, n - 1)
	var i1 := clampi(int(ceil(t1 * 25.0)), i0, n - 1)
	var best_i := -1
	var best_s := -1.0
	for idx in range(i0, i1 + 1):
		var sv := float(sib[idx])
		if sv > best_s:
			best_s = sv
			best_i = idx
	if best_i < 0 or best_s < 42.0:
		return Vector2(-1.0, 0.0)
	return Vector2(clampf((float(best_i) + 0.5) / 25.0, t0 + 0.015, t1 - 0.015), best_s)


static func _primary_vowel_index(w_ph: Array) -> int:
	var best_idx := -1
	var best_rank := 0
	for pi in w_ph.size():
		var ph := str(w_ph[pi])
		var rank := 0
		if ph in ["AA", "AE", "AO"]: rank = 5
		elif ph in ["EH", "OW", "IY"]: rank = 4
		elif ph in ["UW", "AH", "ER"]: rank = 3
		elif ph in ["IH", "UH"]: rank = 2
		if rank > best_rank:
			best_rank = rank
			best_idx = pi
	return best_idx


func build_timeline(line_id: String, text: String, duration: float, cues: Array = [], words: Array = [], energy: Array = [], sib: Array = []) -> Dictionary:
	var cache_key := "%s|%s|%.3f|%d|%d|%d|%d" % [line_id, text, duration, cues.size(), words.size(), energy.size(), sib.size()]
	if _timeline_cache.has(cache_key):
		return _timeline_cache[cache_key]

	# 1. Extract speech islands from acoustic cues (or build deterministic text-clock island)
	var islands: Array = []
	var cur_start := -1.0
	var cur_end := -1.0
	var cur_cues: Array = []
	for c in cues:
		if not c is Array or c.size() < 3: continue
		var t0 := float(c[0])
		var t1 := float(c[1])
		var sh := str(c[2])
		if t1 <= t0: continue
		if sh == "X":
			if cur_start >= 0.0 and (t1 - t0) >= 0.085:
				islands.append([cur_start, cur_end, cur_cues])
				cur_start = -1.0; cur_end = -1.0; cur_cues = []
			elif cur_start >= 0.0:
				cur_end = t1
		else:
			if cur_start < 0.0: cur_start = t0
			cur_end = t1
			cur_cues.append([t0, t1, sh])
	if cur_start >= 0.0 and not cur_cues.is_empty():
		islands.append([cur_start, cur_end, cur_cues])

	var prosodic_items := text_to_prosodic_phones(text)
	if islands.is_empty():
		if duration <= 0.05:
			var empty_res := {"centers": PackedFloat32Array(), "events": []}
			_timeline_cache[cache_key] = empty_res
			return empty_res
		islands.append([0.04, maxf(0.12, duration - 0.06), [[0.04, maxf(0.12, duration - 0.06), "C"]]])

	# 2. Align prosodic phones — prefer EXACT acoustic word-level forced timestamps when available!
	var events: Array = [] # [center, dur, ph, stress, brow_b, warm_b, taper, breath_flag]
	var rhubarb_map := {"A": "M", "B": "IH", "C": "EH", "D": "AA", "E": "AO", "F": "OW", "G": "F", "H": "L", "X": "SIL"}
	if not words.is_empty():
		var is_q := "?" in text
		var is_ex := "!" in text
		var first_w0 := float(words[0][0]) if words[0] is Array and words[0].size() >= 3 else 0.05
		if first_w0 >= 0.025:
			events.append([maxf(0.0, first_w0 - 0.090), 0.175, "SIL", 0.0, 0.0, 0.0, 1.0, 1.0])
		var prev_end := -1.0
		var n_w := words.size()
		for wi in n_w:
			var we = words[wi]
			if not we is Array or we.size() < 3: continue
			var wt0 := float(we[0])
			var wt1 := maxf(wt0 + 0.04, float(we[1]))
			var wtxt := str(we[2])
			var lw := wtxt.to_lower()
			if prev_end >= 0.0:
				var gap_w := wt0 - prev_end
				if gap_w >= 0.24:
					events.append([prev_end + 0.050, 0.095, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
					events.append([wt0 - 0.085, 0.165, "SIL", 0.0, 0.0, 0.0, 1.0, 0.85])
				elif gap_w >= 0.090:
					events.append([0.5 * (prev_end + wt0), maxf(0.075, gap_w), "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
			var w_ph := word_to_phones(wtxt)
			if w_ph.is_empty():
				prev_end = wt1
				continue
			var tot_dw := 0.0
			for ph_s in w_ph:
				tot_dw += float(PHONE_DUR.get(ph_s, 1.0))
			tot_dw = maxf(tot_dw, 1.0)
			var is_neg := lw in NEGATION_WORDS
			var is_func := lw in FUNCTION_WORDS
			var base_st := 0.78 if is_func else (1.16 if (is_neg or is_ex) else 1.04)
			var br_b := -0.26 if is_neg else ((0.42 if float(wi) / maxf(float(n_w), 1.0) > 0.55 else 0.15) if is_q else (0.18 if is_ex else 0.0))
			var wm_b := 0.35 if lw in WARM_CUES else (-0.18 if (is_neg or lw in SERIOUS_CUES) else 0.0)
			var w_span := wt1 - wt0
			var v_idx := _primary_vowel_index(w_ph) if w_ph.size() >= 2 and w_span >= 0.18 else -1
			var pk := _rms_peak_in_span(energy, wt0, wt1) if (v_idx >= 0 and not energy.is_empty()) else Vector2(-1.0, 0.0)
			var pre_w := 0.0
			var v_w := 0.0
			var post_w := 0.0
			if pk.x > 0.0 and v_idx >= 0:
				for pi in w_ph.size():
					var dw_i := float(PHONE_DUR.get(w_ph[pi], 1.0))
					if pi < v_idx: pre_w += dw_i
					elif pi == v_idx: v_w = dw_i
					else: post_w += dw_i
			var use_snap := pk.x > 0.0 and v_idx >= 0 and v_w > 0.0
			var v_dur_nom := w_span * (v_w / tot_dw) if use_snap else 0.0
			var v_ctr_nom := wt0 + w_span * ((pre_w + 0.5 * v_w) / tot_dw) if use_snap else 0.0
			var min_pre := float(v_idx) * 0.026
			var min_post := float(w_ph.size() - 1 - v_idx) * 0.026
			var v_ctr_snap := clampf(lerpf(v_ctr_nom, pk.x, 0.68), wt0 + min_pre + 0.5 * v_dur_nom, wt1 - min_post - 0.5 * v_dur_nom) if use_snap else 0.0
			var pre_span := maxf(min_pre, v_ctr_snap - 0.5 * v_dur_nom - wt0) if use_snap else 0.0
			var post_span := maxf(min_post, wt1 - (v_ctr_snap + 0.5 * v_dur_nom)) if use_snap else 0.0
			var cur_t := wt0
			var word_ev_start := events.size()
			for pi in w_ph.size():
				var ph_s: String = w_ph[pi]
				var d_p := w_span * (float(PHONE_DUR.get(ph_s, 1.0)) / tot_dw)
				if use_snap:
					if pi < v_idx and pre_w > 0.0:
						d_p = pre_span * (float(PHONE_DUR.get(ph_s, 1.0)) / pre_w)
					elif pi == v_idx:
						d_p = maxf(0.036, v_dur_nom)
					elif pi > v_idx and post_w > 0.0:
						d_p = post_span * (float(PHONE_DUR.get(ph_s, 1.0)) / post_w)
				var tp_v := 0.86 if (wi == n_w - 1 and pi == w_ph.size() - 1) else 1.0
				events.append([cur_t + 0.5 * d_p, maxf(0.026, d_p), ph_s, base_st, br_b, wm_b, tp_v, 0.0])
				cur_t += d_p
			# Snap prominent sibilant/fricative phoneme (S/Z/SH/CH/F/V) onto real 25Hz sibilant burst peak inside word!
			if not sib.is_empty() and w_span >= 0.14:
				var sib_pk := _sib_peak_in_span(sib, wt0, wt1)
				if sib_pk.x > 0.0:
					var best_ev_i := -1
					var best_dist := 99.0
					for ei in range(word_ev_start, events.size()):
						var eph := str(events[ei][2])
						if eph in ["S", "Z", "SH", "ZH", "CH", "JH", "F", "V"]:
							var dist := absf(float(events[ei][0]) - sib_pk.x)
							if dist < best_dist:
								best_dist = dist
								best_ev_i = ei
					if best_ev_i >= 0 and best_dist < 0.14:
						var lo_c := (float(events[best_ev_i - 1][0]) + 0.022) if best_ev_i > word_ev_start else (wt0 + 0.015)
						var hi_c := (float(events[best_ev_i + 1][0]) - 0.022) if best_ev_i + 1 < events.size() else (wt1 - 0.015)
						if hi_c > lo_c:
							events[best_ev_i][0] = clampf(lerpf(float(events[best_ev_i][0]), sib_pk.x, 0.72), lo_c, hi_c)
			prev_end = wt1
		if prev_end >= 0.0:
			events.append([prev_end + 0.045, 0.095, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
			events.append([prev_end + 0.115, 0.115, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
	elif prosodic_items.is_empty():
		var first_on := float(islands[0][0])
		if first_on >= 0.025:
			events.append([maxf(0.0, first_on - 0.090), 0.175, "SIL", 0.0, 0.0, 0.0, 1.0, 1.0])
		for c in cues:
			if c is Array and c.size() >= 3 and float(c[1]) > float(c[0]):
				var t0 := float(c[0]); var t1 := float(c[1])
				events.append([0.5 * (t0 + t1), maxf(0.035, t1 - t0), rhubarb_map.get(str(c[2]), "SIL"), 1.0, 0.0, 0.0, 1.0, 0.0])
		var last_end := float(islands[islands.size() - 1][1])
		events.append([last_end + 0.050, 0.10, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
	else:
		var total_speech_dur := 0.0
		for isl in islands: total_speech_dur += maxf(0.02, float(isl[1]) - float(isl[0]))
		var total_w := 0.0
		for it in prosodic_items: total_w += float(PHONE_DUR.get(it[0], 1.0))

		var first_on := float(islands[0][0])
		if first_on >= 0.025:
			events.append([maxf(0.0, first_on - 0.090), 0.175, "SIL", 0.0, 0.0, 0.0, 1.0, 1.0])
		elif first_on >= 0.0:
			events.append([first_on - 0.090, 0.165, "SIL", 0.0, 0.0, 0.0, 1.0, 0.80])

		var p_idx := 0
		var n_phones := prosodic_items.size()
		var cum_target_w := 0.0
		var w_acc := 0.0
		for idx_is in islands.size():
			var a := float(islands[idx_is][0])
			var b := float(islands[idx_is][1])
			var is_cues: Array = islands[idx_is][2]
			var slice_items: Array = []
			if idx_is == islands.size() - 1:
				slice_items = prosodic_items.slice(p_idx)
				p_idx = n_phones
			else:
				cum_target_w += (maxf(0.02, b - a) / maxf(total_speech_dur, 1e-4)) * total_w
				while p_idx < n_phones:
					var pw := float(PHONE_DUR.get(prosodic_items[p_idx][0], 1.0))
					if not slice_items.is_empty() and (w_acc + pw * 0.5) > cum_target_w:
						break
					slice_items.append(prosodic_items[p_idx])
					w_acc += pw
					p_idx += 1
				if slice_items.is_empty() and p_idx < n_phones:
					slice_items.append(prosodic_items[p_idx])
					w_acc += float(PHONE_DUR.get(prosodic_items[p_idx][0], 1.0))
					p_idx += 1

			var aligned := _viterbi_align_island(slice_items, is_cues)
			var n_al := aligned.size()
			for ai in n_al:
				var al: Array = aligned[ai]
				var tp_v := float(al[6])
				if n_al >= 4 and ai == n_al - 1: tp_v = minf(tp_v, 0.82)
				elif n_al >= 4 and ai == n_al - 2: tp_v = minf(tp_v, 0.92)
				events.append([al[0], al[1], al[2], al[3], al[4], al[5], tp_v, 0.0])

			if idx_is + 1 < islands.size():
				var gap_b := float(islands[idx_is + 1][0])
				var gap_d := gap_b - b
				if gap_d >= 0.26:
					events.append([b + 0.055, 0.10, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
					events.append([gap_b - 0.090, 0.175, "SIL", 0.0, 0.0, 0.0, 1.0, 0.90])
				elif gap_d >= 0.085:
					events.append([0.5 * (b + gap_b), maxf(0.08, gap_d), "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])

		var t_last := float(islands[islands.size() - 1][1])
		events.append([t_last + 0.045, 0.095, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])
		events.append([t_last + 0.115, 0.115, "SIL", 0.0, 0.0, 0.0, 1.0, 0.0])

	# Split long holds (>0.20s) so local +/-280ms kernel stays continuous
	var holds: Array = []
	for ev in events:
		if float(ev[1]) <= 0.20 or ev[2] == "SIL":
			holds.append(ev)
			continue
		var count := int(ceil(float(ev[1]) / 0.18))
		var span_h := float(ev[1]) / float(count)
		for hi in count:
			holds.append([float(ev[0]) + (float(hi) + 0.5 - float(count) * 0.5) * span_h, span_h, ev[2], ev[3], ev[4], ev[5], ev[6], ev[7]])
	holds.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

	# 3. Compile coarticulated evaluation tuples
	var n_ev := holds.size()
	var compiled: Array = []
	var centers := PackedFloat32Array()
	centers.resize(n_ev)
	for idx_ev in n_ev:
		var ev: Array = holds[idx_ev]
		var center := float(ev[0])
		var d_ph := float(ev[1])
		var ph: String = ev[2]
		var st_v := float(ev[3])
		var br_b := float(ev[4])
		var wm_b := float(ev[5])
		var tp_v := float(ev[6])
		var br_flag := float(ev[7])
		var cls: String = PHONE_CLASS.get(ph, "VOWEL_OPEN")
		var half_d := maxf(0.022, d_ph * 0.50)
		var nxt_ph: String = holds[idx_ev + 1][2] if (idx_ev + 1 < n_ev) else "SIL"
		var prv_ph: String = holds[idx_ev - 1][2] if (idx_ev > 0) else "SIL"
		var nxt_cls: String = PHONE_CLASS.get(nxt_ph, "SIL")

		var tau_pre := maxf(0.046, half_d * 1.22)
		var tau_post := maxf(0.042, half_d * 1.10)
		if cls in ["BILABIAL", "LABIODENT"]:
			tau_pre = maxf(0.040, half_d * 1.02)
			tau_post = maxf(0.030, half_d * (0.76 if (ph in ["P", "B"] and nxt_cls.begins_with("VOWEL")) else 0.88))
		elif ph in ["T", "D"] and nxt_cls.begins_with("VOWEL"):
			tau_pre = maxf(0.028, half_d * 0.92)
			tau_post = maxf(0.024, half_d * 0.78)
		elif ph in ["K", "G"] and nxt_cls.begins_with("VOWEL"):
			tau_pre = maxf(0.032, half_d * 1.00)
			tau_post = maxf(0.026, half_d * 0.84)
		elif cls in ["VOWEL_RND", "ROUND_GL", "PAL_SIB"]:
			tau_pre = maxf(0.052, half_d * 1.18)
			tau_post = maxf(0.042, half_d * 1.04)

		var bt: Array = PHONEME_TARGETS.get(ph, PHONEME_TARGETS["SIL"])
		var t0 := float(bt[0]); var t1 := float(bt[1]); var t2 := float(bt[2]); var t3 := float(bt[3])
		var t4 := float(bt[4]); var t5 := float(bt[5]); var t6 := float(bt[6])
		var t7 := float(bt[7]); var t8 := float(bt[8]); var t9 := float(bt[9])

		# Bell-Berti & Harris anticipatory rounding & front-vowel spreading
		var rnd_applied := false
		if ph in TRANSPARENT_RND:
			var rnd_ph := ""
			var rnd_dist := 0
			for step_i in [1, 2]:
				if idx_ev + step_i >= n_ev: break
				var cand: String = holds[idx_ev + step_i][2]
				if cand == "SIL": break
				if cand in ROUNDED_TRIGGERS:
					rnd_ph = cand; rnd_dist = step_i; break
				if cand not in TRANSPARENT_RND: break
			if not rnd_ph.is_empty():
				var gain := 0.20 if rnd_dist == 1 else 0.075
				var rt: Array = PHONEME_TARGETS[rnd_ph]
				t2 = maxf(t2, float(rt[2]) * gain)
				t1 = maxf(-0.26, t1 * (1.0 - gain) + float(rt[1]) * gain)
				rnd_applied = true
		if not rnd_applied and ph in TRANSPARENT_SPR:
			var spr_ph := ""
			var spr_dist := 0
			for step_i in [1, 2]:
				if idx_ev + step_i >= n_ev: break
				var cand: String = holds[idx_ev + step_i][2]
				if cand == "SIL": break
				if cand in SPREAD_TRIGGERS:
					spr_ph = cand; spr_dist = step_i; break
				if cand not in TRANSPARENT_SPR: break
			if not spr_ph.is_empty():
				var is_hi := spr_ph in ["IY", "Y", "PAL"]
				var sp_gain := (0.15 if is_hi else 0.09) if spr_dist == 1 else (0.08 if is_hi else 0.04)
				t1 = minf(1.0, t1 + sp_gain)
				t3 = minf(1.0, t3 + (0.08 if spr_dist == 1 else 0.04))

		if cls.begins_with("VOWEL"):
			var s_mul := clampf(st_v, 0.66, 1.18) * tp_v
			t0 = minf(1.0, t0 * s_mul)
			t1 = clampf(t1 * (0.85 + 0.15 * s_mul), -1.0, 1.0)
			t2 = minf(1.0, t2 * (0.85 + 0.15 * s_mul))
			t3 = minf(1.0, t3 * s_mul)
		elif br_flag > 0.1:
			t0 = 0.08 * br_flag; t1 = 0.02; t3 = 0.04 * br_flag
		elif tp_v < 0.99 and ph != "SIL":
			t0 *= tp_v; t1 *= (0.88 + 0.12 * tp_v); t3 *= tp_v

		var dom: Array = CLASS_DOM.get(cls, CLASS_DOM["VOWEL_OPEN"])
		var is_sil := (ph == "SIL")
		var pros_e := 0.0
		var brow_e := 0.10 * br_flag
		var warm_e := 0.0
		if not is_sil:
			var v_boost := 1.0 if cls.begins_with("VOWEL") else 0.45
			pros_e = clampf((st_v - 0.40) * 0.95 * v_boost * tp_v, 0.0, 1.0)
			var stress_lift := maxf(0.0, st_v - 1.02) * 1.15 * v_boost if br_b >= 0.0 else 0.0
			brow_e = clampf(stress_lift + br_b, -0.5, 1.0)
			warm_e = clampf(wm_b + maxf(0.0, t1) * 0.08, -0.3, 0.08) if wm_b < -0.05 else clampf(wm_b + t1 * 0.34 + pros_e * 0.14, -0.3, 0.8)

		centers[idx_ev] = center
		compiled.append({
			"c": center, "ph": ph, "nxt_v": nxt_cls.begins_with("VOWEL"),
			"ipre": 1.0 / maxf(tau_pre, 0.018), "ipost": 1.0 / maxf(tau_post, 0.018),
			"pros": pros_e, "brow": brow_e, "br": br_flag, "warm": warm_e, "sil": is_sil,
			"dm": dom,
			"nt": [dom[0]*t0, dom[1]*t1, dom[2]*t2, dom[3]*t3, dom[4]*t4, dom[5]*t5, dom[6]*t6, dom[7]*t7, dom[7]*t8, dom[7]*t9],
			"t4": t4, "t5": t5,
			"ck": int(CONSTRICTION_KIND.get(ph, 0)),
			"rt": t2 if ph in ROUNDED_TRIGGERS else 0.0,
		})

	var result := {"centers": centers, "events": compiled}
	if _timeline_cache.size() >= 128: _timeline_cache.clear()
	_timeline_cache[cache_key] = result
	return result


func eval_performance(line_id: String, text: String, duration: float, position: float, cues: Array = [], lead_seconds: float = 0.042, words: Array = [], energy: Array = []) -> Array:
	var tl := build_timeline(line_id, text, duration, cues, words, energy)
	var events: Array = tl.events
	if events.is_empty(): return ZERO_PERF.duplicate()
	var centers: PackedFloat32Array = tl.centers
	var t := position + lead_seconds
	if t < centers[0] - 0.28 or t > centers[centers.size() - 1] + 0.22:
		return ZERO_PERF.duplicate()

	var n0 := 0.0; var n1 := 0.0; var n2 := 0.0; var n3 := 0.0; var n4 := 0.0
	var n5 := 0.0; var n6 := 0.0; var n7 := 0.0; var n8 := 0.0; var n9 := 0.0
	var d0 := 0.032; var d1 := 0.032; var d2 := 0.032; var d3 := 0.032
	var d4 := 0.032; var d5 := 0.032; var d6 := 0.032; var d7 := 0.032
	var active_w := 0.0; var sil_w := 0.0
	var p_sum := 0.0; var b_sum := 0.0; var w_sum := 0.0
	var pw_den := 0.0; var bw_den := 0.0; var ww_den := 0.0
	var br_peak := 0.0; var press_peak := 0.0; var tuck_peak := 0.0; var round_peak := 0.0
	var pk_sz := 0.0; var pk_sh := 0.0; var pk_th := 0.0; var pk_tdn := 0.0; var pk_l := 0.0

	for i in events.size():
		var c_t := centers[i]
		if c_t < t - 0.28: continue
		if c_t > t + 0.28: break
		var ev: Dictionary = events[i]
		var dt := t - c_t
		var dt_p := dt * 7.6923077
		var kp := exp(-(dt_p * dt_p))
		var dt_b := (dt + 0.075) * 9.5238095
		var kb := exp(-(dt_b * dt_b))
		var dt_w := (dt - 0.055) * 6.4516129
		var kw := exp(-(dt_w * dt_w))
		p_sum += kp * float(ev.pros); pw_den += kp
		b_sum += kb * float(ev.brow); bw_den += kb
		w_sum += kw * float(ev.warm); ww_den += kw

		var br_e := float(ev.br)
		if br_e > 0.0:
			var ub := dt * 12.5
			br_peak = maxf(br_peak, exp(-(ub * ub)) * br_e)

		var u := (-dt * float(ev.ipre)) if dt < 0.0 else (dt * float(ev.ipost))
		if u >= 2.55: continue
		var k := exp(-(u * u) / (1.0 + 0.12 * u))
		if u > 2.0:
			var fade := (2.55 - u) / 0.55
			k *= fade * fade * (3.0 - 2.0 * fade)

		var ck: int = ev.ck
		var rt := float(ev.rt)
		if ck > 0 or rt > 0.0:
			var pk := k * (2.0 - k)
			match ck:
				1: pk_sz = maxf(pk_sz, pk)
				2: pk_sh = maxf(pk_sh, pk)
				3: pk_th = maxf(pk_th, pk)
				4: pk_tdn = maxf(pk_tdn, pk)
				5: pk_l = maxf(pk_l, pk)
			if rt > 0.0: round_peak = maxf(round_peak, rt * pk)

		var nt: Array = ev.nt
		var dm: Array = ev.dm
		n0 += k * float(nt[0]); n1 += k * float(nt[1]); n2 += k * float(nt[2]); n3 += k * float(nt[3])
		if float(nt[4]) != 0.0:
			n4 += k * float(nt[4])
			tuck_peak = maxf(tuck_peak, float(ev.t4) * k * (2.0 - k))
		if float(nt[5]) != 0.0:
			n5 += k * float(nt[5])
			press_peak = maxf(press_peak, float(ev.t5) * k * (2.0 - k))
		n6 += k * float(nt[6]); n7 += k * float(nt[7]); n8 += k * float(nt[8]); n9 += k * float(nt[9])
		d0 += k * float(dm[0]); d1 += k * float(dm[1]); d2 += k * float(dm[2]); d3 += k * float(dm[3])
		d4 += k * float(dm[4]); d5 += k * float(dm[5]); d6 += k * float(dm[6]); d7 += k * float(dm[7])

		if ev.sil and br_e < 0.1: sil_w += k * 1.8
		else: active_w += k

	var jaw := n0 / d0
	var wid := n1 / d1
	var puk := n2 / d2
	var ulft := n3 / d3
	var tuck := clampf(maxf(tuck_peak, n4 / d4), 0.0, 1.0)
	var press := clampf(maxf(press_peak, n5 / d5), 0.0, 1.0)
	var cln := n6 / d6
	var inv_d7 := 1.0 / d7
	var talv := n7 * inv_d7
	var titd := n8 * inv_d7
	var tpal := n9 * inv_d7

	# VANCE v23.1 natural conversational excursion
	jaw = minf(1.0, pow(maxf(jaw, 0.0), 0.90) * 1.12)
	if ulft > 0.02: ulft = minf(1.0, ulft * 0.96)
	if puk > 0.02: puk = minf(1.0, puk * 0.92)
	if wid > 0.02: wid = minf(1.0, wid * 1.04)
	elif wid < -0.02: wid = maxf(-1.0, wid * 0.86)
	if titd > 0.04: titd = minf(1.0, pow(titd, 0.90) * 1.04)

	# VANCE v25.5 consonant jaw-constriction ceilings
	var c_pull := 0.0
	if pk_sz > 0.0 and jaw > 0.27: c_pull = maxf(c_pull, (jaw - 0.27) * 0.98 * pk_sz)
	if pk_sh > 0.0 and jaw > 0.32: c_pull = maxf(c_pull, (jaw - 0.32) * 0.92 * pk_sh)
	if pk_th > 0.0 and jaw > 0.34: c_pull = maxf(c_pull, (jaw - 0.34) * 0.96 * pk_th)
	if pk_tdn > 0.0 and jaw > 0.36: c_pull = maxf(c_pull, (jaw - 0.36) * 0.88 * pk_tdn)
	if pk_l > 0.0 and jaw > 0.46: c_pull = maxf(c_pull, (jaw - 0.46) * 0.88 * pk_l)
	jaw -= c_pull
	if round_peak > 0.0: puk = maxf(puk, 0.84 * round_peak)

	# Biomechanical JALI constraints (Edwards et al. SIGGRAPH 2016)
	if press > 0.26:
		var closing := minf(1.0, (press - 0.26) / 0.50)
		var cg := 1.0 - closing * closing * (3.0 - 2.0 * closing)
		jaw *= cg; puk *= cg; ulft *= cg; tuck *= cg; talv *= cg; titd *= cg
	if tuck > 0.30:
		var contact := minf(1.0, (tuck - 0.30) / 0.42)
		jaw -= maxf(0.0, jaw - 0.21) * contact * contact * (3.0 - 2.0 * contact)
		ulft = maxf(ulft, tuck * 0.62)
		titd *= maxf(0.0, 1.0 - (tuck - 0.30) * 1.8181818)

	var br_val := 0.0
	if br_peak > 0.0:
		br_val = clampf(br_peak * maxf(0.0, 1.0 - maxf(0.0, jaw - 0.16) * 2.4), 0.0, 1.0)

	var activity := clampf(active_w / maxf(active_w + sil_w, 1e-4), 0.0, 1.0)
	var p_out := clampf(p_sum / maxf(pw_den, 0.25), 0.0, 1.0)
	var b_out := clampf(b_sum / maxf(bw_den, 0.25), -0.5, 1.0)
	var w_out := clampf(w_sum / maxf(ww_den, 0.25), -0.3, 0.8)

	return [
		clampf(jaw, 0.0, 1.0), clampf(wid, -1.0, 1.0), clampf(puk, 0.0, 1.0),
		clampf(ulft, 0.0, 1.0), tuck, press, clampf(cln, 0.0, 1.0),
		clampf(talv, 0.0, 1.0), clampf(titd, 0.0, 1.0), clampf(tpal, 0.0, 1.0),
		activity, p_out, b_out, br_val, w_out,
	]


## Direct ARPAbet phoneme -> 18-class comic manifold (0..17), expanded across 40 hand-inked
## NB3 mouth key tiles + 195 optical-flow interstitials in eval_comic_visemes().
const PHONE_TO_COMIC := {
	"SIL": 0,
	"P": 1, "B": 1, "M": 1,
	"F": 2, "V": 2,
	"IY": 3, "S": 3, "Z": 3, "Y": 3, "PAL": 3,
	"IH": 13, "T": 13, "D": 13, "N": 13,
	"EH": 4, "AH": 4,
	"ER": 14, "UH": 14,
	"AA": 5,
	"AO": 15,
	"OW": 6,
	"UW": 12, "W": 12,
	"TH": 8, "DH": 8, "L": 8,
	"SH": 9, "ZH": 9, "CH": 9, "JH": 9, "R": 9,
	"AE": 10,
	"K": 11, "G": 11, "NG": 11, "HH": 11,
}

static func _sample_25hz(arr: Array, pos: float, fallback: float) -> float:
	if arr.is_empty() or pos < 0.0:
		return fallback
	var n := arr.size()
	var fidx := pos * 25.0
	var i0 := clampi(int(floorf(fidx)), 0, n - 1)
	var i1 := clampi(i0 + 1, 0, n - 1)
	var frac := clampf(fidx - float(i0), 0.0, 1.0)
	return lerpf(float(arr[i0]), float(arr[i1]), frac) * 0.01


## Evaluate smooth Cohen & Massaro coarticulated comic viseme key target (vis_a, vis_b, blend_t)
## across all 40 hand-inked NB3 comic mouth keys with 25Hz spectral sibilant + formant-tilt alignment!
func eval_comic_visemes(line_id: String, text: String, duration: float, position: float, cues: Array = [], lead_seconds: float = 0.041, is_proud: bool = false, _has_closed_tile: bool = false, words: Array = [], energy: Array = [], mood_class: String = "", sib: Array = [], tilt: Array = []) -> Dictionary:
	var rest_idx := 0
	var tl := build_timeline(line_id, text, duration, cues, words, energy, sib)
	var events: Array = tl.events
	if events.is_empty():
		return {"a": rest_idx, "b": rest_idx, "t": 0.0, "activity": 0.0, "openness": 0.0, "sib": 0.0, "tilt": 0.5}
	var centers: PackedFloat32Array = tl.centers
	var t := position + lead_seconds
	if t < centers[0] - 0.22 or t > centers[centers.size() - 1] + 0.18:
		return {"a": rest_idx, "b": rest_idx, "t": 0.0, "activity": 0.0, "openness": 0.0, "sib": 0.0, "tilt": 0.5}

	# Sample real 25Hz spectral sibilant burst & formant brightness at t
	var ac_sib := _sample_25hz(sib, t, -1.0)
	var ac_tilt := _sample_25hz(tilt, t, 0.5)

	# Accumulate temporal dominance weights across 16 base phonetic classes (0..15)
	# Also track active plosive/fricative/lingual release bursts (P/B -> mbp_release, F/V -> fv_open, TH/L -> th_open)
	var w := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var active_sum := 0.0
	var sil_sum := 0.0
	var plos_rel_w := 0.0
	var fv_rel_w := 0.0
	var th_rel_w := 0.0
	for i in events.size():
		var c_t := centers[i]
		if c_t < t - 0.24: continue
		if c_t > t + 0.24: break
		var ev: Dictionary = events[i]
		var dt := t - c_t
		var u := (-dt * float(ev.ipre) * 0.96) if dt < 0.0 else (dt * float(ev.ipost) * 0.96)
		if u >= 2.35: continue
		var k := exp(-(u * u) * 0.95)
		var ph := str(ev.get("ph", "SIL"))
		var nxt_v := bool(ev.get("nxt_v", false))
		if nxt_v and dt > 0.008 and dt < 0.068:
			if ph in ["P", "B"]:
				plos_rel_w = maxf(plos_rel_w, k)
			elif ph in ["F", "V"] and dt > 0.012:
				fv_rel_w = maxf(fv_rel_w, k)
			elif ph in ["TH", "DH", "L"] and dt > 0.014:
				th_rel_w = maxf(th_rel_w, k)
		var vid := int(PHONE_TO_COMIC.get(ph, 4))
		# Classic 2D animation under-articulation: emphasize unmistakable visual anchors
		# (M/B/P, F/V, open vowels, rounded OO/W) and de-emphasize rapid filler consonants (T/D/N/K/G)!
		var sal := 1.0
		if vid == 1: sal = 1.64
		elif vid == 2: sal = 1.50
		elif vid == 9: sal = 1.32
		elif vid == 10: sal = 1.28
		elif vid == 12: sal = 1.44
		elif vid == 8: sal = 1.22
		elif vid == 11: sal = 0.72  # under-articulate K/G/NG/HH so vowels flow cleanly
		elif vid == 13: sal = 0.80  # under-articulate rapid T/D/N/IH filler chatter
		elif vid in [5, 6, 7, 15]: sal = 1.36
		elif vid == 14: sal = 1.15
		elif vid == 0: sal = 1.30 if float(ev.br) < 0.1 else 0.35

		# Real 25Hz spectral acoustic snapping:
		# - Sibilant hiss (> 3.2 kHz) boosts local S/Z/SH/CH/F/V phonemes precisely onto the real burst!
		# - Dark low-F2 formant tilt boosts rounded OH/OO/W; bright high-F1/F2 tilt boosts AA/AE/EE!
		if ac_sib >= 0.0:
			if ac_sib > 0.45 and vid in [2, 3, 9]:
				sal *= (1.0 + (ac_sib - 0.45) * 1.45)
			elif ac_sib < 0.14 and vid in [2, 9]:
				sal *= 0.78
		if not tilt.is_empty():
			if ac_tilt < 0.34 and vid in [6, 7, 12, 14, 15]:
				sal *= (1.0 + (0.34 - ac_tilt) * 1.15)
			elif ac_tilt > 0.68 and vid in [3, 5, 10, 13]:
				sal *= (1.0 + (ac_tilt - 0.68) * 1.10)

		w[vid] += k * sal
		if ev.sil and float(ev.br) < 0.1:
			sil_sum += k * 1.4
		else:
			active_sum += k

	var activity := clampf(active_sum / maxf(active_sum + sil_sum, 1e-4), 0.0, 1.0)
	if activity < 0.14:
		return {"a": rest_idx, "b": rest_idx, "t": 0.0, "activity": activity, "openness": 0.0, "sib": maxf(0.0, ac_sib), "tilt": ac_tilt}

	# Pick primary (a) and runner-up (b) classes
	var best_i := 0; var best_w := -1.0
	var sec_i := 0; var sec_w := -1.0
	for idx in 16:
		var wi := float(w[idx])
		if wi > best_w:
			sec_w = best_w; sec_i = best_i
			best_w = wi; best_i = idx
		elif wi > sec_w:
			sec_w = wi; sec_i = idx

	var tot_ab := maxf(best_w + maxf(sec_w, 0.0), 1e-4)
	var ratio_b := maxf(sec_w, 0.0) / tot_ab
	var u_b := clampf((ratio_b - 0.12) / 0.38, 0.0, 1.0)
	var blend_t := u_b * u_b * (3.0 - 2.0 * u_b) * 0.50

	var is_stern := mood_class in ["stern", "angry", "frustrated"]
	var is_alarmed := mood_class in ["alarmed", "anxious", "worried", "concerned"]

	# Remap to full 40-key emotion-colored hand-inked NB3 mouth ladder!
	var map_vis := func(v: int) -> int:
		if v == 0: return rest_idx
		if is_proud:
			if v == 1: return 17             # proud_mbp
			if v == 2: return 18             # proud_fv
			if v == 8: return 19             # proud_th_l
			if v == 3: return 9              # proud_ee (softened dynamically in engine on unstressed syllables!)
			if v == 13: return 37            # proud_part_2 (warm relaxed, less toothy!)
			if v == 11: return 36            # proud_part_1 (gentle warm smile)
			if v == 4: return 16             # proud_mid
			if v == 10: return 16            # proud_mid (avoid constant wide toothpaste grin on AE!)
			if v == 5: return 10             # proud_open
			if v in [6, 14, 15]: return 38   # proud_oh (warm rounded)
			if v in [7, 9, 12]: return 11    # proud_round
		if v == 12: return 22                # tight_oo (pursed UW/W)
		if is_stern and v == 3: return 20    # grit_ee (controlled stern EE/S)
		if is_stern and v == 4: return 33    # stern_mid (firm commanding mid)
		if is_alarmed and v == 5: return 21  # alarmed_aa (downturned urgent AA)
		if is_alarmed and v == 4: return 35  # alarmed_mid (tense urgent mid)
		if v == 9: return 12                 # sh_ch
		if v == 10: return 14                # ae_smile
		if v == 11: return 15                # k_g_n
		if v == 13: return 25                # mid_wide (IH/T/D/N)
		if v == 14: return 26                # mid_round (ER/UH)
		if v == 15: return 27                # oh_open (AO/AW)
		return v

	var va: int = map_vis.call(best_i)
	var vb: int = map_vis.call(sec_i)
	# Distinct plosive/fricative/lingual release bursts heading into a following vowel:
	# P/B seals on mbp (1) then pops through mbp_release (29), while nasal M holds mbp (1) cleanly!
	if not is_proud:
		if va == 1 and plos_rel_w > 0.42:
			va = 29  # mbp_release plosive lip pop!
		elif va == 2 and fv_rel_w > 0.46:
			va = 30  # fv_open releasing labiodental!
		elif va == 8 and th_rel_w > 0.46:
			va = 31  # th_open releasing lingual!
	elif va == 17 and plos_rel_w > 0.48:
		va = 36      # proud_part_1 smiling plosive release!
	if va == vb:
		blend_t = 0.0

	var open_map := [0.0, 0.05, 0.24, 0.34, 0.54, 0.88, 0.66, 0.44, 0.40, 0.38, 0.64, 0.28, 0.36, 0.42, 0.48, 0.74]
	var openness := clampf(float(open_map[best_i]) * (1.0 - blend_t) + float(open_map[sec_i]) * blend_t, 0.0, 1.0)
	return {"a": va, "b": vb, "t": blend_t, "activity": activity, "openness": openness, "sib": maxf(0.0, ac_sib), "tilt": ac_tilt}


## Evaluate continuous 12-channel Cohen & Massaro comic viseme weight distribution (sum = 1.0).
## Feeds the engine's per-channel attack/release smoother so EVERY phoneme glides with zero snap-backs!
func eval_comic_weights(line_id: String, text: String, duration: float, position: float, cues: Array = [], lead_seconds: float = 0.044, is_proud: bool = false) -> Dictionary:
	var out_w := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var tl := build_timeline(line_id, text, duration, cues)
	var events: Array = tl.events
	if events.is_empty():
		out_w[0] = 1.0
		return {"weights": out_w, "activity": 0.0}
	var centers: PackedFloat32Array = tl.centers
	var t := position + lead_seconds
	if t < centers[0] - 0.24 or t > centers[centers.size() - 1] + 0.20:
		out_w[0] = 1.0
		return {"weights": out_w, "activity": 0.0}

	var w9 := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var active_sum := 0.0
	var sil_sum := 0.0
	for i in events.size():
		var c_t := centers[i]
		if c_t < t - 0.26: continue
		if c_t > t + 0.26: break
		var ev: Dictionary = events[i]
		var dt := t - c_t
		var u := (-dt * float(ev.ipre) * 0.90) if dt < 0.0 else (dt * float(ev.ipost) * 0.90)
		if u >= 2.45: continue
		var k := exp(-(u * u) * 0.92)
		var ph := str(ev.get("ph", "SIL"))
		var vid := int(PHONE_TO_COMIC.get(ph, 4))
		if vid == 12: vid = 7
		elif vid == 13: vid = 3
		elif vid == 14: vid = 4
		elif vid == 15: vid = 6
		var sal := 1.0
		if vid == 1: sal = 1.65
		elif vid == 2: sal = 1.55
		elif vid == 9: sal = 1.45
		elif vid == 10: sal = 1.38
		elif vid == 8: sal = 1.35
		elif vid == 11: sal = 1.25
		elif vid in [5, 6, 7]: sal = 1.28
		elif vid == 0: sal = 1.25 if float(ev.br) < 0.1 else 0.30
		w9[vid] += k * sal
		if ev.sil and float(ev.br) < 0.1:
			sil_sum += k * 1.35
		else:
			active_sum += k

	var activity := clampf(active_sum / maxf(active_sum + sil_sum, 1e-4), 0.0, 1.0)
	var tot := 0.0
	for idx in 12:
		tot += float(w9[idx])
	if tot < 1e-4 or activity < 0.08:
		out_w[0] = 1.0
		return {"weights": out_w, "activity": activity}

	var sharp_sum := 0.0
	for idx in 12:
		var p_w := pow(maxf(float(w9[idx]) / tot, 0.0), 1.35)
		w9[idx] = p_w
		sharp_sum += p_w
	sharp_sum = maxf(sharp_sum, 1e-4)

	var act_gate := clampf((activity - 0.08) / 0.22, 0.0, 1.0)
	act_gate = act_gate * act_gate * (3.0 - 2.0 * act_gate)

	for idx in 12:
		var nw := (float(w9[idx]) / sharp_sum) * act_gate
		var target_slot := idx
		if idx == 9: target_slot = 11 if is_proud else 3
		elif idx == 10: target_slot = 9 if is_proud else 4
		elif idx == 11: target_slot = 9 if is_proud else 3
		elif is_proud:
			if idx in [3, 4]: target_slot = 9
			elif idx == 5: target_slot = 10
			elif idx in [6, 7]: target_slot = 11
		out_w[target_slot] = float(out_w[target_slot]) + nw
	out_w[0] = float(out_w[0]) + (1.0 - act_gate)
	return {"weights": out_w, "activity": activity}


static func _det_sign(actor: String, line_id: String, idx: int) -> float:
	var s := "%s|%s|%d" % [actor, line_id, idx]
	var h := 2166136261
	for i in s.length():
		h = int(((h ^ s.unicode_at(i)) * 16777619) & 0x7FFFFFFF)
	return 1.0 if (h & 1) == 0 else -1.0


func eval_gesture(line_id: String, text: String, duration: float, position: float, actor_tag: String, cues: Array = [], lead_seconds: float = 0.045, words: Array = [], energy: Array = []) -> Dictionary:
	var zero := {"nod": 0.0, "yaw": 0.0, "roll": 0.0, "lean": 0.0, "inhale": 0.0, "activity": 0.0, "accent": 0.0}
	var tl := build_timeline(line_id, text, duration, cues, words, energy)
	var events: Array = tl.events
	if events.is_empty(): return zero
	var cache_key := "%s|%s|%.3f|%s|%d" % [line_id, text, duration, actor_tag, words.size()]
	var plan: Dictionary
	if _gesture_cache.has(cache_key):
		plan = _gesture_cache[cache_key]
	else:
		var active_evs: Array = []
		var inhales: Array = []
		for ev in events:
			if float(ev.br) > 0.1: inhales.append([float(ev.c), float(ev.br)])
			if not ev.sil: active_evs.append(ev)
		if active_evs.is_empty():
			plan = {"phrases": [], "emphases": [], "inhales": [], "t_min": 0.0, "t_max": 0.0}
		else:
			var phrases: Array = []
			var sub_s := 0
			var p_idx := 0
			var has_punct := 1.0 if ("." in text or "!" in text or "?" in text or "," in text) else 0.65
			var q_bias := 1.0 if "?" in text else (-1.0 if "." in text else 0.5)
			for k in range(1, active_evs.size()):
				var gap := float(active_evs[k].c) - float(active_evs[k - 1].c)
				var span_t := float(active_evs[k].c) - float(active_evs[sub_s].c)
				if gap >= 0.22 or span_t >= 1.85:
					phrases.append([float(active_evs[sub_s].c) - 0.04, float(active_evs[k - 1].c) + 0.06,
						_det_sign(actor_tag, line_id, p_idx * 2), _det_sign(actor_tag, line_id, p_idx * 2 + 1), q_bias, has_punct])
					p_idx += 1; sub_s = k
			phrases.append([float(active_evs[sub_s].c) - 0.04, float(active_evs[active_evs.size() - 1].c) + 0.06,
				_det_sign(actor_tag, line_id, p_idx * 2), _det_sign(actor_tag, line_id, p_idx * 2 + 1), q_bias, has_punct])

			# Select isolated emphasis peaks (>= 0.45s spacing)
			var cands: Array = []
			for ev in active_evs:
				var sal := 0.62 * float(ev.pros) + 0.34 * absf(float(ev.brow)) + (0.18 if "!" in text else 0.06)
				if sal >= 0.44: cands.append([sal, float(ev.c)])
			cands.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
			var emphases: Array = []
			for c in cands:
				var t0 := float(c[1])
				var too_close := false
				for sel in emphases:
					if absf(t0 - float(sel[0])) < 0.48: too_close = true; break
				if not too_close:
					emphases.append([t0, clampf((float(c[0]) - 0.28) / 0.54, 0.55, 1.0)])
			emphases.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
			plan = {
				"phrases": phrases, "emphases": emphases, "inhales": inhales,
				"t_min": float(active_evs[0].c) - 0.28, "t_max": float(active_evs[active_evs.size() - 1].c) + 0.32,
			}
		if _gesture_cache.size() >= 128: _gesture_cache.clear()
		_gesture_cache[cache_key] = plan

	if plan.phrases.is_empty(): return zero
	var t := position + lead_seconds
	if t < float(plan.t_min) or t > float(plan.t_max): return zero

	var nod_v := 0.0; var accent_v := 0.0
	for em in plan.emphases:
		var t0 := float(em[0]); var amp := float(em[1])
		var dt := t - t0
		if dt < -0.35 or dt > 0.55: continue
		var d_ant := (t - (t0 - 0.105)) / 0.085
		var d_imp := (t - (t0 + 0.025)) / 0.115
		var d_rec := (t - (t0 + 0.205)) / 0.150
		var k_imp := exp(-(d_imp * d_imp))
		nod_v += amp * (-0.28 * exp(-(d_ant * d_ant)) + k_imp - 0.16 * exp(-(d_rec * d_rec)))
		accent_v = maxf(accent_v, amp * k_imp)

	var yaw_v := 0.0; var roll_v := 0.0; var lean_v := 0.0; var act_v := 0.0
	for ph in plan.phrases:
		var p_start := float(ph[0]); var p_end := float(ph[1])
		if t < p_start - 0.05 or t > p_end + 0.18: continue
		var ys := float(ph[2]); var rs := float(ph[3]); var qb := float(ph[4]); var hp := float(ph[5])
		var span := maxf(0.18, p_end - p_start)
		var u := (t - p_start) / span
		var end_lean := -0.26 if qb > 0.8 else 0.221
		if u >= 0.0 and u <= 1.0:
			var arc := pow(maxf(0.0, sin(PI * u)), 1.15)
			yaw_v += ys * arc * (0.48 + 0.34 * hp)
			roll_v += rs * arc * (0.42 + 0.38 * hp)
			lean_v += 0.28 * arc * hp + end_lean * u * u * (3.0 - 2.0 * u)
			act_v = maxf(act_v, arc)
		elif t > p_end:
			var r := (t - p_end) / 0.18
			if r < 1.0: lean_v += end_lean * (1.0 - r * r * (3.0 - 2.0 * r))

	var inhale_v := 0.0
	for inh in plan.inhales:
		var dt_i := (t - float(inh[0])) / 0.085
		if dt_i > -3.0 and dt_i < 3.0:
			inhale_v = maxf(inhale_v, float(inh[1]) * exp(-(dt_i * dt_i)))

	return {
		"nod": clampf(nod_v, -0.45, 1.15), "yaw": clampf(yaw_v, -1.0, 1.0),
		"roll": clampf(roll_v, -1.0, 1.0), "lean": clampf(lean_v, -0.6, 0.8),
		"inhale": clampf(inhale_v, 0.0, 1.0), "activity": clampf(act_v, 0.0, 1.0),
		"accent": clampf(accent_v, 0.0, 1.0),
	}
