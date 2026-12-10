class_name Player
extends CharacterBody3D
## First-person player: movement, camera, weapons.

signal died
signal weapon_changed(name: String)

const WALK := 4.6
const SPRINT := 6.8
const JUMP_V := 5.4
const GRAV := 16.0
const SHOTGUN_SCENE := preload("res://assets/models/shotgun.glb")

const WEAPONS := {
	"pistol": {"label": "M9 PISTOL", "dmg": 34.0, "head": 3.0, "rate": 0.26, "mag": 12, "reserve": 84,
		"auto": false, "pellets": 1, "spread": 0.010, "recoil": 2.2, "reload": 1.25, "range": 90.0, "kick": 0.05},
	"shotgun": {"label": "SPAS-12 SHOTGUN", "dmg": 15.0, "head": 2.0, "rate": 0.85, "mag": 6, "reserve": 30,
		"auto": false, "pellets": 8, "spread": 0.060, "recoil": 7.5, "reload": 2.2, "range": 40.0, "kick": 0.13},
	"rifle": {"label": "ASSAULT RIFLE", "dmg": 27.0, "head": 3.0, "rate": 0.095, "mag": 30, "reserve": 150,
		"auto": true, "pellets": 1, "spread": 0.018, "recoil": 1.5, "reload": 1.9, "range": 120.0, "kick": 0.035},
}

var hud: Hud
var main: Node
var sfx: Dictionary = {}
var cam: Camera3D
var head: Node3D
var hand: Node3D
var flashlight: SpotLight3D
var muzzle_light: OmniLight3D
var muzzle_flash: MeshInstance3D
var views: Dictionary = {}

var hp := 100.0
var max_hp := 100.0
var yaw := 0.0
var pitch := 0.0
var sens := 0.0042
var alive := true
var cur := "pistol"
var unlocked := {"pistol": true, "shotgun": false, "rifle": false}
var mag := {}
var reserve := {}
var fire_cd := 0.0
var reload_t := -1.0
var kick := 0.0
var cam_kick := 0.0
var bob_t := 0.0
var step_t := 0.0
var flash_t := 0.0
var _sway := Vector2.ZERO
var heart_t := 0.0
var _audio: Dictionary = {}


func setup(p_hud: Hud, p_main: Node, p_sfx: Dictionary) -> void:
	hud = p_hud
	main = p_main
	sfx = p_sfx
	collision_layer = 4
	collision_mask = 1 | 2
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)

	head = Node3D.new()
	head.position.y = 1.58
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 78.0
	cam.near = 0.05
	cam.far = 120.0
	head.add_child(cam)
	cam.current = true

	flashlight = SpotLight3D.new()
	flashlight.spot_range = 34.0
	flashlight.spot_angle = 30.0
	flashlight.spot_angle_attenuation = 0.6
	flashlight.light_energy = 5.0
	flashlight.light_color = Color(1.0, 0.95, 0.82)
	flashlight.position = Vector3(0.15, -0.12, 0.0)
	cam.add_child(flashlight)

	hand = Node3D.new()
	hand.position = Vector3(0.24, -0.24, -0.45)
	cam.add_child(hand)
	_build_views()

	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.7, 0.3)
	muzzle_light.omni_range = 9.0
	muzzle_light.light_energy = 0.0
	hand.add_child(muzzle_light)
	muzzle_light.position = Vector3(0.0, 0.05, -0.8)

	for k in ["gun", "step", "reload", "hurt", "heart", "pickup", "empty"]:
		var ap := AudioStreamPlayer.new()
		add_child(ap)
		_audio[k] = ap
	for w in WEAPONS:
		mag[w] = WEAPONS[w]["mag"]
		reserve[w] = WEAPONS[w]["reserve"]
	_show_weapon("pistol")


