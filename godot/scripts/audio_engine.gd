class_name AscentAudio
extends Node

const SAMPLE_RATE: int = 44100
const WIND_BUS_NAME: String = "AscentWind"

var _wind_player: AudioStreamPlayer
var _wind_bus_idx: int = -1
var _bandpass: AudioEffectBandPassFilter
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


func update_wind(elev: float, storm_phase: String, storm_timer: float, storm_strength: float) -> void:
	if _wind_bus_idx == -1:
		return
	var base_alt_wind: float = AscentMath.smoothstep_val(95.0, 320.0, elev) * 0.045
	var storm_audio: float = storm_strength * 0.28
	var warn_audio: float = AscentMath.smoothstep_val(10.0, 0.0, storm_timer) * 0.12 if storm_phase == "warning" else 0.0
	var gain: float = base_alt_wind + storm_audio + warn_audio
	AudioServer.set_bus_volume_db(_wind_bus_idx, linear_to_db(maxf(0.0001, gain)))
	if _bandpass != null:
		_bandpass.cutoff_hz = 160.0 + storm_strength * 540.0 + (180.0 if storm_phase == "warning" else 0.0)
