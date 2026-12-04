class_name PetAgent
extends Node3D
## Community body. Movement is Phase1Actions._path only, not Walker and not a navmesh.
##
## 遊美 carry hook, locked (local, before any parent scale):
## CarryAnchor.position = Vector3(0, 48, 0)
## CarrySprite.pixel_size = 0.55
## CarrySprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
## CarrySprite.centered = true

enum State { IDLE, WANDER, MOVE_TO_TARGET, WORK_GARDEN, CARRY_ITEM, COOK, EAT, SLEEP, INTERACT }

const BODY_TEX := "res://hd2d_stage/pet/r4/pet_tuanrong_radiant_side_idle_01.png"

var data: PetData
var state: State = State.IDLE
var carrying := false
var from_stock := false
var speed_mul := 1.0
var hop_left := 0.0
var snack_left := 0.0
var hungry_mark := false
var pat_pending := false
var select_ring: Sprite3D
var smoke: Sprite3D
var bubble_anchor: Node3D
var snack_mark: Sprite3D
var _stir: AudioStreamPlayer
var task := ""
var station: Workstation
var work_t := 0.0
var work_need := 1.5
var idle_t := 0.0
var snack := false
var sprite: Sprite3D
var bubble: Sprite3D
var carry_anchor: Node3D
var carry_sprite: Sprite3D
var ring: MeshInstance3D
var _smoke: Array[MeshInstance3D] = []


func setup(row: PetData) -> void:
	data = row
	name = "Pet_%s" % row.id
	_build_body()
	_build_bubble()
	_build_carry()
	_build_ring()
	_build_click()


func state_zh() -> String:
	if state == State.WORK_GARDEN:
		return "照顧花槽"
	if state == State.CARRY_ITEM or carrying and state == State.MOVE_TO_TARGET:
		return "搬運"
	if state == State.COOK:
		return "煮食"
	if state == State.EAT:
		return "進食"
	if state == State.INTERACT:
		return "互動"
	if state == State.SLEEP:
		return "瞓"
	if state == State.WANDER or state == State.IDLE:
		return "閒逛"
	if task == "eat":
		return "進食"
	if task == "deliver":
		return "搬運"
	if task == "water":
		return "照顧花槽"
	return "閒逛"


func trait_zh() -> String:
	match data.trait_key():
		"diligent":
			return "勤力"
		"clingy":
			return "黐人"
		_:
			return "懶散"


func note_arrived(kind: String) -> void:
	if kind == "water":
		state = State.WORK_GARDEN
		_begin_work(_pace("work_sec", 1.5))
		_start_looped("sfx_garden_water_loop", "SFX")
		return
	if kind == "deliver":
		state = State.COOK
		_begin_work(_pace("work_sec", 1.5))
		_show_smoke(true)
		_begin_cook_audio()
		return
	if kind == "store":
		carrying = false
		if from_stock:
			_town().call("add_material", 1)
		from_stock = false
		if carry_sprite:
			carry_sprite.visible = false
		_release_station()
		state = State.IDLE
		idle_t = 0.0
		return
	if kind == "eat":
		state = State.EAT
		snack = false
		_begin_work(_pace("eat_sec", 1.6))
		_sfx("sfx_feed_meal")
		return
	if kind == "wander":
		_release_station()
		state = State.IDLE
		idle_t = 0.0


func play_pat() -> void:
	if not _can_interrupt():
		return
	on_interrupt(false)
	state = State.INTERACT
	pat_pending = true
	_begin_work(1.1)
	_sfx_fixed("sfx_pet_pat", "Pet", 1.0)


func play_snack() -> void:
	if snack_left > 0.0 or not _can_interrupt():
		return
	on_interrupt(false)
	state = State.EAT
	snack = true
	snack_left = float(_town().call("cfg_num", "snack_cooldown_sec", 15.0)) if _town() else 15.0
	_begin_work(_pace("eat_sec", 1.6))
	if snack_mark:
		snack_mark.visible = true
	_sfx("sfx_feed_meal")


func on_interrupt(divert_carry: bool = true) -> void:
	var was_cook := state == State.COOK
	var was_water := state == State.WORK_GARDEN
	_release_station()
	_stop_run()
	_end_cook_audio(was_cook)
	if was_water:
		_stop_looped()
	if divert_carry and carrying:
		_go_crate()
		return
	state = State.IDLE
	idle_t = 0.0


