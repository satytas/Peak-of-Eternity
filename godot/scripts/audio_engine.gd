class_name AscentAudio
extends Node

const SAMPLE_RATE: int = 44100
const WIND_BUS_NAME: String = "AscentWind"
const ENGINE_BUS_NAME: String = "AscentEngine"

var _wind_player: AudioStreamPlayer
var _wind_bus_idx: int = -1
var _bandpass: AudioEffectBandPassFilter
var _engine_bus_idx: int = -1
var _engine_lowpass: AudioEffectLowPassFilter
var _stream_player: AudioStreamPlayer
var _rpm_idle_player: AudioStreamPlayer
var _rpm_low_player: AudioStreamPlayer
var _rpm_mid_player: AudioStreamPlayer
var _rpm_high_player: AudioStreamPlayer
var _mech_growl_player: AudioStreamPlayer
var _strain_lug_player: AudioStreamPlayer
var _cabin_body_player: AudioStreamPlayer
var _tire_roll_player: AudioStreamPlayer
var _boost_sample_player: AudioStreamPlayer
var _boost_jet_player: AudioStreamPlayer
var _coldgas_player: AudioStreamPlayer
var _all_car_players: Array[AudioStreamPlayer] = []
var _boost_vol_smooth: float = 0.0
var _thruster_vol_smooth: float = 0.0
var _cabin_mix_smooth: float = 0.0
var _load_audio_smooth: float = 0.0
var _strain_audio_smooth: float = 0.0
var _turn_audio_smooth: float = 0.0
var _speed_audio_smooth: float = 0.0
var _eng_var_phase: float = 0.0
var _was_boost_active: bool = false
var _boost_ign_cd: float = 0.0
var _throttle_kick_cd: float = 0.0
var _prev_thr_for_kick: float = 0.0
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _rng := RandomNumberGenerator.new()


func _silence_all_car_players() -> void:
	for p in _all_car_players:
		if p != null:
			p.volume_db = -80.0


