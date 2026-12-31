extends RefCounted
## One picture on its way through the page's own decoder. A browser build has a single thread, and decoding a sheet of mouths on it
## held the game for up to 0.3 s. The page's ImageDecoder works beside the game: the file goes over in slices of a few milliseconds,
## and what comes back is the same picture, to within one step of brightness as it is laid on. Not every browser has the decoder.

const SLICE := 288 * 1024       # bytes a step; a multiple of three, so that every slice is whole as text
const PAGE := """
window.vancePicture = type => {
	const parts = [];
	return {
		add: text => { parts.push(fetch('data:;base64,' + text).then(part => part.arrayBuffer())); },
		decode: done => {
			Promise.all(parts).then(all => new Blob(all).arrayBuffer())
				.then(data => new ImageDecoder({type, data, premultiplyAlpha: 'none', colorSpaceConversion: 'none'}).decode())
				.then(async ({image}) => {
					const wide = image.displayWidth, high = image.displayHeight, points = new Uint8Array(wide * high * 4);
					await image.copyTo(points, {format: 'RGBA', colorSpace: 'srgb'});
					image.close();
					done(wide, high, points.buffer);
				}).catch(() => done(0, 0, null));
		},
	};
};
"""

var done := false
var picture: Image              # stays null if the page could not
var _bytes: PackedByteArray
var _at := 0
var _job: JavaScriptObject
var _answer: JavaScriptObject
static var _there := -1         # whether this page can do it: not asked yet, no, yes
static var _open: Array = []    # the page answers through an object of ours, so a picture nobody waits for any more is kept until then


static func here() -> bool:
	if _there < 0:
		_there = int(OS.has_feature("web") and JavaScriptBridge.eval("typeof ImageDecoder", true) == "function")
		if _there == 1: JavaScriptBridge.eval(PAGE, true)
	return _there == 1


func _init(path: String) -> void:
	_bytes = FileAccess.get_file_as_bytes(path)
	_job = JavaScriptBridge.get_interface("window").vancePicture("image/webp" if path.ends_with(".webp") else "image/png")
	_answer = JavaScriptBridge.create_callback(_back)
	_open.append(self)


## Call once a frame until it is done.
func step() -> void:
	if _at < 0: return
	if _at < _bytes.size():
		_job.add(Marshalls.raw_to_base64(_bytes.slice(_at, _at + SLICE)))
		_at += SLICE
		return
	_at = -1
	_job.decode(_answer)


func _back(answer: Array) -> void:
	if int(answer[0]) > 0:
		picture = Image.create_from_data(int(answer[0]), int(answer[1]), false, Image.FORMAT_RGBA8, JavaScriptBridge.js_buffer_to_packed_byte_array(answer[2]))
	done = true
	_open.erase(self)
