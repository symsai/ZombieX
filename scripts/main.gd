extends Node3D
## Zombie X - game controller: world setup, waves, effects, menus.

const MAP_SCENE := preload("res://assets/models/map.glb")
const SAVE_PATH := "user://zombiex.cfg"
const PADS_X := [-19.0, -9.5, 0.0, 9.5, 19.0]
const PAD_Z := 32.5

var hud: Hud
var player: Player
var map_root: Node3D
var env: Environment
var moon: DirectionalLight3D
var menu_cam: Camera3D
var fx: Node3D
var ambient: AudioStreamPlayer
var sfx: Dictionary = {}
var zombies: Array = []
var pickups: Array = []
var red_lights: Array = []

var state := "menu"      # menu | playing | paused | over
var wave := 0
var to_spawn := 0
var alive_cap := 8
var spawn_t := 0.0
var break_t := 0.0
var between := true
var score := 0
var kills := 0
var best := 0
var quality := 1
var floor_y := 0.5
var spawn_points: Array[Vector3] = []
var menu_t := 0.0
var autotest := false
var test_time := 0.0
var test_report_t := 0.0
var test_weapon_t := 0.0
var nav_ok := false
var mortal := false


func _ready() -> void:
	randomize()
	autotest = "--autotest" in OS.get_cmdline_user_args()
	mortal = "--mortal" in OS.get_cmdline_user_args()
	_load_save()
	DisplayServer.screen_set_keep_on(true)
	_build_sfx()
	_build_environment()
	_build_map()
	fx = Node3D.new()
	add_child(fx)

	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(hud)
	hud.set_quality(quality)
	hud.play_pressed.connect(start_game)
	hud.restart_pressed.connect(start_game)
	hud.menu_pressed.connect(go_menu)
	hud.pause_pressed.connect(_toggle_pause)
	hud.resume_pressed.connect(_toggle_pause)
	hud.quality_changed.connect(_apply_quality)
	_apply_quality(quality)
	hud.show_menu(best)

	menu_cam = Camera3D.new()
	menu_cam.fov = 70.0
	add_child(menu_cam)
	menu_cam.current = true

	ambient = AudioStreamPlayer.new()
	ambient.stream = sfx["wind"]
	ambient.volume_db = -14.0
	add_child(ambient)
	ambient.play()

	if autotest:
		print("[autotest] nav_ok=", nav_ok, " floor_y=", floor_y)
		start_game.call_deferred()


# ------------------------------------------------------------------ setup

func _build_sfx() -> void:
	sfx["shot_pistol"] = Sfx.gunshot(0.45, 160.0, 0.55, 14.0, 1)
	sfx["shot_shotgun"] = Sfx.gunshot(0.8, 110.0, 0.9, 7.0, 2)
	sfx["shot_rifle"] = Sfx.gunshot(0.35, 190.0, 0.6, 18.0, 3)
	sfx["click"] = Sfx.click(0.12, 4, 1500.0)
	sfx["reload"] = Sfx.reload_snd()
	sfx["groan"] = [Sfx.groan(78.0, 1.5, 21), Sfx.groan(95.0, 1.2, 22), Sfx.groan(65.0, 1.8, 23)]
	sfx["thud"] = Sfx.thud(0.18, 110.0, 8)
	sfx["hurt"] = Sfx.hurt()
	sfx["heart"] = Sfx.heartbeat()
	sfx["pickup"] = Sfx.pickup()
	sfx["step"] = Sfx.thud(0.12, 70.0, 9)
	sfx["wind"] = Sfx.wind()


func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.22, 0.27, 0.38)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.045, 0.055, 0.08)
	env.fog_density = 0.035
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.82
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-58.0, 35.0, 0.0)
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.light_energy = 0.7
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 45.0
	moon.shadow_bias = 0.06
	add_child(moon)

	# flickering red emergency lights near the spawn pads
	for x in [-19.0, 19.0]:
		for z in [-PAD_Z, PAD_Z]:
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.18, 0.1)
			l.omni_range = 14.0
			l.light_energy = 1.2
			l.position = Vector3(x, 4.0, z * 0.85)
			add_child(l)
			red_lights.append(l)


