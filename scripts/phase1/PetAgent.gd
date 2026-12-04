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
			return "勤奮"
		"clingy":
			return "黏人"
		_:
			return "懶"


func note_arrived(kind: String) -> void:
	if kind == "water":
		state = State.WORK_GARDEN
		_begin_work(_pace("work_sec", 1.5))
		return
	if kind == "deliver":
		state = State.COOK
		_begin_work(_pace("work_sec", 1.5))
		_show_smoke(true)
		return
	if kind == "eat":
		state = State.EAT
		snack = false
		_begin_work(_pace("eat_sec", 1.6))
		return
	if kind == "wander":
		_release_station()
		state = State.IDLE
		idle_t = 0.0


func play_pat() -> void:
	if not _can_interrupt():
		return
	_release_station()
	_stop_run()
	state = State.INTERACT
	_begin_work(1.1)
	data.mood = minf(100.0, data.mood + float(_town().call("cfg_num", "pat_mood", 8.0)))


func play_snack() -> void:
	if not _can_interrupt():
		return
	_release_station()
	_stop_run()
	state = State.EAT
	snack = true
	_begin_work(_pace("eat_sec", 1.6))
	_sfx("sfx_feed_snack")


func set_role(role: String) -> void:
	if role == "hunter":
		return
	data.role = role


func face_dir(dir_x: float) -> void:
	if sprite:
		sprite.flip_h = dir_x < 0.0


func _process(dt: float) -> void:
	if data == null:
		return
	_tick_needs(dt)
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
	if bubble:
		bubble.modulate = _bubble_color()


func _choose() -> void:
	if carrying:
		_depart_delivery()
		return
	if data.stamina < 18.0:
		state = State.SLEEP
		_begin_work(_pace("sleep_sec", 1.6))
		return
	if _wants_meal():
		var bowl := _town().call("free_station", "bowl", data.id) as Workstation
		if bowl and bowl.reserve(data.id):
			_go(bowl, "eat")
			return
	if data.role == "gardener":
		var bed := _town().call("free_station", "planter", data.id) as Workstation
		if bed and bed.reserve(data.id):
			_go(bed, "water")
			return
	state = State.WANDER
	_go_wander()


func _depart_delivery() -> void:
	var stove := _town().call("free_station", "stove", data.id) as Workstation
	if stove and stove.reserve(data.id):
		_go(stove, "deliver")
		return
	var crate := _town().call("free_station", "crate", data.id) as Workstation
	if crate and crate.reserve(data.id):
		_go(crate, "deliver")
		return
	state = State.WANDER
	_go_wander()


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
		_release_station()
		state = State.IDLE
		idle_t = _pace("start_delay", 0.4)
		return
	if state == State.COOK:
		_show_smoke(false)
		carrying = false
		if carry_sprite:
			carry_sprite.visible = false
		if int(_town().call("material_count")) > 0:
			_town().call("add_material", -1)
		_town().call("add_food", 1)
		_release_station()
		_sfx("sfx_feed_meal")
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.EAT:
		var gain := float(_town().call("cfg_num", "snack_satiety", 14.0)) if snack else float(_town().call("cfg_num", "meal_satiety", 28.0))
		if not snack and int(_town().call("food_count")) > 0:
			_town().call("add_food", -1)
		data.satiety = minf(100.0, data.satiety + gain)
		snack = false
		_release_station()
		if not snack:
			_sfx("sfx_feed_meal")
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.SLEEP:
		data.stamina = minf(100.0, data.stamina + 24.0)
		state = State.IDLE
		idle_t = 0.0
		return
	if state == State.INTERACT:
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
	bubble = Sprite3D.new()
	bubble.name = "BubbleSprite3D"
	bubble.pixel_size = 0.4
	bubble.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	bubble.position = Vector3(0, 62, 0)
	bubble.shaded = false
	bubble.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	bubble.texture = _disc(Color(1, 1, 1, 0.9))
	add_child(bubble)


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
	carry_sprite.texture = _disc(Color(0.92, 0.24, 0.28, 1))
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


func _build_click() -> void:
	var area := Area3D.new()
	area.name = "PetClick"
	area.input_ray_pickable = true
	area.collision_layer = 4
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 16.0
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


func _show_smoke(on: bool) -> void:
	if not on:
		for puff in _smoke:
			if is_instance_valid(puff):
				puff.queue_free()
		_smoke.clear()
		return
	if not _smoke.is_empty():
		return
	for i in 4:
		var puff := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 2.2
		puff.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.95, 0.95, 0.92, 0.75)
		puff.material_override = mat
		puff.position = Vector3(sin(float(i)) * 3.0, 8.0 + float(i) * 4.0, 0)
		add_child(puff)
		_smoke.append(puff)


func _bubble_color() -> Color:
	match state:
		State.WORK_GARDEN:
			return Color(0.45, 0.75, 1.0)
		State.CARRY_ITEM:
			return Color(0.95, 0.45, 0.35)
		State.COOK:
			return Color(1.0, 0.55, 0.2)
		State.EAT:
			return Color(1.0, 0.82, 0.35)
		State.SLEEP:
			return Color(0.7, 0.7, 0.85)
		_:
			return Color(1, 1, 1, 0.85)


func _disc(color: Color) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var d := Vector2(x - 7.5, y - 7.5).length()
			img.set_pixel(x, y, color if d < 7.0 else Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)
