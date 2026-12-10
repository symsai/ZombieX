class_name Zombie
extends CharacterBody3D
## One zombie: chases the player along the navmesh, attacks in melee,
## and is animated procedurally by posing the model's skeleton.

signal died(zombie: Zombie, headshot: bool)

const MODEL_SCENE := preload("res://assets/models/zombie.glb")
const MODEL_HEIGHT := 2.68  # height of the imported model in metres before scaling

var kind := "walker"
var hp := 100.0
var max_hp := 100.0
var speed := 1.5
var damage := 12.0
var height := 1.8
var player: Node3D
var state := "chase"     # chase | attack | dead
var attack_cd := 0.0
var attack_t := -1.0
var phase := 0.0
var flinch := 0.0
var groan_t := 0.0
var dead_t := 0.0
var neighbors: Array = []
var sfx: Dictionary = {}

var model: Node3D
var pivot: Node3D
var skel: Skeleton3D
var agent: NavigationAgent3D
var groan_player: AudioStreamPlayer3D
var nav_t := 0.0
var _hit_flash := 0.0
var _mats: Array[StandardMaterial3D] = []

# skeleton helpers
var S := Basis.IDENTITY          # skeleton-space -> model-space basis
var F := Vector3.FORWARD         # model-space direction the zombie faces
var U := Vector3.UP
var bone: Dictionary = {}
var rest_basis: Dictionary = {}
var arm_dir: Dictionary = {}


func setup(p_kind: String, p_player: Node3D, p_sfx: Dictionary, wave: int) -> void:
	kind = p_kind
	player = p_player
	sfx = p_sfx
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = 0.6
	var hp_scale := 1.0 + 0.06 * float(wave - 1)
	match kind:
		"runner":
			max_hp = 60.0 * hp_scale
			speed = randf_range(3.3, 4.0)
			damage = 9.0
			height = 1.75
		"tank":
			max_hp = 380.0 * hp_scale
			speed = randf_range(1.3, 1.6)
			damage = 26.0
			height = 2.4
		_:
			max_hp = 100.0 * hp_scale
			speed = randf_range(1.2, 2.0)
			damage = 12.0
			height = randf_range(1.7, 1.9)
	hp = max_hp
	groan_t = randf_range(1.0, 4.0)

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38 * (height / 1.8)
	cap.height = height
	cs.shape = cap
	cs.position.y = height * 0.5
	add_child(cs)

	pivot = Node3D.new()
	add_child(pivot)
	model = Node3D.new()
	pivot.add_child(model)
	var inst: Node3D = MODEL_SCENE.instantiate()
	model.add_child(inst)
	var sc: float = height / MODEL_HEIGHT
	inst.scale = Vector3.ONE * sc
	# remove the white "splat" plane that sits under the zombie's feet
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Plane"):
			mi.queue_free()
		else:
			_tint(mi as MeshInstance3D)
	for ap in inst.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()
	var sks := inst.find_children("*", "Skeleton3D", true, false)
	if sks.size() > 0:
		skel = sks[0]
		_setup_skeleton(inst)

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.7
	agent.target_desired_distance = 1.0
	agent.radius = 0.4
	agent.height = 1.8
	add_child(agent)

	groan_player = AudioStreamPlayer3D.new()
	groan_player.max_distance = 28.0
	groan_player.unit_size = 5.0
	groan_player.volume_db = -4.0
	groan_player.position.y = height * 0.9
	add_child(groan_player)


func _tint(mi: MeshInstance3D) -> void:
	# darker, dirtier, per-zombie variation so they do not all look identical
	var base: Material = mi.get_active_material(0)
	if base is StandardMaterial3D:
		var m: StandardMaterial3D = base.duplicate()
		var d := randf_range(0.55, 0.8)
		m.albedo_color = Color(d, d * randf_range(0.9, 1.0), d * randf_range(0.85, 1.0))
		m.roughness = 0.95
		m.metallic = 0.0
		m.emission_enabled = true
		m.emission = Color(0.0, 0.0, 0.0)
		mi.set_surface_override_material(0, m)
		_mats.append(m)