func set_role(role: String) -> void:
	if role == "hunter" or role == data.role:
		return
	data.role = role
	on_interrupt(true)


func face_dir(dir_x: float) -> void:
	if sprite:
		sprite.flip_h = dir_x < 0.0


func _process(dt: float) -> void:
	if data == null:
		return
	if snack_left > 0.0:
		snack_left = maxf(0.0, snack_left - dt)
	_tick_needs(dt)
	if hop_left > 0.0:
		hop_left -= dt
		global_position.y = sin(hop_left * 20.0) * 2.4
		if hop_left <= 0.0:
			global_position.y = 0.0
			_release_station()
			state = State.IDLE
			idle_t = _pace("start_delay", 0.4)
		_place_ring()
		return
	match state:
		State.IDLE:
			idle_t += dt
			if idle_t < _pace("start_delay", 1.0):
				return
			_choose()
		State.WANDER, State.MOVE_TO_TARGET, State.CARRY_ITEM:
			pass
		State.WORK_GARDEN, State.COOK, State.EAT, State.SLEEP, State.INTERACT:
			_tick_work(dt)
	_place_ring()
	if select_ring:
		var town := _town()
		select_ring.visible = town != null and town.get("selected") == self
	if _stir:
		_stir.volume_db = _audible_db()
	_sync_bubble()
	_sync_smoke()


func _choose() -> void:
	if carrying:
		_depart_delivery()
		return
	if data.stamina < 18.0:
		state = State.SLEEP
		_begin_work(_pace("sleep_sec", 1.6))
		return
	if data.satiety < float(_town().call("cfg_num", "satiety_eat_below", 40.0)):
		if int(_town().call("food_count")) > 0:
			hungry_mark = false
			var bowl := _town().call("free_station", "bowl", data.id) as Workstation
			if bowl and bowl.reserve(data.id):
				_go(bowl, "eat")
				return
		else:
			data.mood = maxf(10.0, data.mood - 2.0)
			speed_mul *= 0.85
			hungry_mark = true
	else:
		hungry_mark = false
	var job := _pick_job()
	if job == "tend_bed" or job == "fill_raw":
		var bed := _town().call("free_station", "planter", data.id) as Workstation
		if bed and bed.reserve(data.id):
			_go(bed, "water")
			return
	if job == "cook" or job == "crate_to_stove" or job == "fill_food":
		if int(_town().call("material_count")) > 0:
			var stove := _town().call("free_station", "stove", data.id) as Workstation
			if stove and stove.reserve(data.id):
				_town().call("add_material", -1)
				carrying = true
				from_stock = true
				if carry_sprite:
					carry_sprite.visible = true
				_go(stove, "deliver")
				return
	state = State.WANDER
	_go_wander()


func _pick_job() -> String:
	var weights: Dictionary = {}
	var raw: Variant = _town().call("weights_for", data.role)
	if raw is Dictionary:
		weights = raw
	var bag: Array[String] = []
	for key in weights.keys():
		var n := int(weights[key])
		if n <= 0 or not _job_ok(str(key)):
			continue
		for _i in n:
			bag.append(str(key))
	if bag.is_empty():
		return "wander"
	return bag[randi() % bag.size()]


func _job_ok(key: String) -> bool:
	var food_n := int(_town().call("food_count"))
	var limit := int(_town().call("cfg_num", "cook_only_if_food_below", 2.0))
	var stove_free := _town().call("free_station", "stove", data.id) != null
	var raw_n := int(_town().call("material_count"))
	if key == "wander":
		return true
	if key == "tend_bed" or key == "fill_raw":
		return _town().call("free_station", "planter", data.id) != null
	if key == "cook":
		return food_n < limit and stove_free and raw_n > 0
	if key == "crate_to_stove" or key == "fill_food":
		return food_n < limit and stove_free and raw_n > 0
	if key == "carry_to_crate":
		return carrying
	return false


func _depart_delivery() -> void:
	var food_n := int(_town().call("food_count"))
	var limit := int(_town().call("cfg_num", "cook_only_if_food_below", 2.0))
	if food_n < limit:
		var stove := _town().call("free_station", "stove", data.id) as Workstation
		if stove and stove.reserve(data.id):
			_go(stove, "deliver")
			return
	_go_crate()


