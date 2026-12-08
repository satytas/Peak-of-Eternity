class_name AscentAudio
extends Node

const SAMPLE_RATE: int = 44100
const WIND_BUS_NAME: String = "AscentWind"

var _wind_player: AudioStreamPlayer
var _wind_bus_idx: int = -1
var _bandpass: AudioEffectBandPassFilter
var _stream_player: AudioStreamPlayer
var _engine_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()

	_wind_bus_idx = AudioServer.get_bus_index(WIND_BUS_NAME)
	if _wind_bus_idx == -1:
		_wind_bus_idx = AudioServer.bus_count
		AudioServer.add_bus(_wind_bus_idx)
		AudioServer.set_bus_name(_wind_bus_idx, WIND_BUS_NAME)
		AudioServer.set_bus_send(_wind_bus_idx, "Master")

		_bandpass = AudioEffectBandPassFilter.new()
		_bandpass.cutoff_hz = 180.0
		_bandpass.resonance = 1.1
		AudioServer.add_bus_effect(_wind_bus_idx, _bandpass)
	else:
		if AudioServer.get_bus_effect_count(_wind_bus_idx) > 0:
			_bandpass = AudioServer.get_bus_effect(_wind_bus_idx, 0) as AudioEffectBandPassFilter

	AudioServer.set_bus_volume_db(_wind_bus_idx, -80.0)

	# 3-second looping brown-noise wind buffer
	var sample_count: int = SAMPLE_RATE * 3
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	var last_out: float = 0.0
	for i in sample_count:
		var white: float = _rng.randf() * 2.0 - 1.0
		last_out = (last_out + 0.03 * white) / 1.03
		var val: int = clampi(int(last_out * 2.8 * 32767.0), -32767, 32767)
		pcm.encode_s16(i * 2, val)

	var wind_stream := AudioStreamWAV.new()
	wind_stream.format = AudioStreamWAV.FORMAT_16_BITS
	wind_stream.mix_rate = SAMPLE_RATE
	wind_stream.stereo = false
	wind_stream.data = pcm
	wind_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wind_stream.loop_begin = 0
	wind_stream.loop_end = sample_count

	_wind_player = AudioStreamPlayer.new()
	_wind_player.stream = wind_stream
	_wind_player.bus = WIND_BUS_NAME
	add_child(_wind_player)
	_wind_player.play()

	for _i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_players.append(p)

	# 1.2-second seamless looping punchy 4x4 diesel/boxer engine rumble (audible fundamental + rich harmonics)
	var eng_len: int = int(1.2 * float(SAMPLE_RATE))
	var eng_pcm := PackedByteArray()
	eng_pcm.resize(eng_len * 2)
	var eng_lp: float = 0.0
	var base_f: float = 45.0
	for i in eng_len:
		var t_s: float = float(i) / float(SAMPLE_RATE)
		# Integer multiples of 1/1.2s (45Hz * 1.2 = 54 cycles) guarantee zero click at loop seam
		var cyc_1: float = sin(t_s * TAU * base_f)
		var cyc_2: float = sin(t_s * TAU * (base_f * 2.0))
		var cyc_3: float = sin(t_s * TAU * (base_f * 3.0))
		var cyc_4: float = sin(t_s * TAU * (base_f * 4.0))
		var chug_mod: float = 0.72 + 0.28 * sin(t_s * TAU * (base_f * 0.5))
		var raw_tone: float = (cyc_1 * 0.45 + cyc_2 * 0.38 + cyc_3 * 0.24 + cyc_4 * 0.14) * chug_mod
		var warm_sat: float = tanh(raw_tone * 1.55)
		var white: float = _rng.randf() * 2.0 - 1.0
		eng_lp = eng_lp + 0.12 * (white - eng_lp)
		var v: float = (warm_sat * 0.76 + eng_lp * 0.42) * 0.48
		eng_pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	var eng_stream := AudioStreamWAV.new()
	eng_stream.format = AudioStreamWAV.FORMAT_16_BITS
	eng_stream.mix_rate = SAMPLE_RATE
	eng_stream.stereo = false
	eng_stream.data = eng_pcm
	eng_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	eng_stream.loop_begin = 0
	eng_stream.loop_end = eng_len

	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = eng_stream
	_engine_player.bus = "Master"
	_engine_player.volume_db = -80.0
	add_child(_engine_player)
	_engine_player.play()

	# 2.4-second seamless bubbling mountain brook / river stream PCM loop
	var brook_len: int = int(2.4 * float(SAMPLE_RATE))
	var brook_f := PackedFloat32Array()
	brook_f.resize(brook_len)
	var b_lp1: float = 0.0
	var b_lp2: float = 0.0
	for i in brook_len:
		var t_s: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf() * 2.0 - 1.0
		b_lp1 = b_lp1 + 0.16 * (white - b_lp1)
		b_lp2 = b_lp2 + 0.045 * (b_lp1 - b_lp2)
		var rush: float = (b_lp1 - b_lp2 * 0.65) * (0.80 + 0.22 * sin(t_s * TAU / 2.4 * 2.0))
		brook_f[i] = rush * 0.42
	for _bi in 26:
		var start_idx: int = _rng.randi_range(0, brook_len - 1)
		var b_dur: int = _rng.randi_range(900, 2600)
		var bf0: float = _rng.randf_range(420.0, 980.0)
		var bf1: float = bf0 * _rng.randf_range(1.25, 1.65)
		var b_ph: float = 0.0
		for k in b_dur:
			var kt: float = float(k) / float(b_dur)
			var b_env: float = sin(kt * PI) * exp(-kt * 2.5)
			b_ph += lerpf(bf0, bf1, kt) / float(SAMPLE_RATE)
			var idx_w: int = (start_idx + k) % brook_len
			brook_f[idx_w] += sin(b_ph * TAU) * b_env * 0.14
	var xf_len: int = 1024
	for k in xf_len:
		var alpha: float = float(k) / float(xf_len)
		var v_head: float = brook_f[k]
		var v_tail: float = brook_f[brook_len - xf_len + k]
		brook_f[k] = lerpf(v_tail, v_head, alpha)

	var brook_pcm := PackedByteArray()
	brook_pcm.resize(brook_len * 2)
	for i in brook_len:
		brook_pcm.encode_s16(i * 2, clampi(int(clampf(brook_f[i], -1.0, 1.0) * 32767.0), -32767, 32767))

	var brook_stream := AudioStreamWAV.new()
	brook_stream.format = AudioStreamWAV.FORMAT_16_BITS
	brook_stream.mix_rate = SAMPLE_RATE
	brook_stream.stereo = false
	brook_stream.data = brook_pcm
	brook_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	brook_stream.loop_begin = 0
	brook_stream.loop_end = brook_len

	_stream_player = AudioStreamPlayer.new()
	_stream_player.stream = brook_stream
	_stream_player.bus = "Master"
	_stream_player.volume_db = -80.0
	add_child(_stream_player)
	_stream_player.play()


