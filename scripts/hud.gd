class_name Hud
extends CanvasLayer
## Touch controls (Android), keyboard+mouse (desktop testing), HUD and menus.

signal play_pressed
signal restart_pressed
signal resume_pressed
signal menu_pressed
signal pause_pressed
signal quality_changed(level: int)

const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]

var move_vec := Vector2.ZERO
var fire_held := false
var in_game := false
var quality := 1

var _look := Vector2.ZERO
var _jump := false
var _switch := false
var _reload := false
var _light := false
var _tap := false

var _joy_id := -1
var _joy_origin := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _look_id := -1
var _fire_id := -1
var _btn_ids := {}
var _is_mobile := false
var _vsize := Vector2(1280, 720)

var touch: Control
var info_wave: Label
var info_score: Label
var info_left: Label
var info_ammo: Label
var info_weapon: Label
var hp_bar: ColorRect
var hp_back: ColorRect
var hp_label: Label
var toast_label: Label
var toast_t := 0.0
var dmg_rect: ColorRect
var dmg_mat: ShaderMaterial
var dmg_i := 0.0
var hit_marker := 0.0
var hit_head := false
var menu: Control
var pause_panel: Control
var over_panel: Control
var credits_panel: Control
var best_label: Label
var over_label: Label
var quality_btn: Button
var ammo_text := ""
var hp_frac := 1.0


func _ready() -> void:
	layer = 10
	_is_mobile = OS.has_feature("mobile")
	_build()
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	show_menu(0)


func _on_resize() -> void:
	_vsize = get_viewport().get_visible_rect().size


# ---------------------------------------------------------------- building

func _label(text: String, size: int, color := Color.WHITE, parent: Node = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(l)
	return l


func _button(text: String, parent: Node, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(420, 74)
	b.add_theme_font_size_override("font_size", 32)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.35, 0.04, 0.04, 0.92)
	sb.border_color = Color(0.8, 0.12, 0.1)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(10)
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.55, 0.07, 0.06, 0.95)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", sb)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _panel(dim := 0.62) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.0, 0.0, dim)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(cc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	cc.add_child(vb)
	c.set_meta("box", vb)
	add_child(c)
	return c


func _build() -> void:
	# damage vignette
	dmg_rect = ColorRect.new()
	dmg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	dmg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform float base_dark = 0.55;