func _go_crate() -> void:
	var crate := _town().call("free_station", "crate", data.id) as Workstation
	if crate and crate.reserve(data.id):
		_go(crate, "store")
		return
	state = State.IDLE
	idle_t = 0.0


func _go(next: Workstation, next_task: String) -> void:
	station = next
	task = next_task
	if next_task == "deliver":
		state = State.CARRY_ITEM
	elif next_task == "eat":
		state = State.MOVE_TO_TARGET
	else:
		state = State.MOVE_TO_TARGET
	var actions: Node = _actions()
	if actions and actions.has_method("begin_pet"):
		actions.call("begin_pet", data.id, self, next_task, next.interaction_point, next.focus_point, data.lane, _jitter())


func _go_wander() -> void:
	task = "wander"
	state = State.WANDER
	var goal := _wander_goal()
	var actions: Node = _actions()
	if actions and actions.has_method("begin_pet"):
		actions.call("begin_pet", data.id, self, "wander", goal, goal, data.lane, _jitter())


func _wander_goal() -> Vector3:
	if data.trait_key() == "clingy" and _town():
		var other: PetAgent = _town().call("nearest_other", self)
		if other:
			var near := float(_pace_row().get("near_people", 18))
			return other.global_position + Vector3(data.lane, 0.0, near)
	return Vector3(randf_range(-20.0, 28.0), 0.0, randf_range(28.0, 62.0))


func _tick_work(dt: float) -> void:
	work_t += dt
	global_position.y = absf(sin(work_t * 8.0)) * 1.2
	var u := clampf(work_t / maxf(work_need, 0.1), 0.0, 1.0)
	if ring:
		ring.visible = true
		ring.scale = Vector3(0.35 + u, 1.0, 0.35 + u)
	if state == State.EAT and int(work_t * 8.0) % 2 == 0:
		pass
	if work_t < work_need:
		return
	_finish_work()


func _finish_work() -> void:
	global_position.y = 0.0
	if ring:
		ring.visible = false
	if state == State.WORK_GARDEN:
		carrying = true
		if carry_sprite:
			carry_sprite.visible = true
		_town().call("add_material", 1)
		_stop_looped()
		_sfx("sfx_furn_pickup")
		hop_left = 0.25
		return
	if state == State.COOK:
		_show_smoke(false)
		carrying = false
		if carry_sprite:
			carry_sprite.visible = false
		if not from_stock and int(_town().call("material_count")) > 0:
			_town().call("add_material", -1)
		from_stock = false
		_town().call("add_food", 1)
		_release_station()
		_end_cook_audio(true)
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.EAT:
		var gain := float(_town().call("cfg_num", "snack_satiety", 14.0)) if snack else float(_town().call("cfg_num", "meal_satiety", 28.0))
		if not snack and int(_town().call("food_count")) > 0:
			_town().call("add_food", -1)
		data.satiety = minf(100.0, data.satiety + gain)
		snack = false
		if snack_mark:
			snack_mark.visible = false
		_release_station()
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.SLEEP:
		data.stamina = minf(100.0, data.stamina + 24.0)
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.INTERACT:
		if pat_pending:
			data.mood = minf(100.0, data.mood + float(_town().call("cfg_num", "pat_mood", 8.0)))
			pat_pending = false
		state = State.IDLE
		idle_t = 0.0


func _wants_meal() -> bool:
	if _town() == null or int(_town().call("food_count")) <= 0:
		return false
	return data.satiety < float(_town().call("cfg_num", "satiety_eat_below", 40.0))


func _can_interrupt() -> bool:
	return not carrying and state != State.COOK and state != State.WORK_GARDEN and state != State.CARRY_ITEM


func _tick_needs(dt: float) -> void:
	if state == State.SLEEP or state == State.EAT:
		return
	data.stamina = maxf(0.0, data.stamina - dt * 0.35)
	data.satiety = maxf(0.0, data.satiety - dt * 0.15)


func _begin_work(seconds: float) -> void:
	work_t = 0.0
	work_need = maxf(0.4, seconds)
	if ring:
		ring.visible = true


func _release_station() -> void:
	if station:
		station.release(data.id)
		station = null