func play_sound(freq_start: float, freq_end: float, dur: float, vol: float = 0.06, wave_type: String = "triangle") -> void:
	var n: int = maxi(64, int(dur * float(SAMPLE_RATE)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)

	var phase: float = 0.0
	var f0: float = maxf(18.0, freq_start)
	var f1: float = maxf(18.0, freq_end)
	var freq_ratio: float = f1 / f0

	for i in n:
		var t_norm: float = float(i) / float(n)
		var freq: float = f0 * pow(freq_ratio, t_norm)
		phase += freq / float(SAMPLE_RATE)
		phase -= floorf(phase)

		var raw: float = 0.0
		match wave_type:
			"sine":
				raw = sin(phase * TAU)
			"sawtooth":
				raw = 2.0 * phase - 1.0
			_:
				raw = 1.0 - 4.0 * absf(phase - 0.5)

		var env_amp: float = vol * pow(0.001 / maxf(0.001, vol), t_norm)
		var s: int = clampi(int(raw * env_amp * 32767.0), -32767, 32767)
		pcm.encode_s16(i * 2, s)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm

	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor += 1
	player.stream = wav
	player.play()


func play_pick_strike(is_ice: bool) -> void:
	play_sound(1020.0 if is_ice else 660.0, 350.0 if is_ice else 200.0, 0.09, 0.08, "triangle")
	play_sound(150.0, 55.0, 0.08, 0.07, "sine")


func _emit_pcm_buffer(pcm: PackedByteArray) -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor += 1
	player.stream = wav
	player.play()


func play_piton_hammer(locked_in: bool) -> void:
	var dur: float = 0.22 if locked_in else 0.12
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ring_f1: float = 690.0 if locked_in else 840.0
	var ring_f2: float = 1140.0 if locked_in else 1390.0
	var p1: float = 0.0
	var p2: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var strike_impact: float = exp(-t * 48.0)
		var ring_env: float = exp(-t * (14.0 if locked_in else 22.0))
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + 0.35 * (white - lp)
		p1 += ring_f1 / float(SAMPLE_RATE)
		p2 += ring_f2 / float(SAMPLE_RATE)
		var metal: float = sin(p1 * TAU) * 0.55 + sin(p2 * TAU) * 0.28
		var v: float = (lp * strike_impact * 0.85 + metal * ring_env * 0.45) * 0.08
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_rope_yank(step_idx: int) -> void:
	# Taut braided nylon rope snap + leather glove pull + dry carabiner tick
	var dur: float = 0.14
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var clink_f: float = 1320.0 + float(step_idx) * 210.0
	var pc: float = 0.0
	var rope_thrum_f: float = 135.0 + float(step_idx) * 28.0
	var pt: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var rub_env: float = minf(t * 14.0, 1.0) * pow(1.0 - t, 1.4)
		var clink_env: float = exp(-t * 44.0)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.24 * (white - lp1)
		lp2 = lp2 + 0.08 * (lp1 - lp2)
		var rope_rub: float = (lp1 - lp2 * 0.6) * rub_env * 0.75
		pt += (rope_thrum_f * (1.0 + 0.25 * (1.0 - t))) / float(SAMPLE_RATE)
		pc += clink_f / float(SAMPLE_RATE)
		var clink: float = (sin(pc * TAU) * 0.4 + sin(pc * TAU * 1.52) * 0.25) * clink_env
		var thrum: float = sin(pt * TAU) * exp(-t * 18.0) * 0.35
		var s: float = (rope_rub + thrum * 0.55 + clink * 0.32) * 0.065
		pcm.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_piton_pop() -> void:
	# Crisp metallic toggle pop out of rock + faint gravel rattle
	var dur: float = 0.24
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		p1 += 980.0 / float(SAMPLE_RATE)
		p2 += 1640.0 / float(SAMPLE_RATE)
		var pop_env: float = exp(-t * 24.0)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + 0.22 * (white - lp)
		var pebble: float = lp * exp(-maxf(0.0, t - 0.03) * 14.0) * 0.65
		var ring: float = (sin(p1 * TAU) * 0.5 + sin(p2 * TAU) * 0.35) * pop_env
		var v: float = (ring + pebble) * 0.075
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_reel_click(progress: float = 0.5) -> void:
	# Tactile belay spool / carabiner ratchet tick while scrolling rope back
	var dur: float = 0.042
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var f: float = 780.0 + progress * 340.0
	var ph: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 58.0)
		ph += f / float(SAMPLE_RATE)
		lp = lp + 0.35 * ((_rng.randf() * 2.0 - 1.0) - lp)
		var v: float = (sin(ph * TAU) * 0.35 + lp * 0.7) * env * 0.045
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_storm_beacon() -> void:
	# Deep canyon gale swell + atmospheric low mountain ridge resonance (replaces flat synth tone)
	var dur: float = 1.85
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var swell: float = sin(t * PI) * pow(1.0 - t * 0.35, 0.7)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.055 * (white - lp1)
		lp2 = lp2 + 0.025 * (lp1 - lp2)
		var howl_f: float = 215.0 + sin(t * PI * 1.4) * 32.0
		p1 += howl_f / float(SAMPLE_RATE)
		p2 += (howl_f * 1.498) / float(SAMPLE_RATE)
		var flute: float = (sin(p1 * TAU) * 0.45 + sin(p2 * TAU) * 0.20) * 0.25
		var v: float = (lp2 * 2.2 + flute) * swell * 0.085
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_scrape(surface_mat: String = "rock") -> void:
	var is_ice: bool = surface_mat == "ice"
	var is_snow: bool = surface_mat == "snow"
	var dur: float = 0.16 if is_ice else (0.19 if is_snow else 0.22)
	var n: int = maxi(128, int(dur * float(SAMPLE_RATE)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var smooth_coeff: float = 0.34 if is_ice else (0.11 if is_snow else 0.16)
	var vol: float = 0.022 if is_ice else (0.018 if is_snow else 0.026)

	# Randomized gravel / pebble micro-grains for granite rock & packed soil
	var grain_a: float = 0.22 + _rng.randf() * 0.25
	var grain_b: float = 0.56 + _rng.randf() * 0.28

	for i in n:
		var t: float = float(i) / float(n)
		# Smooth natural onset and fade out (avoids repeating mechanical wah-wah pulse)
		var env_c: float = minf(t * 7.5, 1.0) * pow(1.0 - t, 0.85)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + smooth_coeff * (white - lp1)
		lp2 = lp2 + (smooth_coeff * 0.45) * (lp1 - lp2)
		var sample_v: float = 0.0
		if is_ice:
			# Crisp dry crystalline ice edge rasp
			sample_v = (lp1 - lp2 * 0.55) * 1.15
		elif is_snow:
			# Soft muffled powder crush
			sample_v = lp2 * 1.25
		else:
			# Dry sandstone/granite grit + occasional subtle pebble tick
			var grit: float = lp2 * 0.85 + (lp1 - lp2) * 0.35
			var click_a: float = exp(-absf(t - grain_a) * 165.0)
			var click_b: float = exp(-absf(t - grain_b) * 185.0)
			sample_v = grit * (1.0 + (click_a + click_b) * 0.75)
		var s: int = clampi(int(sample_v * env_c * vol * 32767.0), -32767, 32767)
		pcm.encode_s16(i * 2, s)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm

	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor += 1
	player.stream = wav
	player.play()


func play_bird_chirp() -> void:
	var note_count: int = _rng.randi_range(2, 4)
	var base_pitch: float = _rng.randf_range(1850.0, 2950.0)
	var dur: float = 0.08 + float(note_count) * 0.11
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph: float = 0.0
	var prev_note: int = -1
	var f0_note: float = base_pitch
	var f1_note: float = base_pitch * 1.25
	for i in n:
		var t_s: float = float(i) / float(SAMPLE_RATE)
		var note_slot: int = int(t_s / 0.11)
		if note_slot != prev_note:
			prev_note = note_slot
			f0_note = base_pitch * _rng.randf_range(0.86, 1.18)
			f1_note = f0_note * _rng.randf_range(0.82, 1.42)
		var local_t: float = fmod(t_s, 0.11) / 0.072
		var v: float = 0.0
		if note_slot < note_count and local_t <= 1.0:
			var env: float = sin(local_t * PI) * pow(1.0 - local_t * 0.5, 0.7)
			var vibrato: float = sin(t_s * TAU * 28.0) * 95.0
			var freq: float = lerpf(f0_note, f1_note, local_t) + vibrato
			ph += freq / float(SAMPLE_RATE)
			v = (sin(ph * TAU) * 0.80 + sin(ph * TAU * 2.0) * 0.18) * env * 0.032
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func update_stream_audio(proximity: float, elev: float, bII: float) -> void:
	if _stream_player == null:
		return
	var alt_fade: float = 1.0 - AscentMath.smoothstep_val(bII - 10.0, bII + 12.0, elev)
	var gain: float = clampf(proximity * alt_fade, 0.0, 1.0) * 0.14
	var target_db: float = -80.0 if gain <= 0.002 else linear_to_db(gain)
	_stream_player.volume_db = lerpf(_stream_player.volume_db, target_db, 0.16)


func play_footstep(is_ice: bool, is_snow: bool, speed_ratio: float = 1.0, surface_mat: String = "rock") -> void:
	var is_water: bool = surface_mat == "water"
	var is_grass: bool = surface_mat == "grass"
	var dur: float = 0.135 if is_water else (0.095 if is_snow else (0.082 if is_grass else 0.075))
	var n: int = maxi(128, int(dur * float(SAMPLE_RATE)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)

	var lp: float = 0.0
	var lp_low: float = 0.0
	var smooth_coeff: float = 0.44 if is_water else (0.28 if is_ice else (0.14 if is_snow else (0.16 if is_grass else 0.22)))
	var vol: float = clampf((0.026 if is_water else (0.014 if is_grass else 0.018)) * (0.75 + 0.35 * speed_ratio), 0.01, 0.042)
	var phase: float = 0.0
	var base_thump_hz: float = 110.0 if is_water else (58.0 if is_grass else (68.0 + _rng.randf() * 14.0))

	for i in n:
		var t: float = float(i) / float(n)
		var env_curve: float = sin(t * PI) * pow(1.0 - t, 1.15 if is_water else 1.35)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + smooth_coeff * (white - lp)
		lp_low = lp_low + 0.08 * (lp - lp_low)
		phase += (base_thump_hz * (1.2 - 0.55 * t if is_water else 1.0 - 0.35 * t)) / float(SAMPLE_RATE)
		var sample_val: float = 0.0
		if is_water:
			var splash_hp: float = (lp - lp_low) * 1.45
			var slosh: float = sin(phase * TAU) * 0.28 * (1.0 - t)
			sample_val = (splash_hp * 0.85 + slosh) * env_curve * vol
		elif is_grass:
			var rustle: float = lp * 0.65 + (lp - lp_low) * 0.45
			var soft_thump: float = sin(phase * TAU) * 0.24 * (1.0 - t)
			sample_val = (rustle * 0.68 + soft_thump) * env_curve * vol
		else:
			var crunch: float = lp * (0.85 + 0.35 * sin(t * 28.0 + _rng.randf() * 0.4))
			var thump: float = sin(phase * TAU) * 0.32 * (1.0 - t)
			sample_val = (crunch * 0.72 + thump) * env_curve * vol
		var s: int = clampi(int(sample_val * 32767.0), -32767, 32767)
		pcm.encode_s16(i * 2, s)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm

	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor += 1
	player.stream = wav
	player.play()


func update_wind(elev: float, storm_phase: String, storm_timer: float, storm_strength: float) -> void:
	if _wind_bus_idx == -1:
		return
	var pine_breeze: float = (1.0 - AscentMath.smoothstep_val(65.0, 125.0, elev)) * 0.016
	var base_alt_wind: float = AscentMath.smoothstep_val(95.0, 320.0, elev) * 0.045
	var storm_audio: float = storm_strength * 0.28
	var warn_audio: float = AscentMath.smoothstep_val(10.0, 0.0, storm_timer) * 0.12 if storm_phase == "warning" else 0.0
	var gain: float = pine_breeze + base_alt_wind + storm_audio + warn_audio
	AudioServer.set_bus_volume_db(_wind_bus_idx, linear_to_db(maxf(0.0001, gain)))
	if _bandpass != null:
		var forest_cutoff_lift: float = (1.0 - AscentMath.smoothstep_val(65.0, 125.0, elev)) * 75.0
		_bandpass.cutoff_hz = 160.0 + forest_cutoff_lift + storm_strength * 540.0 + (180.0 if storm_phase == "warning" else 0.0)


func update_car_engine(active: bool, speed_ratio: float, throttle_amt: float, boost_active: bool, thrusting: bool) -> void:
	if _engine_player == null:
		return
	if not active:
		_engine_player.volume_db = -80.0
		return
	var thr: float = clampf(absf(throttle_amt), 0.0, 1.0)
	var spd: float = clampf(speed_ratio, 0.0, 1.35)
	var target_gain: float = 0.11 + thr * 0.11 + spd * 0.09 + (0.07 if boost_active else 0.0)
	_engine_player.volume_db = linear_to_db(clampf(target_gain, 0.01, 0.42))
	var want_pitch: float = 0.86 + spd * 0.88 + thr * 0.28 + (0.30 if boost_active else 0.0) + (0.16 if thrusting else 0.0)
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, clampf(want_pitch, 0.72, 2.40), 0.20)


func play_car_latch(entering: bool) -> void:
	var dur: float = 0.16
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph: float = 0.0
	var lp: float = 0.0
	var f0: float = 190.0 if entering else 150.0
	var f1: float = 340.0 if entering else 105.0
	for i in n:
		var t: float = float(i) / float(n)
		var clunk: float = exp(-t * 36.0)
		var latch2: float = exp(-absf(t - 0.36) * 58.0) * 0.7
		lp = lp + 0.18 * ((_rng.randf() * 2.0 - 1.0) - lp)
		ph += lerpf(f0, f1, t) / float(SAMPLE_RATE)
		var v: float = (sin(ph * TAU) * 0.45 * (clunk + latch2) + lp * clunk * 0.75) * 0.10
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_car_thruster_burst() -> void:
	var dur: float = 0.28
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = minf(t * 28.0, 1.0) * pow(1.0 - t, 1.35)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.42 * (white - lp1)
		lp2 = lp2 + 0.14 * (lp1 - lp2)
		var hiss: float = (lp1 - lp2 * 0.45) * 0.95
		var body_air: float = lp2 * 0.65
		var v: float = (hiss + body_air) * env * 0.10
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_car_land(impact_speed: float) -> void:
	var strength: float = clampf((impact_speed - 3.0) / 14.0, 0.25, 1.0)
	var dur: float = 0.18
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 19.0)
		ph += lerpf(92.0, 38.0, t) / float(SAMPLE_RATE)
		lp = lp + 0.12 * ((_rng.randf() * 2.0 - 1.0) - lp)
		var v: float = (sin(ph * TAU) * 0.75 + lp * 0.85) * env * 0.11 * strength
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_car_spikes(deploying: bool) -> void:
	var dur: float = 0.30 if deploying else 0.32
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph1: float = 0.0
	var ph2: float = 0.0
	var ph3: float = 0.0
	var f0: float = 210.0 if deploying else 360.0
	var f1: float = 68.0 if deploying else 220.0
	for i in n:
		var t: float = float(i) / float(n)
		var slam: float = exp(-absf(t - 0.11) * 34.0) if deploying else (exp(-absf(t - 0.08) * 42.0) * 0.85 + exp(-absf(t - 0.40) * 32.0) * 0.55)
		var ring_env: float = exp(-maxf(0.0, t - 0.08) * 14.0) if deploying else exp(-t * 15.0)
		var hiss: float = exp(-t * 10.0) if deploying else (minf(t * 24.0, 1.0) * exp(-t * 6.0))
		lp = lp + 0.34 * ((_rng.randf() * 2.0 - 1.0) - lp)
		ph1 += lerpf(f0, f1, t) / float(SAMPLE_RATE)
		ph2 += (640.0 if deploying else 470.0) / float(SAMPLE_RATE)
		ph3 += (1180.0 if deploying else 820.0) / float(SAMPLE_RATE)
		var metal: float = sin(ph1 * TAU) * 0.65 * slam + (sin(ph2 * TAU) * 0.42 + sin(ph3 * TAU) * 0.22) * ring_env
		var v: float = (metal + lp * (0.42 * hiss + 0.60 * slam)) * 0.20
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_spike_clank(step_idx: int) -> void:
	# Strong heavy steel-on-steel hydraulic clank at each notched drop (steps 1 -> 2 -> 3)
	var dur: float = 0.145
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph_low: float = 0.0
	var ph_m1: float = 0.0
	var ph_m2: float = 0.0
	var ph_m3: float = 0.0
	var low_f: float = 165.0 - float(step_idx - 1) * 18.0
	var m1_f: float = 470.0 + float(step_idx - 1) * 75.0
	var m2_f: float = 840.0 + float(step_idx - 1) * 110.0
	var m3_f: float = 1410.0 + float(step_idx - 1) * 145.0
	for i in n:
		var t: float = float(i) / float(n)
		var bang_env: float = exp(-t * 42.0)
		var ring_env: float = exp(-t * 17.5)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + 0.40 * (white - lp)
		ph_low += lerpf(low_f * 1.35, low_f * 0.72, minf(t * 4.0, 1.0)) / float(SAMPLE_RATE)
		ph_m1 += m1_f / float(SAMPLE_RATE)
		ph_m2 += m2_f / float(SAMPLE_RATE)
		ph_m3 += m3_f / float(SAMPLE_RATE)
		var thud: float = sin(ph_low * TAU) * 0.75 * bang_env
		var clang: float = (sin(ph_m1 * TAU) * 0.55 + sin(ph_m2 * TAU) * 0.36 + sin(ph_m3 * TAU) * 0.22) * ring_env
		var v: float = tanh((thud + clang + lp * bang_env * 0.75) * 1.45) * 0.18
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_car_ignition() -> void:
	# Relay click -> 4 distinct heavy starter crank chugs -> deep engine catch roar settling into idle
	var dur: float = 1.56
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph_crank: float = 0.0
	var ph_eng: float = 0.0
	var ph_whine: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + 0.18 * (white - lp)
		var v: float = 0.0
		if t < 0.04:
			# Crisp starter solenoid clack
			var sol: float = exp(-t * 140.0)
			v = (sin(t * TAU * 920.0) * 0.55 + white * 0.45) * sol * 0.22
		elif t < 0.58:
			# Distinct starter motor cranking chug-chug-chug-chug
			var ct_c: float = (t - 0.04) / 0.54
			var crank_pulse: float = pow(maxf(0.0, sin(ct_c * TAU * 4.0)), 1.35)
			var crank_env: float = 0.24 + 0.76 * crank_pulse
			ph_crank += lerpf(78.0, 124.0, crank_pulse) / float(SAMPLE_RATE)
			ph_whine += lerpf(320.0, 440.0, crank_pulse) / float(SAMPLE_RATE)
			var chug: float = sin(ph_crank * TAU) * 0.58 + sin(ph_crank * TAU * 2.0) * 0.34 + sin(ph_whine * TAU) * 0.24 + lp * 0.48
			v = tanh(chug * 1.45) * crank_env * 0.22
		else:
			# Big diesel/off-road engine catch & flare down into idle rumble
			var ct: float = (t - 0.58) / 0.42
			var flare_up: float = minf(ct * 3.8, 1.0)
			var settle_dn: float = clampf((ct - 0.24) / 0.76, 0.0, 1.0)
			var rev_freq: float = lerpf(58.0, 134.0, flare_up) - settle_dn * 74.0
			ph_eng += rev_freq / float(SAMPLE_RATE)
			ph_whine += (rev_freq * 3.5) / float(SAMPLE_RATE)
			var fade_out: float = clampf((1.0 - t) * 7.5, 0.0, 1.0)
			var roar: float = sin(ph_eng * TAU) * 0.55 + sin(ph_eng * TAU * 2.0) * 0.40 + sin(ph_eng * TAU * 3.0) * 0.22 + sin(ph_whine * TAU) * 0.16 + lp * 0.52
			v = tanh(roar * 1.6) * fade_out * 0.26
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_headlight_switch(turning_on: bool) -> void:
	var dur: float = 0.14 if turning_on else 0.075
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 52.0)
		if turning_on:
			env += exp(-absf(t - 0.52) * 58.0) * 0.45
		ph += (1180.0 if turning_on else 740.0) / float(SAMPLE_RATE)
		var v: float = (sin(ph * TAU) * 0.55 + (_rng.randf() * 2.0 - 1.0) * 0.45) * env * 0.12
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)