void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.85));
	float vig = smoothstep(0.30, 0.80, d);
	vec3 red = vec3(0.65, 0.0, 0.0);
	float a = clamp(vig * base_dark + vig * intensity, 0.0, 1.0);
	COLOR = vec4(mix(vec3(0.0), red, clamp(intensity, 0.0, 1.0)), a);
}
"""
	dmg_mat = ShaderMaterial.new()
	dmg_mat.shader = sh
	dmg_rect.material = dmg_mat
	add_child(dmg_rect)

	touch = Control.new()
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.draw.connect(_draw_touch)
	add_child(touch)

	info_wave = _label("WAVE 1", 36, Color(1, 0.35, 0.3), touch)
	info_wave.position = Vector2(30, 14)
	info_score = _label("0", 30, Color(1, 1, 1), touch)
	info_score.position = Vector2(30, 60)
	info_left = _label("", 28, Color(0.9, 0.9, 0.9), touch)
	info_left.position = Vector2(30, 100)
	info_ammo = _label("12 / 84", 52, Color(1, 1, 1), touch)
	info_weapon = _label("", 24, Color(0.85, 0.85, 0.85), touch)
	hp_back = ColorRect.new()
	hp_back.color = Color(0, 0, 0, 0.55)
	hp_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.add_child(hp_back)
	hp_bar = ColorRect.new()
	hp_bar.color = Color(0.75, 0.08, 0.08)
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.add_child(hp_bar)
	hp_label = _label("100", 26, Color.WHITE, touch)
	toast_label = _label("", 44, Color(1, 0.85, 0.5), touch)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate.a = 0.0

	# main menu
	menu = _panel(0.55)
	var vb: VBoxContainer = menu.get_meta("box")
	var title := _label("ZOMBIE X", 120, Color(0.85, 0.08, 0.06))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 14)
	vb.add_child(title)
	best_label = _label("", 30, Color(0.9, 0.9, 0.9))
	best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(best_label)
	_button("PLAY", vb, func(): play_pressed.emit())
	quality_btn = _button("GRAPHICS: MEDIUM", vb, _cycle_quality)
	_button("CREDITS", vb, func(): credits_panel.show(); menu.hide())

	pause_panel = _panel(0.65)
	var pv: VBoxContainer = pause_panel.get_meta("box")
	_label("PAUSED", 80, Color.WHITE, pv).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button("RESUME", pv, func(): resume_pressed.emit())
	_button("RESTART", pv, func(): restart_pressed.emit())
	_button("MAIN MENU", pv, func(): menu_pressed.emit())
	pause_panel.hide()

	over_panel = _panel(0.72)
	var ov: VBoxContainer = over_panel.get_meta("box")
	var yd := _label("YOU DIED", 110, Color(0.85, 0.08, 0.06), ov)
	yd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_label = _label("", 34, Color.WHITE, ov)
	over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button("TRY AGAIN", ov, func(): restart_pressed.emit())
	_button("MAIN MENU", ov, func(): menu_pressed.emit())
	over_panel.hide()

	credits_panel = _panel(0.85)
	var cv: VBoxContainer = credits_panel.get_meta("box")
	var ct := _label("CREDITS", 64, Color.WHITE, cv)
	ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var cl := _label("Map: \"Fps Tdm Map\" by Riyan (CC BY 4.0)\nZombie: \"Zombie\" by Giuseppe / losko (CC BY 4.0)\nShotgun: \"SPAS Shotgun\" by TORI106 (CC BY 4.0)\nAll via Sketchfab. Made with Godot Engine.", 28, Color(0.9, 0.9, 0.9), cv)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button("BACK", cv, func(): credits_panel.hide(); menu.show())
	credits_panel.hide()


func _cycle_quality() -> void:
	quality = (quality + 1) % 3
	quality_btn.text = "GRAPHICS: " + QUALITY_NAMES[quality]
	quality_changed.emit(quality)


func set_quality(q: int) -> void:
	quality = q
	quality_btn.text = "GRAPHICS: " + QUALITY_NAMES[q]


# ---------------------------------------------------------------- screens

func show_menu(best: int) -> void:
	in_game = false
	_release_all()
	menu.show()
	pause_panel.hide()
	over_panel.hide()
	credits_panel.hide()
	touch.hide()
	best_label.text = "BEST SCORE: %d" % best if best > 0 else "Survive the night."
	_set_mouse(false)


func show_game() -> void:
	in_game = true
	menu.hide()
	pause_panel.hide()
	over_panel.hide()
	touch.show()
	_set_mouse(true)


func show_pause(on: bool) -> void:
	pause_panel.visible = on
	if on:
		_release_all()
		_set_mouse(false)
	else:
		_set_mouse(true)


func show_over(score: int, wave: int, kills: int, best: int) -> void:
	in_game = false
	_release_all()
	over_label.text = "Score %d   |   Wave %d   |   Kills %d\nBest %d" % [score, wave, kills, best]
	over_panel.show()
	_set_mouse(false)


func _set_mouse(captured: bool) -> void:
	if _is_mobile:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _release_all() -> void:
	_joy_id = -1
	_look_id = -1
	_fire_id = -1
	_btn_ids.clear()
	move_vec = Vector2.ZERO
	fire_held = false
	_look = Vector2.ZERO


# ---------------------------------------------------------------- state API

func set_stats(hp: float, max_hp: float, wave: int, score: int, left: int, ammo: String, weapon: String) -> void:
	hp_frac = clampf(hp / max_hp, 0.0, 1.0)
	info_wave.text = "WAVE %d" % wave
	info_score.text = "SCORE %d" % score
	info_left.text = "ZOMBIES LEFT: %d" % left
	info_ammo.text = ammo
	info_weapon.text = weapon
	hp_label.text = str(int(ceil(hp)))


func toast(text: String, secs := 2.5) -> void:
	toast_label.text = text
	toast_t = secs


func flash_damage(amount: float) -> void:
	dmg_i = maxf(dmg_i, amount)


func hitmarker(head: bool) -> void:
	hit_marker = 0.18
	hit_head = head


func take_look() -> Vector2:
	var v := _look
	_look = Vector2.ZERO
	return v * (_vsize.y / 720.0 if _is_mobile else 1.0)


func consume_jump() -> bool:
	var v := _jump
	_jump = false
	return v


func consume_switch() -> bool:
	var v := _switch
	_switch = false
	return v


func consume_reload() -> bool:
	var v := _reload
	_reload = false
	return v


func consume_light() -> bool:
	var v := _light
	_light = false
	return v


func consume_fire_tap() -> bool:
	var v := _tap
	_tap = false
	return v


# ---------------------------------------------------------------- layout

func _buttons() -> Dictionary:
	var s := _vsize
	return {
		"fire": [Vector2(s.x - 150, s.y - 170), 92.0],
		"jump": [Vector2(s.x - 330, s.y - 110), 56.0],
		"reload": [Vector2(s.x - 300, s.y - 250), 52.0],
		"switch": [Vector2(s.x - 90, s.y - 355), 50.0],
		"light": [Vector2(s.x - 210, s.y - 360), 44.0],
		"pause": [Vector2(s.x - 60, 60), 38.0],
	}


func _joy_default() -> Vector2:
	return Vector2(_vsize.x * 0.13, _vsize.y * 0.74)


# ---------------------------------------------------------------- drawing

func _draw_touch() -> void:
	var s := _vsize
	var font := ThemeDB.fallback_font
	# crosshair
	var c := s * 0.5
	var col := Color(1, 1, 1, 0.75)
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		touch.draw_line(c + d * 9.0, c + d * 20.0, col, 3.0)
	touch.draw_circle(c, 2.0, col)
	if hit_marker > 0.0:
		var hc := Color(1, 0.2, 0.2, 0.95) if hit_head else Color(1, 1, 1, 0.95)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			touch.draw_line(c + d * 10.0, c + d * 22.0, hc, 3.0)
	if not _is_mobile and not OS.has_feature("web"):
		return
	# joystick
	var base := _joy_origin if _joy_id != -1 else _joy_default()
	var knob := _joy_pos if _joy_id != -1 else base
	touch.draw_arc(base, 90.0, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 4.0)
	touch.draw_circle(base, 88.0, Color(1, 1, 1, 0.06))
	touch.draw_circle(knob, 42.0, Color(1, 1, 1, 0.35))
	# buttons
	var labels := {"fire": "FIRE", "jump": "JUMP", "reload": "RELOAD", "switch": "GUN", "light": "LIGHT", "pause": "II"}
	var b := _buttons()
	for k in b:
		var p: Vector2 = b[k][0]
		var r: float = b[k][1]
		var down: bool = (k == "fire" and _fire_id != -1) or _btn_ids.values().has(k)
		touch.draw_circle(p, r, Color(0.8, 0.1, 0.08, 0.55) if down else Color(0, 0, 0, 0.35))
		touch.draw_arc(p, r, 0.0, TAU, 40, Color(1, 1, 1, 0.5), 3.0)
		var fs := 30 if k == "fire" else 20
		var tsz := font.get_string_size(labels[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		touch.draw_string(font, p + Vector2(-tsz.x * 0.5, tsz.y * 0.3), labels[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9))


func _process(delta: float) -> void:
	_vsize = get_viewport().get_visible_rect().size
	if dmg_i > 0.0:
		dmg_i = maxf(0.0, dmg_i - delta * 1.1)
	var low := clampf((0.4 - hp_frac) / 0.4, 0.0, 1.0) * 0.35 if in_game else 0.0
	dmg_mat.set_shader_parameter("intensity", maxf(dmg_i, low))
	dmg_mat.set_shader_parameter("base_dark", 0.55 if in_game else 0.8)
	if hit_marker > 0.0:
		hit_marker -= delta
	if toast_t > 0.0:
		toast_t -= delta
		toast_label.modulate.a = clampf(toast_t * 2.0, 0.0, 1.0)
	var s := _vsize
	info_ammo.position = Vector2(s.x - info_ammo.size.x - 340, s.y - 100)
	info_weapon.position = Vector2(s.x - info_weapon.size.x - 340, s.y - 130)
	hp_back.position = Vector2(30, s.y - 60)
	hp_back.size = Vector2(320, 30)
	hp_bar.position = hp_back.position + Vector2(3, 3)
	hp_bar.size = Vector2(314 * hp_frac, 24)
	hp_bar.color = Color(0.75, 0.08, 0.08).lerp(Color(0.95, 0.5, 0.1), 1.0 - hp_frac) if hp_frac < 0.3 else Color(0.75, 0.08, 0.08)
	hp_label.position = hp_back.position + Vector2(330, -4)
	toast_label.size = Vector2(s.x, 60)
	toast_label.position = Vector2(0, s.y * 0.2)
	if in_game:
		touch.queue_redraw()
		if not _is_mobile:
			_desktop_keys()


func _desktop_keys() -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): v.y -= 1.0
	if Input.is_key_pressed(KEY_S): v.y += 1.0
	if Input.is_key_pressed(KEY_A): v.x -= 1.0
	if Input.is_key_pressed(KEY_D): v.x += 1.0
	if v.length() > 0.0:
		v = v.normalized() * (1.0 if Input.is_key_pressed(KEY_SHIFT) else 0.8)
	move_vec = v


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if not in_game:
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_drag(event)
	elif not _is_mobile:
		_on_desktop(event)


func _hit_button(p: Vector2) -> String:
	var b := _buttons()
	for k in b:
		if p.distance_to(b[k][0]) <= float(b[k][1]) + 10.0:
			return k
	return ""


func _on_touch(e: InputEventScreenTouch) -> void:
	var p := e.position
	if e.pressed:
		var k := _hit_button(p)
		if k != "":
			_btn_ids[e.index] = k
			match k:
				"fire":
					_fire_id = e.index
					fire_held = true
					_tap = true
				"jump": _jump = true
				"reload": _reload = true
				"switch": _switch = true
				"light": _light = true
				"pause": pause_pressed.emit()
		elif p.x < _vsize.x * 0.42 and _joy_id == -1:
			_joy_id = e.index
			_joy_origin = p
			_joy_pos = p
		elif _look_id == -1:
			_look_id = e.index
	else:
		if e.index == _joy_id:
			_joy_id = -1
			move_vec = Vector2.ZERO
		if e.index == _look_id:
			_look_id = -1
		if e.index == _fire_id:
			_fire_id = -1
			fire_held = false
		_btn_ids.erase(e.index)


func _on_drag(e: InputEventScreenDrag) -> void:
	if e.index == _joy_id:
		var d := e.position - _joy_origin
		var maxr := 90.0
		if d.length() > maxr:
			_joy_origin += d.normalized() * (d.length() - maxr)
			d = d.limit_length(maxr)
		_joy_pos = _joy_origin + d
		var v := d / maxr
		# dead zone
		if v.length() < 0.12:
			v = Vector2.ZERO
		move_vec = v
	elif e.index == _look_id:
		_look += e.relative
	elif e.index == _fire_id and _btn_ids.get(e.index, "") == "fire":
		_look += e.relative * 0.8   # aim while holding fire


func _on_desktop(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look += event.relative
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			fire_held = event.pressed
			if event.pressed:
				_tap = true
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_switch = true
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: _jump = true
			KEY_R: _reload = true
			KEY_Q: _switch = true
			KEY_F: _light = true
			KEY_ESCAPE: pause_pressed.emit()