func _stop_run() -> void:
	var actions := _actions()
	if actions and actions.has_method("cancel_pet"):
		actions.call("cancel_pet", data.id)


func _pace(key: String, fallback: float) -> float:
	return float(_pace_row().get(key, fallback))


func _pace_row() -> Dictionary:
	var town := _town()
	if town == null or data == null:
		return {}
	var row: Variant = town.call("pace_of", data.trait_key())
	if row is Dictionary:
		return row
	return {}


func _sfx(hook: String) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio and audio.has_method("play"):
		audio.call("play", hook, self)
		if audio.has_method("attenuate_last"):
			audio.call("attenuate_last", _audible_db())


func _audible_db() -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return -6.0
	if not cam.is_position_in_frustum(global_position):
		return -38.0
	var dist := cam.global_position.distance_to(global_position)
	if dist < 160.0:
		return 0.0
	return clampf(-0.06 * (dist - 160.0), -28.0, 0.0)


func _begin_cook_audio() -> void:
	_sfx("sfx_kitchen_cook_start")
	_start_looped("sfx_kitchen_stir_loop", "SFX")


func _end_cook_audio(play_done: bool) -> void:
	_stop_looped()
	if play_done:
		_sfx("sfx_kitchen_cook_done")


func _start_looped(hook: String, bus: String) -> void:
	_stop_looped()
	var audio := get_node_or_null("/root/AudioManager")
	if audio == null:
		return
	var rec: Dictionary = audio.call("resolve_play", hook, self)
	if bool(rec.get("silent", true)):
		return
	var st := load(str(rec.get("stream", ""))) as AudioStream
	if st == null:
		return
	st = st.duplicate()
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	elif st is AudioStreamWAV:
		(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	_stir = AudioStreamPlayer.new()
	_stir.name = "PetLoop"
	_stir.stream = st
	_stir.bus = bus
	_stir.pitch_scale = 1.0
	_stir.volume_db = _audible_db()
	add_child(_stir)
	_stir.play()


func _stop_looped() -> void:
	if _stir == null or not is_instance_valid(_stir):
		_stir = null
		return
	var player := _stir
	_stir = null
	var start_lin := db_to_linear(player.volume_db)
	var tw := create_tween()
	tw.tween_method(func(k: float) -> void:
		var lin := start_lin * 0.5 * (1.0 + cos(k * PI))
		player.volume_db = linear_to_db(maxf(lin, 0.0001))
	, 0.0, 1.0, 0.02)
	tw.tween_callback(func() -> void:
		player.stop()
		player.queue_free()
	)


func _sfx_fixed(hook: String, bus: String, pitch: float) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio == null or not audio.has_method("play"):
		return
	audio.call("play", hook, self)
	if audio.has_method("tune_last"):
		audio.call("tune_last", bus, pitch, _audible_db())


func _town() -> Node:
	if is_inside_tree():
		return get_node_or_null("/root/CommunityManager")
	return null


func _jitter() -> float:
	return fposmod(float(data.id.hash()) * 0.001, 1.0)


func _actions() -> Node:
	var p1 := get_node_or_null("/root/Phase1")
	return p1.get("actions") if p1 else null


func _build_body() -> void:
	sprite = Sprite3D.new()
	sprite.name = "BodySprite"
	sprite.pixel_size = 0.7
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.alpha_scissor_threshold = 0.5
	sprite.centered = true
	sprite.position = Vector3(0, 22, 0)
	sprite.modulate = data.color_tint
	var tex := load(BODY_TEX) as Texture2D
	if tex:
		sprite.texture = tex
	add_child(sprite)


func _build_bubble() -> void:
	bubble_anchor = Node3D.new()
	bubble_anchor.name = "BubbleAnchor"
	bubble_anchor.position = Vector3(0, 72, 0)
	add_child(bubble_anchor)
	bubble = Sprite3D.new()
	bubble.name = "BubbleSprite3D"
	bubble.pixel_size = 0.50
	bubble.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	bubble.centered = true
	bubble.shaded = false
	bubble.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	bubble.modulate = Color.WHITE
	bubble_anchor.add_child(bubble)


func _build_carry() -> void:
	carry_anchor = Node3D.new()
	carry_anchor.name = "CarryAnchor"
	carry_anchor.position = Vector3(0, 48, 0)
	add_child(carry_anchor)
	carry_sprite = Sprite3D.new()
	carry_sprite.name = "CarrySprite"
	carry_sprite.pixel_size = 0.55
	carry_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	carry_sprite.centered = true
	carry_sprite.shaded = false
	carry_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	carry_sprite.texture = _opt_tex("res://art/phase1/community/carry_harvest.png")
	carry_sprite.visible = false
	carry_anchor.add_child(carry_sprite)


func _build_ring() -> void:
	ring = MeshInstance3D.new()
	ring.name = "ProgressRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 7.0
	torus.outer_radius = 9.0
	ring.mesh = torus
	ring.position = Vector3(0, 0.4, 0)
	ring.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.86, 0.35)
	ring.material_override = mat
	add_child(ring)
	# 團絨 side-idle opaque width 45 px, coat pixel_size 1, live node scale 0.7 → 31.5 wu.
	# 64×32 at pixel_size 0.42 is 26.88×13.44. scale.z * 2 undoes the oblique squash
	# so the XZ footprint is a circle, then both axes fit that 31.5 wu body.
	var ring_fit := 31.5 / (64.0 * 0.42)
	select_ring = Sprite3D.new()
	select_ring.name = "SelectRing"
	select_ring.pixel_size = 0.42
	select_ring.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	select_ring.centered = true
	select_ring.shaded = false
	select_ring.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	select_ring.rotation_degrees.x = -90.0
	select_ring.position = Vector3(0, 1.0, 0)
	select_ring.scale = Vector3(ring_fit, 1.0, ring_fit * 2.0)
	select_ring.texture = _opt_tex("res://art/phase1/community/select_ring.png")
	select_ring.visible = false
	add_child(select_ring)
	smoke = Sprite3D.new()
	smoke.name = "SmokeSheet"
	smoke.pixel_size = 0.70
	smoke.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	smoke.centered = true
	smoke.shaded = false
	smoke.hframes = 4
	smoke.vframes = 1
	smoke.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	smoke.texture = _opt_tex("res://art/phase1/community/smoke_sheet.png")
	smoke.visible = false
	add_child(smoke)
	snack_mark = Sprite3D.new()
	snack_mark.name = "SnackMark"
	snack_mark.pixel_size = 0.55
	snack_mark.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	snack_mark.centered = true
	snack_mark.shaded = false
	snack_mark.position = Vector3(12, 2, 10)
	snack_mark.texture = _opt_tex("res://art/phase1/community/carry_harvest.png")
	snack_mark.visible = false
	add_child(snack_mark)