func _build_map() -> void:
	map_root = MAP_SCENE.instantiate()
	add_child(map_root)
	for mi in map_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.create_trimesh_collision()
		for s in m.mesh.get_surface_count():
			var mat := m.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm: StandardMaterial3D = mat.duplicate()
				sm.roughness = maxf(sm.roughness, 0.85)
				sm.metallic = 0.0
				sm.albedo_color = sm.albedo_color * Color(0.8, 0.8, 0.85)
				m.set_surface_override_material(s, sm)
	floor_y = _ground_y(Vector3(0, 0, PAD_Z), 0.5)
	for x in PADS_X:
		for z in [-PAD_Z, PAD_Z]:
			var p := Vector3(x, 0, z)
			p.y = _ground_y(p, floor_y)
			spawn_points.append(p)
	_bake_nav()


func _ground_y(p: Vector3, fallback: float) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 30.0, p.z), Vector3(p.x, -20.0, p.z), 1)
	var hit := space.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else fallback


func _bake_nav() -> void:
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.45
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.6
	nm.agent_max_slope = 45.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, self)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	add_child(region)
	nav_ok = nm.get_polygon_count() > 0


func _apply_quality(q: int) -> void:
	quality = q
	moon.shadow_enabled = q >= 1
	env.fog_density = 0.045 if q == 0 else 0.035
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if q == 2 else Viewport.MSAA_DISABLED
	vp.scaling_3d_scale = 0.75 if q == 0 else 1.0
	if player:
		player.flashlight.shadow_enabled = q == 2
	_save()


func _load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		best = int(cf.get_value("game", "best", 0))
		quality = int(cf.get_value("game", "quality", 1))


func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("game", "best", best)
	cf.set_value("game", "quality", quality)
	cf.save(SAVE_PATH)


# ------------------------------------------------------------------ flow

func _clear_game() -> void:
	get_tree().paused = false
	for z in zombies:
		if is_instance_valid(z):
			z.queue_free()
	zombies.clear()
	for p in pickups:
		if is_instance_valid(p):
			p.queue_free()
	pickups.clear()
	if player and is_instance_valid(player):
		player.queue_free()
	player = null


func start_game() -> void:
	_clear_game()
	state = "playing"
	wave = 0
	score = 0
	kills = 0
	to_spawn = 0
	between = true
	break_t = 4.0
	player = Player.new()
	add_child(player)
	player.setup(hud, self, sfx)
	player.global_position = Vector3(0.0, floor_y + 0.15, PAD_Z - 1.0)
	player.flashlight.shadow_enabled = quality == 2
	player.died.connect(_on_player_died)
	if autotest:
		player.unlock("shotgun")
		player.unlock("rifle")
	hud.show_game()
	hud.toast("SURVIVE THE NIGHT", 3.0)


func go_menu() -> void:
	_clear_game()
	state = "menu"
	menu_cam.current = true
	hud.show_menu(best)


func _toggle_pause() -> void:
	if state == "playing":
		state = "paused"
		get_tree().paused = true
		hud.show_pause(true)
	elif state == "paused":
		state = "playing"
		get_tree().paused = false
		hud.show_pause(false)


func _on_player_died() -> void:
	state = "over"
	best = maxi(best, score)
	_save()
	var tw := create_tween()
	tw.tween_property(player.head, "position:y", 0.35, 0.6)
	tw.parallel().tween_property(player.head, "rotation:z", 0.9, 0.6)
	await get_tree().create_timer(1.6).timeout
	if state == "over":
		hud.show_over(score, wave, kills, best)


func _start_wave() -> void:
	wave += 1
	to_spawn = 5 + wave * 3
	alive_cap = mini(7 + wave, 14)
	spawn_t = 1.0
	between = false
	hud.toast("WAVE %d" % wave, 2.5)


func _pick_spawn() -> Vector3:
	var far: Array[Vector3] = []
	for p in spawn_points:
		var d := p.distance_to(player.global_position)
		if d > 14.0 and d < 48.0:
			far.append(p)
	if far.is_empty():
		far = spawn_points
	return far[randi() % far.size()]


