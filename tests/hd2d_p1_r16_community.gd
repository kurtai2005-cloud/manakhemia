extends SceneTree
## Software capture of the community loop. Each frame is one simulation step.
## Not a phone frame-rate measurement, and frames are not interpolated.

const OUT := "/tmp/r16_clip"
const STILLS := "/opt/cursor/artifacts/vc27_r16"
const STEP := 0.1
var _n := 0
var _grab := false
var _last_us := 0
var _saw_water := false
var _saw_carry := false
var _saw_smoke := false
var _saw_eat := false
var _still_water := false
var _still_carry := false
var _still_smoke := false
var _still_eat := false


func _initialize() -> void:
	DisplayServer.window_set_size(Vector2i(540, 1140))
	DirAccess.make_dir_recursive_absolute(OUT)
	DirAccess.make_dir_recursive_absolute(STILLS)
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for _i in range(240):
		await process_frame
		if main.get_node_or_null("Phase1Hud") != null and bool(root.get_node("CommunityManager").get("running")):
			break
	var p1: Node = root.get_node("Phase1")
	if p1.hud and p1.hud.modal and p1.hud.modal.visible:
		p1.close_modal()
	if bool(main.get("in_interior")):
		main.exit_house(true)
	var cm := root.get_node("CommunityManager")
	print("PETS ", cm.get("pets").size(), " STATIONS ", cm.get("stations").size())
	if cm.get("pets").size() < 2:
		print("R16_FAIL pets")
		quit(1)
		return
	_grab = true
	_last_us = Time.get_ticks_usec()
	var guard := 0
	while guard < 900 and not (_saw_water and _saw_carry and _saw_smoke and _saw_eat):
		await _tick(main)
		guard += 1
	# Hold the finished exterior beat for at least one simulation second.
	for _i in 12:
		await _tick(main)
	_grab = false
	Engine.time_scale = 1.0
	var conflict: bool = bool(cm.call("reserve_conflict"))
	print("R16_MILESTONES water=", _saw_water, " carry=", _saw_carry, " smoke=", _saw_smoke, " eat=", _saw_eat, " conflict=", conflict, " frames=", _n)
	print("R16_STOCK food=", cm.get("food"), " materials=", cm.get("materials"))
	if not (_saw_water and _saw_carry and _saw_smoke and _saw_eat) or conflict:
		print("R16_FAIL")
		quit(1)
		return
	print("R16_OK")
	quit(0)


func _tick(main: Node) -> void:
	await process_frame
	var now := Time.get_ticks_usec()
	var wall := maxf(float(now - _last_us) / 1000000.0, 0.016)
	_last_us = now
	Engine.time_scale = clampf(STEP / wall, 0.01, 1.0)
	var subject := root.get_node("CommunityManager").call("camera_subject") as PetAgent
	if subject and main.get("phase1_on"):
		var home_y := 58.0
		main.set("phase1_manual", true)
		main.set("follow_walker", null)
		main.set("phase1_from", Vector3(subject.global_position.x, home_y, subject.global_position.z))
		main.set("phase1_to", Vector3(subject.global_position.x, home_y, subject.global_position.z))
		main.set("phase1_t", 1.0)
	for pet in root.get_node("CommunityManager").get("pets"):
		if pet.state == PetAgent.State.WORK_GARDEN:
			_saw_water = true
			if not _still_water and pet.work_t > pet.work_need * 0.45:
				_still_water = true
				_still(STILLS + "/r16_water.png")
		if pet.carrying and (pet.state == PetAgent.State.CARRY_ITEM or pet.state == PetAgent.State.MOVE_TO_TARGET or pet.state == PetAgent.State.WANDER):
			_saw_carry = true
			if not _still_carry:
				_still_carry = true
				_still(STILLS + "/r16_carry.png")
		if pet.state == PetAgent.State.COOK:
			_saw_smoke = true
			if not _still_smoke and pet.work_t > pet.work_need * 0.4:
				_still_smoke = true
				_still(STILLS + "/r16_smoke.png")
		if pet.state == PetAgent.State.EAT and not pet.snack:
			_saw_eat = true
			if not _still_eat and pet.work_t > pet.work_need * 0.4:
				_still_eat = true
				_still(STILLS + "/r16_eat.png")
	if not _grab:
		return
	var img := root.get_viewport().get_texture().get_image()
	if img == null:
		return
	if img.get_width() != 540 or img.get_height() != 1140:
		img = img.duplicate()
		img.resize(540, 1140, Image.INTERPOLATE_NEAREST)
	img.save_png(OUT + "/f%04d.png" % _n)
	_n += 1


func _still(path: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	if img == null:
		return
	if img.get_width() != 540 or img.get_height() != 1140:
		img = img.duplicate()
		img.resize(540, 1140, Image.INTERPOLATE_NEAREST)
	img.save_png(path)
	print("STILL ", path)
