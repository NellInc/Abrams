extends RefCounted
## Bounded ordinary-key navigation. No guest memory, save or simulation writes.
const ROOT_LABELS := ["SCENARIO","CAMPAIGN","M1-INFO","EXIT"]
const ROOT_RECTS := [[20,12,64,8],[104,12,64,8],[188,12,56,8],[264,12,32,8]]
# The original M1-INFO dropdown, observed live (1 November 2026).
const INFO_RECTS := {"CREW":[200,24,32,8],"AMMO":[200,36,32,8],"ARMAMENT":[184,48,64,8]}
const TARGETS := {"scenario":0,"campaign":1,"info":2}
const BOOT_STEPS := [[3,["return"]],[600,[]],[120,[]],[3,["escape"]],[180,[]],[3,["space"]],[300,[]],[60,["return"]],[120,[]],[300,[]]]
const TextProof = preload("res://scripts/pc_frontend_music.gd")
var proof = TextProof.new()
var phase := "idle"
var destination := ""
var steps: Array = []
var _paused_boot_steps: Array = []
var _paused_settle_steps: Array = []
var _boot_inflight := false
var _awaiting_boot_finish := false
var _step_inflight := false
var _boot_total := 0
var _boot_done := 0
var booted := false
var selected := -1
var submenu := ""
var moves := 0
var failure := ""
var root_since := -1
var return_ready := false

func classify(source: Image, program: Dictionary, presentation: Dictionary) -> Dictionary:
	var result := {"selected":-1,"submenu":""}
	if source==null or source.get_size()!=Vector2i(320,200) or program.get("name")!="START" or presentation.get("frontend_program")!=program: return result
	var runs = presentation.get("text_runs")
	if not runs is Array or runs.is_empty(): return result
	var verified := proof.verified_text(source,presentation)
	# Invalid extra runs cannot prove that a modal is absent.
	if verified.size()!=runs.size(): return result
	if "MISSION:" in verified and "TIME:" in verified and "SKILL:" in verified and "BEGIN" in verified:
		result.submenu="scenario"
	elif "CAMPAIGN" in verified and runs.any(func(run):return run.text=="BEGIN" and run.rect.map(func(value):return int(value))==[116,24,40,8]):
		result.submenu="campaign"
	elif INFO_RECTS.keys().all(func(label):return runs.any(func(run):return run.text==label and run.rect.map(func(value):return int(value))==INFO_RECTS[label])):
		result.submenu="info"
	if runs.size()!=4: return result
	var seen: Array = []
	var active := -1
	for run in runs:
		var index := ROOT_LABELS.find(run.text)
		if index<0 or index in seen or run.rect.map(func(value):return int(value))!=ROOT_RECTS[index]: return result
		seen.append(index)
		if run.get("foreground")==4:
			if active!=-1:return result
			active=index
		elif run.get("foreground")!=1:return result
	result.selected=active
	return result

func observe(source: Image, program: Dictionary, presentation: Dictionary, sequence: int) -> void:
	var was_awaiting_boot := _awaiting_boot_finish
	_boot_inflight=false
	_awaiting_boot_finish=false
	_step_inflight=false
	var view := classify(source,program,presentation)
	if was_awaiting_boot and view.selected<0 and view.submenu.is_empty() and _paused_settle_steps.is_empty():
		_paused_settle_steps=[[60,[]]]
	# A load can restore an earlier sequence; the dwell restarts from it.
	if view.selected<0 or view.selected!=selected or sequence<root_since: root_since=-1
	selected=view.selected
	submenu=view.submenu
	if selected>=0 and root_since<0: root_since=sequence
	# Original dropdown painting is asynchronous. A root-like intermediate
	# frame must never replace Campaign/name entry with the cover.
	return_ready=phase=="playing" and selected>=0 and sequence-root_since>=90