func _metal(c: Color, rough := 0.45, metal := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_views() -> void:
	var dark := _metal(Color(0.09, 0.09, 0.1))
	var grip := _metal(Color(0.12, 0.1, 0.08), 0.8, 0.1)
	# pistol
	var pistol := Node3D.new()
	_box(pistol, Vector3(0.05, 0.07, 0.30), Vector3(0, 0.04, -0.12), dark)
	_box(pistol, Vector3(0.045, 0.12, 0.06), Vector3(0, -0.04, 0.02), grip).rotation.x = deg_to_rad(-12.0)
	_box(pistol, Vector3(0.02, 0.02, 0.02), Vector3(0, 0.085, -0.25), dark)
	var pm := Node3D.new()
	pm.name = "Muzzle"
	pm.position = Vector3(0, 0.04, -0.28)
	pistol.add_child(pm)
	hand.add_child(pistol)
	views["pistol"] = pistol
	# rifle
	var rifle := Node3D.new()
	_box(rifle, Vector3(0.06, 0.09, 0.62), Vector3(0, 0.02, -0.25), dark)
	_box(rifle, Vector3(0.035, 0.035, 0.30), Vector3(0, 0.035, -0.70), dark)
	_box(rifle, Vector3(0.05, 0.16, 0.08), Vector3(0, -0.10, -0.18), dark).rotation.x = deg_to_rad(8.0)
	_box(rifle, Vector3(0.05, 0.11, 0.05), Vector3(0, -0.07, 0.05), grip).rotation.x = deg_to_rad(-15.0)
	_box(rifle, Vector3(0.055, 0.10, 0.22), Vector3(0, 0.0, 0.22), grip)
	_box(rifle, Vector3(0.02, 0.04, 0.05), Vector3(0, 0.085, -0.45), dark)
	var rm := Node3D.new()
	rm.name = "Muzzle"
	rm.position = Vector3(0, 0.035, -0.86)
	rifle.add_child(rm)
	hand.add_child(rifle)
	views["rifle"] = rifle
	# shotgun (your SPAS model), auto-fitted to ~0.85 m
	var sg := Node3D.new()
	var model: Node3D = SHOTGUN_SCENE.instantiate()
	sg.add_child(model)
	hand.add_child(sg)
	var box := _model_aabb(model)
	var length := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var sc := 0.85 / length
	model.scale = Vector3.ONE * sc
	model.rotation.y = -PI / 2.0           # barrel (-X) -> forward (-Z)
	var c := box.get_center() * sc
	model.position = -(Basis(Vector3.UP, -PI / 2.0) * c) + Vector3(0, 0.0, -0.18)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sm := Node3D.new()
	sm.name = "Muzzle"
	sm.position = Vector3(0, 0.04, -0.62)
	sg.add_child(sm)
	views["shotgun"] = sg

	muzzle_flash = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.28, 0.28)
	muzzle_flash.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_color = Color(1.0, 0.75, 0.35, 0.9)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.no_depth_test = true
	muzzle_flash.material_override = fm
	muzzle_flash.visible = false
	muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hand.add_child(muzzle_flash)


func _model_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var t := Transform3D.IDENTITY
		var n: Node = m
		while n != null and n != root:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		var b := t * m.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func _show_weapon(w: String) -> void:
	cur = w
	for k in views:
		(views[k] as Node3D).visible = (k == w)
	var mz: Node3D = (views[w] as Node3D).get_node("Muzzle")
	muzzle_flash.position = mz.position
	reload_t = -1.0
	kick = 0.0
	weapon_changed.emit(WEAPONS[w]["label"])


func unlock(w: String) -> void:
	unlocked[w] = true
	reserve[w] = WEAPONS[w]["reserve"]
	mag[w] = WEAPONS[w]["mag"]


func next_weapon() -> void:
	var order := ["pistol", "shotgun", "rifle"]
	var i := order.find(cur)
	for k in range(1, order.size() + 1):
		var w: String = order[(i + k) % order.size()]
		if unlocked[w]:
			_show_weapon(w)
			return


func _play(key: String, stream: AudioStream, db := 0.0, pitch := 1.0) -> void:
	var ap: AudioStreamPlayer = _audio[key]
	ap.stream = stream
	ap.volume_db = db
	ap.pitch_scale = pitch
	ap.play()


func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)
	_play("pickup", sfx["pickup"], -4.0)


func add_ammo(frac: float) -> void:
	for w in WEAPONS:
		if unlocked[w]:
			var cap: int = int(WEAPONS[w]["reserve"])
			reserve[w] = mini(int(reserve[w]) + int(ceil(cap * frac)), cap * 2)
	_play("pickup", sfx["pickup"], -4.0)


func take_damage(amount: float, _from: Vector3) -> void:
	if not alive:
		return
	hp -= amount
	hud.flash_damage(clampf(amount / 30.0, 0.35, 1.0))
	_play("hurt", sfx["hurt"], -2.0, randf_range(0.9, 1.1))
	cam_kick += 0.06
	if hp <= 0.0:
		hp = 0.0
		alive = false
		died.emit()


func _start_reload() -> void:
	var w: Dictionary = WEAPONS[cur]
	if reload_t >= 0.0 or int(mag[cur]) >= int(w["mag"]) or int(reserve[cur]) <= 0:
		return
	reload_t = 0.0
	_play("reload", sfx["reload"], -2.0, 1.0 if cur != "shotgun" else 0.75)


func _fire() -> void:
	var w: Dictionary = WEAPONS[cur]
	if int(mag[cur]) <= 0:
		fire_cd = 0.25
		_play("gun", sfx["click"], -2.0)
		_start_reload()
		return
	mag[cur] = int(mag[cur]) - 1
	fire_cd = float(w["rate"])
	_play("gun", sfx["shot_" + cur], 0.0, randf_range(0.97, 1.03))
	kick = float(w["kick"]) * 3.0
	cam_kick += deg_to_rad(float(w["recoil"]))
	yaw += randf_range(-0.004, 0.004) * float(w["recoil"])
	flash_t = 0.045
	muzzle_flash.visible = true
	muzzle_flash.rotation.z = randf() * TAU
	muzzle_light.light_energy = 3.5
	var space := get_world_3d().direct_space_state
	var b := cam.global_transform.basis
	var from := cam.global_position
	for p in int(w["pellets"]):
		var sp := float(w["spread"])
		var d := (-b.z + b.x * randf_range(-sp, sp) + b.y * randf_range(-sp, sp)).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, from + d * float(w["range"]), 3)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			main.on_bullet_hit(hit, d, w)
	if int(mag[cur]) == 0 and int(reserve[cur]) > 0:
		_start_reload.call_deferred()