func _build_click() -> void:
	var area := Area3D.new()
	area.name = "PetClick"
	area.input_ray_pickable = true
	area.collision_layer = 4
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 15.75 + 10.0
	shape.shape = sphere
	shape.position = Vector3(0, 18, 0)
	area.add_child(shape)
	add_child(area)
	area.input_event.connect(_on_click)


func _on_click(_cam: Node, event: InputEvent, _pos: Vector3, _normal: Vector3, _idx: int) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and _town():
		_town().call("select", self)


func _place_ring() -> void:
	if ring:
		ring.global_position = Vector3(global_position.x, 0.4, global_position.z)
	if select_ring:
		select_ring.global_position = Vector3(global_position.x, 1.0, global_position.z)


func _show_smoke(on: bool) -> void:
	if smoke:
		smoke.visible = on


func _sync_smoke() -> void:
	if smoke == null or not smoke.visible:
		return
	smoke.frame = int(Time.get_ticks_msec() / 125.0) % 4
	if station:
		# Plaza stove is scaled 1.6. Fallback chimney top is local (8, 31, -6).
		smoke.global_position = station.focus_point + Vector3(12.8, 49.6, -9.6)


func _sync_bubble() -> void:
	if bubble == null:
		return
	var key := "rest"
	if hungry_mark:
		key = "hungry"
	elif state == State.WORK_GARDEN:
		key = "water"
	elif carrying or state == State.CARRY_ITEM:
		key = "carry"
	elif state == State.COOK:
		key = "cook"
	var tex := _opt_tex("res://art/phase1/community/bubble_%s.png" % key)
	if tex != null and bubble.texture != tex:
		bubble.texture = tex


func _opt_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path) or FileAccess.file_exists(path):
		return load(path) as Texture2D
	return null