func _spawn_zombie() -> void:
	var roll := randf()
	var kind := "walker"
	if wave >= 5 and roll < 0.06 + 0.01 * wave:
		kind = "tank"
	elif wave >= 3 and roll < 0.30:
		kind = "runner"
	var z := Zombie.new()
	zombies.append(z)
	add_child(z)
	z.setup(kind, player, sfx, wave)
	z.neighbors = zombies
	z.died.connect(_on_zombie_died)
	z.global_position = _pick_spawn() + Vector3(randf_range(-1, 1), 0.1, randf_range(-1, 1))
	z.rotation.y = randf() * TAU


func _alive_count() -> int:
	var n := 0
	for z in zombies:
		if is_instance_valid(z) and z.state != "dead":
			n += 1
	return n


func _on_zombie_died(z: Zombie, headshot: bool) -> void:
	kills += 1
	score += 100 + (50 if headshot else 0) + (150 if z.kind == "tank" else 0)
	if randf() < 0.12:
		_spawn_pickup("ammo", z.global_position)
	elif randf() < 0.07:
		_spawn_pickup("health", z.global_position)
	if player and not player.unlocked["shotgun"] and score >= 800:
		player.unlock("shotgun")
		hud.toast("SHOTGUN UNLOCKED  (tap GUN)", 3.5)
	if player and not player.unlocked["rifle"] and score >= 2600:
		player.unlock("rifle")
		hud.toast("RIFLE UNLOCKED  (tap GUN)", 3.5)


func _spawn_pickup(kind: String, pos: Vector3) -> void:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.35, 0.22, 0.25) if kind == "ammo" else Vector3(0.3, 0.2, 0.3)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.25, 0.4, 0.15) if kind == "ammo" else Color(0.9, 0.9, 0.9)
	m.emission_enabled = true
	m.emission = Color(0.2, 0.9, 0.2) if kind == "ammo" else Color(1.0, 0.1, 0.1)
	m.emission_energy_multiplier = 0.8
	mi.material_override = m
	n.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = m.emission
	l.omni_range = 3.0
	l.light_energy = 0.8
	n.add_child(l)
	n.position = pos + Vector3(0, 0.45, 0)
	n.set_meta("kind", kind)
	n.set_meta("life", 30.0)
	add_child(n)
	pickups.append(n)


func _process(delta: float) -> void:
	for l in red_lights:
		(l as OmniLight3D).light_energy = 1.2 + sin(Time.get_ticks_msec() * 0.004 + (l as Node3D).position.x) * 0.5 * (1.0 if randf() > 0.03 else 0.0)
	if state == "menu":
		menu_t += delta * 0.12
		menu_cam.position = Vector3(cos(menu_t) * 24.0, 11.0, sin(menu_t) * 30.0)
		menu_cam.look_at(Vector3(0, 1.5, 0))
		return
	if state != "playing" or player == null:
		return

	# pickups
	for p in pickups.duplicate():
		if not is_instance_valid(p):
			pickups.erase(p)
			continue
		(p as Node3D).rotate_y(delta * 1.8)
		p.position.y += sin(Time.get_ticks_msec() * 0.004) * delta * 0.1
		var life: float = float(p.get_meta("life")) - delta
		p.set_meta("life", life)
		var d: float = p.global_position.distance_to(player.global_position + Vector3(0, 0.8, 0))
		if d < 1.6:
			if p.get_meta("kind") == "ammo":
				player.add_ammo(0.35)
				hud.toast("AMMO", 1.0)
			else:
				player.heal(30.0)
				hud.toast("+HEALTH", 1.0)
			pickups.erase(p)
			p.queue_free()
		elif life <= 0.0:
			pickups.erase(p)
			p.queue_free()

	# wave logic
	var alive := _alive_count()
	if between:
		break_t -= delta
		if break_t <= 0.0:
			_start_wave()
	else:
		spawn_t -= delta
		if to_spawn > 0 and spawn_t <= 0.0 and alive < alive_cap:
			_spawn_zombie()
			to_spawn -= 1
			spawn_t = maxf(0.5, 1.6 - 0.08 * wave)
		elif to_spawn == 0 and alive == 0:
			between = true
			break_t = 8.0
			player.add_ammo(0.4)
			player.heal(25.0)
			score += 200 * wave
			hud.toast("WAVE %d CLEARED" % wave, 3.0)

	var w: Dictionary = Player.WEAPONS[player.cur]
	var ammo_txt := "%d / %d" % [player.mag[player.cur], player.reserve[player.cur]]
	if player.reload_t >= 0.0:
		ammo_txt = "RELOADING"
	hud.set_stats(player.hp, player.max_hp, maxi(wave, 1), score, to_spawn + alive, ammo_txt, String(w["label"]))