func _setup_skeleton(inst: Node3D) -> void:
	var names := {
		"thigh_l": "thigh.L", "thigh_r": "thigh.R", "shin_l": "shin.L", "shin_r": "shin.R",
		"arm_l": "upper_arm.L", "arm_r": "upper_arm.R", "fore_l": "forearm.L", "fore_r": "forearm.R",
		"hand_l": "hand_L", "hand_r": "hand_R", "torso": "copro", "head": "head", "mouth": "mounth",
	}
	for k in names:
		for i in skel.get_bone_count():
			if skel.get_bone_name(i).begins_with(names[k]):
				bone[k] = i
				break
	skel.reset_bone_poses()
	var t := Transform3D.IDENTITY
	var n: Node = skel
	while n != null and n != model:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	S = t.basis.orthonormalized()
	for k in bone:
		rest_basis[k] = skel.get_bone_global_rest(bone[k]).basis
	# which way does this model face? mouth is in front of the head centre.
	if bone.has("mouth") and bone.has("head"):
		var d: Vector3 = S * (skel.get_bone_global_rest(bone["mouth"]).origin - skel.get_bone_global_rest(bone["head"]).origin)
		d.y = 0.0
		F = d.normalized() if d.length() > 0.001 else Vector3(0, 0, 1)
	else:
		F = Vector3(0, 0, 1)
	# side direction of each arm in model space
	for a in ["arm_l", "arm_r"]:
		var child_key: String = "fore_l" if a == "arm_l" else "fore_r"
		if bone.has(a) and bone.has(child_key):
			var dd: Vector3 = S * (skel.get_bone_global_rest(bone[child_key]).origin - skel.get_bone_global_rest(bone[a]).origin)
			dd.y = 0.0
			arm_dir[a] = dd.normalized()
	# rotate so that "front" points to this node's -Z
	var phi := atan2(F.x, F.z)
	model.rotation.y = PI - phi


func _rot(key: String, axis_model: Vector3, ang: float, extra: Basis = Basis.IDENTITY) -> void:
	if not bone.has(key):
		return
	var i: int = bone[key]
	var delta := Basis(( S.inverse() * axis_model).normalized(), ang) * extra
	var parent := skel.get_bone_parent(i)
	var pg := Basis.IDENTITY
	if parent >= 0:
		pg = skel.get_bone_global_pose(parent).basis.orthonormalized()
	var tgt: Basis = delta * (rest_basis[key] as Basis)
	var local := pg.inverse() * tgt
	skel.set_bone_pose_rotation(i, local.get_rotation_quaternion())


func _animate(delta: float, moving: bool) -> void:
	if skel == null:
		return
	var run := clampf(speed / 1.6, 0.8, 2.6)
	if moving:
		phase += delta * 4.2 * run
	else:
		phase += delta * 1.5
	var sw := sin(phase)
	var leg_axis := (-U).cross(F).normalized()
	var side_pitch := F.cross(U).normalized()   # positive angle raises a forward-pointing limb
	var amp := 0.55 if moving else 0.0
	# torso lean forward
	if bone.has("torso"):
		_rot("torso", U.cross(F).normalized(), 0.18 + (0.12 if kind == "runner" else 0.0) + 0.04 * sin(phase * 0.5))
	_rot("thigh_l", leg_axis, amp * sw)
	_rot("thigh_r", leg_axis, -amp * sw)
	_rot("shin_l", leg_axis, -maxf(0.0, -sw) * 0.9 * (1.0 if moving else 0.0))
	_rot("shin_r", leg_axis, -maxf(0.0, sw) * 0.9 * (1.0 if moving else 0.0))
	# arms reach forward like a zombie, with sway; swing down during an attack
	var reach := 1.35
	var raise := 0.35 + 0.08 * sin(phase * 0.9)
	if attack_t >= 0.0:
		var a := clampf(attack_t / 0.5, 0.0, 1.0)
		raise = lerpf(0.9, -0.5, smoothstep(0.35, 0.8, a))
	for a_key in ["arm_l", "arm_r"]:
		if not arm_dir.has(a_key):
			continue
		var d: Vector3 = arm_dir[a_key]
		var yaw_axis := d.cross(F).normalized()
		var yaw_ang := reach
		var pitch := Basis(( S.inverse() * side_pitch).normalized(), raise)
		var yaw_b := Basis((S.inverse() * yaw_axis).normalized(), yaw_ang)
		var i: int = bone[a_key]
		var parent := skel.get_bone_parent(i)
		var pg := Basis.IDENTITY
		if parent >= 0:
			pg = skel.get_bone_global_pose(parent).basis.orthonormalized()
		# apply yaw (to the front) then pitch; both expressed in skeleton space
		var tgt: Basis = (pitch * yaw_b) * (rest_basis[a_key] as Basis)
		skel.set_bone_pose_rotation(i, (pg.inverse() * tgt).get_rotation_quaternion())
	_rot("head", leg_axis, 0.12 * sin(phase * 0.7) - 0.1)
	# hit flinch: shove the model back a bit
	pivot.rotation.x = flinch * 0.3


func take_damage(amount: float, headshot: bool, _hit_pos: Vector3) -> void:
	if state == "dead":
		return
	hp -= amount
	flinch = 1.0
	_hit_flash = 0.12
	for m in _mats:
		m.emission = Color(0.5, 0.0, 0.0)
	if hp <= 0.0:
		_die(headshot)
	else:
		if sfx.has("thud"):
			_play_3d(sfx["thud"], -2.0)


