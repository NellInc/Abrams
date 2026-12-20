extends SceneTree
const Coach = preload("res://scripts/range_coach.gd")
const Sim = preload("res://scripts/simulation.gd")
var sim := Sim.new()
var coach := Coach.new()
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)

func tick(input: Dictionary = {}, overview := false, scan := 0.0) -> String:
	return coach.observe(sim,input,sim.tick(input),overview,scan)

func _initialize() -> void:
	check(not coach.guided,"free practice on start")
	coach.guided = true
	tick({"select_target":true,"lock_target":true})
	check(coach.sight(sim) == "TRACKING","initial travel")
	check("tracking" in tick({"fire":true}),"early miss")
	check("Reloading" in tick({"fire":true}),"blocked shot")
	for i in 240: tick()
	check(coach.sight(sim) == "ON AIM","alignment")
	check("770" in tick({"select_weapon":2,"fire":true}),"AX too close")
	for i in 300: tick()
	tick({"select_weapon":0,"fire":true,"machinegun":true})
	check(coach.step == Coach.CHARLIE and coach.mg_shots == 1 and coach.mg_hits == 0,"split fire and Alpha")
	tick({"select_target":true,"lock_target":true,"select_weapon":2})
	for i in 240: tick()
	tick({"fire":true})
	check(coach.step == Coach.DRIVE,"Charlie")
	for i in 12: tick({"throttle":1.0})
	tick({"stop":true})
	check(coach.step == Coach.MAP and sim.speed == 0,"drive and brake")
	tick({"station":1})
	tick({},true)
	tick({},true,-PI/2)
	tick({"station":0})
	tick({"radio":true})
	check(coach.step == Coach.DONE,"stations")
	var copy := Coach.new()
	copy.restore({"shots":5,"hits":2,"coach":coach.save()})
	check(copy.save() == coach.save(),"coach save")
	var old := Coach.new()
	old.restore({"shots":5,"hits":2})
	check(old.legacy_shots == 5 and old.legacy_hits == 2,"older totals")
	sim.ammo[2] = 0
	check("empty" in tick({"fire":true}),"empty round")
	sim.fuel = 0
	tick()
	check(coach.outcome(sim)[0] == "Fuel exhausted","fuel")
	sim.reset()
	sim.ammo.fill(0)
	tick()
	check(coach.outcome(sim)[0] == "Ammunition exhausted","ammunition")
	print("Range coach failures: ",failures)
	quit(1 if failures else 0)