func _physics_process(delta: float) -> void:
	if autotest:
		_run_autotest(delta)


# ------------------------------------------------------------------ combat fx

func on_bullet_hit(hit: Dictionary, dir: Vector3, w: Dictionary) -> void:
	var col: Object = hit["collider"]
	var pos: Vector3 = hit["position"]
	var nrm: Vector3 = hit["normal"]
	if col is Zombie:
		var z := col as Zombie
		var rel := pos.y - z.global_position.y
		var head := rel > z.height * 0.80
		var dmg := float(w["dmg"]) * (float(w["head"]) if head else 1.0)
		if int(w["pellets"]) > 1:
			var dist := pos.distance_to(player.cam.global_position)
			dmg *= clampf(1.15 - dist / 22.0, 0.25, 1.0)
		z.take_damage(dmg, head, pos)
		_burst(pos, -dir * 0.5 + nrm * 0.5, Color(0.5, 0.02, 0.02), 14 if head else 8, 0.035)
		hud.hitmarker(head)
	else:
		_burst(pos, nrm, Color(0.75, 0.7, 0.6), 5, 0.02)


func _burst(pos: Vector3, normal: Vector3, color: Color, amount: int, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = amount
	p.lifetime = 0.55
	p.explosiveness = 1.0
	p.direction = normal
	p.spread = 55.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 4.0
	p.gravity = Vector3(0, -9.8, 0)
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 2.0
	sm.radial_segments = 4
	sm.rings = 2
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = m
	p.mesh = sm
	fx.add_child(p)
	p.global_position = pos
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ headless self-test

func _run_autotest(delta: float) -> void:
	test_time += delta
	test_report_t += delta
	test_weapon_t += delta
	if state == "playing" and player:
		var best_z: Zombie = null
		var bd := 1e9
		for z in zombies:
			if is_instance_valid(z) and z.state != "dead":
				var d: float = z.global_position.distance_to(player.global_position)
				if d < bd:
					bd = d
					best_z = z
		if best_z:
			var t := best_z.global_position + Vector3(0, best_z.height * 0.9, 0) - player.cam.global_position
			player.yaw = atan2(-t.x, -t.z)
			player.pitch = asin(clampf(t.y / maxf(t.length(), 0.01), -1.0, 1.0))
			if not mortal:
				hud._tap = true
				hud.fire_held = true
		else:
			hud.fire_held = false
		if not mortal:
			player.hp = maxf(player.hp, 40.0)
		if test_weapon_t > 8.0:
			test_weapon_t = 0.0
			hud._switch = true
	if test_report_t >= 5.0:
		test_report_t = 0.0
		var zinfo := ""
		for z in zombies:
			if is_instance_valid(z) and z.state != "dead":
				zinfo += " [%s %.1fm hp%.0f %s]" % [z.kind, z.global_position.distance_to(player.global_position), z.hp, z.state]
				if zinfo.length() > 220:
					break
		print("[autotest] t=%.0f wave=%d alive=%d kills=%d score=%d hp=%.0f weapon=%s ammo=%s/%s%s" % [test_time, wave, _alive_count(), kills, score, player.hp, player.cur, str(player.mag[player.cur]), str(player.reserve[player.cur]), zinfo])
		for z in zombies:
			if is_instance_valid(z) and z.state != "dead":
				print("[autotest] pose ", z.debug_pose())
				break
	if mortal and state == "over" and test_time > 8.0:
		print("[autotest] player died OK, score=", score, " best=", best)
		get_tree().quit()
	if test_time > 60.0:
		print("[autotest] DONE kills=%d wave=%d" % [kills, wave])
		get_tree().quit()