func _physics_process(delta: float) -> void:
	if not alive:
		return
	# --- look ---
	var look := hud.take_look()
	yaw -= look.x * sens
	pitch = clampf(pitch - look.y * sens, deg_to_rad(-85.0), deg_to_rad(85.0))
	cam_kick = lerpf(cam_kick, 0.0, clampf(delta * 9.0, 0.0, 1.0))
	rotation.y = yaw
	head.rotation.x = clampf(pitch + cam_kick, deg_to_rad(-88.0), deg_to_rad(88.0))

	# --- move ---
	var mv := hud.move_vec
	var sprint := mv.length() > 0.92
	var dir := (transform.basis * Vector3(mv.x, 0.0, mv.y)).normalized() * minf(mv.length(), 1.0)
	var spd := SPRINT if sprint else WALK
	var tv := dir * spd
	var accel := 14.0 if is_on_floor() else 4.0
	velocity.x = move_toward(velocity.x, tv.x, accel * delta * 3.0)
	velocity.z = move_toward(velocity.z, tv.z, accel * delta * 3.0)
	if is_on_floor():
		velocity.y = -0.5
		if hud.consume_jump():
			velocity.y = JUMP_V
	else:
		velocity.y -= GRAV * delta
		hud.consume_jump()
	_try_step(Vector3(velocity.x, 0, velocity.z) * delta)
	move_and_slide()
	if global_position.y < -30.0:
		take_damage(9999.0, global_position)

	# --- footsteps / head bob ---
	var hs := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hs > 0.5:
		bob_t += delta * hs * 1.9
		step_t -= delta * hs
		if step_t <= 0.0:
			step_t = 2.3
			_play("step", sfx["step"], -9.0, randf_range(0.85, 1.15))
	head.position.y = 1.58 + sin(bob_t) * 0.025 * clampf(hs / WALK, 0.0, 1.5)
	var tgt_sway := Vector2(-look.x, -look.y) * 0.0007
	_sway = _sway.lerp(tgt_sway, clampf(delta * 8.0, 0.0, 1.0))

	# --- weapon handling ---
	fire_cd -= delta
	if hud.consume_switch():
		next_weapon()
	if hud.consume_reload():
		_start_reload()
	if hud.consume_light():
		flashlight.visible = not flashlight.visible
	if reload_t >= 0.0:
		reload_t += delta
		if reload_t >= float((WEAPONS[cur] as Dictionary)["reload"]):
			var w: Dictionary = WEAPONS[cur]
			var need: int = int(w["mag"]) - int(mag[cur])
			var take: int = mini(need, int(reserve[cur]))
			mag[cur] = int(mag[cur]) + take
			reserve[cur] = int(reserve[cur]) - take
			reload_t = -1.0
	var wd: Dictionary = WEAPONS[cur]
	var tap := hud.consume_fire_tap()
	var wants_fire: bool = hud.fire_held if bool(wd["auto"]) else tap
	if wants_fire and fire_cd <= 0.0 and reload_t < 0.0:
		_fire()

	# --- viewmodel animation ---
	kick = lerpf(kick, 0.0, clampf(delta * 14.0, 0.0, 1.0))
	var reload_dip := 0.0
	if reload_t >= 0.0:
		var r := reload_t / float(wd["reload"])
		reload_dip = sin(r * PI) * 0.28
	hand.position = Vector3(0.24 + _sway.x + sin(bob_t * 0.5) * 0.008, -0.24 - reload_dip + _sway.y + abs(sin(bob_t)) * 0.008, -0.45 + kick)
	hand.rotation = Vector3(kick * 1.6 + reload_dip * 1.2, 0.0, reload_dip * 0.8)
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			muzzle_flash.visible = false
	muzzle_light.light_energy = lerpf(muzzle_light.light_energy, 0.0, clampf(delta * 30.0, 0.0, 1.0))

	# --- low health heartbeat ---
	if hp < 35.0:
		heart_t -= delta
		if heart_t <= 0.0:
			heart_t = 0.9 + hp / 100.0
			_play("heart", sfx["heart"], 2.0)


func _try_step(motion: Vector3) -> void:
	if motion.length() < 0.0005 or not is_on_floor():
		return
	var xf := global_transform
	if not test_move(xf, motion.normalized() * 0.3):
		return
	var up := Vector3.UP * 0.55
	if test_move(xf, up):
		return
	if test_move(xf.translated(up), motion.normalized() * 0.3):
		return
	global_position += up
