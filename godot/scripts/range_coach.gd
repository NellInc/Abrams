extends RefCounted
## Presentation only. Observe resolved shots and controls, never drive the simulation.
const Keyboard = preload("res://scripts/pc_keyboard.gd")
enum { ALPHA, CHARLIE, DRIVE, BRAKE, MAP, SCAN, RETURN, REPORT, DONE }
var guided := false
var step := ALPHA
var map_seen := 0
var mg_shots := 0
var mg_hits := 0
var legacy_shots := 0
var legacy_hits := 0
var suggestion := ""

func save() -> Array:
	return [mg_shots,mg_hits,legacy_shots,legacy_hits,step,guided]

func restore(data: Dictionary) -> void:
	# Earlier saves kept only totals. Never assign their hits to a guessed weapon.
	legacy_shots = data.shots
	legacy_hits = data.hits
	var values: Variant = data.get("coach")
	if not values is Array or values.size() != 6 or not values[5] is bool: return
	for i in 5:
		if not values[i] is int or values[i] < 0: return
	if values[4] > DONE or values[1] > values[0] or values[3] > values[2]: return
	if values[0] > data.shots-values[2] or values[1] > data.hits-values[3]: return
	if values[0]+values[2]-values[1]-values[3] > data.shots-data.hits: return
	mg_shots = values[0]
	mg_hits = values[1]
	legacy_shots = values[2]
	legacy_hits = values[3]
	step = values[4]
	guided = values[5]

func sight(sim) -> String:
	if sim.selected_target < 0: return "SEARCH"
	if not sim.locked: return "SELECTED"
	var at: Vector2 = sim.targets[sim.selected_target].pos
	if absf(angle_difference(sim.turret,sim.bearing_to(at))) > 0.00001 or absf(sim.elevation-sim.elevation_to(at)) > 0.00001:
		return "TRACKING"
	return "ON AIM"

func observe(sim, input: Dictionary, events: Array, overview: bool, scan: float) -> String:
	var feedback := ""
	var fired := false
	var mg_fired := false
	for event in events:
		if event.type != "impact": continue
		if event.weapon == sim.weapon: fired = true
		if event.weapon == 3:
			mg_fired = true
			mg_shots += 1
			if event.target >= 0: mg_hits += 1
		if event.target < 0:
			feedback = _miss(sim,event.weapon)
	if sim.station == 0:
		if input.get("fire",false) and not fired:
			feedback = "Weapon empty. Select another round." if sim.ammo[sim.weapon] == 0 else "Reloading. Wait for READY before firing."
		elif input.get("machinegun",false) and sim.ammo[3] == 0 and feedback.is_empty() and not mg_fired:
			feedback = "M240 empty. Use the main gun."
	if feedback != "": suggestion = feedback
	if guided:
		match step:
			ALPHA:
				if not sim.targets[0].alive: step = CHARLIE
			CHARLIE:
				if not sim.targets[2].alive: step = DRIVE
			DRIVE:
				if sim.control_hull and absf(sim.speed) > 0.3: step = BRAKE
			BRAKE:
				if input.get("stop",false) and sim.control_hull and sim.station != 2 and sim.speed == 0: step = MAP
			MAP:
				if sim.station == 1:
					map_seen |= 2 if overview else 1
					if map_seen == 3: step = SCAN
			SCAN:
				if sim.station == 1 and scan != 0: step = RETURN
			RETURN:
				if sim.station == 0: step = REPORT
			REPORT:
				if sim.station == 0 and input.get("radio",false): step = DONE
	return feedback

func _miss(sim, weapon: int) -> String:
	if weapon == 2:
		# A manually aimed shot can also fall inside AX minimum range.
		var forward := Vector2(-sin(sim.turret),-cos(sim.turret))
		for target in sim.targets:
			if not target.alive: continue
			var offset: Vector2 = target.pos - sim.pos
			var along := offset.dot(forward)
			var height: float = sim.rules.sight_height + tan(sim.elevation)*along
			if along > 0 and along <= sim.rules.weapon_min_ranges[2] and absf(offset.cross(forward)) <= sim.rules.target_radius and absf(height-sim.rules.target_center_height) <= sim.rules.target_vertical_radius:
				return "AX needs more than %d m. Use HEAT or SABOT." % sim.rules.weapon_min_ranges[2]
	if sim.selected_target >= 0:
		var distance: float = sim.pos.distance_to(sim.targets[sim.selected_target].pos)
		if weapon == 2 and distance <= sim.rules.weapon_min_ranges[2]:
			return "AX needs more than %d m. Use HEAT or SABOT." % sim.rules.weapon_min_ranges[2]
		if distance > sim.rules.weapon_ranges[weapon]:
			return "Target beyond %d m. Change weapon or move closer." % sim.rules.weapon_ranges[weapon]
		if sight(sim) == "TRACKING": return "Turret still tracking. Wait for ON AIM."
	return "Miss. Enter selects a target. L tracks it."

func prompt(sim) -> String:
	if step <= CHARLIE:
		if sim.station != 0: return "F1   Return to the gunner."
		var index := 0 if step == ALPHA else 2
		if step == CHARLIE and sim.weapon != 2 and sim.ammo[2] > 0:
			return "3   Select AX. From the start Alpha is inside 770 m. Charlie is beyond it."
		if sim.selected_target != index:
			return "Enter   Cycle to %s. If missing, aim towards it in turret mode (C)." % sim.targets[index].name
		if not sim.locked: return "L   Track %s. Watch the sight settle." % sim.targets[index].name
		if sight(sim) == "TRACKING": return "Wait for ON AIM. READY only means the weapon is loaded."
		if sim.ammo[sim.weapon] == 0: return "Select a loaded weapon. 1 HEAT   2 SABOT   3 AX   M machine gun"
		if sim.weapon == 2 and sim.pos.distance_to(sim.targets[index].pos) <= sim.rules.weapon_min_ranges[2]:
			return "AX needs more than 770 m. Press 1 for HEAT or 2 for SABOT."
		return "Space   Fire when READY and ON AIM."
	if step in [DRIVE,BRAKE]:
		if sim.station == 2: return "F4   Switch to the driver."
		if not sim.control_hull: return "C   Switch from TURRET to HULL before driving and braking."
		if step == DRIVE: return "HULL   Hold Up to drive. C switches between turret and hull."
		return "Release Up and press %s to stop instantly here. Check for 00 km/h." % Keyboard.brake_label()
	if step in [MAP,SCAN]:
		if sim.station != 1: return "F2   Open the map. In missions speed persists. Brake early in HULL."
		if step == MAP: return "Find the lane stakes on the map. Press Z to find them at the other scale."
		return "F8   Scan right without moving the turret. F7 looks ahead."
	if step == RETURN: return "F1   Return to the gunner and check the original sight bearing."
	if step == REPORT: return "R   Read the scripted range report. In missions R retrieves pending radio."
	return "Drills complete. Finish the remaining targets or press G for free practice."

func outcome(sim) -> Array:
	if sim.status == "won":
		return ["All targets neutralised",suggestion if suggestion else "In missions, brake early in HULL. Check for zero speed."]
	if sim.hull <= 0: return ["Vehicle disabled","Inspect hull integrity with D."]
	if sim.fuel <= 0: return ["Fuel exhausted","Watch the fuel gauge. All four targets are visible from the start."]
	return ["Ammunition exhausted","Wait for ON AIM and READY to conserve rounds."]