func _make_wav_loop_from_floats(buf: PackedFloat32Array, crossfade: int = 1024) -> AudioStreamWAV:
	# True click-free seamless loop: crossfade extra tail [loop_n .. n-1] into head [0 .. xf-1] and trim to loop_n!
	var total_n: int = buf.size()
	var xf: int = mini(crossfade, total_n / 5)
	var loop_n: int = total_n - xf if xf > 0 else total_n
	if xf > 0:
		for k in xf:
			var a: float = 0.5 - 0.5 * cos((float(k) / float(xf)) * PI)
			buf[k] = lerpf(buf[loop_n + k], buf[k], a)
	var pcm := PackedByteArray()
	pcm.resize(loop_n * 2)
	for i in loop_n:
		pcm.encode_s16(i * 2, clampi(int(clampf(buf[i], -1.0, 1.0) * 32767.0), -32767, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = loop_n
	return wav


func _highpass_wav_stream(src: AudioStreamWAV, cutoff_hz: float, crossfade: int = 1024, two_pole: bool = true) -> AudioStreamWAV:
	if src == null or src.data.size() < 64:
		return null
	var raw: PackedByteArray = src.data
	var ch: int = 2 if src.stereo else 1
	var total_n: int = raw.size() / (2 * ch)
	if total_n < 256:
		return null
	var rate: float = float(maxi(8000, src.mix_rate))
	var rc: float = 1.0 / (TAU * maxf(18.0, cutoff_hz))
	var dt_s: float = 1.0 / rate
	var alpha: float = rc / (rc + dt_s)
	var buf := PackedFloat32Array()
	buf.resize(total_n)
	var prev_in1: float = 0.0
	var prev_out1: float = 0.0
	var prev_in2: float = 0.0
	var prev_out2: float = 0.0
	# Pre-warm filter state from tail of loop so sample 0 starts in steady state (ZERO loop-seam tick!)
	var pre_n: int = mini(512, total_n)
	for w in pre_n:
		var idx_w: int = total_n - pre_n + w
		var xw: float = float(raw.decode_s16(idx_w * 2 * ch)) / 32767.0
		var y1w: float = alpha * (prev_out1 + xw - prev_in1)
		prev_in1 = xw
		prev_out1 = y1w
		if two_pole:
			var y2w: float = alpha * (prev_out2 + y1w - prev_in2)
			prev_in2 = y1w
			prev_out2 = y2w
	var peak: float = 0.001
	for i in total_n:
		var x: float = float(raw.decode_s16(i * 2 * ch)) / 32767.0
		var y1: float = alpha * (prev_out1 + x - prev_in1)
		prev_in1 = x
		prev_out1 = y1
		var out_v: float = y1
		if two_pole:
			var y2: float = alpha * (prev_out2 + y1 - prev_in2)
			prev_in2 = y1
			prev_out2 = y2
			out_v = y2
		buf[i] = out_v
		peak = maxf(peak, absf(out_v))
	var norm_g: float = minf(0.84 / peak, 2.2)
	for i in total_n:
		buf[i] *= norm_g
	var xf: int = mini(crossfade, total_n / 6)
	var loop_n: int = total_n - xf
	for k in xf:
		var a: float = 0.5 - 0.5 * cos((float(k) / float(xf)) * PI)
		buf[k] = lerpf(buf[loop_n + k], buf[k], a)
	var pcm := PackedByteArray()
	pcm.resize(loop_n * 2)
	for i in loop_n:
		pcm.encode_s16(i * 2, clampi(int(clampf(buf[i], -1.0, 1.0) * 32767.0), -32767, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = src.mix_rate
	wav.stereo = false
	wav.data = pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = loop_n
	return wav


func _create_car_loop_player(stream: AudioStream, bus_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = bus_name
	p.volume_db = -80.0
	add_child(p)
	if stream != null:
		p.play()
	_all_car_players.append(p)
	return p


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

	# 3-second true-seamless brown-noise wind buffer (zero loop seam tick!)
	var wind_xf: int = 2048
	var wind_total: int = SAMPLE_RATE * 3 + wind_xf
	var wind_f := PackedFloat32Array()
	wind_f.resize(wind_total)
	var last_out: float = 0.0
	for i in wind_total:
		var white: float = _rng.randf() * 2.0 - 1.0
		last_out = (last_out + 0.03 * white) / 1.03
		wind_f[i] = clampf(last_out * 2.8, -0.95, 0.95)
	var wind_stream: AudioStreamWAV = _make_wav_loop_from_floats(wind_f, wind_xf)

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

	_engine_bus_idx = AudioServer.get_bus_index(ENGINE_BUS_NAME)
	if _engine_bus_idx == -1:
		_engine_bus_idx = AudioServer.bus_count
		AudioServer.add_bus(_engine_bus_idx)
		AudioServer.set_bus_name(_engine_bus_idx, ENGINE_BUS_NAME)
		AudioServer.set_bus_send(_engine_bus_idx, "Master")

		_engine_lowpass = AudioEffectLowPassFilter.new()
		_engine_lowpass.cutoff_hz = 3800.0
		_engine_lowpass.resonance = 0.45
		AudioServer.add_bus_effect(_engine_bus_idx, _engine_lowpass)
	else:
		if AudioServer.get_bus_effect_count(_engine_bus_idx) > 0:
			_engine_lowpass = AudioServer.get_bus_effect(_engine_bus_idx, 0) as AudioEffectLowPassFilter

	# High-pass the recorded booster rush sample above 220Hz: crisp jet punch with ZERO weird sub-bass mud!
	var bank_boost_raw: AudioStreamWAV = EngineAudioBank.get_boost_stream()
	var bank_boost_crisp: AudioStreamWAV = _highpass_wav_stream(bank_boost_raw, 220.0, 1536, true)
	# Original recorded cabin resonance: gentle 1-pole >42Hz + seamless crossfade (deep warm body, ZERO loop ticking or sealed train boom!)
	var bank_cabin_raw: AudioStreamWAV = EngineAudioBank.get_cabin_stream()
	var bank_cabin_matched: AudioStreamWAV = _highpass_wav_stream(bank_cabin_raw, 42.0, 1536, false)

	# Restore the original 4-band real recorded EngineAudioBank diesel loops, smoothed with pre-warmed seamless loop crossfading (ZERO ticking!)
	# Gentle 1-pole >30Hz preserves full deep diesel rumble while keeping sub-bass clean and balanced!
	var bank_idle: AudioStreamWAV = _highpass_wav_stream(EngineAudioBank.get_rpm_idle_stream(), 30.0, 1400, false)
	var bank_low: AudioStreamWAV = _highpass_wav_stream(EngineAudioBank.get_rpm_low_stream(), 30.0, 1200, false)
	var bank_mid: AudioStreamWAV = _highpass_wav_stream(EngineAudioBank.get_rpm_mid_stream(), 32.0, 1100, false)
	var bank_high: AudioStreamWAV = _highpass_wav_stream(EngineAudioBank.get_rpm_high_stream(), 34.0, 1100, false)

	var xf_eng: int = 2048

	_rpm_idle_player = _create_car_loop_player(bank_idle, ENGINE_BUS_NAME)
	_rpm_low_player = _create_car_loop_player(bank_low, ENGINE_BUS_NAME)
	_rpm_mid_player = _create_car_loop_player(bank_mid, ENGINE_BUS_NAME)
	_rpm_high_player = _create_car_loop_player(bank_high, ENGINE_BUS_NAME)

	# Layer 5: Mechanical 4-Speed Gearbox & Transfer-Case Mesh (pitches through speed gears 1->2->3->4!)
	var gb_n: int = SAMPLE_RATE + xf_eng
	var gb_f := PackedFloat32Array()
	gb_f.resize(gb_n)
	var gb_lp1: float = 0.0
	var gb_lp2: float = 0.0
	for i in gb_n:
		var t_g: float = float(i) / float(SAMPLE_RATE)
		var mesh: float = (
			sin(t_g * TAU * 150.0) * 0.28
			+ sin(t_g * TAU * 300.0 + 0.45) * 0.28
			+ sin(t_g * TAU * 450.0 + 1.10) * 0.16
			+ sin(t_g * TAU * 600.0 + 0.20) * 0.08
		) * (0.86 + 0.14 * sin(t_g * TAU * 20.0))
		var w_g: float = _rng.randf() * 2.0 - 1.0
		gb_lp1 = gb_lp1 + 0.20 * (w_g - gb_lp1)
		gb_lp2 = gb_lp2 + 0.055 * (gb_lp1 - gb_lp2)
		gb_f[i] = clampf(tanh((mesh * 0.58 + (gb_lp1 - gb_lp2 * 0.84) * 0.58) * 1.12) * 0.50, -0.95, 0.95)
	_mech_growl_player = _create_car_loop_player(_make_wav_loop_from_floats(gb_f, xf_eng), ENGINE_BUS_NAME)

	# Layer 6: Steep Hill Heavy-Torque Climbing Grunt (48-340Hz — earth-shaking deep diesel lug!)
	var lug_n: int = SAMPLE_RATE + xf_eng
	var lug_f := PackedFloat32Array()
	lug_f.resize(lug_n)
	var lug_lp1: float = 0.0
	var lug_lp2: float = 0.0
	var lug_hp_x: float = 0.0
	var lug_hp_y: float = 0.0
	for i in lug_n:
		var tl: float = float(i) / float(SAMPLE_RATE)
		var throb: float = 0.76 + 0.24 * sin(tl * TAU * 10.0)
		var torque_body: float = (
			sin(tl * TAU * 48.0) * 0.56
			+ sin(tl * TAU * 96.0 + 0.35) * 0.48
			+ sin(tl * TAU * 144.0 + 0.80) * 0.30
			+ sin(tl * TAU * 192.0 + 0.20) * 0.16
		) * throb
		var wl: float = _rng.randf() * 2.0 - 1.0
		lug_lp1 = lug_lp1 + 0.12 * (wl - lug_lp1)
		lug_lp2 = lug_lp2 + 0.034 * (lug_lp1 - lug_lp2)
		var raw_l: float = tanh((torque_body * 0.80 + (lug_lp1 - lug_lp2 * 0.72) * 0.50) * 1.24)
		lug_hp_y = 0.9958 * (lug_hp_y + raw_l - lug_hp_x)
		lug_hp_x = raw_l
		lug_f[i] = clampf(lug_hp_y * 0.58, -0.95, 0.95)
	_strain_lug_player = _create_car_loop_player(_make_wav_loop_from_floats(lug_f, xf_eng), ENGINE_BUS_NAME)

	# Layer 7: Restored Warm Cabin & Chassis Hum routed through ENGINE_BUS_NAME so it matches outside pitch, load & EQ!
	_cabin_body_player = _create_car_loop_player(bank_cabin_matched, ENGINE_BUS_NAME) if bank_cabin_matched != null else null

	# Layer 8: Soft Low-Frequency Off-Road Tire Tread Roll (warm muted rubber rumble routed through engine bus — ZERO harsh hiss!)
	var tire_n: int = int(1.5 * float(SAMPLE_RATE)) + xf_eng
	var tire_f := PackedFloat32Array()
	tire_f.resize(tire_n)
	var tr_lp1: float = 0.0
	var tr_lp2: float = 0.0
	for i in tire_n:
		var tt: float = float(i) / float(SAMPLE_RATE)
		var wt: float = _rng.randf() * 2.0 - 1.0
		tr_lp1 = tr_lp1 + 0.095 * (wt - tr_lp1)
		tr_lp2 = tr_lp2 + 0.022 * (tr_lp1 - tr_lp2)
		var tread_mod: float = 0.90 + 0.10 * sin(tt * TAU * 14.0)
		tire_f[i] = clampf((tr_lp1 - tr_lp2 * 0.72) * tread_mod * 0.56, -0.95, 0.95)
	_tire_roll_player = _create_car_loop_player(_make_wav_loop_from_floats(tire_f, xf_eng), ENGINE_BUS_NAME)

	# Layer 9-10: Balanced Aerodynamic Jet/Rocket Booster (high-passed >210Hz — rich fuller punch, ZERO weird muddy sub-bass!)
	var jet_n: int = int(1.5 * float(SAMPLE_RATE)) + xf_eng
	var jet_f := PackedFloat32Array()
	jet_f.resize(jet_n)
	var j_lp1: float = 0.0
	var j_lp2: float = 0.0
	var j_hp_x: float = 0.0
	var j_hp_y: float = 0.0
	for i in jet_n:
		var tj: float = float(i) / float(SAMPLE_RATE)
		var wj: float = _rng.randf() * 2.0 - 1.0
		j_lp1 = j_lp1 + 0.38 * (wj - j_lp1)
		j_lp2 = j_lp2 + 0.085 * (j_lp1 - j_lp2)
		var rush: float = (j_lp1 - j_lp2 * 0.86) * (0.90 + 0.10 * sin(tj * TAU * 16.0))
		var turbine: float = sin(tj * TAU * 560.0) * 0.060 + sin(tj * TAU * 840.0 + 0.4) * 0.036 + sin(tj * TAU * 1260.0 + 0.9) * 0.018
		var raw_j: float = tanh((rush * 1.25 + turbine) * 1.10)
		j_hp_y = 0.971 * (j_hp_y + raw_j - j_hp_x)
		j_hp_x = raw_j
		jet_f[i] = clampf(j_hp_y * 0.62, -0.95, 0.95)
	var jet_stream: AudioStreamWAV = _make_wav_loop_from_floats(jet_f, xf_eng)
	_boost_sample_player = _create_car_loop_player(bank_boost_crisp if bank_boost_crisp != null else jet_stream, "Master")
	_boost_jet_player = _create_car_loop_player(jet_stream, "Master")

	# Pressurized cold-gas lift thruster loop (Spacebar) — crisp airy vent hiss
	var cg_n: int = int(1.5 * float(SAMPLE_RATE)) + xf_eng
	var cg_f := PackedFloat32Array()
	cg_f.resize(cg_n)
	var cg_lp1: float = 0.0
	var cg_lp2: float = 0.0
	for i in cg_n:
		var t_cg: float = float(i) / float(SAMPLE_RATE)
		var w_cg: float = _rng.randf() * 2.0 - 1.0
		cg_lp1 = cg_lp1 + 0.34 * (w_cg - cg_lp1)
		cg_lp2 = cg_lp2 + 0.085 * (cg_lp1 - cg_lp2)
		var body_cg: float = (cg_lp1 - cg_lp2 * 0.84) * 0.95 + sin(t_cg * TAU * 320.0) * 0.035
		cg_f[i] = clampf(body_cg * 0.50, -0.95, 0.95)
	_coldgas_player = _create_car_loop_player(_make_wav_loop_from_floats(cg_f, xf_eng), "Master")

	# 2.4-second true-seamless bubbling mountain brook / river stream PCM loop
	var brook_xf: int = 2048
	var brook_total: int = int(2.4 * float(SAMPLE_RATE)) + brook_xf
	var brook_f := PackedFloat32Array()
	brook_f.resize(brook_total)
	var b_lp1: float = 0.0
	var b_lp2: float = 0.0
	for i in brook_total:
		var t_s: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf() * 2.0 - 1.0
		b_lp1 = b_lp1 + 0.16 * (white - b_lp1)
		b_lp2 = b_lp2 + 0.045 * (b_lp1 - b_lp2)
		var rush: float = (b_lp1 - b_lp2 * 0.65) * (0.80 + 0.22 * sin(t_s * TAU / 2.4 * 2.0))
		brook_f[i] = rush * 0.42
	for _bi in 26:
		var start_idx: int = _rng.randi_range(0, brook_total - 1)
		var b_dur: int = _rng.randi_range(900, 2600)
		var bf0: float = _rng.randf_range(420.0, 980.0)
		var bf1: float = bf0 * _rng.randf_range(1.25, 1.65)
		var b_ph: float = 0.0
		for k in b_dur:
			var kt: float = float(k) / float(b_dur)
			var b_env: float = sin(kt * PI) * exp(-kt * 2.5)
			b_ph += lerpf(bf0, bf1, kt) / float(SAMPLE_RATE)
			var idx_w: int = (start_idx + k) % brook_total
			brook_f[idx_w] += sin(b_ph * TAU) * b_env * 0.14
	var brook_stream: AudioStreamWAV = _make_wav_loop_from_floats(brook_f, brook_xf)

	_stream_player = AudioStreamPlayer.new()
	_stream_player.stream = brook_stream
	_stream_player.bus = "Master"
	_stream_player.volume_db = -80.0
	add_child(_stream_player)
	_stream_player.play()


func _load_wav_loop(path: String) -> AudioStreamWAV:
	if FileAccess.file_exists(path):
		var raw: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if raw.size() >= 44 and raw.slice(0, 4).get_string_from_ascii() == "RIFF":
			var channels: int = 1
			var mix_rate: int = SAMPLE_RATE
			var bits: int = 16
			var pos: int = 12
			var pcm := PackedByteArray()
			while pos + 8 <= raw.size():
				var cid: String = raw.slice(pos, pos + 4).get_string_from_ascii()
				var csize: int = raw.decode_u32(pos + 4)
				pos += 8
				if cid == "fmt " and pos + 16 <= raw.size():
					channels = raw.decode_u16(pos + 2)
					mix_rate = raw.decode_u32(pos + 4)
					bits = raw.decode_u16(pos + 14)
				elif cid == "data" and pos + csize <= raw.size():
					pcm = raw.slice(pos, pos + csize)
					break
				pos += csize + (csize & 1)
			if not pcm.is_empty() and bits == 16:
				var wav := AudioStreamWAV.new()
				wav.format = AudioStreamWAV.FORMAT_16_BITS
				wav.mix_rate = mix_rate
				wav.stereo = (channels >= 2)
				wav.data = pcm
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = pcm.size() / (2 * maxi(1, channels))
				return wav
	if ResourceLoader.exists(path):
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is AudioStreamWAV:
			var dup: AudioStreamWAV = (loaded as AudioStreamWAV).duplicate()
			dup.loop_mode = AudioStreamWAV.LOOP_FORWARD
			return dup
	return null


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


func update_car_engine(
	active: bool,
	engine_rpm_norm: float,
	throttle_amt: float,
	boost_active: bool,
	thrusting: bool,
	load_factor: float = 0.0,
	in_cabin: bool = false,
	redline_amt: float = 0.0,
	boost_burn: float = -1.0,
	thruster_burn: float = -1.0,
	climb_strain: float = 0.0,
	steer_amt: float = 0.0,
	speed_mps: float = 0.0
) -> void:
	if not active:
		_silence_all_car_players()
		_boost_vol_smooth = 0.0
		_thruster_vol_smooth = 0.0
		_cabin_mix_smooth = 0.0
		_load_audio_smooth = 0.0
		_strain_audio_smooth = 0.0
		_turn_audio_smooth = 0.0
		_speed_audio_smooth = 0.0
		_was_boost_active = false
		_prev_thr_for_kick = 0.0
		return

	var rpm_n: float = clampf(engine_rpm_norm, 0.0, 1.0)
	var thr: float = clampf(absf(throttle_amt), 0.0, 1.0)
	var ld: float = clampf(load_factor, 0.0, 1.0)
	var st_in: float = clampf(climb_strain, 0.0, 1.0)
	var spd_n: float = clampf(speed_mps / 24.0, 0.0, 1.25)
	var turn_raw: float = clampf(absf(steer_amt) * clampf(speed_mps / 7.5, 0.0, 1.0), 0.0, 1.0)
	var hi_spd_s: float = clampf((redline_amt - 0.80) / 0.25, 0.0, 1.0)
	var coast_overrun: float = clampf((rpm_n - 0.30) / 0.48, 0.0, 1.0) * (1.0 - clampf(thr * 4.0, 0.0, 1.0))

	var target_on_load: float = clampf(thr * 0.70 + ld * 0.48 + st_in * 0.40 + turn_raw * 0.05, 0.0, 1.0)
	_load_audio_smooth = lerpf(_load_audio_smooth, target_on_load, 0.15)
	_strain_audio_smooth = lerpf(_strain_audio_smooth, st_in, 0.12)
	_turn_audio_smooth = lerpf(_turn_audio_smooth, turn_raw, 0.06)
	_speed_audio_smooth = lerpf(_speed_audio_smooth, clampf(spd_n, 0.0, 1.0), 0.14)
	_cabin_mix_smooth = lerpf(_cabin_mix_smooth, 1.0 if in_cabin else 0.0, 0.14)
	_boost_ign_cd = maxf(0.0, _boost_ign_cd - 0.016)
	_throttle_kick_cd = maxf(0.0, _throttle_kick_cd - 0.016)

	var b_lvl: float = clampf(boost_burn, 0.0, 1.0) if boost_burn >= 0.0 else (1.0 if boost_active else 0.0)
	var t_lvl: float = clampf(thruster_burn, 0.0, 1.0) if thruster_burn >= 0.0 else (1.0 if thrusting else 0.0)
	_boost_vol_smooth = lerpf(_boost_vol_smooth, b_lvl, 0.20 if b_lvl > _boost_vol_smooth else 0.12)
	_thruster_vol_smooth = lerpf(_thruster_vol_smooth, t_lvl, 0.20 if t_lvl > _thruster_vol_smooth else 0.12)

	if boost_active and not _was_boost_active and _boost_ign_cd <= 0.0:
		play_boost_ignition(in_cabin)
		_boost_ign_cd = 0.65
	_was_boost_active = boost_active

	# Punchy mechanical throttle-valve / turbo-bark kick when stepping onto the gas (inspired by thruster ignition!)
	if thr > 0.62 and _prev_thr_for_kick < 0.25 and _throttle_kick_cd <= 0.0 and not boost_active:
		play_throttle_kick(clampf(0.55 + ld * 0.35 + (0.18 if speed_mps < 6.0 else 0.0), 0.50, 1.0), in_cabin)
		_throttle_kick_cd = 0.72
	_prev_thr_for_kick = lerpf(_prev_thr_for_kick, thr, 0.28)

	_eng_var_phase += 0.044 + rpm_n * 0.056
	var idle_lope: float = 1.0 + sin(_eng_var_phase * 0.62) * 0.009 * (1.0 - rpm_n * 0.65)
	var overrun_burble: float = 1.0 - coast_overrun * 0.018 * (0.5 + 0.5 * sin(_eng_var_phase * 3.0))
	var strain_sag: float = 1.0 - _strain_audio_smooth * 0.075 - _turn_audio_smooth * 0.010
	var micro_pitch: float = idle_lope * overrun_burble * strain_sag

	# Simulated 4-speed expedition truck gear sawtooth for distinct audible speed progression
	var spd_g: float = clampf(speed_mps / 25.0, 0.0, 1.0)
	var gear_frac: float = fmod(spd_g * 3.4, 1.0)
	var gear_pitch_wave: float = lerpf(0.76, 1.24, gear_frac) * lerpf(0.92, 1.18, spd_g)

	# 4-Band Original Recorded EngineAudioBank Crossfade (Idle -> Low Torque -> Mid Cruise -> High Surge)
	var drive_n: float = clampf(rpm_n * 0.66 + _speed_audio_smooth * 0.34, 0.0, 1.0)
	var w_idle: float = clampf(1.0 - (drive_n - 0.06) / 0.28, 0.0, 1.0)
	var w_low: float = clampf((drive_n - 0.04) / 0.20, 0.0, 1.0) * clampf(1.0 - (drive_n - 0.36) / 0.28, 0.0, 1.0)
	var w_mid: float = clampf((drive_n - 0.26) / 0.24, 0.0, 1.0) * clampf(1.0 - (drive_n - 0.64) / 0.28, 0.0, 1.0)
	var w_high: float = clampf((drive_n - 0.56) / 0.28, 0.0, 1.0)
	var w_sum: float = maxf(0.001, w_idle + w_low + w_mid + w_high)
	w_idle /= w_sum
	w_low /= w_sum
	w_mid /= w_sum
	w_high /= w_sum

	# Inside cab keeps 74% of exterior real engine clarity while blending the balanced deep cabin hum (never sealed like a train!)
	var cab_presence: float = lerpf(1.0, 0.74, _cabin_mix_smooth)
	var base_eng_gain: float = (0.18 + drive_n * 0.08 + _load_audio_smooth * 0.09) * cab_presence

	if _rpm_idle_player != null:
		if not _rpm_idle_player.playing:
			_rpm_idle_player.play()
		var g_id: float = base_eng_gain * w_idle * 1.04
		_rpm_idle_player.volume_db = -80.0 if g_id <= 0.002 else linear_to_db(clampf(g_id, 0.002, 0.40))
		_rpm_idle_player.pitch_scale = lerpf(_rpm_idle_player.pitch_scale, clampf((0.80 + rpm_n * 0.38) * micro_pitch, 0.72, 1.18), 0.16)

	if _rpm_low_player != null:
		if not _rpm_low_player.playing:
			_rpm_low_player.play()
		var g_lo: float = base_eng_gain * w_low * (1.06 + _load_audio_smooth * 0.14)
		_rpm_low_player.volume_db = -80.0 if g_lo <= 0.002 else linear_to_db(clampf(g_lo, 0.002, 0.40))
		var p_lo: float = clampf((0.76 + rpm_n * 0.44 + _speed_audio_smooth * 0.10) * micro_pitch, 0.70, 1.26)
		_rpm_low_player.pitch_scale = lerpf(_rpm_low_player.pitch_scale, p_lo, 0.16)

	if _rpm_mid_player != null:
		if not _rpm_mid_player.playing:
			_rpm_mid_player.play()
		var g_mi: float = base_eng_gain * w_mid * (1.08 + _load_audio_smooth * 0.16)
		_rpm_mid_player.volume_db = -80.0 if g_mi <= 0.002 else linear_to_db(clampf(g_mi, 0.002, 0.42))
		var p_mi: float = clampf((0.74 + drive_n * 0.50) * micro_pitch, 0.68, 1.34)
		_rpm_mid_player.pitch_scale = lerpf(_rpm_mid_player.pitch_scale, p_mi, 0.16)

	if _rpm_high_player != null:
		if not _rpm_high_player.playing:
			_rpm_high_player.play()
		var g_hi: float = base_eng_gain * w_high * (1.12 + hi_spd_s * 0.18)
		_rpm_high_player.volume_db = -80.0 if g_hi <= 0.002 else linear_to_db(clampf(g_hi, 0.002, 0.44))
		var p_hi: float = clampf((0.74 + drive_n * 0.56 + hi_spd_s * 0.10) * micro_pitch, 0.70, 1.42)
		_rpm_high_player.pitch_scale = lerpf(_rpm_high_player.pitch_scale, p_hi, 0.16)

	# Layer 5: Subtle 4-Speed Gearbox & Transfer-Case Mechanical Presence underneath the real engine loops
	if _mech_growl_player != null:
		if not _mech_growl_player.playing:
			_mech_growl_player.play()
		var g_gb: float = (0.022 + _speed_audio_smooth * 0.046 + _load_audio_smooth * 0.032) * cab_presence
		_mech_growl_player.volume_db = -80.0 if g_gb <= 0.003 else linear_to_db(clampf(g_gb, 0.003, 0.16))
		var p_gb: float = clampf(gear_pitch_wave * 0.90 * micro_pitch, 0.64, 1.40)
		_mech_growl_player.pitch_scale = lerpf(_mech_growl_player.pitch_scale, p_gb, 0.14)

	# Layer 6: Steep Hill Heavy-Torque Climbing Grunt (blends naturally under real engine when climbing hard!)
	if _strain_lug_player != null:
		if not _strain_lug_player.playing:
			_strain_lug_player.play()
		var g_lug: float = _strain_audio_smooth * (0.12 + thr * 0.06) * cab_presence
		_strain_lug_player.volume_db = -80.0 if g_lug <= 0.003 else linear_to_db(clampf(g_lug, 0.003, 0.22))
		var p_lug: float = clampf(0.76 + rpm_n * 0.24 - _strain_audio_smooth * 0.06, 0.68, 1.10)
		_strain_lug_player.pitch_scale = lerpf(_strain_lug_player.pitch_scale, p_lug, 0.14)

	# Layer 7: Original Recorded Cabin & Chassis Resonance (balanced deep warmth — subtle outside, cozy inside, pitch-locked!)
	if _cabin_body_player != null:
		if not _cabin_body_player.playing:
			_cabin_body_player.play()
		var hum_ext: float = 0.036 + drive_n * 0.018 + _load_audio_smooth * 0.016
		var hum_cab: float = 0.088 + drive_n * 0.036 + _load_audio_smooth * 0.030
		var g_hum: float = lerpf(hum_ext, hum_cab, _cabin_mix_smooth)
		_cabin_body_player.volume_db = -80.0 if g_hum <= 0.002 else linear_to_db(clampf(g_hum, 0.002, 0.22))
		var p_hum: float = clampf((0.72 + rpm_n * 0.40 + _speed_audio_smooth * 0.12) * micro_pitch, 0.66, 1.32)
		_cabin_body_player.pitch_scale = lerpf(_cabin_body_player.pitch_scale, p_hum, 0.16)

	# Layer 8: Gentle Speed-Proportional Off-Road Tire Tread Roll (smooth and subtle — NO harsh left/right steering hiss!)
	if _tire_roll_player != null:
		if not _tire_roll_player.playing:
			_tire_roll_player.play()
		var roll_g: float = (_speed_audio_smooth * 0.036) * lerpf(1.0, 0.65, _cabin_mix_smooth)
		_tire_roll_player.volume_db = -80.0 if roll_g <= 0.003 else linear_to_db(clampf(roll_g, 0.003, 0.10))
		var p_roll: float = clampf(0.76 + _speed_audio_smooth * 0.42, 0.72, 1.28)
		_tire_roll_player.pitch_scale = lerpf(_tire_roll_player.pitch_scale, p_roll, 0.12)

	# Balanced Deep Dynamic Low-Pass Filter (rich deep real engine outside; warm matched cabin interior without train-seal!)
	if _engine_lowpass != null:
		var cut_ext: float = lerpf(1850.0, 3950.0, _load_audio_smooth) + _speed_audio_smooth * 580.0 - coast_overrun * 180.0
		var cut_cab: float = lerpf(1080.0, 2320.0, _load_audio_smooth) + _speed_audio_smooth * 380.0
		var want_cut_s: float = clampf(lerpf(cut_ext, cut_cab, _cabin_mix_smooth), 1000.0, 4600.0)
		_engine_lowpass.cutoff_hz = lerpf(_engine_lowpass.cutoff_hz, want_cut_s, 0.16)

	# Layer 9-10: Crisp Aerodynamic Jet/Afterburner Booster (high-passed crackle + bright turbine rush, ZERO deep bass!)
	if _boost_sample_player != null:
		if not _boost_sample_player.playing:
			_boost_sample_player.play()
		var bg_s: float = _boost_vol_smooth * lerpf(0.18, 0.12, _cabin_mix_smooth)
		_boost_sample_player.volume_db = -80.0 if bg_s <= 0.002 else linear_to_db(clampf(bg_s, 0.002, 0.22))
		var p_bs: float = clampf(1.08 + _boost_vol_smooth * 0.24 + _speed_audio_smooth * 0.18, 1.02, 1.56)
		_boost_sample_player.pitch_scale = lerpf(_boost_sample_player.pitch_scale, p_bs, 0.16)

	if _boost_jet_player != null:
		if not _boost_jet_player.playing:
			_boost_jet_player.play()
		var bg_j: float = _boost_vol_smooth * lerpf(0.19, 0.13, _cabin_mix_smooth)
		_boost_jet_player.volume_db = -80.0 if bg_j <= 0.002 else linear_to_db(clampf(bg_j, 0.002, 0.24))
		var p_bj: float = clampf(1.02 + _boost_vol_smooth * 0.34 + _speed_audio_smooth * 0.20, 0.96, 1.62)
		_boost_jet_player.pitch_scale = lerpf(_boost_jet_player.pitch_scale, p_bj, 0.15)

	# Cold-Gas Lift Thruster (Spacebar)
	if _coldgas_player != null:
		if not _coldgas_player.playing:
			_coldgas_player.play()
		var tg: float = _thruster_vol_smooth * lerpf(0.16, 0.11, _cabin_mix_smooth)
		_coldgas_player.volume_db = -80.0 if tg <= 0.002 else linear_to_db(clampf(tg, 0.002, 0.22))
		_coldgas_player.pitch_scale = lerpf(_coldgas_player.pitch_scale, 1.12 + _thruster_vol_smooth * 0.24, 0.14)


func play_throttle_kick(intensity: float = 0.70, in_cabin: bool = false) -> void:
	# Crisp mechanical intake-valve snap + turbo-ignition bark whoosh when stepping hard onto the gas!
	var dur: float = 0.24
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var ph_v: float = 0.0
	var ph_b: float = 0.0
	var ph_t: float = 0.0
	var vol_k: float = clampf(intensity, 0.35, 1.0) * (0.14 if in_cabin else 0.18)
	for i in n:
		var t: float = float(i) / float(n)
		var w: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.30 * (w - lp1)
		lp2 = lp2 + 0.075 * (lp1 - lp2)
		var bp_air: float = lp1 - lp2 * 0.84
		# Crisp fuel-valve snap
		var click_env: float = exp(-t * 34.0)
		ph_v += lerpf(320.0, 145.0, minf(t * 10.0, 1.0)) / float(SAMPLE_RATE)
		var valve: float = sin(ph_v * TAU) * 0.45 * click_env
		# Mid-range ignition exhaust bark + pressurized turbo air flare (ZERO sub-bass mud!)
		var punch_env: float = minf(t * 24.0, 1.0) * exp(-t * 8.5)
		ph_b += lerpf(195.0, 118.0, minf(t * 3.5, 1.0)) / float(SAMPLE_RATE)
		ph_t += lerpf(540.0, 960.0, t) / float(SAMPLE_RATE)
		var intake: float = (sin(ph_b * TAU) * 0.42 + sin(ph_b * TAU * 2.0) * 0.22 + bp_air * 1.45 + sin(ph_t * TAU) * 0.14) * punch_env
		var v: float = tanh((valve + intake) * 1.20) * vol_k
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_boost_ignition(in_cabin: bool = false) -> void:
	# Bright, crisp, snappy afterburner light-off: metallic igniter click + airy pressurized jet flare + rising turbine spool (ZERO deep bass boom!)
	var dur: float = 0.32
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var ph_valve: float = 0.0
	var ph_flare: float = 0.0
	var ph_jet: float = 0.0
	var vol_s: float = 0.16 if in_cabin else 0.22
	for i in n:
		var t: float = float(i) / float(n)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.38 * (white - lp1)
		lp2 = lp2 + 0.095 * (lp1 - lp2)
		var bp_whoosh: float = lp1 - lp2 * 0.88
		# Stage 1: Crisp metallic igniter / fuel-valve snap
		var valve_env: float = exp(-t * 42.0)
		ph_valve += lerpf(420.0, 185.0, minf(t * 14.0, 1.0)) / float(SAMPLE_RATE)
		var valve_thunk: float = sin(ph_valve * TAU) * 0.48 * valve_env
		# Stage 2: Clean airy mid-high ignition flare (no weird deep sub-bass!)
		var boom_t: float = maxf(0.0, t - 0.012)
		var boom_env: float = minf(boom_t * 26.0, 1.0) * exp(-boom_t * 9.0)
		ph_flare += lerpf(260.0, 155.0, minf(boom_t * 4.5, 1.0)) / float(SAMPLE_RATE)
		var chamber_flare: float = (sin(ph_flare * TAU) * 0.36 + bp_whoosh * 1.65) * boom_env
		# Stage 3: Rising crisp supersonic turbine spool handoff
		var jet_env: float = clampf((t - 0.025) * 8.5, 0.0, 1.0) * pow(1.0 - t, 0.65)
		ph_jet += lerpf(440.0, 880.0, t) / float(SAMPLE_RATE)
		var jet_spool: float = (bp_whoosh * 1.40 + sin(ph_jet * TAU) * 0.15) * jet_env
		var v: float = tanh((valve_thunk + chamber_flare + jet_spool) * 1.18) * vol_s
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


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
	var strength: float = clampf((impact_speed - 2.6) / 13.0, 0.28, 1.0)
	var dur: float = 0.30
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph_sub: float = 0.0
	var ph_body: float = 0.0
	var ph_spr: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var sub_env: float = exp(-t * 11.5)
		var clunk_env: float = exp(-t * 24.0)
		var creak_env: float = exp(-absf(t - 0.32) * 14.0) * 0.45
		ph_sub += lerpf(64.0, 28.0, minf(t * 2.5, 1.0)) / float(SAMPLE_RATE)
		ph_body += lerpf(135.0, 58.0, t) / float(SAMPLE_RATE)
		ph_spr += lerpf(210.0, 140.0, t) / float(SAMPLE_RATE)
		lp = lp + 0.10 * ((_rng.randf() * 2.0 - 1.0) - lp)
		var thump: float = sin(ph_sub * TAU) * 0.88 * sub_env + sin(ph_body * TAU) * 0.42 * clunk_env
		var spring_settle: float = sin(ph_spr * TAU) * 0.18 * creak_env
		var v: float = tanh((thump + lp * 0.90 * sub_env + spring_settle) * 1.45) * 0.165 * strength
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_air_brake_hiss(intensity: float = 0.75) -> void:
	# Authentic heavy truck pneumatic air-brake discharge psst when stopping from speed
	var str_v: float = clampf(intensity, 0.30, 1.0)
	var dur: float = 0.34
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var ph_v: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var valve_pop: float = exp(-t * 55.0)
		var hiss_env: float = minf(t * 42.0, 1.0) * pow(1.0 - t, 1.85)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp1 = lp1 + 0.52 * (white - lp1)
		lp2 = lp2 + 0.18 * (lp1 - lp2)
		var band_hiss: float = (lp1 - lp2 * 0.75) * 1.15
		ph_v += 280.0 / float(SAMPLE_RATE)
		var v: float = (band_hiss * hiss_env * 0.85 + sin(ph_v * TAU) * 0.35 * valve_pop) * 0.115 * str_v
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_suspension_thud(intensity: float = 0.6) -> void:
	# Heavy chassis/suspension thud & subtle frame creak over big rocks and terrain jolts
	var str_v: float = clampf(intensity, 0.25, 1.0)
	var dur: float = 0.19
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph_lo: float = 0.0
	var ph_cr: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 21.0)
		var creak_e: float = sin(minf(t * 2.0, 1.0) * PI) * exp(-t * 8.5)
		ph_lo += lerpf(78.0, 36.0, t) / float(SAMPLE_RATE)
		ph_cr += lerpf(168.0, 118.0, t) / float(SAMPLE_RATE)
		lp = lp + 0.11 * ((_rng.randf() * 2.0 - 1.0) - lp)
		var v: float = tanh((sin(ph_lo * TAU) * 0.72 * env + lp * 0.65 * env + sin(ph_cr * TAU) * 0.16 * creak_e) * 1.35) * 0.105 * str_v
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_strain_clank(intensity: float = 0.65) -> void:
	# Heavy mechanical drivetrain clank, axle groan & chassis stress creak under steep climb effort
	var str_v: float = clampf(intensity, 0.25, 1.0)
	var dur: float = _rng.randf_range(0.20, 0.30)
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var lp: float = 0.0
	var ph_a: float = 0.0
	var ph_b: float = 0.0
	var ph_c: float = 0.0
	var f_a: float = _rng.randf_range(165.0, 235.0)
	var f_b: float = _rng.randf_range(390.0, 560.0)
	var f_c: float = _rng.randf_range(76.0, 108.0)
	var has_double: bool = _rng.randf() < 0.45
	for i in n:
		var t: float = float(i) / float(n)
		var hit1: float = exp(-t * 34.0)
		var hit2: float = exp(-absf(t - 0.34) * 44.0) * (0.65 if has_double else 0.0)
		var groan: float = sin(minf(t * 1.4, 1.0) * PI) * exp(-t * 5.5) * 0.42
		ph_a += lerpf(f_a, f_a * 0.78, t) / float(SAMPLE_RATE)
		ph_b += lerpf(f_b, f_b * 0.86, t) / float(SAMPLE_RATE)
		ph_c += lerpf(f_c, f_c * 0.72, t) / float(SAMPLE_RATE)
		lp = lp + 0.16 * ((_rng.randf() * 2.0 - 1.0) - lp)
		var metal: float = (sin(ph_a * TAU) * 0.48 + sin(ph_b * TAU) * 0.32) * (hit1 + hit2)
		var torque_creak: float = sin(ph_c * TAU) * groan + sin(ph_a * 0.52 * TAU) * groan * 0.55
		var v: float = tanh((metal + torque_creak + lp * 0.55 * hit1) * 1.45) * 0.105 * str_v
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


func play_cabinet_latch(opening: bool) -> void:
	# Crisp metallic electrical cabinet latch click + subtle relay hum tick
	var dur: float = 0.19 if opening else 0.15
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph_clk: float = 0.0
	var ph_hum: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var clack: float = exp(-t * 48.0)
		var latch2: float = exp(-absf(t - 0.28) * 72.0) * 0.65
		lp = lp + 0.28 * ((_rng.randf() * 2.0 - 1.0) - lp)
		ph_clk += (420.0 if opening else 290.0) / float(SAMPLE_RATE)
		ph_hum += 120.0 / float(SAMPLE_RATE)
		var relay: float = sin(ph_hum * TAU) * (0.28 if opening else 0.10) * minf(t * 14.0, 1.0) * (1.0 - t)
		var v: float = (sin(ph_clk * TAU) * 0.42 * (clack + latch2) + lp * clack * 0.62 + relay * 0.35) * 0.11
		pcm.encode_s16(i * 2, clampi(int(v * 32767.0), -32767, 32767))
	_emit_pcm_buffer(pcm)


func play_car_ignition() -> void:
	# Heavy armored diesel cold-start (2.05s):
	#   0.00-0.06s: Heavy breaker/solenoid clunk (95Hz punch + metallic snap)
	#   0.06-0.90s: 4 slow high-compression diesel crank chugs (38-54Hz + starter gear whine)
	#   0.90-2.05s: Deep ignition BOOM (32Hz sub kick + diesel roar + turbo spool 560->1380Hz)
	var dur: float = 2.05
	var n: int = int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var ph_sol: float = 0.0
	var ph_crank: float = 0.0
	var ph_whine: float = 0.0
	var ph_sub: float = 0.0
	var ph_eng: float = 0.0
	var ph_turbo: float = 0.0
	var lp: float = 0.0
	var lp_deep: float = 0.0
	for i in n:
		var t_s: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf() * 2.0 - 1.0
		lp = lp + 0.16 * (white - lp)
		lp_deep = lp_deep + 0.055 * (white - lp_deep)
		var v: float = 0.0
		if t_s < 0.06:
			var ct_s: float = t_s / 0.06
			var sol_env: float = exp(-ct_s * 5.8)
			ph_sol += lerpf(118.0, 74.0, ct_s) / float(SAMPLE_RATE)
			var clunk: float = sin(ph_sol * TAU) * 0.72 + sin(t_s * TAU * 860.0) * 0.30 * exp(-ct_s * 14.0) + white * 0.38 * exp(-ct_s * 12.0)
			v = tanh(clunk * 1.65) * sol_env * 0.28
		elif t_s < 0.90:
			var ct_c: float = (t_s - 0.06) / 0.84
			var crank_pulse: float = pow(maxf(0.0, sin(ct_c * TAU * 4.0)), 1.45)
			var crank_env: float = 0.26 + 0.74 * crank_pulse
			var f_crank: float = lerpf(38.0, 54.0, crank_pulse)
			var f_whine: float = lerpf(140.0, 195.0, crank_pulse)
			ph_crank += f_crank / float(SAMPLE_RATE)
			ph_whine += f_whine / float(SAMPLE_RATE)
			var chug: float = (
				sin(ph_crank * TAU) * 0.68
				+ sin(ph_crank * TAU * 2.0) * 0.40
				+ sin(ph_crank * TAU * 3.0) * 0.20
				+ sin(ph_whine * TAU) * 0.22
				+ lp_deep * 0.85
				+ lp * 0.34
			)
			v = tanh(chug * 1.55) * crank_env * 0.28
		else:
			var ct: float = (t_s - 0.90) / 1.15
			var kick_env: float = exp(-ct * 7.5)
			var flare_up: float = minf(ct * 4.2, 1.0)
			var settle_dn: float = clampf((ct - 0.22) / 0.78, 0.0, 1.0)
			var rev_f: float = lerpf(46.0, 88.0, flare_up) - settle_dn * 44.0
			var sub_f: float = lerpf(38.0, 30.0, minf(ct * 2.5, 1.0))
			var turbo_f: float = lerpf(560.0, 1380.0, minf(ct * 2.1, 1.0)) - settle_dn * 520.0
			ph_sub += sub_f / float(SAMPLE_RATE)
			ph_eng += rev_f / float(SAMPLE_RATE)
			ph_turbo += turbo_f / float(SAMPLE_RATE)
			var turbo_env: float = minf(ct * 5.0, 1.0) * pow(1.0 - ct, 0.85)
			var fade_out: float = clampf((1.0 - ct) * 5.2, 0.0, 1.0)
			var boom: float = sin(ph_sub * TAU) * 0.88 * kick_env
			var roar: float = (
				sin(ph_eng * TAU) * 0.62
				+ sin(ph_eng * TAU * 2.0) * 0.44
				+ sin(ph_eng * TAU * 3.0) * 0.28
				+ sin(ph_eng * TAU * 4.0) * 0.16
				+ sin(ph_turbo * TAU) * 0.12 * turbo_env
				+ lp_deep * 0.90
				+ lp * 0.42
			)
			v = tanh((boom + roar) * 1.68) * fade_out * 0.34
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