func begin(choice: String) -> bool:
	if phase not in ["idle","playing"] or not TARGETS.has(choice): return false
	destination=choice;failure="";moves=0;return_ready=false
	if not _paused_settle_steps.is_empty():
		steps=_paused_settle_steps.duplicate(true)
		_paused_settle_steps.clear()
		phase="select"
	elif selected>=0 and not _step_inflight:
		_paused_boot_steps.clear()
		_paused_settle_steps.clear()
		_boot_inflight=false
		_awaiting_boot_finish=false
		phase="select"
	elif not _paused_boot_steps.is_empty():
		steps=_paused_boot_steps.duplicate(true)
		_paused_boot_steps.clear()
		phase="boot"
	elif _awaiting_boot_finish:
		_awaiting_boot_finish=false
		steps.clear()
		phase="boot"
	elif not submenu.is_empty() and not _step_inflight:
		_paused_settle_steps.clear()
		if submenu==choice:
			phase="playing"
		else:
			steps=[[3,["escape"]],[60,[]]]
			phase="select"
	elif _step_inflight:
		steps=[[60,[]]]
		phase="select"
	elif not booted:
		booted=true;phase="boot";_boot_total=0;_boot_done=0
		for step in BOOT_STEPS:
			var remaining := int(step[0])
			_boot_total+=remaining
			while remaining>0:
				var count:=mini(remaining,60)
				steps.append([count,step[1].duplicate()]);remaining-=count
	else:
		_fail()
	return true

func cancel() -> void:
	if phase=="boot":
		_paused_boot_steps=steps.duplicate(true)
		if _paused_boot_steps.is_empty() and _boot_inflight:
			_awaiting_boot_finish=true
	elif phase in ["select","open"]:
		# Keep only neutral settle frames (no keys) so cancelling mid-transition
		# never re-sends a key and never strands the cover in permanent fallback.
		_paused_settle_steps=[]
		for pending in steps:
			if pending is Array and pending.size()>=2 and (pending[1] as Array).is_empty():
				_paused_settle_steps.append(pending.duplicate(true))
		if _paused_settle_steps.is_empty() and ((selected<0 and submenu.is_empty()) or _step_inflight):
			_paused_settle_steps=[[60,[]]]
	steps.clear()
	phase="idle"
	return_ready=false

func progress() -> float:
	if phase=="boot" and _boot_total>0:
		return clampf(float(_boot_done)/float(_boot_total)*0.85,0.0,0.85)
	if phase=="select": return 0.90
	if phase=="open": return 0.96
	if phase=="playing": return 1.0
	return 0.0

func next_step() -> Array:
	if not steps.is_empty():
		var next: Array=steps.pop_front()
		_step_inflight=true
		if phase=="boot":
			_boot_inflight=true
			_boot_done+=int(next[0])
		return next
	_boot_inflight=false
	if phase=="boot":phase="select"
	if phase=="select":
		if selected<0:
			if not submenu.is_empty():
				if submenu==destination:
					phase="playing";return []
				if moves<3:
					moves+=1
					steps=[[3,["escape"]],[60,[]]]
					_step_inflight=true
					return steps.pop_front()
			_fail();return []
		var target:int=TARGETS[destination]
		if selected==target:
			phase="open";steps=[[3,["return"]],[60,[]]]
		elif moves<3:
			moves+=1
			steps=[[3,["left" if selected>target else "right"]],[30,[]]]
		else:_fail();return []
		_step_inflight=true
		return steps.pop_front()
	if phase=="open":
		if submenu==destination:phase="playing"
		else:_fail()
	return []

func _fail() -> void:
	steps.clear();phase="fallback"
	failure="Could not open the selected menu. Continue in the original game."

func rest() -> void:
	phase="idle";return_ready=false

## A loaded or restored timeline is a new observation; its root dwell starts again.
func reset_observation() -> void:
	selected=-1;submenu="";root_since=-1;return_ready=false
	_boot_inflight=false;_awaiting_boot_finish=false;_step_inflight=false;_paused_settle_steps.clear()
