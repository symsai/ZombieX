class_name Sfx
extends RefCounted
## Procedurally generated sound effects (no audio files needed).
## Replace any of these with real .ogg/.wav files later if you want.

const RATE := 22050


static func _make(s: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = s.size()
	return w


static func _buf(dur: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(RATE * dur))
	return s


static func gunshot(dur: float, boom: float, noise_amt: float, decay: float, seed_v: int) -> AudioStreamWAV:
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var lp := 0.0
	var lp2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var nz := rng.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.45
		lp2 += (lp - lp2) * 0.25
		var crack := nz * exp(-t * 400.0) * 0.9
		var body := lp * exp(-t * decay) * noise_amt
		var thump := sin(TAU * (boom * exp(-t * 14.0) + 38.0) * t) * exp(-t * decay * 0.55)
		var tail := lp2 * exp(-t * decay * 0.25) * 0.25
		s[i] = (crack + body + thump * 0.95 + tail) * 0.8
	return _make(s)


static func click(dur: float, seed_v: int, pitch: float) -> AudioStreamWAV:
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for i in s.size():
		var t := float(i) / RATE
		var env := exp(-t * 90.0)
		s[i] = (rng.randf_range(-1.0, 1.0) * 0.5 + sin(TAU * pitch * t) * 0.6) * env
	return _make(s)


static func reload_snd(dur := 0.9) -> AudioStreamWAV:
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var hits: Array = [0.05, 0.42, 0.78]
	var pit: Array = [900.0, 500.0, 1300.0]
	for i in s.size():
		var t := float(i) / RATE
		var v := 0.0
		for k in hits.size():
			var dt: float = t - float(hits[k])
			if dt >= 0.0:
				v += (rng.randf_range(-1.0, 1.0) * 0.4 + sin(TAU * float(pit[k]) * dt) * 0.5) * exp(-dt * 70.0)
		s[i] = v * 0.7
	return _make(s)


static func groan(base: float, dur: float, seed_v: int) -> AudioStreamWAV:
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var phase := 0.0
	var lp := 0.0
	var lp_b := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var u := t / dur
		var f := base + 14.0 * sin(TAU * 5.0 * t) + 30.0 * (1.0 - u) - 18.0 * u
		phase += f / RATE
		var saw := fposmod(phase, 1.0) * 2.0 - 1.0
		var sq := 1.0 if fposmod(phase * 2.0, 1.0) < 0.35 else -1.0
		var raw := saw * 0.55 + sq * 0.25 + rng.randf_range(-1.0, 1.0) * 0.35
		lp += (raw - lp) * 0.10
		lp_b += (lp - lp_b) * 0.35
		var env := pow(sin(PI * u), 0.6) * (0.75 + 0.25 * sin(TAU * 9.0 * t))
		s[i] = lp_b * env * 1.8
	return _make(s)


static func thud(dur: float, pitch: float, seed_v: int) -> AudioStreamWAV:
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.2
		s[i] = (lp * 0.6 + sin(TAU * pitch * (1.0 - t * 2.0) * t) * 0.9) * exp(-t * 28.0)
	return _make(s)


static func hurt() -> AudioStreamWAV:
	var s := _buf(0.35)
	var phase := 0.0
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in s.size():
		var t := float(i) / RATE
		phase += (190.0 - 150.0 * t) / RATE
		var raw := (fposmod(phase, 1.0) * 2.0 - 1.0) * 0.6 + rng.randf_range(-1.0, 1.0) * 0.25
		lp += (raw - lp) * 0.2
		s[i] = lp * exp(-t * 7.0) * 1.2
	return _make(s)


static func heartbeat() -> AudioStreamWAV:
	var s := _buf(1.0)
	for i in s.size():
		var t := float(i) / RATE
		var v := sin(TAU * 52.0 * t) * exp(-t * 22.0)
		var t2 := t - 0.22
		if t2 > 0.0:
			v += sin(TAU * 46.0 * t2) * exp(-t2 * 26.0) * 0.8
		s[i] = v * 0.9
	return _make(s)


static func pickup() -> AudioStreamWAV:
	var s := _buf(0.3)
	for i in s.size():
		var t := float(i) / RATE
		var f := 660.0 if t < 0.1 else 990.0
		s[i] = sin(TAU * f * t) * exp(-fposmod(t, 0.1) * 18.0) * 0.4
	return _make(s)


static func wind(dur := 8.0) -> AudioStreamWAV:
	# Sum of sines on whole cycles -> loops perfectly without a click.
	var s := _buf(dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var comps: Array = []
	for k in 40:
		var cycles := rng.randi_range(int(dur * 50.0), int(dur * 380.0))
		comps.append([float(cycles) / dur, rng.randf() * TAU, rng.randf_range(0.2, 1.0) / (1.0 + float(cycles) / (dur * 120.0))])
	var mods: Array = []
	for k in 3:
		mods.append([float(rng.randi_range(1, 4)) / dur, rng.randf() * TAU])
	for i in s.size():
		var t := float(i) / RATE
		var v := 0.0
		for c in comps:
			v += sin(TAU * float(c[0]) * t + float(c[1])) * float(c[2])
		var m := 0.0
		for md in mods:
			m += sin(TAU * float(md[0]) * t + float(md[1]))
		s[i] = v * 0.035 * (0.65 + 0.2 * m)
	return _make(s, true)
