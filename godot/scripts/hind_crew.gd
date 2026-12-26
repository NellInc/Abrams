extends RefCounted
## Shared portrait and attention state, one per visible cabin.
const PORTRAITS := "res://assets/hind_portraits_v1.json"
const PORTRAIT_SHA := "142accf9f2737fe710c2205c6319adeb642dd89b0817ab4f13e84a538ed12ac2"
static var portraits: Texture2D

# Both seats and both simulations share one small colour/depth atlas.
static func preload_faces() -> void:
	if portraits or not FileAccess.file_exists(PORTRAITS): return
	if FileAccess.get_sha256(PORTRAITS)!=PORTRAIT_SHA: return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PORTRAITS))
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(data.atlas))!=OK: return
	image.generate_mipmaps()
	portraits=ImageTexture.create_from_image(image)

const NECK := Vector3(1.0,110.0,84.0)
# The same point in the Mi-24V of the detailed tiers. Its pilot sits
# further forward and lower than in the Standard model.
const DETAILED_NECK := Vector3(0.0,192.0,61.5)
# Passenger eye line and portrait scale in each authored cabin. The driver
# sits opposite at -x. Aircraft retain their tandem layout and neck pivot.
const STYLES := [137,141,143,159]
const ROAD := {
	137: Vector4(8.0,34.0,13.8,0.205),
	141: Vector4(12.4,10.4,13.95,0.33),
	143: Vector4(12.4,10.4,13.95,0.33),
	159: Vector4(13.6,42.5,27.75,0.48),
}
const WINDOWS := ["truck_split_windscreen","truck_cab_sideglass","btr_crew_windscreen",
	"brdm_broad_crew_windscreen","brdm_crew_side_glass"]

static func pivot(shape: int, detailed := false) -> Vector3:
	if shape not in ROAD: return DETAILED_NECK if detailed else NECK
	var seat: Vector4 = ROAD[shape]
	return Vector3(seat.x,seat.y,seat.z)

const LIMIT := deg_to_rad(77.0)
var gaze := Vector2.ZERO
var target := Vector2.ZERO
var seconds := 0.0
var seated := false
var materials: Array[ShaderMaterial] = []

func observe(direction: Vector3) -> void:
	if not direction.is_finite() or direction.is_zero_approx(): return
	var level := Vector2(direction.x,direction.y).length()
	var turn := atan2(direction.x,direction.y) if level>0.001 else gaze.x
	# The shortest angle changes sign directly aft. Keep the last shoulder
	# through that blind sector, then return through centre rather than wrap.
	if seated and absf(turn)>deg_to_rad(132.0) and absf(target.x)>0.01:
		turn = signf(target.x)*LIMIT
	target = Vector2(clampf(turn,-LIMIT,LIMIT),clampf(atan2(direction.z,level),-0.47,0.39))
	if not seated:
		gaze = target
		seated = true

func bind(material: ShaderMaterial) -> void:
	materials.append(material)
	material.set_shader_parameter("has_portraits",portraits!=null)
	material.set_shader_parameter("cabin_portraits",portraits)
	material.set_shader_parameter("crew_pose",Vector3(gaze.x,gaze.y,seconds))

func advance(delta: float) -> void:
	if not is_finite(delta) or delta<=0.0: return
	var dt := minf(delta,0.1)
	seconds = fposmod(seconds+dt,24.0)
	var follow := gaze.lerp(target,1.0-exp(-8.0*dt))
	gaze = gaze.move_toward(follow,2.1*dt)
	for material in materials:
		material.set_shader_parameter("crew_pose",Vector3(gaze.x,gaze.y,seconds))