func _die(headshot: bool) -> void:
	state = "dead"
	collision_layer = 0
	collision_mask = 1
	if sfx.has("groan"):
		_play_3d(sfx["groan"][randi() % (sfx["groan"] as Array).size()], 0.0, 0.8)
	died.emit(self, headshot)


func _play_3d(stream: AudioStream, db := 0.0, pitch := 1.0) -> void:
	groan_player.stream = stream
	groan_player.volume_db = db
	groan_player.pitch_scale = pitch
	groan_player.play()


func _physics_process(delta: float) -> void:
	if _hit_flash > 0.0:
		_hit_flash -= delta
		if _hit_flash <= 0.0:
			for m in _mats:
				m.emission = Color(0, 0, 0)
	flinch = maxf(0.0, flinch - delta * 5.0)

	if state == "dead":
		dead_t += delta
		# fall backwards, then sink and disappear
		var k := clampf(dead_t / 0.7, 0.0, 1.0)
		pivot.rotation.x = k * k * 1.5
		pivot.position.y = 0.05 * k
		if not is_on_floor():
			velocity.y -= 16.0 * delta
			move_and_slide()
		if dead_t > 6.0:
			pivot.position.y -= delta * 0.3
		if dead_t > 9.0:
			queue_free()
		return

	if player == null or not is_instance_valid(player):
		return

	var to_p := player.global_position - global_position
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()

	groan_t -= delta
	if groan_t <= 0.0 and sfx.has("groan"):
		groan_t = randf_range(4.0, 9.0)
		if dist < 30.0 and not groan_player.playing:
			var arr: Array = sfx["groan"]
			_play_3d(arr[randi() % arr.size()], -6.0, randf_range(0.85, 1.15) * (1.2 if kind == "runner" else (0.7 if kind == "tank" else 1.0)))

	attack_cd -= delta
	var want := Vector3.ZERO
	var moving := false

	if state == "attack":
		attack_t += delta
		if attack_t >= 0.45 and attack_cd <= 0.0:
			attack_cd = 1.0
			if dist < 2.0 and absf(to_p.y) < 1.8 and player.has_method("take_damage"):
				player.take_damage(damage, global_position)
		if attack_t >= 0.9:
			attack_t = -1.0
			state = "chase"
	else:
		if dist < 1.35 and absf(to_p.y) < 1.6 and attack_cd <= 0.0:
			state = "attack"
			attack_t = 0.0
		else:
			nav_t -= delta
			if nav_t <= 0.0:
				nav_t = 0.25
				agent.target_position = player.global_position
			var next_pos := agent.get_next_path_position()
			var dir := next_pos - global_position
			dir.y = 0.0
			if agent.is_navigation_finished() or dir.length() < 0.05:
				dir = flat
			if dir.length() > 0.01 and dist > 1.0:
				want = dir.normalized()
				moving = true

	# separate from other zombies
	var push := Vector3.ZERO
	for n in neighbors:
		if is_instance_valid(n) and n != self and n.state != "dead":
			var d: Vector3 = global_position - n.global_position
			d.y = 0.0
			var l := d.length()
			if l < 0.9 and l > 0.001:
				push += d / l * (0.9 - l)
	var vel := want * speed * (0.5 if flinch > 0.5 else 1.0) + push * 2.5
	velocity.x = vel.x
	velocity.z = vel.z
	if not is_on_floor():
		velocity.y -= 16.0 * delta
	else:
		velocity.y = -0.5

	_try_step(Vector3(vel.x, 0, vel.z) * delta)
	move_and_slide()

	# face the player (or where we're heading)
	var face := flat if state == "attack" or not moving else want
	if face.length() > 0.01:
		var target_yaw := atan2(-face.x, -face.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 8.0, 0.0, 1.0))

	_animate(delta, moving)


func _try_step(motion: Vector3) -> void:
	if motion.length() < 0.0005 or not is_on_floor():
		return
	var xf := global_transform
	if not test_move(xf, motion.normalized() * 0.25):
		return
	var up := Vector3.UP * 0.55
	if test_move(xf, up):
		return
	if test_move(xf.translated(up), motion.normalized() * 0.25):
		return
	global_position += up


func debug_pose() -> String:
	if skel == null:
		return "no skeleton"
	var out := ""
	for k in ["hand_l", "hand_r", "thigh_l", "shin_l", "shin_r", "head"]:
		if bone.has(k):
			var gp: Vector3 = to_local(skel.global_transform * skel.get_bone_global_pose(bone[k]).origin)
			out += "%s=(%.2f,%.2f,%.2f) " % [k, gp.x, gp.y, gp.z]
	return out + " F=" + str(F) + " armdir=" + str(arm_dir)
