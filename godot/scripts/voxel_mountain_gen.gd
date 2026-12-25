@tool
class_name AscentVoxelGen
extends RefCounted

# Native 1:1 world-meter voxel scale (required by VoxelLodTerrain clipbox streaming & culling)
const VOXEL_SCALE: float = 1.0
const INV_VOXEL_SCALE: float = 1.0

# Native C++ ZN_FastNoiseLite instances shared identically between:
# 1) VoxelGeneratorGraph (compiled C++ SIMD terrain meshing & collision)
# 2) GDScript instant SDF queries (spawn, warps, prop placement, wall collision)
var noise_macro: ZN_FastNoiseLite
var noise_warp_x: ZN_FastNoiseLite
var noise_warp_y: ZN_FastNoiseLite
var noise_region: ZN_FastNoiseLite
var noise_zone: ZN_FastNoiseLite
var noise_pass: ZN_FastNoiseLite
var noise_style: ZN_FastNoiseLite
var noise_boulder: ZN_FastNoiseLite
var noise_ridge: ZN_FastNoiseLite
var noise_detail: ZN_FastNoiseLite
var noise_cave: ZN_FastNoiseLite
var noise_canyon: ZN_FastNoiseLite
var noise_stack: ZN_FastNoiseLite
var noise_macro_wide: ZN_FastNoiseLite
var noise_massif: ZN_FastNoiseLite
var noise_gully: ZN_FastNoiseLite
var noise_biome_mix: ZN_FastNoiseLite

var steepness: float = 1.0
var stage1_steepness: float = 1.0
var stage2_steepness: float = 1.0
var stage3_steepness: float = 1.0
var stage4_steepness: float = 1.0
var cliff_coverage: float = 1.0
var pass_width: float = 1.0
var cliff_relief: float = 1.0
var hill_height: float = 1.0
var hill_scale: float = 1.0
var ridge_sharpness: float = 1.0
var terrace_strength: float = 0.45
var surface_roughness: float = 1.0
var pass_flatness: float = 1.0
var canyon_strength: float = 0.0
var canyon_width: float = 1.0
var canyon_winding: float = 1.0
var cave_frequency: float = 0.75
var stage_contrast: float = 1.0
var warp_strength: float = 1.0
var biome_balance: float = 0.0
var boulder_strength: float = 1.0
var bastion_height: float = 1.0
var hill_variation: float = 0.50
var hill_randomness: float = 0.50
var hill_spikiness: float = 0.50
var stacked_hill_chance: float = 0.0
var hill_spacing: float = 1.0
var terrain_realism: float = 0.0
var massif_architecture: float = 0.0
var cliff_headwalls: float = 0.0
var erosion_gullies: float = 0.0
var terrain_seed: int = 101
var bounds: AscentSettings.StageBounds
var _stage4_length: float = 1200.0

# Cached non-linear Godot Curves (null when linear/default -> 0 diff vs default terrain)
var _curve_height: Curve = null
var _curve_scale: Curve = null
var _curve_variation: Curve = null
var _curve_biome: Curve = null
var _curve_randomness: Curve = null
var _curve_spikiness: Curve = null
var _curve_stacked: Curve = null
var _curve_spacing: Curve = null
var _curve_realism: Curve = null
var _curve_massif: Curve = null
var _curve_cliff: Curve = null
var _curve_gully: Curve = null
var _curve_steepness: Curve = null

# Per-stage multi-preset biome mixing (empty at default -> 0.0000 drift, 0 extra graph nodes!)
var _stage_mix_profiles: Dictionary = {} # "s1".."s4" -> Array of {w: float (sum=1), p: Dictionary, biomes: Array}
var _stage_mix_ramps: Dictionary = {} # "s1".."s4" -> {start, end, maxBlend}
var _stage_mix_modes: Dictionary = {} # "s1".."s4" -> "biomes"
var _stage_mix_smooth: Dictionary = {} # "s1".."s4" -> true
var _has_stage_mix: bool = false
var _max_realism: float = 0.0
var _max_massif: float = 0.0
var _max_cliff: float = 0.0
var _max_gully: float = 0.0
var _max_stacked: float = 0.0
var _max_spike_delta: float = 0.0
var _max_hh: float = 1.0
var _max_rnd_lo: float = 0.0

var _s1: float = 12.4
var _s2: float = 2.35
var _s3: float = 1.78
var _s4: float = 1.38
var _spawn_z: float = -49.6
var last_compile_ok: bool = true


func _init() -> void:
	# Preserved Stage I macro rolling hills & Stage II-IV wide sweeping mountain hills (isotropic ground X, Z)
	noise_macro = ZN_FastNoiseLite.new()
	noise_macro.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_macro.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_macro.fractal_octaves = 2
	noise_macro.period = 330.0
	noise_macro.seed = 101

	# Organic 2-octave horizontal domain warping so hills & ridges curve naturally
	noise_warp_x = ZN_FastNoiseLite.new()
	noise_warp_x.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_warp_x.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_warp_x.fractal_octaves = 2
	noise_warp_x.period = 270.0
	noise_warp_x.seed = 808

	noise_warp_y = ZN_FastNoiseLite.new()
	noise_warp_y.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_warp_y.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_warp_y.fractal_octaves = 2
	noise_warp_y.period = 250.0
	noise_warp_y.seed = 909

	# Scattered mini-biome regions: broad calm walkable alpine zones vs dense steep climbable hill massifs
	noise_region = ZN_FastNoiseLite.new()
	noise_region.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_region.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_region.fractal_octaves = 2
	noise_region.period = 420.0
	noise_region.seed = 1010

	# Wide rounded mountain massifs & climbable rocky shoulders (isotropic X, Z)
	noise_zone = ZN_FastNoiseLite.new()
	noise_zone.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_zone.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_zone.fractal_octaves = 2
	noise_zone.period = 240.0
	noise_zone.seed = 505

	# Wide natural connecting saddle/pass calmer (reduces hill height smoothly — zero trench carving!)
	noise_pass = ZN_FastNoiseLite.new()
	noise_pass.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_pass.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_pass.fractal_octaves = 2
	noise_pass.period = 310.0
	noise_pass.seed = 606

	# Regional hill-height prominence variation (makes some hills/massifs tower taller while others stay modest)
	noise_style = ZN_FastNoiseLite.new()
	noise_style.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_style.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_style.fractal_octaves = 2
	noise_style.period = 260.0
	noise_style.seed = 1111

	# Secondary smaller hills, knolls & natural hillside bumps (kept calmer so Stage II breathes)
	noise_boulder = ZN_FastNoiseLite.new()
	noise_boulder.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_boulder.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_boulder.fractal_octaves = 2
	noise_boulder.period = 84.0
	noise_boulder.seed = 1212

	# Smooth FBM base for wide diagonal alpine ridges & arêtes
	noise_ridge = ZN_FastNoiseLite.new()
	noise_ridge.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_ridge.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_ridge.fractal_octaves = 2
	noise_ridge.period = 175.0
	noise_ridge.seed = 202

	# Broad natural surface undulation
	noise_detail = ZN_FastNoiseLite.new()
	noise_detail.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_detail.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_detail.fractal_octaves = 1
	noise_detail.period = 52.0
	noise_detail.seed = 303

	noise_cave = ZN_FastNoiseLite.new()
	noise_cave.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_cave.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_cave.fractal_octaves = 1
	noise_cave.period = 115.0
	noise_cave.seed = 404

	noise_canyon = ZN_FastNoiseLite.new()
	noise_canyon.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_canyon.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_canyon.fractal_octaves = 1
	noise_canyon.period = 290.0
	noise_canyon.seed = 707

	# Secondary stacked hills spawned atop large primary hills (disabled at default stacked_hill_chance = 0.0)
	noise_stack = ZN_FastNoiseLite.new()
	noise_stack.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_stack.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_stack.fractal_octaves = 2
	noise_stack.period = 92.0
	noise_stack.seed = 1515

	# Wide-spaced mega-hill field so larger hills dynamically sit farther apart than smaller hills
	noise_macro_wide = ZN_FastNoiseLite.new()
	noise_macro_wide.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_macro_wide.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_macro_wide.fractal_octaves = 2
	noise_macro_wide.period = 560.0
	noise_macro_wide.seed = 1616

	# Colossal tectonic massif & deep glacial valley field (used when massif_architecture > 0)
	noise_massif = ZN_FastNoiseLite.new()
	noise_massif.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_massif.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_massif.fractal_octaves = 2
	noise_massif.fractal_gain = 0.40
	noise_massif.period = 960.0
	noise_massif.seed = 1717

	# Sweeping downhill-oriented avalanche couloirs & solid granite buttress ribs (used when erosion_gullies > 0)
	noise_gully = ZN_FastNoiseLite.new()
	noise_gully.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_gully.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_gully.fractal_octaves = 2
	noise_gully.fractal_gain = 0.40
	noise_gully.period = 135.0
	noise_gully.seed = 1818

	# Regional territory selector for per-stage multi-preset biome mixing (only active when stage_biome_mixes is non-empty)
	noise_biome_mix = ZN_FastNoiseLite.new()
	noise_biome_mix.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2
	noise_biome_mix.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise_biome_mix.fractal_octaves = 2
	noise_biome_mix.fractal_gain = 0.45
	noise_biome_mix.period = 620.0
	noise_biome_mix.seed = 1919


func configure(s: AscentSettings) -> void:
	steepness = clampf(s.overall_steepness, 0.15, 5.00)
	stage1_steepness = clampf(s.stage1_steepness, 0.15, 5.00)
	stage2_steepness = clampf(s.stage2_steepness, 0.15, 5.00)
	stage3_steepness = clampf(s.stage3_steepness, 0.15, 5.00)
	stage4_steepness = clampf(s.stage4_steepness, 0.15, 5.00)
	cliff_coverage = clampf(s.cliff_coverage, 0.0, 2.2)
	pass_width = clampf(s.pass_width, 0.3, 2.5)
	cliff_relief = clampf(s.cliff_relief, 0.15, 2.4)
	hill_height = clampf(s.hill_height, 0.1, 5.0)
	hill_scale = clampf(s.hill_scale, 0.3, 5.0)
	ridge_sharpness = clampf(s.ridge_sharpness, 0.0, 2.5)
	terrace_strength = clampf(s.terrace_strength, 0.0, 2.0)
	surface_roughness = clampf(s.surface_roughness, 0.0, 2.5)
	pass_flatness = clampf(s.pass_flatness, 0.0, 1.8)
	canyon_strength = clampf(s.canyon_strength, 0.0, 2.5)
	canyon_width = clampf(s.canyon_width, 0.3, 2.5)
	canyon_winding = clampf(s.canyon_winding, 0.3, 2.5)
	cave_frequency = clampf(s.cave_frequency, 0.0, 2.5)
	stage_contrast = clampf(s.stage_contrast, 0.3, 2.5)
	warp_strength = clampf(s.warp_strength, 0.0, 2.5)
	biome_balance = clampf(s.biome_balance, -2.50, 2.50)
	boulder_strength = clampf(s.boulder_strength, 0.0, 5.0)
	bastion_height = clampf(s.bastion_height, 0.0, 5.0)
	hill_variation = clampf(s.hill_variation, 0.0, 2.50)
	hill_randomness = clampf(s.hill_randomness, 0.0, 2.50)
	hill_spikiness = clampf(s.hill_spikiness, 0.0, 2.50)
	stacked_hill_chance = clampf(s.stacked_hill_chance, 0.0, 2.50)
	hill_spacing = clampf(s.hill_spacing, 0.25, 5.00)
	terrain_realism = clampf(s.terrain_realism, 0.0, 2.00)
	massif_architecture = clampf(s.massif_architecture, 0.0, 2.00)
	cliff_headwalls = clampf(s.cliff_headwalls, 0.0, 2.00)
	erosion_gullies = clampf(s.erosion_gullies, 0.0, 2.00)
	terrain_seed = clampi(s.terrain_seed, 1, 9999)
	bounds = s.get_stage_bounds()
	_stage4_length = maxf(80.0, roundf(s.stage4_length * s.stage_length_scale))

	_curve_height = null if s.is_curve_linear("hill_height") else s.build_godot_curve("hill_height")
	_curve_scale = null if s.is_curve_linear("hill_scale") else s.build_godot_curve("hill_scale")
	_curve_variation = null if s.is_curve_linear("hill_variation") else s.build_godot_curve("hill_variation")
	_curve_biome = null if s.is_curve_linear("biome_balance") else s.build_godot_curve("biome_balance")
	_curve_randomness = null if s.is_curve_linear("hill_randomness") else s.build_godot_curve("hill_randomness")
	_curve_spikiness = null if s.is_curve_linear("hill_spikiness") else s.build_godot_curve("hill_spikiness")
	_curve_stacked = null if s.is_curve_linear("stacked_hill_chance") else s.build_godot_curve("stacked_hill_chance")
	_curve_spacing = null if s.is_curve_linear("hill_spacing") else s.build_godot_curve("hill_spacing")
	_curve_realism = null if s.is_curve_linear("terrain_realism") else s.build_godot_curve("terrain_realism")
	_curve_massif = null if s.is_curve_linear("massif_architecture") else s.build_godot_curve("massif_architecture")
	_curve_cliff = null if s.is_curve_linear("cliff_headwalls") else s.build_godot_curve("cliff_headwalls")
	_curve_gully = null if s.is_curve_linear("erosion_gullies") else s.build_godot_curve("erosion_gullies")
	_curve_steepness = null if s.is_curve_linear("overall_steepness") else s.build_godot_curve("overall_steepness")

	var base_seed: int = terrain_seed * 17
	noise_macro.seed = base_seed + 101
	noise_warp_x.seed = base_seed + 808
	noise_warp_y.seed = base_seed + 909
	noise_region.seed = base_seed + 1010
	noise_zone.seed = base_seed + 505
	noise_pass.seed = base_seed + 606
	noise_style.seed = base_seed + 1111
	noise_boulder.seed = base_seed + 1212
	noise_ridge.seed = base_seed + 202
	noise_detail.seed = base_seed + 303
	noise_cave.seed = base_seed + 404
	noise_canyon.seed = base_seed + 707
	noise_stack.seed = base_seed + 1515
	noise_macro_wide.seed = base_seed + 1616
	noise_massif.seed = base_seed + 1717
	noise_gully.seed = base_seed + 1818
	noise_biome_mix.seed = base_seed + 1919

	# Resolve per-stage multi-preset altitude zones & optional per-zone 2D biome patches (empty at default -> 0.0000 drift!)
	_stage_mix_profiles.clear()
	_stage_mix_ramps = AscentSettings._clone_stage_mix_ramps(s.stage_mix_ramps)
	_stage_mix_modes = AscentSettings._clone_stage_mix_modes(s.stage_mix_modes)
	_stage_mix_smooth = AscentSettings._clone_stage_mix_smooth(s.stage_mix_smooth)
	_max_realism = terrain_realism
	_max_massif = massif_architecture
	_max_cliff = cliff_headwalls
	_max_gully = erosion_gullies
	_max_stacked = stacked_hill_chance
	_max_spike_delta = maxf(0.0, (hill_spikiness - 0.50) * 2.0)
	_max_hh = hill_height
	_max_rnd_lo = clampf((0.50 - hill_randomness) / 0.50, 0.0, 1.0)
	var stage_st_mult: Dictionary = {"s1": 1.0, "s2": 1.0, "s3": 1.0, "s4": 1.0}
	for sk in ["s1", "s2", "s3", "s4"]:
		var raw_mix: Array = s.get_stage_mix(sk)
		if raw_mix.is_empty():
			continue
		var biomes_on: bool = s.is_stage_biomes_enabled(sk)
		var total_w: float = 0.0
		for e in raw_mix:
			total_w += maxf(0.001, float((e as Dictionary).get("weight", 100.0)))
		var resolved: Array = []
		var avg_overall_st: float = 0.0
		for e in raw_mix:
			var ed: Dictionary = e as Dictionary
			var wn: float = maxf(0.001, float(ed.get("weight", 100.0))) / total_w
			var str_v: float = clampf(float(ed.get("strength", 1.0)), 0.0, 2.0)
			var base_p: Dictionary = ed.get("params", {}) as Dictionary
			var scaled_p: Dictionary = AscentSettings.scale_preset_dict(base_p, str_v)
			var sub_resolved: Array = []
			var entry_st: float = float(scaled_p.get("overallSteepness", 1.0))
			if biomes_on and ed.has("biomes") and ed["biomes"] is Array and (ed["biomes"] as Array).size() >= 2:
				var raw_sub: Array = ed["biomes"] as Array
				var sub_tot: float = 0.0
				for sb in raw_sub:
					sub_tot += maxf(0.001, float((sb as Dictionary).get("weight", 50.0)))
				entry_st = 0.0
				for sb in raw_sub:
					var sbd: Dictionary = sb as Dictionary
					var swn: float = maxf(0.001, float(sbd.get("weight", 50.0))) / sub_tot
					var sstr: float = clampf(float(sbd.get("strength", 1.0)), 0.0, 2.0)
					var sp: Dictionary = AscentSettings.scale_preset_dict(sbd.get("params", {}) as Dictionary, sstr)
					sub_resolved.append({"w": swn, "p": sp})
					_max_realism = maxf(_max_realism, float(sp.get("terrainRealism", 0.0)))
					_max_massif = maxf(_max_massif, float(sp.get("massifArchitecture", 0.0)))
					_max_cliff = maxf(_max_cliff, float(sp.get("cliffHeadwalls", 0.0)))
					_max_gully = maxf(_max_gully, float(sp.get("erosionGullies", 0.0)))
					_max_stacked = maxf(_max_stacked, float(sp.get("stackedHillChance", 0.0)))
					_max_spike_delta = maxf(_max_spike_delta, maxf(0.0, (float(sp.get("hillSpikiness", 0.50)) - 0.50) * 2.0))
					_max_hh = maxf(_max_hh, float(sp.get("hillHeight", 1.0)))
					_max_rnd_lo = maxf(_max_rnd_lo, clampf((0.50 - float(sp.get("hillRandomness", 0.50))) / 0.50, 0.0, 1.0))
					entry_st += swn * float(sp.get("overallSteepness", 1.0))
			else:
				_max_realism = maxf(_max_realism, float(scaled_p.get("terrainRealism", 0.0)))
				_max_massif = maxf(_max_massif, float(scaled_p.get("massifArchitecture", 0.0)))
				_max_cliff = maxf(_max_cliff, float(scaled_p.get("cliffHeadwalls", 0.0)))
				_max_gully = maxf(_max_gully, float(scaled_p.get("erosionGullies", 0.0)))
				_max_stacked = maxf(_max_stacked, float(scaled_p.get("stackedHillChance", 0.0)))
				_max_spike_delta = maxf(_max_spike_delta, maxf(0.0, (float(scaled_p.get("hillSpikiness", 0.50)) - 0.50) * 2.0))
				_max_hh = maxf(_max_hh, float(scaled_p.get("hillHeight", 1.0)))
				_max_rnd_lo = maxf(_max_rnd_lo, clampf((0.50 - float(scaled_p.get("hillRandomness", 0.50))) / 0.50, 0.0, 1.0))
			resolved.append({"w": wn, "p": scaled_p, "biomes": sub_resolved})
			avg_overall_st += wn * entry_st
		_stage_mix_profiles[sk] = resolved
		stage_st_mult[sk] = clampf(avg_overall_st / maxf(0.15, steepness), 0.25, 3.0)
	_has_stage_mix = not _stage_mix_profiles.is_empty()

	# Shape Randomness: 0.50 = exact baseline (2 octaves, gain 0.50); <0.50 smooths toward circles; >0.50 adds wild octaves
	# Also adds crisp bold alpine rock faces when Alpine Realism > 0 (bypassed at default 0.0!)
	var rnd_lo: float = clampf((0.50 - hill_randomness) / 0.50, 0.0, 1.0)
	var rnd_hi: float = clampf((hill_randomness - 0.50) / 0.50, 0.0, 4.0)
	var dyn_oct: int = 2
	var dyn_gain: float = 0.5
	if rnd_hi > 0.001:
		dyn_oct = 5 if rnd_hi > 2.2 else (4 if rnd_hi > 0.65 else 3)
		dyn_gain = clampf(0.5 + 0.16 * minf(rnd_hi, 1.8), 0.5, 0.78)
	elif rnd_lo > 0.001:
		dyn_oct = 2
		dyn_gain = 0.5 * (1.0 - rnd_lo)
	elif _max_realism > 0.001:
		# Clean bold alpine rock faces on Stage II-IV noises ONLY (keeps Stage I noise_macro & noise_detail 0.0000m untouched!)
		dyn_oct = 3
		dyn_gain = clampf(0.35 + 0.04 * minf(_max_realism, 1.5), 0.35, 0.41)
	if rnd_hi > 0.001 or rnd_lo > 0.001:
		for nf in [noise_macro, noise_macro_wide, noise_zone, noise_ridge, noise_boulder, noise_stack]:
			nf.fractal_octaves = dyn_oct
			nf.fractal_gain = dyn_gain
		noise_detail.fractal_octaves = 3 if rnd_hi > 1.5 else (2 if rnd_hi > 0.45 else 1)
		noise_detail.fractal_gain = 0.5
	else:
		noise_macro.fractal_octaves = 2
		noise_macro.fractal_gain = 0.5
		noise_macro_wide.fractal_octaves = 2
		noise_macro_wide.fractal_gain = 0.5
		for nf in [noise_zone, noise_stack]:
			nf.fractal_octaves = dyn_oct
			nf.fractal_gain = dyn_gain
		noise_ridge.fractal_octaves = 2
		noise_ridge.fractal_gain = 0.40
		noise_boulder.fractal_octaves = 2
		noise_boulder.fractal_gain = 0.42
		noise_detail.fractal_octaves = 1
		noise_detail.fractal_gain = 0.5

	# Dynamic size-to-distance spacing: bigger/taller hills automatically spread farther apart, amplified/decreased by hill_spacing!
	var eff_spacing: float = hill_scale * pow(maxf(0.15, hill_height), 0.55) * hill_spacing * hill_spacing
	noise_macro.period = 330.0 * eff_spacing
	noise_macro_wide.period = 560.0 * eff_spacing
	noise_warp_x.period = 270.0 * eff_spacing
	noise_warp_y.period = 250.0 * eff_spacing
	noise_region.period = 420.0 * eff_spacing
	noise_zone.period = 240.0 * eff_spacing
	noise_pass.period = 310.0 * eff_spacing
	noise_style.period = 260.0 * eff_spacing
	noise_boulder.period = 84.0 * hill_scale
	noise_ridge.period = 175.0 * eff_spacing
	noise_detail.period = 52.0
	noise_cave.period = 115.0
	noise_canyon.period = 290.0 / clampf(canyon_winding, 0.35, 2.4)
	noise_stack.period = 92.0 * eff_spacing
	noise_massif.period = 960.0 * eff_spacing
	noise_gully.period = 135.0 * hill_scale
	noise_biome_mix.period = 620.0

	_s1 = 12.4 / maxf(0.25, steepness * stage1_steepness * float(stage_st_mult["s1"]))
	_s2 = 2.35 / maxf(0.25, steepness * stage2_steepness * float(stage_st_mult["s2"]))
	_s3 = 1.78 / maxf(0.25, steepness * stage3_steepness * float(stage_st_mult["s3"]))
	_s4 = 1.38 / maxf(0.25, steepness * stage4_steepness * float(stage_st_mult["s4"]))
	_spawn_z = compute_base_z(4.0)


static func _append_const_term(acc: String, v: float, var_name: String) -> String:
	if acc == "":
		if v >= 0.0:
			return "%.6f * %s" % [v, var_name]
		return "0.0 - %.6f * %s" % [absf(v), var_name]
	if v >= 0.0:
		return "%s + %.6f * %s" % [acc, v, var_name]
	return "%s - %.6f * %s" % [acc, absf(v), var_name]


static func _append_dyn_term(acc: String, lhs: String, rhs: String) -> String:
	if acc == "":
		return "%s * %s" % [lhs, rhs]
	return "%s + %s * %s" % [acc, lhs, rhs]


static func _stage_border_warp_val(x: float, z: float, phase: float, amp: float) -> float:
	var wx: float = x + sin(z * 0.0016 + phase) * 340.0 + sin(x * 0.0013 - phase * 0.7 + 1.570796) * 220.0
	var wz: float = z + sin(x * 0.0015 - phase * 0.5 + 1.570796) * 340.0 + sin(z * 0.0014 + phase * 1.1) * 190.0
	var w1: float = sin(wx * 0.0024 + wz * 0.0015 + phase)
	var w2: float = sin(wx * 0.0048 - wz * 0.0036 + phase * 1.7 + 1.570796)
	var w3: float = sin(wx * 0.0095 + wz * 0.0072 - phase * 0.9)
	return (w1 * 0.54 + w2 * 0.30 + w3 * 0.16) * amp


static func _stage1_border_offset_val(x: float, z: float) -> float:
	var wx: float = x + sin(z * 0.0024 + 1.1) * 210.0 + sin(x * 0.0017 - 0.8 + 1.570796) * 140.0
	var wz: float = z + sin(x * 0.0022 - 0.7 + 1.570796) * 210.0 + sin(z * 0.0019 + 1.4) * 120.0
	var w1: float = sin(wx * 0.0036 + wz * 0.0021 + 0.6) * 0.5 + 0.5
	var w2: float = sin(wx * 0.0064 - wz * 0.0052 + 2.0 + 1.570796) * 0.5 + 0.5
	var w3: float = sin(wx * 0.0135 + wz * 0.0110 - 1.3) * 0.5 + 0.5
	var b: float = clampf((w1 * 0.52 + w2 * 0.32 + w3 * 0.16 - 0.14) / 0.72, 0.0, 1.0)
	return ((3.0 - 2.0 * b) * b * b - 0.35) * 96.0


static func _add_border_warp_node(fn: VoxelGraphFunction, n_x: int, n_z: int, phase: float, amp: float, pos_y: float) -> int:
	var p1: float = fposmod(phase, TAU)
	var p2: float = fposmod(1.570796 - phase * 0.7, TAU)
	var p3: float = fposmod(1.570796 - phase * 0.5, TAU)
	var p4: float = fposmod(phase * 1.1, TAU)
	var p5: float = fposmod(phase * 1.7 + 1.570796, TAU)
	var p6: float = fposmod(-phase * 0.9, TAU)

	var n_wx: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-60, pos_y))
	fn.set_node_param(n_wx, 0, "x + sin(z * 0.0016 + %.6f) * 340.0 + sin(x * 0.0013 + %.6f) * 220.0" % [p1, p2])
	fn.set_expression_node_inputs(n_wx, PackedStringArray(["x", "z"]))
	fn.add_connection(n_x, 0, n_wx, 0)
	fn.add_connection(n_z, 0, n_wx, 1)

	var n_wz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-60, pos_y + 26.0))
	fn.set_node_param(n_wz, 0, "z + sin(x * 0.0015 + %.6f) * 340.0 + sin(z * 0.0014 + %.6f) * 190.0" % [p3, p4])
	fn.set_expression_node_inputs(n_wz, PackedStringArray(["x", "z"]))
	fn.add_connection(n_x, 0, n_wz, 0)
	fn.add_connection(n_z, 0, n_wz, 1)

	var n_w: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(20, pos_y))
	fn.set_node_param(
		n_w,
		0,
		"(sin(wx * 0.0024 + wz * 0.0015 + %.6f) * 0.54 + sin(wx * 0.0048 - wz * 0.0036 + %.6f) * 0.30 + sin(wx * 0.0095 + wz * 0.0072 + %.6f) * 0.16) * %.3f"
		% [p1, p5, p6, amp]
	)
	fn.set_expression_node_inputs(n_w, PackedStringArray(["wx", "wz"]))
	fn.add_connection(n_wx, 0, n_w, 0)
	fn.add_connection(n_wz, 0, n_w, 1)
	return n_w


static func _add_stage1_border_offset_node(fn: VoxelGraphFunction, n_x: int, n_z: int, pos_y: float) -> int:
	var n_wx: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-60, pos_y))
	fn.set_node_param(n_wx, 0, "x + sin(z * 0.0024 + 1.1) * 210.0 + sin(x * 0.0017 + 0.770796) * 140.0")
	fn.set_expression_node_inputs(n_wx, PackedStringArray(["x", "z"]))
	fn.add_connection(n_x, 0, n_wx, 0)
	fn.add_connection(n_z, 0, n_wx, 1)

	var n_wz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-60, pos_y + 26.0))
	fn.set_node_param(n_wz, 0, "z + sin(x * 0.0022 + 0.870796) * 210.0 + sin(z * 0.0019 + 1.4) * 120.0")
	fn.set_expression_node_inputs(n_wz, PackedStringArray(["x", "z"]))
	fn.add_connection(n_x, 0, n_wz, 0)
	fn.add_connection(n_z, 0, n_wz, 1)

	var n_b: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(10, pos_y))
	fn.set_node_param(
		n_b,
		0,
		"clamp(((sin(wx * 0.0036 + wz * 0.0021 + 0.6) * 0.5 + 0.5) * 0.52 + (sin(wx * 0.0064 - wz * 0.0052 + 3.570796) * 0.5 + 0.5) * 0.32 + (sin(wx * 0.0135 + wz * 0.0110 - 1.3) * 0.5 + 0.5) * 0.16 - 0.14) / 0.72, 0.0, 1.0)"
	)
	fn.set_expression_node_inputs(n_b, PackedStringArray(["wx", "wz"]))
	fn.add_connection(n_wx, 0, n_b, 0)
	fn.add_connection(n_wz, 0, n_b, 1)

	var n_off: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(65, pos_y))
	fn.set_node_param(n_off, 0, "((3.0 - 2.0 * b) * b * b - 0.35) * 96.0")
	fn.set_expression_node_inputs(n_off, PackedStringArray(["b"]))
	fn.add_connection(n_b, 0, n_off, 0)
	return n_off


func _resolve_stage_ramp(stage_key: String) -> Vector3:
	# Returns Vector3(y_lo, y_hi, max_blend) — exact 0.0000m identical to built-in defaults when untouched!
	if not _stage_mix_ramps.has(stage_key):
		match stage_key:
			"s1":
				return Vector3(0.0, maxf(1.0, bounds.II * 0.50), 1.0)
			"s2":
				return Vector3(bounds.II + 140.0, bounds.II + 800.0, 1.0)
			"s3":
				return Vector3(bounds.III, bounds.III + (bounds.IV - bounds.III) * 0.50, 0.50)
			"s4":
				return Vector3(bounds.IV, bounds.IV + 1000.0, 0.50)
			_:
				return Vector3(0.0, 100.0, 1.0)
	var rd: Dictionary = _stage_mix_ramps[stage_key] as Dictionary
	var st: float = clampf(float(rd.get("start", 0.0)), 0.0, 0.95)
	var en: float = clampf(float(rd.get("end", 0.50)), minf(1.0, st + 0.05), 1.0)
	var mb: float = clampf(float(rd.get("maxBlend", 1.0)), 0.0, 1.0)
	var y_base: float = 0.0
	var y_span: float = 1000.0
	match stage_key:
		"s1":
			y_base = 0.0
			y_span = maxf(1.0, bounds.II)
		"s2":
			y_base = bounds.II
			y_span = maxf(1.0, bounds.III - bounds.II)
		"s3":
			y_base = bounds.III
			y_span = maxf(1.0, bounds.IV - bounds.III)
		"s4":
			y_base = bounds.IV
			y_span = maxf(80.0, _stage4_length)
	return Vector3(y_base + y_span * st, y_base + y_span * en, mb)


func _stage_alt_window(stage_key: String) -> Vector2:
	match stage_key:
		"s1":
			return Vector2(0.0, maxf(1.0, bounds.II))
		"s2":
			return Vector2(bounds.II, bounds.III)
		"s3":
			return Vector2(bounds.III, bounds.IV)
		"s4":
			return Vector2(bounds.IV, bounds.IV + maxf(80.0, _stage4_length))
		_:
			return Vector2(0.0, 1000.0)


func _needs_biome_mix_noise() -> bool:
	if not _has_stage_mix:
		return false
	for sk in ["s1", "s2", "s3", "s4"]:
		if not _stage_mix_profiles.has(sk):
			continue
		var entries: Array = _stage_mix_profiles[sk]
		if entries.size() >= 2 and bool(_stage_mix_smooth.get(sk, false)):
			return true
		for e in entries:
			var sub: Array = (e as Dictionary).get("biomes", []) as Array
			if sub.size() >= 2:
				return true
	return false


func _eval_entry_param(entry: Dictionary, json_key: String, global_val: float, bm_u: float) -> float:
	var sub: Array = entry.get("biomes", []) as Array
	if sub.size() < 2:
		return float((entry["p"] as Dictionary).get(json_key, global_val))
	var bhw: float = 0.065
	var bspan: float = bhw * 2.0
	if sub.size() == 2:
		var bc0: float = float(sub[0]["w"])
		var bt1: float = clampf((bm_u - (bc0 - bhw)) / bspan, 0.0, 1.0)
		var bm1: float = (3.0 - 2.0 * bt1) * bt1 * bt1
		var bm0: float = 1.0 - bm1
		var bv0: float = float((sub[0]["p"] as Dictionary).get(json_key, global_val))
		var bv1: float = float((sub[1]["p"] as Dictionary).get(json_key, global_val))
		return bm0 * bv0 + bm1 * bv1
	var bc0: float = float(sub[0]["w"])
	var bc1: float = bc0 + float(sub[1]["w"])
	var bt1: float = clampf((bm_u - (bc0 - bhw)) / bspan, 0.0, 1.0)
	var bs1: float = (3.0 - 2.0 * bt1) * bt1 * bt1
	var bt2: float = clampf((bm_u - (bc1 - bhw)) / bspan, 0.0, 1.0)
	var bs2: float = (3.0 - 2.0 * bt2) * bt2 * bt2
	var bv0: float = float((sub[0]["p"] as Dictionary).get(json_key, global_val))
	var bv1: float = float((sub[1]["p"] as Dictionary).get(json_key, global_val))
	var bv2: float = float((sub[2]["p"] as Dictionary).get(json_key, global_val))
	return (1.0 - bs1) * bv0 + (bs1 - bs2) * bv1 + bs2 * bv2


func _eval_stage_mix_param(json_key: String, global_val: float, w1: float, w2: float, w3: float, w4: float, x: float, z: float) -> float:
	if not _has_stage_mix:
		return global_val
	var bm_u: float = 0.5
	var has_bm: bool = false
	var weights := [w1, w2, w3, w4]
	var keys := ["s1", "s2", "s3", "s4"]
	var acc: float = 0.0
	for i in 4:
		var sw: float = weights[i]
		if sw <= 0.00001:
			continue
		var sk: String = keys[i]
		if not _stage_mix_profiles.has(sk):
			acc += sw * global_val
			continue
		var entries: Array = _stage_mix_profiles[sk]
		var is_smooth: bool = bool(_stage_mix_smooth.get(sk, false))
		var stage_needs_bm: bool = (entries.size() >= 2 and is_smooth)
		if not stage_needs_bm:
			for e in entries:
				if ((e as Dictionary).get("biomes", []) as Array).size() >= 2:
					stage_needs_bm = true
					break
		if stage_needs_bm and not has_bm:
			bm_u = clampf(0.5 + 0.58 * noise_biome_mix.get_noise_2d(x, z), 0.0, 1.0)
			has_bm = true
		if entries.size() == 1:
			acc += sw * _eval_entry_param(entries[0] as Dictionary, json_key, global_val, bm_u)
			continue
		var win: Vector2 = _stage_alt_window(sk)
		var z_lo: float = compute_base_z_core(win.x)
		var z_hi: float = compute_base_z_core(win.y)
		var u_src: float = clampf((z_lo - z) / maxf(1.0, z_lo - z_hi), 0.0, 1.0)
		var u_eff: float = clampf(u_src + (bm_u - 0.5) * 0.24, 0.0, 1.0) if is_smooth else u_src
		var hw: float = 0.20 if is_smooth else 0.05
		var span: float = hw * 2.0
		if entries.size() == 2:
			var c0: float = float(entries[0]["w"])
			var t1: float = clampf((u_eff - (c0 - hw)) / span, 0.0, 1.0)
			var m1: float = (3.0 - 2.0 * t1) * t1 * t1
			var m0: float = 1.0 - m1
			var v0: float = _eval_entry_param(entries[0] as Dictionary, json_key, global_val, bm_u)
			var v1: float = _eval_entry_param(entries[1] as Dictionary, json_key, global_val, bm_u)
			acc += sw * (m0 * v0 + m1 * v1)
		else:
			var c0: float = float(entries[0]["w"])
			var c1: float = c0 + float(entries[1]["w"])
			var t1: float = clampf((u_eff - (c0 - hw)) / span, 0.0, 1.0)
			var s1: float = (3.0 - 2.0 * t1) * t1 * t1
			var t2: float = clampf((u_eff - (c1 - hw)) / span, 0.0, 1.0)
			var s2: float = (3.0 - 2.0 * t2) * t2 * t2
			var m0: float = 1.0 - s1
			var m1: float = s1 - s2
			var m2: float = s2
			var v0: float = _eval_entry_param(entries[0] as Dictionary, json_key, global_val, bm_u)
			var v1: float = _eval_entry_param(entries[1] as Dictionary, json_key, global_val, bm_u)
			var v2: float = _eval_entry_param(entries[2] as Dictionary, json_key, global_val, bm_u)
			acc += sw * (m0 * v0 + m1 * v1 + m2 * v2)
	return acc


func _build_entry_biome_val_node(
	fn: VoxelGraphFunction,
	entry: Dictionary,
	json_key: String,
	global_val: float,
	bw_arr: Array,
	pos_x: float,
	pos_y: float
) -> int:
	var sub: Array = entry.get("biomes", []) as Array
	if sub.size() < 2 or bw_arr.size() < 2:
		return -1
	var bv0: float = float((sub[0]["p"] as Dictionary).get(json_key, global_val))
	var bv1: float = float((sub[1]["p"] as Dictionary).get(json_key, global_val))
	if sub.size() == 2:
		if absf(bv0 - bv1) <= 0.0005:
			return -1
		var e2: String = _append_const_term("", bv0, "a")
		e2 = _append_const_term(e2, bv1, "b")
		var n_ev2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x, pos_y))
		fn.set_node_param(n_ev2, 0, e2)
		fn.set_expression_node_inputs(n_ev2, PackedStringArray(["a", "b"]))
		fn.add_connection(int(bw_arr[0]), 0, n_ev2, 0)
		fn.add_connection(int(bw_arr[1]), 0, n_ev2, 1)
		return n_ev2
	if bw_arr.size() < 3:
		return -1
	var bv2: float = float((sub[2]["p"] as Dictionary).get(json_key, global_val))
	if absf(bv0 - bv1) <= 0.0005 and absf(bv0 - bv2) <= 0.0005:
		return -1
	var e3: String = _append_const_term("", bv0, "a")
	e3 = _append_const_term(e3, bv1, "b")
	e3 = _append_const_term(e3, bv2, "c")
	var n_ev3: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x, pos_y))
	fn.set_node_param(n_ev3, 0, e3)
	fn.set_expression_node_inputs(n_ev3, PackedStringArray(["a", "b", "c"]))
	fn.add_connection(int(bw_arr[0]), 0, n_ev3, 0)
	fn.add_connection(int(bw_arr[1]), 0, n_ev3, 1)
	fn.add_connection(int(bw_arr[2]), 0, n_ev3, 2)
	return n_ev3


func _build_stage_mix_param_node(
	fn: VoxelGraphFunction,
	json_key: String,
	global_val: float,
	n_wa: int,
	n_wam: int,
	n_wac: int,
	n_wb: int,
	n_wbm: int,
	n_wbc: int,
	n_wc: int,
	n_wcm: int,
	n_wcc: int,
	n_tc: int,
	n_tcm: int,
	n_tcc: int,
	sub_weights: Dictionary,
	entry_biome_weights: Dictionary,
	pos_y: float
) -> int:
	if not _has_stage_mix:
		return -1
	var differs: bool = false
	for sk in ["s1", "s2", "s3", "s4"]:
		if not _stage_mix_profiles.has(sk):
			continue
		for e in _stage_mix_profiles[sk]:
			var ed: Dictionary = e as Dictionary
			var sub: Array = ed.get("biomes", []) as Array
			if sub.size() >= 2:
				for sb in sub:
					if absf(float(((sb as Dictionary)["p"] as Dictionary).get(json_key, global_val)) - global_val) > 0.0005:
						differs = true
						break
			else:
				if absf(float((ed["p"] as Dictionary).get(json_key, global_val)) - global_val) > 0.0005:
					differs = true
			if differs:
				break
		if differs:
			break
	if not differs:
		return -1

	var stage_keys := ["s1", "s2", "s3", "s4"]
	var term_expr: String = ""
	var in_names: Array[String] = []
	var in_nodes: Array[int] = []
	if _stage_mix_profiles.has("s1"):
		in_names.append("wam")
		in_nodes.append(n_wam)
		if n_wac != -1:
			in_names.append("wac")
			in_nodes.append(n_wac)
	else:
		in_names.append("wa")
		in_nodes.append(n_wa)
	if _stage_mix_profiles.has("s2"):
		in_names.append("wbm")
		in_nodes.append(n_wbm)
		if n_wbc != -1:
			in_names.append("wbc")
			in_nodes.append(n_wbc)
	else:
		in_names.append("wb")
		in_nodes.append(n_wb)
	if _stage_mix_profiles.has("s3"):
		in_names.append("wcm")
		in_nodes.append(n_wcm)
		if n_wcc != -1:
			in_names.append("wcc")
			in_nodes.append(n_wcc)
	else:
		in_names.append("wc")
		in_nodes.append(n_wc)
	if _stage_mix_profiles.has("s4"):
		in_names.append("tcm")
		in_nodes.append(n_tcm)
		if n_tcc != -1:
			in_names.append("tcc")
			in_nodes.append(n_tcc)
	else:
		in_names.append("tc")
		in_nodes.append(n_tc)
	var sub_var_names := ["sa", "sb", "sc", "sd"]

	for i in 4:
		var sk: String = stage_keys[i]
		var wn: String
		if i == 0:
			wn = "wam" if _stage_mix_profiles.has("s1") else "wa"
		elif i == 1:
			wn = "wbm" if _stage_mix_profiles.has("s2") else "wb"
		elif i == 2:
			wn = "wcm" if _stage_mix_profiles.has("s3") else "wc"
		else:
			wn = "tcm" if _stage_mix_profiles.has("s4") else "tc"
		if not _stage_mix_profiles.has(sk):
			term_expr = _append_const_term(term_expr, global_val, wn)
			continue
		if i == 0 and n_wac != -1:
			term_expr = _append_const_term(term_expr, global_val, "wac")
		elif i == 1 and n_wbc != -1:
			term_expr = _append_const_term(term_expr, global_val, "wbc")
		elif i == 2 and n_wcc != -1:
			term_expr = _append_const_term(term_expr, global_val, "wcc")
		elif i == 3 and n_tcc != -1:
			term_expr = _append_const_term(term_expr, global_val, "tcc")
		var entries: Array = _stage_mix_profiles[sk]
		var ebw_list: Array = entry_biome_weights.get(sk, []) as Array
		var sv: String = sub_var_names[i]
		if entries.size() == 1:
			var e0: Dictionary = entries[0] as Dictionary
			var bw0: Array = (ebw_list[0] as Array) if ebw_list.size() > 0 else []
			var n_ev0: int = _build_entry_biome_val_node(fn, e0, json_key, global_val, bw0, 420.0, pos_y + float(i) * 18.0)
			if n_ev0 != -1:
				term_expr = _append_dyn_term(term_expr, wn, sv)
				in_names.append(sv)
				in_nodes.append(n_ev0)
			else:
				var sub0: Array = e0.get("biomes", []) as Array
				var v0: float = float(((sub0[0] as Dictionary)["p"] as Dictionary).get(json_key, global_val)) if sub0.size() >= 2 else float((e0["p"] as Dictionary).get(json_key, global_val))
				term_expr = _append_const_term(term_expr, v0, wn)
		else:
			var sw_arr: Array = sub_weights[sk]
			var wvars := ["a", "b", "c"]
			var vvars := ["va", "vb", "vc"]
			var sub_in_names: Array[String] = []
			var sub_in_nodes: Array[int] = []
			var sub_expr: String = ""
			var ecnt: int = mini(entries.size(), 3)
			for ei in ecnt:
				var wv: String = wvars[ei]
				sub_in_names.append(wv)
				sub_in_nodes.append(int(sw_arr[ei]))
				var e_i: Dictionary = entries[ei] as Dictionary
				var bwi: Array = (ebw_list[ei] as Array) if ei < ebw_list.size() else []
				var n_evi: int = _build_entry_biome_val_node(fn, e_i, json_key, global_val, bwi, 385.0, pos_y + float(i) * 20.0 + float(ei) * 6.0)
				if n_evi != -1:
					var vv: String = vvars[ei]
					sub_in_names.append(vv)
					sub_in_nodes.append(n_evi)
					sub_expr = _append_dyn_term(sub_expr, vv, wv)
				else:
					var subi: Array = e_i.get("biomes", []) as Array
					var vi: float = float(((subi[0] as Dictionary)["p"] as Dictionary).get(json_key, global_val)) if subi.size() >= 2 else float((e_i["p"] as Dictionary).get(json_key, global_val))
					sub_expr = _append_const_term(sub_expr, vi, wv)
			var n_sub: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(455, pos_y + float(i) * 20.0))
			fn.set_node_param(n_sub, 0, sub_expr)
			fn.set_expression_node_inputs(n_sub, PackedStringArray(sub_in_names))
			for si_idx in sub_in_nodes.size():
				fn.add_connection(sub_in_nodes[si_idx], 0, n_sub, si_idx)
			term_expr = _append_dyn_term(term_expr, wn, sv)
			in_names.append(sv)
			in_nodes.append(n_sub)

	var n_out_p: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(560, pos_y))
	fn.set_node_param(n_out_p, 0, term_expr)
	fn.set_expression_node_inputs(n_out_p, PackedStringArray(in_names))
	for ii in in_nodes.size():
		fn.add_connection(in_nodes[ii], 0, n_out_p, ii)
	return n_out_p


func _add_base_z_and_slope_nodes(
	fn: VoxelGraphFunction,
	n_y_in: int,
	b2: float,
	b3: float,
	b4: float,
	pos_x: float
) -> Vector2i:
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4

	var n_dya: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x, 580))
	fn.set_node_param(n_dya, 0, "y - %.3f" % b2)
	fn.set_expression_node_inputs(n_dya, PackedStringArray(["y"]))
	fn.add_connection(n_y_in, 0, n_dya, 0)

	var n_dyb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x, 640))
	fn.set_node_param(n_dyb, 0, "y - %.3f" % b3)
	fn.set_expression_node_inputs(n_dyb, PackedStringArray(["y"]))
	fn.add_connection(n_y_in, 0, n_dyb, 0)

	var n_dyc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x, 700))
	fn.set_node_param(n_dyc, 0, "y - %.3f" % b4)
	fn.set_expression_node_inputs(n_dyc, PackedStringArray(["y"]))
	fn.add_connection(n_y_in, 0, n_dyc, 0)

	var n_sqa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 140, 580))
	fn.set_node_param(n_sqa, 0, "sqrt(dy * dy + 256.0)")
	fn.set_expression_node_inputs(n_sqa, PackedStringArray(["dy"]))
	fn.add_connection(n_dya, 0, n_sqa, 0)

	var n_sqb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 140, 640))
	fn.set_node_param(n_sqb, 0, "sqrt(dy * dy + 400.0)")
	fn.set_expression_node_inputs(n_sqb, PackedStringArray(["dy"]))
	fn.add_connection(n_dyb, 0, n_sqb, 0)

	var n_sqc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 140, 700))
	fn.set_node_param(n_sqc, 0, "sqrt(dy * dy + 400.0)")
	fn.set_expression_node_inputs(n_sqc, PackedStringArray(["dy"]))
	fn.add_connection(n_dyc, 0, n_sqc, 0)

	var n_ga: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 580))
	var g12: float = 0.5 * d12
	var ga_expr: String = ("(dy + sq) * %.6f" % g12) if g12 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g12))
	fn.set_node_param(n_ga, 0, ga_expr)
	fn.set_expression_node_inputs(n_ga, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dya, 0, n_ga, 0)
	fn.add_connection(n_sqa, 0, n_ga, 1)

	var n_gb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 640))
	var g23: float = 0.5 * d23
	var gb_expr: String = ("(dy + sq) * %.6f" % g23) if g23 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g23))
	fn.set_node_param(n_gb, 0, gb_expr)
	fn.set_expression_node_inputs(n_gb, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyb, 0, n_gb, 0)
	fn.add_connection(n_sqb, 0, n_gb, 1)

	var n_gc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 700))
	var g34: float = 0.5 * d34
	var gc_expr: String = ("(dy + sq) * %.6f" % g34) if g34 >= 0.0 else ("0.0 - (dy + sq) * %.6f" % absf(g34))
	fn.set_node_param(n_gc, 0, gc_expr)
	fn.set_expression_node_inputs(n_gc, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyc, 0, n_gc, 0)
	fn.add_connection(n_sqc, 0, n_gc, 1)

	var n_bz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 440, 620))
	fn.set_node_param(n_bz, 0, "ga + gb + gc - y * %.6f" % _s1)
	fn.set_expression_node_inputs(n_bz, PackedStringArray(["ga", "gb", "gc", "y"]))
	fn.add_connection(n_ga, 0, n_bz, 0)
	fn.add_connection(n_gb, 0, n_bz, 1)
	fn.add_connection(n_gc, 0, n_bz, 2)
	fn.add_connection(n_y_in, 0, n_bz, 3)

	var n_dra: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 770))
	fn.set_node_param(n_dra, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_dra, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dya, 0, n_dra, 0)
	fn.add_connection(n_sqa, 0, n_dra, 1)

	var n_drb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 830))
	fn.set_node_param(n_drb, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_drb, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyb, 0, n_drb, 0)
	fn.add_connection(n_sqb, 0, n_drb, 1)

	var n_drc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 280, 890))
	fn.set_node_param(n_drc, 0, "0.5 + 0.5 * dy / sq")
	fn.set_expression_node_inputs(n_drc, PackedStringArray(["dy", "sq"]))
	fn.add_connection(n_dyc, 0, n_drc, 0)
	fn.add_connection(n_sqc, 0, n_drc, 1)

	var s12_op: String = ("- dra * %.6f" % d12) if d12 >= 0.0 else ("+ dra * %.6f" % absf(d12))
	var s23_op: String = ("- drb * %.6f" % d23) if d23 >= 0.0 else ("+ drb * %.6f" % absf(d23))
	var s34_op: String = ("- drc * %.6f" % d34) if d34 >= 0.0 else ("+ drc * %.6f" % absf(d34))
	var n_sl: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(pos_x + 440, 820))
	fn.set_node_param(n_sl, 0, "%.6f %s %s %s" % [_s1, s12_op, s23_op, s34_op])
	fn.set_expression_node_inputs(n_sl, PackedStringArray(["dra", "drb", "drc"]))
	fn.add_connection(n_dra, 0, n_sl, 0)
	fn.add_connection(n_drb, 0, n_sl, 1)
	fn.add_connection(n_drc, 0, n_sl, 2)

	return Vector2i(n_bz, n_sl)


func build_surface_height_graph(voxel_scale: float = 1.0) -> VoxelGeneratorGraph:
	return build_voxel_generator_graph(voxel_scale, true)


func build_voxel_generator_graph(voxel_scale: float = 1.0, as_heightfield: bool = false) -> VoxelGeneratorGraph:
	var g := VoxelGeneratorGraph.new()
	g.use_optimized_execution_map = true
	if as_heightfield:
		g.use_subdivision = false
		g.sdf_clip_threshold = 1000000.0
	else:
		g.use_subdivision = true
		g.subdivision_size = 16
		g.sdf_clip_threshold = 2.0

	var fn: VoxelGraphFunction = g.get_main_function()
	var n_in_x: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(-340, 0))
	var n_in_y: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(-340, 80))
	var n_in_z: int = fn.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(-340, 160))
	var n_x: int = n_in_x
	var n_y: int = n_in_y
	var n_z: int = n_in_z
	var use_scale: bool = absf(voxel_scale - 1.0) > 0.001
	if use_scale:
		n_x = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 0))
		fn.set_node_param(n_x, 0, "vx * %.4f" % voxel_scale)
		fn.set_expression_node_inputs(n_x, PackedStringArray(["vx"]))
		fn.add_connection(n_in_x, 0, n_x, 0)

		if not as_heightfield:
			n_y = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 80))
			fn.set_node_param(n_y, 0, "vy * %.4f" % voxel_scale)
			fn.set_expression_node_inputs(n_y, PackedStringArray(["vy"]))
			fn.add_connection(n_in_y, 0, n_y, 0)

		n_z = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-180, 160))
		fn.set_node_param(n_z, 0, "vz * %.4f" % voxel_scale)
		fn.set_expression_node_inputs(n_z, PackedStringArray(["vz"]))
		fn.add_connection(n_in_z, 0, n_z, 0)

	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV

	# In 2D heightfield mode, derive exact base altitude y0 = compute_base_y(z) inside C++ SIMD (0.0001m accuracy!)
	if as_heightfield:
		var z2_pos: float = b2 * _s1
		var z3_pos: float = z2_pos + (b3 - b2) * _s2
		var z4_pos: float = z3_pos + (b4 - b3) * _s3
		var inv1: float = 1.0 / maxf(0.25, _s1)
		var inv2: float = 1.0 / maxf(0.25, _s2)
		var inv3: float = 1.0 / maxf(0.25, _s3)
		var inv4: float = 1.0 / maxf(0.25, _s4)
		var di12: float = inv2 - inv1
		var di23: float = inv3 - inv2
		var di34: float = inv4 - inv3
		var t12: String = ("+ max(0.0, nz - %.3f) * %.6f" % [z2_pos, di12]) if di12 >= 0.0 else ("- max(0.0, nz - %.3f) * %.6f" % [z2_pos, absf(di12)])
		var t23: String = ("+ max(0.0, nz - %.3f) * %.6f" % [z3_pos, di23]) if di23 >= 0.0 else ("- max(0.0, nz - %.3f) * %.6f" % [z3_pos, absf(di23)])
		var t34: String = ("+ max(0.0, nz - %.3f) * %.6f" % [z4_pos, di34]) if di34 >= 0.0 else ("- max(0.0, nz - %.3f) * %.6f" % [z4_pos, absf(di34)])
		var n_nz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-120, 240))
		fn.set_node_param(n_nz, 0, "0.0 - z")
		fn.set_expression_node_inputs(n_nz, PackedStringArray(["z"]))
		fn.add_connection(n_z, 0, n_nz, 0)

		var n_ylin: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(-60, 240))
		fn.set_node_param(n_ylin, 0, "nz * %.6f %s %s %s" % [inv1, t12, t23, t34])
		fn.set_expression_node_inputs(n_ylin, PackedStringArray(["nz"]))
		fn.add_connection(n_nz, 0, n_ylin, 0)

		# 2 Newton iterations solve compute_base_z_core(y) == z to < 0.0001m across all 4 stages
		var bz_sl_0: Vector2i = _add_base_z_and_slope_nodes(fn, n_ylin, b2, b3, b4, -400.0)
		var n_y1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(0, 240))
		fn.set_node_param(n_y1, 0, "(bz - z) / max(0.25, sl) + y")
		fn.set_expression_node_inputs(n_y1, PackedStringArray(["y", "bz", "z", "sl"]))
		fn.add_connection(n_ylin, 0, n_y1, 0)
		fn.add_connection(bz_sl_0.x, 0, n_y1, 1)
		fn.add_connection(n_z, 0, n_y1, 2)
		fn.add_connection(bz_sl_0.y, 0, n_y1, 3)

		var bz_sl_1: Vector2i = _add_base_z_and_slope_nodes(fn, n_y1, b2, b3, b4, -300.0)
		var n_y2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(60, 240))
		fn.set_node_param(n_y2, 0, "(bz - z) / max(0.25, sl) + y")
		fn.set_expression_node_inputs(n_y2, PackedStringArray(["y", "bz", "z", "sl"]))
		fn.add_connection(n_y1, 0, n_y2, 0)
		fn.add_connection(bz_sl_1.x, 0, n_y2, 1)
		fn.add_connection(n_z, 0, n_y2, 2)
		fn.add_connection(bz_sl_1.y, 0, n_y2, 3)
		n_y = n_y2

	var n_out: int = fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2(2260, 140))

	# Isotropic horizontal (x, z) mountain noises eliminate uphill stretching, pinched folds & worm-grooves!
	var n_m: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -240))
	fn.set_node_param(n_m, 0, noise_macro)
	fn.add_connection(n_x, 0, n_m, 0)
	fn.add_connection(n_z, 0, n_m, 1)

	var n_wx: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -140))
	fn.set_node_param(n_wx, 0, noise_warp_x)
	fn.add_connection(n_x, 0, n_wx, 0)
	fn.add_connection(n_z, 0, n_wx, 1)

	var n_wz: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -50))
	fn.set_node_param(n_wz, 0, noise_warp_y)
	fn.add_connection(n_x, 0, n_wz, 0)
	fn.add_connection(n_z, 0, n_wz, 1)

	var n_reg_n: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, 40))
	fn.set_node_param(n_reg_n, 0, noise_region)
	fn.add_connection(n_x, 0, n_reg_n, 0)
	fn.add_connection(n_z, 0, n_reg_n, 1)

	var n_d: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, 140))
	fn.set_node_param(n_d, 0, noise_detail)
	fn.add_connection(n_x, 0, n_d, 0)
	fn.add_connection(n_z, 0, n_d, 1)

	# Shape Randomness: 0.50 = exact baseline; <0.50 smooths into pure circular hills; >0.50 adds wild warping & rough noise
	# Calm curved FBM swirl when Realistic Geology is active so ridges stay straight, angular & tectonic (0.0 drift at default!)
	var rnd_lo: float = clampf((0.50 - hill_randomness) / 0.50, 0.0, 1.0)
	var rnd_hi: float = clampf((hill_randomness - 0.50) / 0.50, 0.0, 4.0)
	var geol_str: float = clampf(maxf(_max_realism, _max_massif), 0.0, 1.0)
	var warp_mult: float = ((1.0 - rnd_lo) + rnd_hi * 2.5) * (1.0 - 0.58 * geol_str * (1.0 - clampf(rnd_hi, 0.0, 1.0)))

	# Optional regional randomness rarity curve (true CDF area-percentile; 0% = 0 warp/roughness, 100% = full 2x!)
	var n_rnd_mod: int = -1
	if _curve_randomness != null:
		var n_ru: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(220, -210))
		fn.set_node_param(n_ru, 0, "clamp(0.5 + 0.537 * wx / sqrt(wx * wx + 0.080), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_ru, PackedStringArray(["wx"]))
		fn.add_connection(n_wx, 0, n_ru, 0)
		var n_rc: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(260, -210))
		fn.set_node_param(n_rc, 0, _curve_randomness)
		fn.add_connection(n_ru, 0, n_rc, 0)
		n_rnd_mod = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, -210))
		fn.set_node_param(n_rnd_mod, 0, "rc * 2.0")
		fn.set_expression_node_inputs(n_rnd_mod, PackedStringArray(["rc"]))
		fn.add_connection(n_rc, 0, n_rnd_mod, 0)

	# Gentle horizontal domain-warped coordinates (px, pz) for organic curving alpine ridges & valleys
	var wx_amp: float = 32.0 * warp_strength * warp_mult
	var wz_amp: float = 32.0 * warp_strength * warp_mult
	var n_px: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, -140))
	if n_rnd_mod != -1:
		fn.set_node_param(n_px, 0, "x + wx * rm * %.4f" % wx_amp)
		fn.set_expression_node_inputs(n_px, PackedStringArray(["x", "wx", "rm"]))
		fn.add_connection(n_x, 0, n_px, 0)
		fn.add_connection(n_wx, 0, n_px, 1)
		fn.add_connection(n_rnd_mod, 0, n_px, 2)
	else:
		fn.set_node_param(n_px, 0, "x + wx * %.4f" % wx_amp)
		fn.set_expression_node_inputs(n_px, PackedStringArray(["x", "wx"]))
		fn.add_connection(n_x, 0, n_px, 0)
		fn.add_connection(n_wx, 0, n_px, 1)

	var n_pz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, -50))
	if n_rnd_mod != -1:
		fn.set_node_param(n_pz, 0, "z + wz * rm * %.4f" % wz_amp)
		fn.set_expression_node_inputs(n_pz, PackedStringArray(["z", "wz", "rm"]))
		fn.add_connection(n_z, 0, n_pz, 0)
		fn.add_connection(n_wz, 0, n_pz, 1)
		fn.add_connection(n_rnd_mod, 0, n_pz, 2)
	else:
		fn.set_node_param(n_pz, 0, "z + wz * %.4f" % wz_amp)
		fn.set_expression_node_inputs(n_pz, PackedStringArray(["z", "wz"]))
		fn.add_connection(n_z, 0, n_pz, 0)
		fn.add_connection(n_wz, 0, n_pz, 1)

	var eff_spacing: float = hill_scale * pow(maxf(0.15, hill_height), 0.55) * hill_spacing * hill_spacing

	# Warped 2D ground geology noises: massif shoulders, hill prominence, smaller hills & ridges
	var n_zn_raw: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -260))
	fn.set_node_param(n_zn_raw, 0, noise_zone)
	fn.add_connection(n_px, 0, n_zn_raw, 0)
	fn.add_connection(n_pz, 0, n_zn_raw, 1)

	var n_st: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -100))
	fn.set_node_param(n_st, 0, noise_style)
	fn.add_connection(n_px, 0, n_st, 0)
	fn.add_connection(n_pz, 0, n_st, 1)

	var n_bld: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(480, -20))
	fn.set_node_param(n_bld, 0, noise_boulder)
	fn.add_connection(n_px, 0, n_bld, 0)
	fn.add_connection(n_pz, 0, n_bld, 1)

	# Diagonal rotated ground coordinates for natural cross-slope alpine ridges & spurs
	var n_rx: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(480, 60))
	fn.set_node_param(n_rx, 0, "px + pz * 0.42")
	fn.set_expression_node_inputs(n_rx, PackedStringArray(["px", "pz"]))
	fn.add_connection(n_px, 0, n_rx, 0)
	fn.add_connection(n_pz, 0, n_rx, 1)

	var n_rz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(480, 140))
	fn.set_node_param(n_rz, 0, "pz - px * 0.35")
	fn.set_expression_node_inputs(n_rz, PackedStringArray(["px", "pz"]))
	fn.add_connection(n_px, 0, n_rz, 0)
	fn.add_connection(n_pz, 0, n_rz, 1)

	var n_r: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, 100))
	fn.set_node_param(n_r, 0, noise_ridge)
	fn.add_connection(n_rx, 0, n_r, 0)
	fn.add_connection(n_rz, 0, n_r, 1)

	# Deeply meandering, organic stage transition weights ta, tb, tc (matches voxel_terrain.gdshader & world_features.gd 1:1!)
	var n_b1_off: int = _add_stage1_border_offset_node(fn, n_x, n_z, 320.0)
	var n_y_ta: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(95, 350))
	fn.set_node_param(n_y_ta, 0, "y - off")
	fn.set_expression_node_inputs(n_y_ta, PackedStringArray(["y", "off"]))
	fn.add_connection(n_y, 0, n_y_ta, 0)
	fn.add_connection(n_b1_off, 0, n_y_ta, 1)

	var n_ta: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(160, 350))
	fn.set_node_param(n_ta, 0, bounds.II - 14.0)
	fn.set_node_param(n_ta, 1, bounds.II + 46.0)
	fn.add_connection(n_y_ta, 0, n_ta, 0)

	var n_b3_w: int = _add_border_warp_node(fn, n_x, n_z, 1.35, 210.0, 415.0)
	var n_y_tb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(95, 430))
	fn.set_node_param(n_y_tb, 0, "y + bw")
	fn.set_expression_node_inputs(n_y_tb, PackedStringArray(["y", "bw"]))
	fn.add_connection(n_y, 0, n_y_tb, 0)
	fn.add_connection(n_b3_w, 0, n_y_tb, 1)

	var n_tb: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(160, 430))
	fn.set_node_param(n_tb, 0, bounds.III - 60.0)
	fn.set_node_param(n_tb, 1, bounds.III + 65.0)
	fn.add_connection(n_y_tb, 0, n_tb, 0)

	var n_b4_w: int = _add_border_warp_node(fn, n_x, n_z, 3.85, 240.0, 495.0)
	var n_y_tc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(95, 510))
	fn.set_node_param(n_y_tc, 0, "y + bw")
	fn.set_expression_node_inputs(n_y_tc, PackedStringArray(["y", "bw"]))
	fn.add_connection(n_y, 0, n_y_tc, 0)
	fn.add_connection(n_b4_w, 0, n_y_tc, 1)

	var n_tc: int = fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2(160, 510))
	fn.set_node_param(n_tc, 0, bounds.IV - 65.0)
	fn.set_node_param(n_tc, 1, bounds.IV + 75.0)
	fn.add_connection(n_y_tc, 0, n_tc, 0)

	# Exclusive stage blend weights (pure-letter names, zero parentheses!)
	var n_wa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 350))
	fn.set_node_param(n_wa, 0, "1.0 - ta")
	fn.set_expression_node_inputs(n_wa, PackedStringArray(["ta"]))
	fn.add_connection(n_ta, 0, n_wa, 0)

	var n_wb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 420))
	fn.set_node_param(n_wb, 0, "ta - ta * tb")
	fn.set_expression_node_inputs(n_wb, PackedStringArray(["ta", "tb"]))
	fn.add_connection(n_ta, 0, n_wb, 0)
	fn.add_connection(n_tb, 0, n_wb, 1)

	var n_wc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(300, 490))
	fn.set_node_param(n_wc, 0, "tb - tb * tc")
	fn.set_expression_node_inputs(n_wc, PackedStringArray(["tb", "tc"]))
	fn.add_connection(n_tb, 0, n_wc, 0)
	fn.add_connection(n_tc, 0, n_wc, 1)

	# Per-Stage Multi-Preset Sequential Mixing parameter nodes (0% bottom -> 100% top along each stage!)
	var n_p_hh: int = -1
	var n_p_bi: int = -1
	var n_p_rl: int = -1
	var n_p_rw: int = -1
	var n_p_ms: int = -1
	var n_p_mw: int = -1
	var n_p_cl: int = -1
	var n_p_gl: int = -1
	var n_p_sp: int = -1
	var n_p_st: int = -1
	var n_p_rnd: int = -1
	if _has_stage_mix:
		var sub_weights: Dictionary = {}
		var entry_biome_weights: Dictionary = {}
		var sw_y: float = 700.0
		var n_bm_u: int = -1
		if _needs_biome_mix_noise():
			var n_bm_raw: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(50, 670))
			fn.set_node_param(n_bm_raw, 0, noise_biome_mix)
			fn.add_connection(n_x, 0, n_bm_raw, 0)
			fn.add_connection(n_z, 0, n_bm_raw, 1)
			n_bm_u = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(115, 670))
			fn.set_node_param(n_bm_u, 0, "clamp(0.5 + 0.58 * b, 0.0, 1.0)")
			fn.set_expression_node_inputs(n_bm_u, PackedStringArray(["b"]))
			fn.add_connection(n_bm_raw, 0, n_bm_u, 0)

		for sk in ["s1", "s2", "s3", "s4"]:
			if not _stage_mix_profiles.has(sk):
				continue
			var entries: Array = _stage_mix_profiles[sk]
			# Build per-entry 2D sub-biome weights if any altitude zone card has 2..3 biomes enabled
			var ebw_list: Array = []
			for ei in entries.size():
				var sub_b: Array = (entries[ei] as Dictionary).get("biomes", []) as Array
				if sub_b.size() < 2 or n_bm_u == -1:
					ebw_list.append([])
					continue
				var bhw: float = 0.065
				var inv_bspan: float = 1.0 / (bhw * 2.0)
				if sub_b.size() == 2:
					var bc0: float = float(sub_b[0]["w"])
					var boff0: float = (bc0 - bhw) * inv_bspan
					var n_bt1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(175, sw_y))
					var bt1_expr: String = ("clamp(b * %.4f - %.4f, 0.0, 1.0)" % [inv_bspan, boff0]) if boff0 >= 0.0 else ("clamp(b * %.4f + %.4f, 0.0, 1.0)" % [inv_bspan, absf(boff0)])
					fn.set_node_param(n_bt1, 0, bt1_expr)
					fn.set_expression_node_inputs(n_bt1, PackedStringArray(["b"]))
					fn.add_connection(n_bm_u, 0, n_bt1, 0)
					var n_bm1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(235, sw_y))
					fn.set_node_param(n_bm1, 0, "(3.0 - 2.0 * t) * t * t")
					fn.set_expression_node_inputs(n_bm1, PackedStringArray(["t"]))
					fn.add_connection(n_bt1, 0, n_bm1, 0)
					var n_bm0: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(235, sw_y + 24.0))
					fn.set_node_param(n_bm0, 0, "1.0 - m")
					fn.set_expression_node_inputs(n_bm0, PackedStringArray(["m"]))
					fn.add_connection(n_bm1, 0, n_bm0, 0)
					ebw_list.append([n_bm0, n_bm1])
					sw_y += 50.0
				else:
					var bc0: float = float(sub_b[0]["w"])
					var bc1: float = bc0 + float(sub_b[1]["w"])
					var boff0: float = (bc0 - bhw) * inv_bspan
					var boff1: float = (bc1 - bhw) * inv_bspan
					var n_bt1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(175, sw_y))
					var bt1_expr: String = ("clamp(b * %.4f - %.4f, 0.0, 1.0)" % [inv_bspan, boff0]) if boff0 >= 0.0 else ("clamp(b * %.4f + %.4f, 0.0, 1.0)" % [inv_bspan, absf(boff0)])
					fn.set_node_param(n_bt1, 0, bt1_expr)
					fn.set_expression_node_inputs(n_bt1, PackedStringArray(["b"]))
					fn.add_connection(n_bm_u, 0, n_bt1, 0)
					var n_bs1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(235, sw_y))
					fn.set_node_param(n_bs1, 0, "(3.0 - 2.0 * t) * t * t")
					fn.set_expression_node_inputs(n_bs1, PackedStringArray(["t"]))
					fn.add_connection(n_bt1, 0, n_bs1, 0)
					var n_bt2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(175, sw_y + 26.0))
					var bt2_expr: String = ("clamp(b * %.4f - %.4f, 0.0, 1.0)" % [inv_bspan, boff1]) if boff1 >= 0.0 else ("clamp(b * %.4f + %.4f, 0.0, 1.0)" % [inv_bspan, absf(boff1)])
					fn.set_node_param(n_bt2, 0, bt2_expr)
					fn.set_expression_node_inputs(n_bt2, PackedStringArray(["b"]))
					fn.add_connection(n_bm_u, 0, n_bt2, 0)
					var n_bs2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(235, sw_y + 26.0))
					fn.set_node_param(n_bs2, 0, "(3.0 - 2.0 * t) * t * t")
					fn.set_expression_node_inputs(n_bs2, PackedStringArray(["t"]))
					fn.add_connection(n_bt2, 0, n_bs2, 0)
					var n_bm0: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(295, sw_y))
					fn.set_node_param(n_bm0, 0, "1.0 - s")
					fn.set_expression_node_inputs(n_bm0, PackedStringArray(["s"]))
					fn.add_connection(n_bs1, 0, n_bm0, 0)
					var n_bm1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(295, sw_y + 26.0))
					fn.set_node_param(n_bm1, 0, "sa - sb")
					fn.set_expression_node_inputs(n_bm1, PackedStringArray(["sa", "sb"]))
					fn.add_connection(n_bs1, 0, n_bm1, 0)
					fn.add_connection(n_bs2, 0, n_bm1, 1)
					ebw_list.append([n_bm0, n_bm1, n_bs2])
					sw_y += 62.0
			entry_biome_weights[sk] = ebw_list

			if entries.size() < 2:
				continue
			var win: Vector2 = _stage_alt_window(sk)
			var z_lo: float = compute_base_z_core(win.x)
			var z_hi: float = compute_base_z_core(win.y)
			var inv_zspan: float = 1.0 / maxf(1.0, z_lo - z_hi)
			var z_off: float = z_lo * inv_zspan
			var n_u_src: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(170, sw_y))
			var u_src_expr: String = ("clamp(%.6f - z * %.6f, 0.0, 1.0)" % [z_off, inv_zspan]) if z_off >= 0.0 else ("clamp(0.0 - %.6f - z * %.6f, 0.0, 1.0)" % [absf(z_off), inv_zspan])
			fn.set_node_param(n_u_src, 0, u_src_expr)
			fn.set_expression_node_inputs(n_u_src, PackedStringArray(["z"]))
			fn.add_connection(n_z, 0, n_u_src, 0)

			var is_smooth: bool = bool(_stage_mix_smooth.get(sk, false))
			var n_u_eff: int = n_u_src
			if is_smooth and n_bm_u != -1:
				n_u_eff = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(215, sw_y))
				fn.set_node_param(n_u_eff, 0, "clamp(u + b * 0.24 - 0.12, 0.0, 1.0)")
				fn.set_expression_node_inputs(n_u_eff, PackedStringArray(["u", "b"]))
				fn.add_connection(n_u_src, 0, n_u_eff, 0)
				fn.add_connection(n_bm_u, 0, n_u_eff, 1)

			var hw: float = 0.20 if is_smooth else 0.05
			var inv_span: float = 1.0 / (hw * 2.0)
			if entries.size() == 2:
				var c0: float = float(entries[0]["w"])
				var uoff0: float = (c0 - hw) * inv_span
				var n_t1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(260, sw_y))
				var t1_expr: String = ("clamp(u * %.4f - %.4f, 0.0, 1.0)" % [inv_span, uoff0]) if uoff0 >= 0.0 else ("clamp(u * %.4f + %.4f, 0.0, 1.0)" % [inv_span, absf(uoff0)])
				fn.set_node_param(n_t1, 0, t1_expr)
				fn.set_expression_node_inputs(n_t1, PackedStringArray(["u"]))
				fn.add_connection(n_u_eff, 0, n_t1, 0)
				var n_m1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(330, sw_y))
				fn.set_node_param(n_m1, 0, "(3.0 - 2.0 * t) * t * t")
				fn.set_expression_node_inputs(n_m1, PackedStringArray(["t"]))
				fn.add_connection(n_t1, 0, n_m1, 0)
				var n_m0: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(330, sw_y + 30.0))
				fn.set_node_param(n_m0, 0, "1.0 - m")
				fn.set_expression_node_inputs(n_m0, PackedStringArray(["m"]))
				fn.add_connection(n_m1, 0, n_m0, 0)
				sub_weights[sk] = [n_m0, n_m1]
				sw_y += 70.0
			elif entries.size() >= 3:
				var c0: float = float(entries[0]["w"])
				var c1: float = c0 + float(entries[1]["w"])
				var uoff0: float = (c0 - hw) * inv_span
				var uoff1: float = (c1 - hw) * inv_span
				var n_t1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(260, sw_y))
				var t1_expr: String = ("clamp(u * %.4f - %.4f, 0.0, 1.0)" % [inv_span, uoff0]) if uoff0 >= 0.0 else ("clamp(u * %.4f + %.4f, 0.0, 1.0)" % [inv_span, absf(uoff0)])
				fn.set_node_param(n_t1, 0, t1_expr)
				fn.set_expression_node_inputs(n_t1, PackedStringArray(["u"]))
				fn.add_connection(n_u_eff, 0, n_t1, 0)
				var n_s1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(320, sw_y))
				fn.set_node_param(n_s1, 0, "(3.0 - 2.0 * t) * t * t")
				fn.set_expression_node_inputs(n_s1, PackedStringArray(["t"]))
				fn.add_connection(n_t1, 0, n_s1, 0)

				var n_t2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(260, sw_y + 35.0))
				var t2_expr: String = ("clamp(u * %.4f - %.4f, 0.0, 1.0)" % [inv_span, uoff1]) if uoff1 >= 0.0 else ("clamp(u * %.4f + %.4f, 0.0, 1.0)" % [inv_span, absf(uoff1)])
				fn.set_node_param(n_t2, 0, t2_expr)
				fn.set_expression_node_inputs(n_t2, PackedStringArray(["u"]))
				fn.add_connection(n_u_eff, 0, n_t2, 0)
				var n_s2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(320, sw_y + 35.0))
				fn.set_node_param(n_s2, 0, "(3.0 - 2.0 * t) * t * t")
				fn.set_expression_node_inputs(n_s2, PackedStringArray(["t"]))
				fn.add_connection(n_t2, 0, n_s2, 0)

				var n_m0: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(380, sw_y))
				fn.set_node_param(n_m0, 0, "1.0 - s")
				fn.set_expression_node_inputs(n_m0, PackedStringArray(["s"]))
				fn.add_connection(n_s1, 0, n_m0, 0)
				var n_m1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(380, sw_y + 30.0))
				fn.set_node_param(n_m1, 0, "sa - sb")
				fn.set_expression_node_inputs(n_m1, PackedStringArray(["sa", "sb"]))
				fn.add_connection(n_s1, 0, n_m1, 0)
				fn.add_connection(n_s2, 0, n_m1, 1)
				sub_weights[sk] = [n_m0, n_m1, n_s2]
				sw_y += 95.0

		var n_wam: int = n_wa
		var n_wac: int = -1
		var n_wbm: int = n_wb
		var n_wbc: int = -1
		var n_wcm: int = n_wc
		var n_wcc: int = -1
		var n_tcm: int = n_tc
		var n_tcc: int = -1

		n_p_hh = _build_stage_mix_param_node(fn, "hillHeight", hill_height, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 960.0)
		n_p_bi = _build_stage_mix_param_node(fn, "biomeBalance", biome_balance, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1020.0)
		n_p_rl = _build_stage_mix_param_node(fn, "terrainRealism", terrain_realism, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1080.0)
		n_p_ms = _build_stage_mix_param_node(fn, "massifArchitecture", massif_architecture, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1140.0)
		n_p_cl = _build_stage_mix_param_node(fn, "cliffHeadwalls", cliff_headwalls, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1200.0)
		n_p_gl = _build_stage_mix_param_node(fn, "erosionGullies", erosion_gullies, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1260.0)
		n_p_sp = _build_stage_mix_param_node(fn, "hillSpikiness", hill_spikiness, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1320.0)
		n_p_st = _build_stage_mix_param_node(fn, "stackedHillChance", stacked_hill_chance, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1380.0)
		n_p_rnd = _build_stage_mix_param_node(fn, "hillRandomness", hill_randomness, n_wa, n_wam, n_wac, n_wb, n_wbm, n_wbc, n_wc, n_wcm, n_wcc, n_tc, n_tcm, n_tcc, sub_weights, entry_biome_weights, 1440.0)
		if n_p_rl != -1:
			n_p_rw = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(640, 1080))
			fn.set_node_param(n_p_rw, 0, "clamp(rl, 0.0, 1.0)")
			fn.set_expression_node_inputs(n_p_rw, PackedStringArray(["rl"]))
			fn.add_connection(n_p_rl, 0, n_p_rw, 0)
		if n_p_ms != -1:
			n_p_mw = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(640, 1140))
			fn.set_node_param(n_p_mw, 0, "clamp(ms, 0.0, 1.0)")
			fn.set_expression_node_inputs(n_p_mw, PackedStringArray(["ms"]))
			fn.add_connection(n_p_ms, 0, n_p_mw, 0)

	# Blend macro & zone hill fields toward pure smooth circular domes when hillRandomness < 0.50 (global OR per-stage Circles!)
	var n_m_eff: int = n_m
	var n_zn: int = n_zn_raw
	if _max_rnd_lo > 0.001:
		var c_freq: float = TAU / maxf(40.0, 155.0 * eff_spacing)
		var n_mc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(260, -280))
		fn.set_node_param(n_mc, 0, "sin(x * %.6f + 1.570796) * sin(z * %.6f + 1.570796) * 0.95" % [c_freq, c_freq])
		fn.set_expression_node_inputs(n_mc, PackedStringArray(["x", "z"]))
		fn.add_connection(n_x, 0, n_mc, 0)
		fn.add_connection(n_z, 0, n_mc, 1)

		var cz_freq: float = TAU / maxf(40.0, 125.0 * hill_scale)
		var n_zc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(600, -260))
		fn.set_node_param(n_zc, 0, "sin(px * %.6f + 1.570796) * sin(pz * %.6f + 1.570796) * 0.85" % [cz_freq, cz_freq])
		fn.set_expression_node_inputs(n_zc, PackedStringArray(["px", "pz"]))
		fn.add_connection(n_px, 0, n_zc, 0)
		fn.add_connection(n_pz, 0, n_zc, 1)

		if n_p_rnd != -1:
			var n_rlo: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(640, 1440))
			fn.set_node_param(n_rlo, 0, "clamp((0.50 - prnd) / 0.50, 0.0, 1.0)")
			fn.set_expression_node_inputs(n_rlo, PackedStringArray(["prnd"]))
			fn.add_connection(n_p_rnd, 0, n_rlo, 0)

			var n_mb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(380, -280))
			fn.set_node_param(n_mb, 0, "m - m * rlo + mc * rlo")
			fn.set_expression_node_inputs(n_mb, PackedStringArray(["m", "mc", "rlo"]))
			fn.add_connection(n_m, 0, n_mb, 0)
			fn.add_connection(n_mc, 0, n_mb, 1)
			fn.add_connection(n_rlo, 0, n_mb, 2)
			n_m_eff = n_mb

			var n_zb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(700, -260))
			fn.set_node_param(n_zb, 0, "zn - zn * rlo + zc * rlo")
			fn.set_expression_node_inputs(n_zb, PackedStringArray(["zn", "zc", "rlo"]))
			fn.add_connection(n_zn_raw, 0, n_zb, 0)
			fn.add_connection(n_zc, 0, n_zb, 1)
			fn.add_connection(n_rlo, 0, n_zb, 2)
			n_zn = n_zb
		else:
			var n_mb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(380, -280))
			fn.set_node_param(n_mb, 0, "m * %.4f + mc * %.4f" % [1.0 - rnd_lo, rnd_lo])
			fn.set_expression_node_inputs(n_mb, PackedStringArray(["m", "mc"]))
			fn.add_connection(n_m, 0, n_mb, 0)
			fn.add_connection(n_mc, 0, n_mb, 1)
			n_m_eff = n_mb

			var n_zb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(700, -260))
			fn.set_node_param(n_zb, 0, "zn * %.4f + zc * %.4f" % [1.0 - rnd_lo, rnd_lo])
			fn.set_expression_node_inputs(n_zb, PackedStringArray(["zn", "zc"]))
			fn.add_connection(n_zn_raw, 0, n_zb, 0)
			fn.add_connection(n_zc, 0, n_zb, 1)
			n_zn = n_zb

	# Optional Hill Height rarity curve (TRUE area-percentile CDF; Y=0% -> flat plain, Y=100% -> full slider height!)
	var n_hc_mod: int = -1
	if _curve_height != null:
		var n_hr: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(540, -350))
		fn.set_node_param(n_hr, 0, "zn * 0.40 - m * 0.60")
		fn.set_expression_node_inputs(n_hr, PackedStringArray(["zn", "m"]))
		fn.add_connection(n_zn, 0, n_hr, 0)
		fn.add_connection(n_m_eff, 0, n_hr, 1)
		var n_hu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(600, -350))
		fn.set_node_param(n_hu, 0, "clamp(0.5 + 0.534 * hr / sqrt(hr * hr + 0.048), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_hu, PackedStringArray(["hr"]))
		fn.add_connection(n_hr, 0, n_hu, 0)
		n_hc_mod = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(660, -350))
		fn.set_node_param(n_hc_mod, 0, _curve_height)
		fn.add_connection(n_hu, 0, n_hc_mod, 0)

	# EXACT analytical base_z(y) and analytic derivative slope(y) — ZERO Curve overshoot, ZERO unary minus, ZERO ident-op-paren!
	var bz_sl: Vector2i = _add_base_z_and_slope_nodes(fn, n_y, b2, b3, b4, 220.0)
	var n_bz: int = bz_sl.x
	var n_sl: int = bz_sl.y

	var n_base: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 720))
	fn.set_node_param(n_base, 0, "(z - bz) / sqrt(1.0 + sl * sl)")
	fn.set_expression_node_inputs(n_base, PackedStringArray(["z", "bz", "sl"]))
	fn.add_connection(n_z, 0, n_base, 0)
	fn.add_connection(n_bz, 0, n_base, 1)
	fn.add_connection(n_sl, 0, n_base, 2)

	# Spawn clearing calm factor
	var neg_spawn_z: float = -_spawn_z
	var dz_expr: String = ("z + %.3f" % neg_spawn_z) if neg_spawn_z >= 0.0 else ("z - %.3f" % absf(neg_spawn_z))
	var n_dz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(460, 440))
	fn.set_node_param(n_dz, 0, dz_expr)
	fn.set_expression_node_inputs(n_dz, PackedStringArray(["z"]))
	fn.add_connection(n_z, 0, n_dz, 0)

	var n_calm: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(600, 440))
	fn.set_node_param(n_calm, 0, "clamp((sqrt(x * x + dz * dz) - 14.0) / 28.0, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_calm, PackedStringArray(["x", "dz"]))
	fn.add_connection(n_x, 0, n_calm, 0)
	fn.add_connection(n_dz, 0, n_calm, 1)

	# Scattered mini-biome regions (broad calm walkable alpine basins vs dense tall hill massifs)
	# Smooth broad transition (no narrow abs(p) cuts slicing through hills!)
	var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
	var rg_off_base: float = 0.06 + 0.16 * (pass_width - 1.0)
	var rg_off: float = rg_off_base - 0.28 * biome_balance
	var n_rg_lin: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(520, 310))
	if n_p_bi != -1:
		var rg_b_str: String = ("reg + %.4f - 0.28 * pbi" % rg_off_base) if rg_off_base >= 0.0 else ("reg - %.4f - 0.28 * pbi" % absf(rg_off_base))
		fn.set_node_param(n_rg_lin, 0, "max(%.4f, clamp((%s) / 0.44, 0.0, 1.0))" % [gentle_floor, rg_b_str])
		fn.set_expression_node_inputs(n_rg_lin, PackedStringArray(["reg", "pbi"]))
		fn.add_connection(n_reg_n, 0, n_rg_lin, 0)
		fn.add_connection(n_p_bi, 0, n_rg_lin, 1)
	else:
		var rg_inner: String = ("reg + %.4f" % rg_off) if rg_off >= 0.0 else ("reg - %.4f" % absf(rg_off))
		fn.set_node_param(n_rg_lin, 0, "max(%.4f, clamp((%s) / 0.44, 0.0, 1.0))" % [gentle_floor, rg_inner])
		fn.set_expression_node_inputs(n_rg_lin, PackedStringArray(["reg"]))
		fn.add_connection(n_reg_n, 0, n_rg_lin, 0)

	var n_rg: int = -1
	if _curve_biome != null:
		# True area-percentile CDF for Walkable <-> Steep Biome graph: X = area %, Y = Steep Cliff Intensity (1 - rg)
		var b_shift: float = 0.28 * biome_balance - 0.16 * (pass_width - 1.0)
		var n_bs: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(560, 310))
		if n_p_bi != -1:
			var pw_off: float = -0.16 * (pass_width - 1.0)
			var bs_p: String = "0.28 * pbi - reg"
			if pw_off > 0.00001:
				bs_p = "0.28 * pbi + %.4f - reg" % pw_off
			elif pw_off < -0.00001:
				bs_p = "0.28 * pbi - %.4f - reg" % absf(pw_off)
			fn.set_node_param(n_bs, 0, bs_p)
			fn.set_expression_node_inputs(n_bs, PackedStringArray(["pbi", "reg"]))
			fn.add_connection(n_p_bi, 0, n_bs, 0)
			fn.add_connection(n_reg_n, 0, n_bs, 1)
		else:
			var bs_expr: String = ("%.4f - reg" % b_shift) if b_shift >= 0.0 else ("0.0 - %.4f - reg" % absf(b_shift))
			fn.set_node_param(n_bs, 0, bs_expr)
			fn.set_expression_node_inputs(n_bs, PackedStringArray(["reg"]))
			fn.add_connection(n_reg_n, 0, n_bs, 0)
		var n_bi: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(620, 310))
		fn.set_node_param(n_bi, 0, "clamp(0.5 + 0.537 * bs / sqrt(bs * bs + 0.080), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_bi, PackedStringArray(["bs"]))
		fn.add_connection(n_bs, 0, n_bi, 0)
		var n_bc: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(680, 310))
		fn.set_node_param(n_bc, 0, _curve_biome)
		fn.add_connection(n_bi, 0, n_bc, 0)
		n_rg = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(740, 310))
		fn.set_node_param(n_rg, 0, "1.0 - bc")
		fn.set_expression_node_inputs(n_rg, PackedStringArray(["bc"]))
		fn.add_connection(n_bc, 0, n_rg, 0)
	else:
		n_rg = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(680, 310))
		fn.set_node_param(n_rg, 0, "(3.0 - 2.0 * rt) * rt * rt")
		fn.set_expression_node_inputs(n_rg, PackedStringArray(["rt"]))
		fn.add_connection(n_rg_lin, 0, n_rg, 0)

	# Broad gently-sloped mountain massif footprint cm in [0, 1] (wide 0.72 apron eliminates vertical thumb/stump edges!)
	# When hill_spacing > 1.0, lift massif emergence threshold so distinct hills pull apart with real open valleys between them!
	var sep_lift: float = (hill_spacing - 1.0) * 0.24
	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base_no_bi: float = -0.02 - cov_shift + sep_lift
	var zn_base: float = zn_base_no_bi - 0.14 * biome_balance
	var n_zn_th: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(820, -290))
	if n_p_bi != -1:
		var zn_h0: String = ("%.4f" % zn_base_no_bi) if zn_base_no_bi >= 0.0 else ("0.0 - %.4f" % absf(zn_base_no_bi))
		fn.set_node_param(n_zn_th, 0, "%s - 0.14 * pbi + 0.22 * rg - tb * 0.07 - tc * 0.07" % zn_h0)
		fn.set_expression_node_inputs(n_zn_th, PackedStringArray(["pbi", "rg", "tb", "tc"]))
		fn.add_connection(n_p_bi, 0, n_zn_th, 0)
		fn.add_connection(n_rg, 0, n_zn_th, 1)
		fn.add_connection(n_tb, 0, n_zn_th, 2)
		fn.add_connection(n_tc, 0, n_zn_th, 3)
	else:
		var zn_head: String = ("%.4f" % zn_base) if zn_base >= 0.0 else ("0.0 - %.4f" % absf(zn_base))
		fn.set_node_param(n_zn_th, 0, "%s + 0.22 * rg - tb * 0.07 - tc * 0.07" % zn_head)
		fn.set_expression_node_inputs(n_zn_th, PackedStringArray(["rg", "tb", "tc"]))
		fn.add_connection(n_rg, 0, n_zn_th, 0)
		fn.add_connection(n_tb, 0, n_zn_th, 1)
		fn.add_connection(n_tc, 0, n_zn_th, 2)

	var n_cliff_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(920, -270))
	fn.set_node_param(n_cliff_t, 0, "clamp((zn - th) / 0.72, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_cliff_t, PackedStringArray(["zn", "th"]))
	fn.add_connection(n_zn, 0, n_cliff_t, 0)
	fn.add_connection(n_zn_th, 0, n_cliff_t, 1)

	var has_s1_mix: bool = _stage_mix_profiles.has("s1")
	var has_s4_mix: bool = _stage_mix_profiles.has("s4")
	var n_ta_eff: int = n_calm if has_s1_mix else n_ta

	var n_cliff: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1020, -270))
	fn.set_node_param(n_cliff, 0, "(3.0 - 2.0 * ct) * ct * ct * ta * calm")
	fn.set_expression_node_inputs(n_cliff, PackedStringArray(["ct", "ta", "calm"]))
	fn.add_connection(n_cliff_t, 0, n_cliff, 0)
	fn.add_connection(n_ta_eff, 0, n_cliff, 1)
	fn.add_connection(n_calm, 0, n_cliff, 2)

	var sc: float = stage_contrast
	var hh: float = hill_height
	var cr: float = cliff_relief
	var spike_delta: float = (hill_spikiness - 0.50) * 2.0
	var r_eps: float = maxf(0.002, 0.14 - minf(spike_delta, 1.0) * 0.134) if spike_delta >= 0.0 else (0.14 - spike_delta * 0.28)
	var rs: float = ridge_sharpness * hh * (1.0 + spike_delta * 0.85) * (1.0 - rnd_lo * 0.85)
	var sr: float = surface_roughness * ((1.0 - rnd_lo) + rnd_hi * 2.4)
	var bh: float = bastion_height * hh * (1.0 + minf(0.0, spike_delta) * 0.42)
	var bs: float = boulder_strength * hh * (1.0 + (hill_variation - 0.50) * 0.85) * (1.0 - rnd_lo * 0.85 + rnd_hi * 0.65)
	var rg_damp_m: float = clampf(0.68 * pass_flatness, 0.0, 0.82)
	var rg_damp_b: float = clampf(0.82 * pass_flatness, 0.0, 0.92)
	var rg_damp_c2: float = clampf(0.90 * pass_flatness, 0.0, 0.96)
	var rg_damp_c3: float = clampf(0.76 * pass_flatness, 0.0, 0.88)
	var rg_damp_c4: float = clampf(0.62 * pass_flatness, 0.0, 0.78)

	# Smooth knoll, rounded-to-spiky ridge spine & small-vs-big hill variation
	var n_bp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, -20))
	fn.set_node_param(n_bp, 0, "clamp((bld + 0.40) / 0.90, 0.0, 1.0)")
	fn.set_expression_node_inputs(n_bp, PackedStringArray(["bld"]))
	fn.add_connection(n_bld, 0, n_bp, 0)

	var n_rp_raw: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 40))
	fn.set_node_param(n_rp_raw, 0, "clamp((0.74 - sqrt(r * r + %.5f)) / 0.56, 0.0, 1.0)" % r_eps)
	fn.set_expression_node_inputs(n_rp_raw, PackedStringArray(["r"]))
	fn.add_connection(n_r, 0, n_rp_raw, 0)

	var n_rp: int = n_rp_raw
	if _curve_spikiness != null:
		var n_rpu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(880, 40))
		fn.set_node_param(n_rpu, 0, "clamp(0.5 + 0.534 * (rp - 0.38) / sqrt((rp - 0.38) * (rp - 0.38) + 0.045), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_rpu, PackedStringArray(["rp"]))
		fn.add_connection(n_rp_raw, 0, n_rpu, 0)
		n_rp = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(930, 40))
		fn.set_node_param(n_rp, 0, _curve_spikiness)
		fn.add_connection(n_rpu, 0, n_rp, 0)

	# Hill Variation (small <-> big hill prominence; at default 0.50 & linear curve -> exact 0.62 + 0.72 * clamp((st+0.40)/0.80))
	var v_spread_raw: float = 0.72 * (hill_variation / 0.50)
	var v_base: float = maxf(0.08, 0.98 - 0.5 * v_spread_raw)
	var v_spread: float = (0.98 + 0.5 * v_spread_raw) - v_base
	var n_pi: int = -1
	if _curve_variation != null:
		var n_vu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(780, 100))
		fn.set_node_param(n_vu, 0, "clamp(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_vu, PackedStringArray(["st"]))
		fn.add_connection(n_st, 0, n_vu, 0)
		var n_vc: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(840, 100))
		fn.set_node_param(n_vc, 0, _curve_variation)
		fn.add_connection(n_vu, 0, n_vc, 0)
		n_pi = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(900, 100))
		fn.set_node_param(n_pi, 0, "%.4f + %.4f * vc" % [v_base, v_spread])
		fn.set_expression_node_inputs(n_pi, PackedStringArray(["vc"]))
		fn.add_connection(n_vc, 0, n_pi, 0)
	else:
		n_pi = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(840, 100))
		fn.set_node_param(n_pi, 0, "%.4f + %.4f * clamp((st + 0.40) / 0.80, 0.0, 1.0)" % [v_base, v_spread])
		fn.set_expression_node_inputs(n_pi, PackedStringArray(["st"]))
		fn.add_connection(n_st, 0, n_pi, 0)

	# Optional Hill Size rarity curve (true CDF area-percentile: 0% = pure compact hills, 100% = pure wide massifs!)
	var n_sz_c: int = -1
	if _curve_scale != null:
		var n_su: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(780, -100))
		fn.set_node_param(n_su, 0, "clamp(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_su, PackedStringArray(["st"]))
		fn.add_connection(n_st, 0, n_su, 0)
		n_sz_c = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(860, -100))
		fn.set_node_param(n_sz_c, 0, _curve_scale)
		fn.add_connection(n_su, 0, n_sz_c, 0)

	# Stage-aware calm-biome damping: Stage II walkable mini-biomes stay genuinely open & calm, while Stage III/IV ramp steeper
	var n_cdamp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(980, 160))
	if has_s1_mix:
		fn.set_node_param(n_cdamp, 0, "1.0 - (wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f) * rg" % [rg_damp_c2, rg_damp_c2, rg_damp_c3, rg_damp_c4])
		fn.set_expression_node_inputs(n_cdamp, PackedStringArray(["wa", "wb", "wc", "tc", "rg"]))
		fn.add_connection(n_wa, 0, n_cdamp, 0)
		fn.add_connection(n_wb, 0, n_cdamp, 1)
		fn.add_connection(n_wc, 0, n_cdamp, 2)
		fn.add_connection(n_tc, 0, n_cdamp, 3)
		fn.add_connection(n_rg, 0, n_cdamp, 4)
	else:
		fn.set_node_param(n_cdamp, 0, "1.0 - (wb * %.4f + wc * %.4f + tc * %.4f) * rg" % [rg_damp_c2, rg_damp_c3, rg_damp_c4])
		fn.set_expression_node_inputs(n_cdamp, PackedStringArray(["wb", "wc", "tc", "rg"]))
		fn.add_connection(n_wb, 0, n_cdamp, 0)
		fn.add_connection(n_wc, 0, n_cdamp, 1)
		fn.add_connection(n_tc, 0, n_cdamp, 2)
		fn.add_connection(n_rg, 0, n_cdamp, 3)

	# Broad natural mountain shoulders & tall massifs (balanced height vs width => zero vertical stumps!)
	var n_bsa: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -320))
	fn.set_node_param(n_bsa, 0, "(0.58 + 0.42 * bp) * %.4f * wb" % (18.5 * cr * bh))
	fn.set_expression_node_inputs(n_bsa, PackedStringArray(["bp", "wb"]))
	fn.add_connection(n_bp, 0, n_bsa, 0)
	fn.add_connection(n_wb, 0, n_bsa, 1)

	var n_bsb: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -250))
	fn.set_node_param(n_bsb, 0, "(0.50 + 0.50 * rp) * %.4f * wc" % (23.0 * cr * sc * bh))
	fn.set_expression_node_inputs(n_bsb, PackedStringArray(["rp", "wc"]))
	fn.add_connection(n_rp, 0, n_bsb, 0)
	fn.add_connection(n_wc, 0, n_bsb, 1)

	var n_bsc: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -180))
	fn.set_node_param(n_bsc, 0, "(0.20 + 0.80 * rp) * %.4f * tc" % (7.5 * cr * sc * bh))
	fn.set_expression_node_inputs(n_bsc, PackedStringArray(["rp", "tc"]))
	fn.add_connection(n_rp, 0, n_bsc, 0)
	fn.add_connection(n_tc, 0, n_bsc, 1)

	# Dynamic per-size hill spacing: big hills smoothly shift into wide-spaced 560m field while small hills stay tighter!
	var dyn_sep: float = clampf(absf(hill_variation - 0.50) * 2.0 + maxf(0.0, hill_height - 1.0) * 0.85 + maxf(0.0, hill_scale - 1.0) * 0.65 + absf(hill_spacing - 1.0) * 0.90, 0.0, 1.0)
	var n_wide_w: int = -1
	if dyn_sep > 0.001:
		var n_mw: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(120, -340))
		fn.set_node_param(n_mw, 0, noise_macro_wide)
		fn.add_connection(n_x, 0, n_mw, 0)
		fn.add_connection(n_z, 0, n_mw, 1)
		n_wide_w = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(980, -140))
		fn.set_node_param(n_wide_w, 0, "clamp((pi - 0.62) / 0.72, 0.0, 1.0) * %.4f * ta" % dyn_sep)
		fn.set_expression_node_inputs(n_wide_w, PackedStringArray(["pi", "ta"]))
		fn.add_connection(n_pi, 0, n_wide_w, 0)
		fn.add_connection(n_ta_eff, 0, n_wide_w, 1)
		var n_m_dyn: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1140, -160))
		fn.set_node_param(n_m_dyn, 0, "(1.0 - ww * 0.82) * m + ww * 0.82 * mw")
		fn.set_expression_node_inputs(n_m_dyn, PackedStringArray(["ww", "m", "mw"]))
		fn.add_connection(n_wide_w, 0, n_m_dyn, 0)
		fn.add_connection(n_m_eff, 0, n_m_dyn, 1)
		fn.add_connection(n_mw, 0, n_m_dyn, 2)
		n_m_eff = n_m_dyn

	# Optional Hill Spacing isolation: when hill_spacing > 1.0 (or custom spacing curve), flatten valley skirts between hills!
	if absf(hill_spacing - 1.0) > 0.005 or _curve_spacing != null:
		var sp_gap: float = clampf((hill_spacing - 1.0) * 0.65, -0.35, 0.80)
		var n_sp_u: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1210, -190))
		if _curve_spacing != null:
			fn.set_node_param(n_sp_u, 0, "clamp(0.5 - 0.537 * m / sqrt(m * m + 0.080), 0.0, 1.0)")
		else:
			fn.set_node_param(n_sp_u, 0, "clamp((0.60 - m) / 1.20, 0.0, 1.0)")
		fn.set_expression_node_inputs(n_sp_u, PackedStringArray(["m"]))
		fn.add_connection(n_m_eff, 0, n_sp_u, 0)
		var n_sp_c: int = n_sp_u
		if _curve_spacing != null:
			n_sp_c = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1260, -190))
			fn.set_node_param(n_sp_c, 0, _curve_spacing)
			fn.add_connection(n_sp_u, 0, n_sp_c, 0)
		var n_m_sep: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1310, -190))
		var gap_thr: float = clampf(0.18 + sp_gap * 0.42, 0.02, 0.62)
		var inv_gap_den: float = 1.0 / maxf(0.25, 1.0 - gap_thr)
		var gap_off: float = gap_thr * inv_gap_den
		fn.set_node_param(n_m_sep, 0, "(0.28 - clamp(sc * %.4f - %.4f, 0.0, 1.0) * 0.96) * ta + m - ta * m" % [inv_gap_den, gap_off])
		fn.set_expression_node_inputs(n_m_sep, PackedStringArray(["m", "ta", "sc"]))
		fn.add_connection(n_m_eff, 0, n_m_sep, 0)
		fn.add_connection(n_ta_eff, 0, n_m_sep, 1)
		fn.add_connection(n_sp_c, 0, n_m_sep, 2)
		n_m_eff = n_m_sep

	# Physics-Grounded Alpine Realism (0% = untouched stylized baseline; 100%-200% = broad pyramidal shoulders,
	# straight angular tectonic ridges, clean open valleys, ZERO circular bowls or stray valley walls!)
	var r_w: float = clampf(terrain_realism, 0.0, 1.0)
	var use_realism: bool = (_max_realism > 0.001)
	var n_rh_raw: int = -1
	var n_real_t: int = -1
	var n_rc_r: int = -1
	if use_realism:
		# Positive-only tectonic mountain chain uplift minus straight angular V-valley cuts (eliminates round bowls!)
		n_rh_raw = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1180, -340))
		fn.set_node_param(n_rh_raw, 0, "clamp((0.26 - m) * 0.72 + (zn + 0.22) * 0.58, 0.0, 1.35)")
		fn.set_expression_node_inputs(n_rh_raw, PackedStringArray(["m", "zn"]))
		fn.add_connection(n_m_eff, 0, n_rh_raw, 0)
		fn.add_connection(n_zn, 0, n_rh_raw, 1)

		# Broad pyramidal shoulders + crisp ridge crests (avoids skinny pinched gothic spires!)
		var n_rh_prof: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1240, -340))
		fn.set_node_param(n_rh_prof, 0, "(0.48 + 0.52 * sqrt(hr + 0.0001)) * hr")
		fn.set_expression_node_inputs(n_rh_prof, PackedStringArray(["hr"]))
		fn.add_connection(n_rh_raw, 0, n_rh_prof, 0)

		if _curve_realism != null:
			var n_ru_r: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1210, -290))
			fn.set_node_param(n_ru_r, 0, "clamp(0.5 - 0.537 * m / sqrt(m * m + 0.080), 0.0, 1.0)")
			fn.set_expression_node_inputs(n_ru_r, PackedStringArray(["m"]))
			fn.add_connection(n_m_eff, 0, n_ru_r, 0)
			n_rc_r = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1260, -290))
			fn.set_node_param(n_rc_r, 0, _curve_realism)
			fn.add_connection(n_ru_r, 0, n_rc_r, 0)

		var n_r_base: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1300, -290))
		if n_p_rl != -1 or n_p_hh != -1:
			if n_p_hh != -1:
				fn.set_node_param(n_r_base, 0, "(1.0 - 0.92 * tc) * (d * 0.72 + bld * 0.28) * 2.8 + (0.84 + 0.16 * clamp((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * 78.0 * phh")
				fn.set_expression_node_inputs(n_r_base, PackedStringArray(["r", "phh", "d", "bld", "tc"]))
				fn.add_connection(n_r, 0, n_r_base, 0)
				fn.add_connection(n_p_hh, 0, n_r_base, 1)
				fn.add_connection(n_d, 0, n_r_base, 2)
				fn.add_connection(n_bld, 0, n_r_base, 3)
				fn.add_connection(n_tc, 0, n_r_base, 4)
			else:
				fn.set_node_param(n_r_base, 0, "(1.0 - 0.92 * tc) * (d * 0.72 + bld * 0.28) * 2.8 + (0.84 + 0.16 * clamp((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * %.4f" % (78.0 * hh))
				fn.set_expression_node_inputs(n_r_base, PackedStringArray(["r", "d", "bld", "tc"]))
				fn.add_connection(n_r, 0, n_r_base, 0)
				fn.add_connection(n_d, 0, n_r_base, 1)
				fn.add_connection(n_bld, 0, n_r_base, 2)
				fn.add_connection(n_tc, 0, n_r_base, 3)
		else:
			var real_amp: float = 78.0 * terrain_realism * hh
			var crag_amp: float = 2.8 * terrain_realism
			fn.set_node_param(n_r_base, 0, "(1.0 - 0.92 * tc) * (d * 0.72 + bld * 0.28) * %.4f + (0.84 + 0.16 * clamp((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * %.4f" % [crag_amp, real_amp])
			fn.set_expression_node_inputs(n_r_base, PackedStringArray(["r", "d", "bld", "tc"]))
			fn.add_connection(n_r, 0, n_r_base, 0)
			fn.add_connection(n_d, 0, n_r_base, 1)
			fn.add_connection(n_bld, 0, n_r_base, 2)
			fn.add_connection(n_tc, 0, n_r_base, 3)

		n_real_t = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1380, -290))
		var tc_real_d: float = 0.15 if has_s4_mix else 0.35
		var rt_expr: String = "(1.0 - %.4f * tc) * rb * hp * ta * cd" % tc_real_d
		var rt_in: Array[String] = ["tc", "rb", "hp", "ta", "cd"]
		var rt_nodes: Array[int] = [n_tc, n_r_base, n_rh_prof, n_ta_eff, n_cdamp]
		if n_p_rl != -1:
			rt_expr += " * prl"
			rt_in.append("prl")
			rt_nodes.append(n_p_rl)
		elif n_p_hh != -1:
			rt_expr += " * %.4f" % terrain_realism
		if n_rc_r != -1:
			rt_expr += " * rc"
			rt_in.append("rc")
			rt_nodes.append(n_rc_r)
		fn.set_node_param(n_real_t, 0, rt_expr)
		fn.set_expression_node_inputs(n_real_t, PackedStringArray(rt_in))
		for rti in rt_nodes.size():
			fn.add_connection(rt_nodes[rti], 0, n_real_t, rti)

	# Optional Massif Architecture (0% = untouched baseline; 100%-200% = solid multi-sided standalone alpine massifs + deep glacial passes!)
	var use_massif: bool = (_max_massif > 0.001)
	var n_mv: int = -1
	var n_massif_t: int = -1
	if use_massif:
		var n_mf: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, -340))
		fn.set_node_param(n_mf, 0, noise_massif)
		fn.add_connection(n_px, 0, n_mf, 0)
		fn.add_connection(n_pz, 0, n_mf, 1)

		var n_mp: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(820, -370))
		fn.set_node_param(n_mp, 0, "clamp((mf + 0.14) / 0.82, 0.0, 1.0)")
		fn.set_expression_node_inputs(n_mp, PackedStringArray(["mf"]))
		fn.add_connection(n_mf, 0, n_mp, 0)

		n_mv = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(820, -310))
		fn.set_node_param(n_mv, 0, "clamp((0.0 - mf - 0.05) / 0.65, 0.0, 1.0)")
		fn.set_expression_node_inputs(n_mv, PackedStringArray(["mf"]))
		fn.add_connection(n_mf, 0, n_mv, 0)

		var n_m_pk: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1020, -370))
		fn.set_node_param(n_m_pk, 0, "(0.82 + 0.18 * clamp((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * (0.52 + 0.48 * sqrt(mp + 0.0001)) * mp * 195.0")
		fn.set_expression_node_inputs(n_m_pk, PackedStringArray(["r", "mp"]))
		fn.add_connection(n_r, 0, n_m_pk, 0)
		fn.add_connection(n_mp, 0, n_m_pk, 1)

		var n_m_vl: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1020, -310))
		fn.set_node_param(n_m_vl, 0, "(3.0 - 2.0 * mv) * mv * mv * 105.0")
		fn.set_expression_node_inputs(n_m_vl, PackedStringArray(["mv"]))
		fn.add_connection(n_mv, 0, n_m_vl, 0)

		var n_m_st: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1180, -390))
		fn.set_node_param(n_m_st, 0, "(0.42 + 0.36 * tb + 0.32 * tc) * ta * calm")
		fn.set_expression_node_inputs(n_m_st, PackedStringArray(["tb", "tc", "ta", "calm"]))
		fn.add_connection(n_tb, 0, n_m_st, 0)
		fn.add_connection(n_tc, 0, n_m_st, 1)
		fn.add_connection(n_ta_eff, 0, n_m_st, 2)
		fn.add_connection(n_calm, 0, n_m_st, 3)

		var n_mc_m: int = -1
		if _curve_massif != null:
			var n_mu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1180, -330))
			fn.set_node_param(n_mu, 0, "clamp(0.5 + 0.537 * mf / sqrt(mf * mf + 0.080), 0.0, 1.0)")
			fn.set_expression_node_inputs(n_mu, PackedStringArray(["mf"]))
			fn.add_connection(n_mf, 0, n_mu, 0)
			n_mc_m = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1260, -330))
			fn.set_node_param(n_mc_m, 0, _curve_massif)
			fn.add_connection(n_mu, 0, n_mc_m, 0)

		n_massif_t = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1380, -370))
		var mas_expr: String = "(pk - vl)"
		var mas_in: Array[String] = ["pk", "vl"]
		var mas_nodes: Array[int] = [n_m_pk, n_m_vl]
		if _curve_biome != null:
			mas_expr = "(0.12 + 0.88 * cd) * (pk - vl)"
			mas_in.insert(0, "cd")
			mas_nodes.insert(0, n_cdamp)
		if n_p_hh != -1:
			mas_expr += " * (0.65 + 0.35 * phh)"
			mas_in.append("phh")
			mas_nodes.append(n_p_hh)
		else:
			mas_expr += " * %.4f" % (0.65 + 0.35 * hh)
		if n_p_ms != -1:
			mas_expr += " * pms"
			mas_in.append("pms")
			mas_nodes.append(n_p_ms)
		else:
			mas_expr += " * %.4f" % massif_architecture
		mas_expr += " * ms"
		mas_in.append("ms")
		mas_nodes.append(n_m_st)
		if n_mc_m != -1:
			mas_expr += " * mc"
			mas_in.append("mc")
			mas_nodes.append(n_mc_m)
		fn.set_node_param(n_massif_t, 0, mas_expr)
		fn.set_expression_node_inputs(n_massif_t, PackedStringArray(mas_in))
		for msi in mas_nodes.size():
			fn.add_connection(mas_nodes[msi], 0, n_massif_t, msi)

	var inv_hh: float = 1.0 / maxf(0.1, hh)
	var n_bast: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, -250))
	var bast_expr: String = "(bsa + bsb + bsc)"
	var bast_in: Array[String] = ["bsa", "bsb", "bsc"]
	var bast_nodes: Array[int] = [n_bsa, n_bsb, n_bsc]
	if n_p_rw != -1:
		bast_expr += " * (1.0 - 0.58 * prw * ta)"
		bast_in.append("prw")
		bast_nodes.append(n_p_rw)
		bast_in.append("ta")
		bast_nodes.append(n_ta_eff)
	elif use_realism:
		bast_expr += " * (1.0 - %.4f * ta)" % (0.58 * r_w)
		bast_in.append("ta")
		bast_nodes.append(n_ta_eff)
	bast_expr += " * cd * cm * pi"
	bast_in.append("cd")
	bast_nodes.append(n_cdamp)
	bast_in.append("cm")
	bast_nodes.append(n_cliff)
	bast_in.append("pi")
	bast_nodes.append(n_pi)
	if n_p_hh != -1:
		bast_expr += " * phh * %.4f" % inv_hh
		bast_in.append("phh")
		bast_nodes.append(n_p_hh)
	fn.set_node_param(n_bast, 0, bast_expr)
	fn.set_expression_node_inputs(n_bast, PackedStringArray(bast_in))
	for bsi in bast_nodes.size():
		fn.add_connection(bast_nodes[bsi], 0, n_bast, bsi)

	# Wide sweeping alpine hills & tall broad peaks (main hero landform — natural sloping flanks!)
	var wa_ma_amp: float = 24.0 if has_s1_mix else 5.8
	var tc_ma_amp: float = 24.0 if has_s4_mix else 12.0
	var n_ma: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, -100))
	fn.set_node_param(n_ma, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [wa_ma_amp * hh, 31.0 * hh, 36.0 * hh * sc, tc_ma_amp * hh * sc])
	fn.set_expression_node_inputs(n_ma, PackedStringArray(["wa", "wb", "wc", "tc"]))
	fn.add_connection(n_wa, 0, n_ma, 0)
	fn.add_connection(n_wb, 0, n_ma, 1)
	fn.add_connection(n_wc, 0, n_ma, 2)
	fn.add_connection(n_tc, 0, n_ma, 3)

	var m_real_damp: float = 0.82 * r_w
	var n_macro_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, -100))
	var macro_expr: String = "(1.0 - %.4f * rg * ta)" % rg_damp_m
	var macro_in: Array[String] = ["rg", "ta"]
	var macro_nodes: Array[int] = [n_rg, n_ta_eff]
	if n_p_rw != -1:
		macro_expr += " * (1.0 - 0.82 * prw * ta)"
		macro_in.append("prw")
		macro_nodes.append(n_p_rw)
	elif use_realism or n_sz_c != -1:
		macro_expr += " * (1.0 - %.4f * ta)" % m_real_damp
	if n_mv != -1:
		if n_p_mw != -1:
			macro_expr += " * (1.0 - 0.55 * pmw * mv * ta)"
			macro_in.append("pmw")
			macro_nodes.append(n_p_mw)
		else:
			macro_expr += " * (1.0 - %.4f * mv * ta)" % (0.55 * minf(1.0, massif_architecture))
		macro_in.append("mv")
		macro_nodes.append(n_mv)
	macro_expr += " * (0.72 + 0.36 * pi * ta)"
	macro_in.append("pi")
	macro_nodes.append(n_pi)
	if n_sz_c != -1:
		macro_expr += " * (2.0 * sz)"
		macro_in.append("sz")
		macro_nodes.append(n_sz_c)
	macro_expr += " * ma * m"
	macro_in.append("ma")
	macro_nodes.append(n_ma)
	macro_in.append("m")
	macro_nodes.append(n_m_eff)
	if n_p_hh != -1:
		macro_expr += " * phh * %.4f" % inv_hh
		macro_in.append("phh")
		macro_nodes.append(n_p_hh)
	fn.set_node_param(n_macro_t, 0, macro_expr)
	fn.set_expression_node_inputs(n_macro_t, PackedStringArray(macro_in))
	for mi in macro_nodes.size():
		fn.add_connection(macro_nodes[mi], 0, n_macro_t, mi)

	# Broad diagonal alpine ridges & climbable mountain spurs (suppressed in valleys when Realism > 0 => ZERO stray thin walls!)
	var tc_ra_amp: float = 18.0 if has_s4_mix else 13.5
	var n_ra: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 40))
	if has_s1_mix:
		fn.set_node_param(n_ra, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [12.0 * rs, 16.5 * rs, 22.5 * rs * sc, tc_ra_amp * rs * sc])
		fn.set_expression_node_inputs(n_ra, PackedStringArray(["wa", "wb", "wc", "tc"]))
		fn.add_connection(n_wa, 0, n_ra, 0)
		fn.add_connection(n_wb, 0, n_ra, 1)
		fn.add_connection(n_wc, 0, n_ra, 2)
		fn.add_connection(n_tc, 0, n_ra, 3)
	else:
		fn.set_node_param(n_ra, 0, "wb * %.4f + wc * %.4f + tc * %.4f" % [16.5 * rs, 22.5 * rs * sc, tc_ra_amp * rs * sc])
		fn.set_expression_node_inputs(n_ra, PackedStringArray(["wb", "wc", "tc"]))
		fn.add_connection(n_wb, 0, n_ra, 0)
		fn.add_connection(n_wc, 0, n_ra, 1)
		fn.add_connection(n_tc, 0, n_ra, 2)

	var n_ridge_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 40))
	var rdg_expr: String = "(0.35 + 0.65 * cm)"
	var rdg_in: Array[String] = ["cm"]
	var rdg_nodes: Array[int] = [n_cliff]
	if n_rh_raw != -1:
		if n_p_rw != -1:
			rdg_expr += " * (1.0 - 0.88 * prw * ta + clamp(hr * 1.15, 0.0, 1.0) * 0.68 * prw * ta)"
			rdg_in.append("prw")
			rdg_nodes.append(n_p_rw)
		else:
			rdg_expr += " * (1.0 - %.4f * ta + clamp(hr * 1.15, 0.0, 1.0) * %.4f * ta)" % [0.88 * r_w, 0.68 * r_w]
		rdg_in.append("ta")
		rdg_nodes.append(n_ta_eff)
		rdg_in.append("hr")
		rdg_nodes.append(n_rh_raw)
	rdg_expr += " * cd * ra * rp"
	rdg_in.append("cd")
	rdg_nodes.append(n_cdamp)
	rdg_in.append("ra")
	rdg_nodes.append(n_ra)
	rdg_in.append("rp")
	rdg_nodes.append(n_rp)
	if n_p_sp != -1:
		rdg_expr += " * clamp(0.20 + 1.60 * psp, 0.20, 1.80)"
		rdg_in.append("psp")
		rdg_nodes.append(n_p_sp)
	if n_p_hh != -1:
		rdg_expr += " * phh * %.4f" % inv_hh
		rdg_in.append("phh")
		rdg_nodes.append(n_p_hh)
	fn.set_node_param(n_ridge_t, 0, rdg_expr)
	fn.set_expression_node_inputs(n_ridge_t, PackedStringArray(rdg_in))
	for rdi in rdg_nodes.size():
		fn.add_connection(rdg_nodes[rdi], 0, n_ridge_t, rdi)

	# Secondary smaller hills & knolls (suppressed in valleys when Realism > 0 so valleys stay clean & open!)
	var n_ba: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 160))
	if has_s1_mix:
		fn.set_node_param(n_ba, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [3.5 * cr * bs, 5.2 * cr * bs, 4.8 * cr * bs, 0.45 * cr * sc * bs])
		fn.set_expression_node_inputs(n_ba, PackedStringArray(["wa", "wb", "wc", "tc"]))
		fn.add_connection(n_wa, 0, n_ba, 0)
		fn.add_connection(n_wb, 0, n_ba, 1)
		fn.add_connection(n_wc, 0, n_ba, 2)
		fn.add_connection(n_tc, 0, n_ba, 3)
	else:
		fn.set_node_param(n_ba, 0, "wb * %.4f + wc * %.4f + tc * %.4f" % [5.2 * cr * bs, 4.8 * cr * bs, 0.45 * cr * sc * bs])
		fn.set_expression_node_inputs(n_ba, PackedStringArray(["wb", "wc", "tc"]))
		fn.add_connection(n_wb, 0, n_ba, 0)
		fn.add_connection(n_wc, 0, n_ba, 1)
		fn.add_connection(n_tc, 0, n_ba, 2)

	var n_bld_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 160))
	var bld_expr: String = "(1.0 - %.4f * rg) * (0.28 + 0.72 * cm)" % rg_damp_b
	var bld_in: Array[String] = ["rg", "cm"]
	var bld_nodes: Array[int] = [n_rg, n_cliff]
	if n_sz_c != -1:
		bld_expr += " * (2.0 - 2.0 * sz)"
		bld_in.append("sz")
		bld_nodes.append(n_sz_c)
	if n_wide_w != -1:
		bld_expr += " * (1.0 - ww * 0.65)"
		bld_in.append("ww")
		bld_nodes.append(n_wide_w)
	if n_rh_raw != -1:
		if n_p_rw != -1:
			bld_expr += " * (1.0 - 0.85 * prw * ta + clamp(hr * 1.10, 0.0, 1.0) * 0.50 * prw * ta)"
			bld_in.append("prw")
			bld_nodes.append(n_p_rw)
		else:
			bld_expr += " * (1.0 - %.4f * ta + clamp(hr * 1.10, 0.0, 1.0) * %.4f * ta)" % [0.85 * r_w, 0.50 * r_w]
		bld_in.append("ta")
		bld_nodes.append(n_ta_eff)
		bld_in.append("hr")
		bld_nodes.append(n_rh_raw)
	bld_expr += " * ba * (max(0.0, bld) * 0.57 + bld * 0.15)"
	bld_in.append("ba")
	bld_nodes.append(n_ba)
	bld_in.append("bld")
	bld_nodes.append(n_bld)
	if n_p_hh != -1:
		bld_expr += " * phh * %.4f" % inv_hh
		bld_in.append("phh")
		bld_nodes.append(n_p_hh)
	fn.set_node_param(n_bld_t, 0, bld_expr)
	fn.set_expression_node_inputs(n_bld_t, PackedStringArray(bld_in))
	for bi in bld_nodes.size():
		fn.add_connection(bld_nodes[bi], 0, n_bld_t, bi)

	# Natural fine surface undulation (calmer in Stage II so hills read clean & grand)
	var n_da: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1120, 270))
	fn.set_node_param(n_da, 0, "wa * %.4f + wb * %.4f + wc * %.4f + tc * %.4f" % [1.10 * sr, 0.55 * sr, 0.50 * sr, 0.12 * sr])
	fn.set_expression_node_inputs(n_da, PackedStringArray(["wa", "wb", "wc", "tc"]))
	fn.add_connection(n_wa, 0, n_da, 0)
	fn.add_connection(n_wb, 0, n_da, 1)
	fn.add_connection(n_wc, 0, n_da, 2)
	fn.add_connection(n_tc, 0, n_da, 3)

	var n_det_t: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 270))
	if n_rnd_mod != -1:
		fn.set_node_param(n_det_t, 0, "da * d * (1.0 - 0.72 * rg * ta) * rm")
		fn.set_expression_node_inputs(n_det_t, PackedStringArray(["da", "d", "rg", "ta", "rm"]))
		fn.add_connection(n_da, 0, n_det_t, 0)
		fn.add_connection(n_d, 0, n_det_t, 1)
		fn.add_connection(n_rg, 0, n_det_t, 2)
		fn.add_connection(n_ta_eff, 0, n_det_t, 3)
		fn.add_connection(n_rnd_mod, 0, n_det_t, 4)
	else:
		fn.set_node_param(n_det_t, 0, "da * d * (1.0 - 0.72 * rg * ta)")
		fn.set_expression_node_inputs(n_det_t, PackedStringArray(["da", "d", "rg", "ta"]))
		fn.add_connection(n_da, 0, n_det_t, 0)
		fn.add_connection(n_d, 0, n_det_t, 1)
		fn.add_connection(n_rg, 0, n_det_t, 2)
		fn.add_connection(n_ta_eff, 0, n_det_t, 3)

	# Optional Extra Spire Peaking when hill_spikiness > 0.50 (bypassed at default 0.50!)
	var n_extra_peak: int = -1
	if _max_spike_delta > 0.001:
		var tc_sp_d: float = 0.15 if has_s4_mix else 0.60
		n_extra_peak = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, -340))
		if n_p_sp != -1 or n_p_hh != -1:
			var sp_expr: String = "(1.0 - %.4f * tc) * max(0.0, 0.0 - m) * max(0.0, 0.0 - m) * 48.0 * ta * cd" % tc_sp_d
			var sp_in: Array[String] = ["tc", "m", "ta", "cd"]
			var sp_nodes: Array[int] = [n_tc, n_m_eff, n_ta_eff, n_cdamp]
			if n_p_sp != -1:
				sp_expr += " * max(0.0, psp * 2.0 - 1.0)"
				sp_in.append("psp")
				sp_nodes.append(n_p_sp)
			else:
				sp_expr += " * %.4f" % maxf(0.0, spike_delta)
			if n_p_hh != -1:
				sp_expr += " * phh"
				sp_in.append("phh")
				sp_nodes.append(n_p_hh)
			else:
				sp_expr += " * %.4f" % hh
			fn.set_node_param(n_extra_peak, 0, sp_expr)
			fn.set_expression_node_inputs(n_extra_peak, PackedStringArray(sp_in))
			for spi in sp_nodes.size():
				fn.add_connection(sp_nodes[spi], 0, n_extra_peak, spi)
		else:
			var sp_amp: float = 48.0 * spike_delta * hh
			fn.set_node_param(n_extra_peak, 0, "(1.0 - %.4f * tc) * max(0.0, 0.0 - m) * max(0.0, 0.0 - m) * %.4f * ta * cd" % [tc_sp_d, sp_amp])
			fn.set_expression_node_inputs(n_extra_peak, PackedStringArray(["tc", "m", "ta", "cd"]))
			fn.add_connection(n_tc, 0, n_extra_peak, 0)
			fn.add_connection(n_m_eff, 0, n_extra_peak, 1)
			fn.add_connection(n_ta_eff, 0, n_extra_peak, 2)
			fn.add_connection(n_cdamp, 0, n_extra_peak, 3)

	# Optional Stacked Hills (Hill-on-Hill) atop already-large primary hills (OFF at default 0.0!)
	var n_stack_t: int = -1
	if _max_stacked > 0.001:
		var n_sn: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, 240))
		fn.set_node_param(n_sn, 0, noise_stack)
		fn.add_connection(n_px, 0, n_sn, 0)
		fn.add_connection(n_pz, 0, n_sn, 1)

		var n_pn: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, 320))
		fn.set_node_param(n_pn, 0, noise_pass)
		fn.add_connection(n_px, 0, n_pn, 0)
		fn.add_connection(n_pz, 0, n_pn, 1)

		var n_pu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(820, 320))
		if _curve_stacked != null:
			fn.set_node_param(n_pu, 0, "clamp(0.5 + 0.537 * pn / sqrt(pn * pn + 0.080), 0.0, 1.0)")
		else:
			fn.set_node_param(n_pu, 0, "clamp((pn + 0.55) / 1.10, 0.0, 1.0)")
		fn.set_expression_node_inputs(n_pu, PackedStringArray(["pn"]))
		fn.add_connection(n_pn, 0, n_pu, 0)

		var n_pu_eff: int = n_pu
		if _curve_stacked != null:
			n_pu_eff = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(920, 320))
			fn.set_node_param(n_pu_eff, 0, _curve_stacked)
			fn.add_connection(n_pu, 0, n_pu_eff, 0)

		var n_big: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1060, 340))
		fn.set_node_param(n_big, 0, "clamp(max((0.0 - m - 0.06) / 0.42, cm * 0.92), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_big, PackedStringArray(["m", "cm"]))
		fn.add_connection(n_m_eff, 0, n_big, 0)
		fn.add_connection(n_cliff, 0, n_big, 1)

		var tc_st_d: float = 0.25 if has_s4_mix else 0.88
		n_stack_t = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1340, 350))
		if n_p_st != -1 or n_p_hh != -1:
			var st_expr: String = "(1.0 - %.4f * tc) * (3.0 - 2.0 * bg) * bg * bg * max(0.0, sn + 0.14) * 34.0 * ta * calm" % tc_st_d
			var st_in: Array[String] = ["tc", "bg", "sn", "ta", "calm"]
			var st_nodes: Array[int] = [n_tc, n_big, n_sn, n_ta_eff, n_calm]
			if _curve_stacked != null:
				st_expr += " * pu"
				st_in.append("pu")
				st_nodes.append(n_pu_eff)
			elif n_p_st != -1:
				st_expr += " * clamp((pu - max(0.0, 1.0 - pst)) / 0.28, 0.0, 1.0) * clamp(pst * 4.0, 0.0, 1.0) * max(1.0, pst)"
				st_in.append("pu")
				st_nodes.append(n_pu_eff)
				st_in.append("pst")
				st_nodes.append(n_p_st)
			else:
				var stk_thr0: float = maxf(0.0, 1.0 - stacked_hill_chance)
				st_expr += " * clamp((pu - %.4f) / 0.28, 0.0, 1.0) * %.4f" % [stk_thr0, maxf(1.0, stacked_hill_chance)]
				st_in.append("pu")
				st_nodes.append(n_pu_eff)
			if _curve_stacked != null and n_p_st != -1:
				st_expr += " * clamp(pst * 4.0, 0.0, 1.0) * max(1.0, pst)"
				st_in.append("pst")
				st_nodes.append(n_p_st)
			if n_p_hh != -1:
				st_expr += " * phh"
				st_in.append("phh")
				st_nodes.append(n_p_hh)
			else:
				st_expr += " * %.4f" % hh
			fn.set_node_param(n_stack_t, 0, st_expr)
			fn.set_expression_node_inputs(n_stack_t, PackedStringArray(st_in))
			for sti in st_nodes.size():
				fn.add_connection(st_nodes[sti], 0, n_stack_t, sti)
		else:
			var stk_thr: float = maxf(0.0, 1.0 - stacked_hill_chance)
			var stk_amp: float = 34.0 * hh * maxf(1.0, stacked_hill_chance)
			if _curve_stacked != null:
				fn.set_node_param(n_stack_t, 0, "(1.0 - %.4f * tc) * (3.0 - 2.0 * bg) * bg * bg * pu * max(0.0, sn + 0.14) * %.4f * ta * calm" % [tc_st_d, stk_amp])
			else:
				fn.set_node_param(n_stack_t, 0, "(1.0 - %.4f * tc) * (3.0 - 2.0 * bg) * bg * bg * clamp((pu - %.4f) / 0.28, 0.0, 1.0) * max(0.0, sn + 0.14) * %.4f * ta * calm" % [tc_st_d, stk_thr, stk_amp])
			fn.set_expression_node_inputs(n_stack_t, PackedStringArray(["tc", "bg", "pu", "sn", "ta", "calm"]))
			fn.add_connection(n_tc, 0, n_stack_t, 0)
			fn.add_connection(n_big, 0, n_stack_t, 1)
			fn.add_connection(n_pu_eff, 0, n_stack_t, 2)
			fn.add_connection(n_sn, 0, n_stack_t, 3)
			fn.add_connection(n_ta_eff, 0, n_stack_t, 4)
			fn.add_connection(n_calm, 0, n_stack_t, 5)

	var has_geol_detail: bool = (_max_cliff > 0.001 or _max_gully > 0.001)
	var n_raw_surf: int = -1
	if n_hc_mod != -1 or has_geol_detail:
		# Primary landform body relief (used by tilted Cliff Headwalls, Erosion Gullies & Hill Height Rarity Curve!)
		var n_body_rl: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1480, 60))
		var rl_expr: String = "mt - bast - rt - bt"
		var rl_in: Array[String] = ["mt", "bast", "rt", "bt"]
		var rl_nodes: Array[int] = [n_macro_t, n_bast, n_ridge_t, n_bld_t]
		if n_extra_peak != -1:
			rl_expr += " - spk"
			rl_in.append("spk")
			rl_nodes.append(n_extra_peak)
		if n_stack_t != -1:
			rl_expr += " - stk"
			rl_in.append("stk")
			rl_nodes.append(n_stack_t)
		if n_real_t != -1:
			rl_expr += " - rlt"
			rl_in.append("rlt")
			rl_nodes.append(n_real_t)
		if n_massif_t != -1:
			rl_expr += " - mas"
			rl_in.append("mas")
			rl_nodes.append(n_massif_t)
		fn.set_node_param(n_body_rl, 0, rl_expr)
		fn.set_expression_node_inputs(n_body_rl, PackedStringArray(rl_in))
		for ri in rl_nodes.size():
			fn.add_connection(rl_nodes[ri], 0, n_body_rl, ri)

		# Optional Cliff Headwalls & Alpine Benches (strictly monotonic 95m-scale tilted strata -> sheer rock faces + wide flat snow shelves, ZERO vertical shark-tooth fins!)
		var n_cliff_hw: int = -1
		if _max_cliff > 0.001:
			var step_h: float = 180.0 * clampf(hill_scale, 0.50, 2.20)
			var n_cl_ph: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1480, -140))
			fn.set_node_param(n_cl_ph, 0, "(0.0 - br * 0.35 + x * 0.24 + z * 0.18 + wx * 18.0) / %.4f" % step_h)
			fn.set_expression_node_inputs(n_cl_ph, PackedStringArray(["br", "x", "z", "wx"]))
			fn.add_connection(n_body_rl, 0, n_cl_ph, 0)
			fn.add_connection(n_x, 0, n_cl_ph, 1)
			fn.add_connection(n_z, 0, n_cl_ph, 2)
			fn.add_connection(n_wx, 0, n_cl_ph, 3)

			var n_cl_sw: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1540, -140))
			fn.set_node_param(n_cl_sw, 0, "max(0.0, sin(ph * 6.283185)) * 0.65")
			fn.set_expression_node_inputs(n_cl_sw, PackedStringArray(["ph"]))
			fn.add_connection(n_cl_ph, 0, n_cl_sw, 0)

			var n_cl_bm: int = -1
			if _curve_cliff != null:
				var n_clu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1480, -80))
				fn.set_node_param(n_clu, 0, "clamp(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)")
				fn.set_expression_node_inputs(n_clu, PackedStringArray(["st"]))
				fn.add_connection(n_st, 0, n_clu, 0)
				n_cl_bm = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1540, -80))
				fn.set_node_param(n_cl_bm, 0, _curve_cliff)
				fn.add_connection(n_clu, 0, n_cl_bm, 0)
			else:
				n_cl_bm = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1540, -80))
				fn.set_node_param(n_cl_bm, 0, "clamp((st + 0.34) / 0.72, 0.0, 1.0)")
				fn.set_expression_node_inputs(n_cl_bm, PackedStringArray(["st"]))
				fn.add_connection(n_st, 0, n_cl_bm, 0)

			var tc_cl_d: float = 0.15 if has_s4_mix else 0.68
			n_cliff_hw = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1600, -110))
			if n_p_cl != -1:
				var cl_sc: float = 8.5 * clampf(hill_scale, 0.65, 1.85)
				fn.set_node_param(n_cliff_hw, 0, "(1.0 - %.4f * tc) * clamp((0.0 - br - 20.0) / 110.0, 0.0, 1.0) * (clamp(pcl, 0.0, 1.0) + max(0.0, pcl - 1.0) * 0.35) * sw * bm * %.4f * ta * calm" % [tc_cl_d, cl_sc])
				fn.set_expression_node_inputs(n_cliff_hw, PackedStringArray(["tc", "br", "pcl", "sw", "bm", "ta", "calm"]))
				fn.add_connection(n_tc, 0, n_cliff_hw, 0)
				fn.add_connection(n_body_rl, 0, n_cliff_hw, 1)
				fn.add_connection(n_p_cl, 0, n_cliff_hw, 2)
				fn.add_connection(n_cl_sw, 0, n_cliff_hw, 3)
				fn.add_connection(n_cl_bm, 0, n_cliff_hw, 4)
				fn.add_connection(n_ta_eff, 0, n_cliff_hw, 5)
				fn.add_connection(n_calm, 0, n_cliff_hw, 6)
			else:
				var eff_cl: float = clampf(cliff_headwalls, 0.0, 1.0) + maxf(0.0, cliff_headwalls - 1.0) * 0.35
				var cl_amp: float = 8.5 * eff_cl * clampf(hill_scale, 0.65, 1.85)
				fn.set_node_param(n_cliff_hw, 0, "(1.0 - %.4f * tc) * clamp((0.0 - br - 20.0) / 110.0, 0.0, 1.0) * sw * bm * %.4f * ta * calm" % [tc_cl_d, cl_amp])
				fn.set_expression_node_inputs(n_cliff_hw, PackedStringArray(["tc", "br", "sw", "bm", "ta", "calm"]))
				fn.add_connection(n_tc, 0, n_cliff_hw, 0)
				fn.add_connection(n_body_rl, 0, n_cliff_hw, 1)
				fn.add_connection(n_cl_sw, 0, n_cliff_hw, 2)
				fn.add_connection(n_cl_bm, 0, n_cliff_hw, 3)
				fn.add_connection(n_ta_eff, 0, n_cliff_hw, 4)
				fn.add_connection(n_calm, 0, n_cliff_hw, 5)

		# Optional Erosion Gullies & Couloirs (broad sweeping downhill chutes & solid granite buttress ribs on steep mountain flanks!)
		var n_gully_t: int = -1
		if _max_gully > 0.001:
			var n_gx: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1380, 220))
			fn.set_node_param(n_gx, 0, "px * 0.85")
			fn.set_expression_node_inputs(n_gx, PackedStringArray(["px"]))
			fn.add_connection(n_px, 0, n_gx, 0)

			var n_gz: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1380, 270))
			fn.set_node_param(n_gz, 0, "pz * 0.16")
			fn.set_expression_node_inputs(n_gz, PackedStringArray(["pz"]))
			fn.add_connection(n_pz, 0, n_gz, 0)

			var n_gn: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(1460, 240))
			fn.set_node_param(n_gn, 0, noise_gully)
			fn.add_connection(n_gx, 0, n_gn, 0)
			fn.add_connection(n_gz, 0, n_gn, 1)

			var n_gv: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1530, 240))
			fn.set_node_param(n_gv, 0, "clamp((0.36 - sqrt(gn * gn + 0.045)) / 0.32, 0.0, 1.0)")
			fn.set_expression_node_inputs(n_gv, PackedStringArray(["gn"]))
			fn.add_connection(n_gn, 0, n_gv, 0)

			var n_ge: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1590, 240))
			fn.set_node_param(n_ge, 0, "gv * gv * 0.55")
			fn.set_expression_node_inputs(n_ge, PackedStringArray(["gv"]))
			fn.add_connection(n_gv, 0, n_ge, 0)

			var tc_gl_d: float = 0.20 if has_s4_mix else 0.55
			n_gully_t = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1650, 240))
			var g_expr: String = "(1.0 - %.4f * tc) * clamp((0.0 - br - 24.0) / 110.0, 0.0, 1.0)" % tc_gl_d
			var g_in: Array[String] = ["tc", "br"]
			var g_nodes: Array[int] = [n_tc, n_body_rl]
			if n_p_hh != -1:
				g_expr += " * (0.65 + 0.35 * phh)"
				g_in.append("phh")
				g_nodes.append(n_p_hh)
			else:
				g_expr += " * %.4f" % (0.65 + 0.35 * hh)
			g_expr += " * ge * cd * 7.5 * ta * calm"
			g_in.append("ge")
			g_nodes.append(n_ge)
			g_in.append("cd")
			g_nodes.append(n_cdamp)
			g_in.append("ta")
			g_nodes.append(n_ta_eff)
			g_in.append("calm")
			g_nodes.append(n_calm)
			if n_p_gl != -1:
				g_expr += " * pgl"
				g_in.append("pgl")
				g_nodes.append(n_p_gl)
			else:
				g_expr += " * %.4f" % erosion_gullies
			if _curve_gully != null:
				var n_gu: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1530, 310))
				fn.set_node_param(n_gu, 0, "clamp(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)")
				fn.set_expression_node_inputs(n_gu, PackedStringArray(["st"]))
				fn.add_connection(n_st, 0, n_gu, 0)
				var n_gc_g: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1590, 310))
				fn.set_node_param(n_gc_g, 0, _curve_gully)
				fn.add_connection(n_gu, 0, n_gc_g, 0)
				g_expr += " * gc"
				g_in.append("gc")
				g_nodes.append(n_gc_g)
			fn.set_node_param(n_gully_t, 0, g_expr)
			fn.set_expression_node_inputs(n_gully_t, PackedStringArray(g_in))
			for gi in g_nodes.size():
				fn.add_connection(g_nodes[gi], 0, n_gully_t, gi)

		var n_all_rl: int = n_body_rl
		if n_cliff_hw != -1 or n_gully_t != -1:
			n_all_rl = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1580, 60))
			var all_expr: String = "br"
			var all_in: Array[String] = ["br"]
			var all_nodes: Array[int] = [n_body_rl]
			if n_cliff_hw != -1:
				all_expr += " - clf"
				all_in.append("clf")
				all_nodes.append(n_cliff_hw)
			if n_gully_t != -1:
				all_expr += " + gly"
				all_in.append("gly")
				all_nodes.append(n_gully_t)
			fn.set_node_param(n_all_rl, 0, all_expr)
			fn.set_expression_node_inputs(n_all_rl, PackedStringArray(all_in))
			for ai in all_nodes.size():
				fn.add_connection(all_nodes[ai], 0, n_all_rl, ai)

		n_raw_surf = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1630, 60))
		if n_hc_mod != -1:
			fn.set_node_param(n_raw_surf, 0, "((1.0 - ta + ta * hc) * rl) + ((1.0 - ta + 0.12 * ta + 0.88 * hc * ta) * dt)")
			fn.set_expression_node_inputs(n_raw_surf, PackedStringArray(["ta", "hc", "rl", "dt"]))
			fn.add_connection(n_ta, 0, n_raw_surf, 0)
			fn.add_connection(n_hc_mod, 0, n_raw_surf, 1)
			fn.add_connection(n_all_rl, 0, n_raw_surf, 2)
			fn.add_connection(n_det_t, 0, n_raw_surf, 3)
		else:
			fn.set_node_param(n_raw_surf, 0, "rl + dt")
			fn.set_expression_node_inputs(n_raw_surf, PackedStringArray(["rl", "dt"]))
			fn.add_connection(n_all_rl, 0, n_raw_surf, 0)
			fn.add_connection(n_det_t, 0, n_raw_surf, 1)
	else:
		n_raw_surf = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1560, 60))
		var raw_expr: String = "mt - bast - rt - bt + dt"
		var raw_in: Array[String] = ["mt", "bast", "rt", "bt", "dt"]
		var raw_nodes: Array[int] = [n_macro_t, n_bast, n_ridge_t, n_bld_t, n_det_t]
		if n_extra_peak != -1:
			raw_expr += " - spk"
			raw_in.append("spk")
			raw_nodes.append(n_extra_peak)
		if n_stack_t != -1:
			raw_expr += " - stk"
			raw_in.append("stk")
			raw_nodes.append(n_stack_t)
		if n_real_t != -1:
			raw_expr += " - rlt"
			raw_in.append("rlt")
			raw_nodes.append(n_real_t)
		if n_massif_t != -1:
			raw_expr += " - mas"
			raw_in.append("mas")
			raw_nodes.append(n_massif_t)
		fn.set_node_param(n_raw_surf, 0, raw_expr)
		fn.set_expression_node_inputs(n_raw_surf, PackedStringArray(raw_in))
		for ri in raw_nodes.size():
			fn.add_connection(raw_nodes[ri], 0, n_raw_surf, ri)

	# Optional Overall Steepness Rarity Graph (0% = gentle low-angle plateaus, 100% = steep high-angle mountain walls!)
	# Bypassed at linear default -> 0.0000m drift!
	var n_surf_in: int = n_raw_surf
	if _curve_steepness != null:
		var n_su: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1560, 150))
		fn.set_node_param(n_su, 0, "clamp(0.5 + 0.537 * reg / sqrt(reg * reg + 0.080), 0.0, 1.0)")
		fn.set_expression_node_inputs(n_su, PackedStringArray(["reg"]))
		fn.add_connection(n_reg_n, 0, n_su, 0)

		var n_sc_v: int = fn.create_node(VoxelGraphFunction.NODE_CURVE, Vector2(1610, 150))
		fn.set_node_param(n_sc_v, 0, _curve_steepness)
		fn.add_connection(n_su, 0, n_sc_v, 0)

		var steep_amp: float = 145.0 * steepness
		n_surf_in = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1650, 95))
		fn.set_node_param(n_surf_in, 0, "((1.0 - ta + 0.35 * ta + 1.30 * sc * ta) * rs) - (sc - 0.5) * %.4f * ta * calm" % steep_amp)
		fn.set_expression_node_inputs(n_surf_in, PackedStringArray(["ta", "sc", "rs", "calm"]))
		fn.add_connection(n_ta, 0, n_surf_in, 0)
		fn.add_connection(n_sc_v, 0, n_surf_in, 1)
		fn.add_connection(n_raw_surf, 0, n_surf_in, 2)
		fn.add_connection(n_calm, 0, n_surf_in, 3)

	# Smooth rational soft-cap (76m in Stage I -> 0.0000m Stage I drift! Lifts cleanly in Stage II+ for tall hills, Realism & Massif Architecture!)
	var soft_cap_hi: float = 76.0 + _max_spike_delta * 46.0 + maxf(0.0, _max_hh - 1.0) * 65.0 + _max_realism * 85.0 + _max_massif * 260.0 + _max_cliff * 40.0 + (95.0 * steepness if _curve_steepness != null else 0.0)
	var n_surf_d: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1680, 15))
	if soft_cap_hi > 76.001:
		fn.set_node_param(n_surf_d, 0, "1.0 + abs(rs) / (76.0 + %.4f * ta)" % (soft_cap_hi - 76.0))
		fn.set_expression_node_inputs(n_surf_d, PackedStringArray(["rs", "ta"]))
		fn.add_connection(n_surf_in, 0, n_surf_d, 0)
		fn.add_connection(n_ta_eff, 0, n_surf_d, 1)
	else:
		fn.set_node_param(n_surf_d, 0, "1.0 + abs(rs) / 76.0000")
		fn.set_expression_node_inputs(n_surf_d, PackedStringArray(["rs"]))
		fn.add_connection(n_surf_in, 0, n_surf_d, 0)

	var n_surf: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1770, 60))
	fn.set_node_param(n_surf, 0, "rs / sd")
	fn.set_expression_node_inputs(n_surf, PackedStringArray(["rs", "sd"]))
	fn.add_connection(n_surf_in, 0, n_surf, 0)
	fn.add_connection(n_surf_d, 0, n_surf, 1)

	# Optional winding canyons in Stage II+ (off by default at canyon_strength = 0.0)
	var n_cn_val: int = -1
	if canyon_strength > 0.01:
		var n_cn_noise: int = fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2(660, -380))
		fn.set_node_param(n_cn_noise, 0, noise_canyon)
		fn.add_connection(n_px, 0, n_cn_noise, 0)
		fn.add_connection(n_pz, 0, n_cn_noise, 1)

		var cw_in: float = 0.036 * canyon_width
		var cw_fade: float = maxf(0.02, 0.065 * canyon_width)
		var c_amp: float = 19.0 * canyon_strength
		n_cn_val = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(920, -380))
		fn.set_node_param(
			n_cn_val,
			0,
			"(1.0 - clamp((abs(cn) - %.5f) / %.5f, 0.0, 1.0)) * (1.0 - tc * 0.65) * max(0.0, 1.0 - sqrt(db * db + 16.0) / 36.0) * %.4f * ta" % [cw_in, cw_fade, c_amp]
		)
		fn.set_expression_node_inputs(n_cn_val, PackedStringArray(["cn", "tc", "db", "ta"]))
		fn.add_connection(n_cn_noise, 0, n_cn_val, 0)
		fn.add_connection(n_tc, 0, n_cn_val, 1)
		fn.add_connection(n_base, 0, n_cn_val, 2)
		fn.add_connection(n_ta, 0, n_cn_val, 3)

	if as_heightfield:
		# Solve db(y, z) + (surf * calm + can) == 0 directly for world surface altitude Y in meters!
		var n_off: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1860, 140))
		if canyon_strength > 0.01:
			fn.set_node_param(n_off, 0, "surf * calm + can")
			fn.set_expression_node_inputs(n_off, PackedStringArray(["surf", "calm", "can"]))
			fn.add_connection(n_surf, 0, n_off, 0)
			fn.add_connection(n_calm, 0, n_off, 1)
			fn.add_connection(n_cn_val, 0, n_off, 2)
		else:
			fn.set_node_param(n_off, 0, "surf * calm")
			fn.set_expression_node_inputs(n_off, PackedStringArray(["surf", "calm"]))
			fn.add_connection(n_surf, 0, n_off, 0)
			fn.add_connection(n_calm, 0, n_off, 1)

		var n_ys1: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1960, 140))
		fn.set_node_param(n_ys1, 0, "y - sqrt(1.0 + sl * sl) * off / max(0.25, sl)")
		fn.set_expression_node_inputs(n_ys1, PackedStringArray(["y", "off", "sl"]))
		fn.add_connection(n_y, 0, n_ys1, 0)
		fn.add_connection(n_off, 0, n_ys1, 1)
		fn.add_connection(n_sl, 0, n_ys1, 2)

		var bz_sl_s1: Vector2i = _add_base_z_and_slope_nodes(fn, n_ys1, b2, b3, b4, 2000.0)
		var n_ys2: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2060, 140))
		fn.set_node_param(n_ys2, 0, "(bz - z - sqrt(1.0 + sl * sl) * off) / max(0.25, sl) + ys")
		fn.set_expression_node_inputs(n_ys2, PackedStringArray(["ys", "z", "bz", "off", "sl"]))
		fn.add_connection(n_ys1, 0, n_ys2, 0)
		fn.add_connection(n_z, 0, n_ys2, 1)
		fn.add_connection(bz_sl_s1.x, 0, n_ys2, 2)
		fn.add_connection(n_off, 0, n_ys2, 3)
		fn.add_connection(bz_sl_s1.y, 0, n_ys2, 4)

		var bz_sl_s2: Vector2i = _add_base_z_and_slope_nodes(fn, n_ys2, b2, b3, b4, 2120.0)
		var n_ys3: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2160, 140))
		fn.set_node_param(n_ys3, 0, "(bz - z - sqrt(1.0 + sl * sl) * off) / max(0.25, sl) + ys")
		fn.set_expression_node_inputs(n_ys3, PackedStringArray(["ys", "z", "bz", "off", "sl"]))
		fn.add_connection(n_ys2, 0, n_ys3, 0)
		fn.add_connection(n_z, 0, n_ys3, 1)
		fn.add_connection(bz_sl_s2.x, 0, n_ys3, 2)
		fn.add_connection(n_off, 0, n_ys3, 3)
		fn.add_connection(bz_sl_s2.y, 0, n_ys3, 4)

		var bz_sl_s3: Vector2i = _add_base_z_and_slope_nodes(fn, n_ys3, b2, b3, b4, 2240.0)
		var n_ys4: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2280, 140))
		fn.set_node_param(n_ys4, 0, "(bz - z - sqrt(1.0 + sl * sl) * off) / max(0.25, sl) + ys")
		fn.set_expression_node_inputs(n_ys4, PackedStringArray(["ys", "z", "bz", "off", "sl"]))
		fn.add_connection(n_ys3, 0, n_ys4, 0)
		fn.add_connection(n_z, 0, n_ys4, 1)
		fn.add_connection(bz_sl_s3.x, 0, n_ys4, 2)
		fn.add_connection(n_off, 0, n_ys4, 3)
		fn.add_connection(bz_sl_s3.y, 0, n_ys4, 4)

		var bz_sl_s4: Vector2i = _add_base_z_and_slope_nodes(fn, n_ys4, b2, b3, b4, 2320.0)
		var n_ys5: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2360, 140))
		fn.set_node_param(n_ys5, 0, "(bz - z - sqrt(1.0 + sl * sl) * off) / max(0.25, sl) + ys")
		fn.set_expression_node_inputs(n_ys5, PackedStringArray(["ys", "z", "bz", "off", "sl"]))
		fn.add_connection(n_ys4, 0, n_ys5, 0)
		fn.add_connection(n_z, 0, n_ys5, 1)
		fn.add_connection(bz_sl_s4.x, 0, n_ys5, 2)
		fn.add_connection(n_off, 0, n_ys5, 3)
		fn.add_connection(bz_sl_s4.y, 0, n_ys5, 4)

		fn.add_connection(n_ys5, 0, n_out, 0)
	else:
		var n_final: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1860, 140))
		if canyon_strength > 0.01:
			fn.set_node_param(n_final, 0, "surf * calm + can + db")
			fn.set_expression_node_inputs(n_final, PackedStringArray(["surf", "calm", "can", "db"]))
			fn.add_connection(n_surf, 0, n_final, 0)
			fn.add_connection(n_calm, 0, n_final, 1)
			fn.add_connection(n_cn_val, 0, n_final, 2)
			fn.add_connection(n_base, 0, n_final, 3)
		else:
			fn.set_node_param(n_final, 0, "surf * calm + db")
			fn.set_expression_node_inputs(n_final, PackedStringArray(["surf", "calm", "db"]))
			fn.add_connection(n_surf, 0, n_final, 0)
			fn.add_connection(n_calm, 0, n_final, 1)
			fn.add_connection(n_base, 0, n_final, 2)
		# Scale SDF by 0.04/voxel_scale so even vertical 80-deg canyon walls stay strictly inside (-1, +1)
		# with zero VoxelBuffer saturation/clamping (eliminates 90-degree voxel staircases completely!)
		var n_scaled_out: int = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(2060, 140))
		fn.set_node_param(n_scaled_out, 0, "val * %.6f" % (0.04 / maxf(0.1, voxel_scale)))
		fn.set_expression_node_inputs(n_scaled_out, PackedStringArray(["val"]))
		fn.add_connection(n_final, 0, n_scaled_out, 0)
		fn.add_connection(n_scaled_out, 0, n_out, 0)

	var compile_res: Dictionary = g.compile()
	last_compile_ok = bool(compile_res.get("success", false))
	if not last_compile_ok:
		print("[AscentVoxelGen] VoxelGeneratorGraph compile FAILED: ", compile_res)
		push_error("AscentVoxelGen: VoxelGeneratorGraph compile failed: %s" % str(compile_res))
	return g


func compute_base_z_core(y: float) -> float:
	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4
	var r2: float = 0.5 * ((y - b2) + sqrt((y - b2) * (y - b2) + 256.0))
	var r3: float = 0.5 * ((y - b3) + sqrt((y - b3) * (y - b3) + 400.0))
	var r4: float = 0.5 * ((y - b4) + sqrt((y - b4) * (y - b4) + 400.0))
	return -y * _s1 + r2 * d12 + r3 * d23 + r4 * d34


func compute_base_z(y: float) -> float:
	return compute_base_z_core(y)


# Exact analytical derivative -d(compute_base_z_core)/dy (matches VoxelGeneratorGraph bit-for-bit!)
func compute_local_slope_s(y: float) -> float:
	var b2: float = bounds.II
	var b3: float = bounds.III
	var b4: float = bounds.IV
	var d12: float = _s1 - _s2
	var d23: float = _s2 - _s3
	var d34: float = _s3 - _s4
	var dr2: float = 0.5 * (1.0 + (y - b2) / sqrt((y - b2) * (y - b2) + 256.0))
	var dr3: float = 0.5 * (1.0 + (y - b3) / sqrt((y - b3) * (y - b3) + 400.0))
	var dr4: float = 0.5 * (1.0 + (y - b4) / sqrt((y - b4) * (y - b4) + 400.0))
	return _s1 - dr2 * d12 - dr3 * d23 - dr4 * d34


func compute_base_y(z: float) -> float:
	var z2: float = -bounds.II * _s1
	var z3: float = z2 - (bounds.III - bounds.II) * _s2
	var z4: float = z3 - (bounds.IV - bounds.III) * _s3
	var y_est: float
	if z >= z2:
		y_est = -z / _s1
	elif z >= z3:
		y_est = bounds.II + (z2 - z) / _s2
	elif z >= z4:
		y_est = bounds.III + (z3 - z) / _s3
	else:
		y_est = bounds.IV + (z4 - z) / _s4
	for _i in 8:
		var z_e: float = compute_base_z_core(y_est)
		var s_loc: float = compute_local_slope_s(y_est)
		var err_z: float = z_e - z
		if absf(err_z) < 0.0005:
			break
		y_est += err_z / maxf(0.5, s_loc)
	return y_est


# Exact GDScript mirror in WORLD METERS calling the IDENTICAL native C++ ZN_FastNoiseLite instances.
# Matches VoxelGeneratorGraph visual & physics surface bit-for-bit across all altitudes!
func eval_sdf(x: float, y: float, z: float) -> float:
	# Evaluate stage weights from compute_base_y(z) (1:1 identical to build_surface_height_graph!)
	# Guarantees 0.00m visual-vs-physics parity across ALL stage transitions (bounds.II/III/IV)
	# and makes eval_sdf strictly monotonic in Y -> mathematically impossible to create invisible floating ground!
	var y_st: float = compute_base_y(z)
	var b1_off: float = _stage1_border_offset_val(x, z)
	var b3_w: float = _stage_border_warp_val(x, z, 1.35, 210.0)
	var b4_w: float = _stage_border_warp_val(x, z, 3.85, 240.0)
	var t2: float = AscentMath.smoothstep_val(bounds.II - 14.0, bounds.II + 46.0, y_st - b1_off)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 60.0, bounds.III + 65.0, y_st + b3_w)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 65.0, bounds.IV + 75.0, y_st + b4_w)

	var bz: float = compute_base_z_core(y)
	var s_loc: float = compute_local_slope_s(y)
	var db: float = (z - bz) / sqrt(1.0 + s_loc * s_loc)

	var w1: float = 1.0 - t2
	var w2: float = t2 * (1.0 - t3)
	var w3: float = t3 * (1.0 - t4)
	var w4: float = t4
	var p_hh: float = hill_height
	var p_bi: float = biome_balance
	var p_rl: float = terrain_realism
	var p_ms: float = massif_architecture
	var p_cl: float = cliff_headwalls
	var p_gl: float = erosion_gullies
	var p_sp: float = hill_spikiness
	var p_st: float = stacked_hill_chance
	var p_rnd: float = hill_randomness
	if _has_stage_mix:
		p_hh = _eval_stage_mix_param("hillHeight", hill_height, w1, w2, w3, w4, x, z)
		p_bi = _eval_stage_mix_param("biomeBalance", biome_balance, w1, w2, w3, w4, x, z)
		p_rl = _eval_stage_mix_param("terrainRealism", terrain_realism, w1, w2, w3, w4, x, z)
		p_ms = _eval_stage_mix_param("massifArchitecture", massif_architecture, w1, w2, w3, w4, x, z)
		p_cl = _eval_stage_mix_param("cliffHeadwalls", cliff_headwalls, w1, w2, w3, w4, x, z)
		p_gl = _eval_stage_mix_param("erosionGullies", erosion_gullies, w1, w2, w3, w4, x, z)
		p_sp = _eval_stage_mix_param("hillSpikiness", hill_spikiness, w1, w2, w3, w4, x, z)
		p_st = _eval_stage_mix_param("stackedHillChance", stacked_hill_chance, w1, w2, w3, w4, x, z)
		p_rnd = _eval_stage_mix_param("hillRandomness", hill_randomness, w1, w2, w3, w4, x, z)

	var calm: float = clampf((sqrt(x * x + (z - _spawn_z) * (z - _spawn_z)) - 14.0) / 28.0, 0.0, 1.0)
	var has_s1_mix: bool = _stage_mix_profiles.has("s1")
	var has_s4_mix: bool = _stage_mix_profiles.has("s4")
	var ta_eff: float = calm if has_s1_mix else t2

	var m: float = noise_macro.get_noise_2d(x, z)
	var d: float = noise_detail.get_noise_2d(x, z)

	var rnd_lo: float = clampf((0.50 - hill_randomness) / 0.50, 0.0, 1.0)
	var rnd_hi: float = clampf((hill_randomness - 0.50) / 0.50, 0.0, 4.0)
	var p_rnd_lo: float = clampf((0.50 - p_rnd) / 0.50, 0.0, 1.0)
	var geol_str: float = clampf(maxf(_max_realism, _max_massif), 0.0, 1.0)
	var warp_mult: float = ((1.0 - rnd_lo) + rnd_hi * 2.5) * (1.0 - 0.58 * geol_str * (1.0 - clampf(rnd_hi, 0.0, 1.0)))
	var eff_spacing: float = hill_scale * pow(maxf(0.15, hill_height), 0.55) * hill_spacing * hill_spacing

	if _max_rnd_lo > 0.001:
		var c_freq: float = TAU / maxf(40.0, 155.0 * eff_spacing)
		var mc: float = sin(x * c_freq + 1.570796) * sin(z * c_freq + 1.570796) * 0.95
		m = m * (1.0 - p_rnd_lo) + mc * p_rnd_lo

	var rnd_mod: float = 1.0
	var wx_n: float = 0.0
	if _curve_randomness != null or ta_eff > 0.0001:
		wx_n = noise_warp_x.get_noise_2d(x, z)
		if _curve_randomness != null:
			var ru: float = clampf(0.5 + 0.537 * wx_n / sqrt(wx_n * wx_n + 0.080), 0.0, 1.0)
			rnd_mod = 2.0 * _curve_randomness.sample_baked(ru)

	var rg: float = 0.0
	var zn: float = 0.0
	var st: float = 0.0
	var bld: float = 0.0
	var r: float = 0.0
	var px: float = x
	var pz: float = z
	var reg_n: float = 0.0
	if ta_eff > 0.0001:
		var wz_n: float = noise_warp_y.get_noise_2d(x, z)
		var w_amp: float = 32.0 * warp_strength * warp_mult * rnd_mod
		px = x + wx_n * w_amp
		pz = z + wz_n * w_amp
		reg_n = noise_region.get_noise_2d(x, z)
		var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
		var rg_off: float = 0.06 - 0.28 * p_bi + 0.16 * (pass_width - 1.0)
		var rg_lin: float = maxf(gentle_floor, clampf((reg_n + rg_off) / 0.44, 0.0, 1.0))
		if _curve_biome != null:
			var b_shift: float = 0.28 * p_bi - 0.16 * (pass_width - 1.0)
			var bs_v: float = b_shift - reg_n
			var bi_u: float = clampf(0.5 + 0.537 * bs_v / sqrt(bs_v * bs_v + 0.080), 0.0, 1.0)
			rg = 1.0 - _curve_biome.sample_baked(bi_u)
		else:
			rg = rg_lin * rg_lin * (3.0 - 2.0 * rg_lin)
		zn = noise_zone.get_noise_2d(px, pz)
		if _max_rnd_lo > 0.001:
			var cz_freq: float = TAU / maxf(40.0, 125.0 * hill_scale)
			var zc: float = sin(px * cz_freq + 1.570796) * sin(pz * cz_freq + 1.570796) * 0.85
			zn = zn * (1.0 - p_rnd_lo) + zc * p_rnd_lo
		st = noise_style.get_noise_2d(px, pz)
		bld = noise_boulder.get_noise_2d(px, pz)
		r = noise_ridge.get_noise_2d(px + pz * 0.42, pz - px * 0.35)

	var hc_val: float = 1.0
	if _curve_height != null and ta_eff > 0.0001:
		var hr_h: float = zn * 0.40 - m * 0.60
		var hu: float = clampf(0.5 + 0.534 * hr_h / sqrt(hr_h * hr_h + 0.048), 0.0, 1.0)
		hc_val = _curve_height.sample_baked(hu)

	var sep_lift: float = (hill_spacing - 1.0) * 0.24
	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base: float = -0.02 - cov_shift - 0.14 * p_bi + sep_lift
	var cm_raw: float = clampf((zn - (zn_base + 0.22 * rg - t3 * 0.07 - t4 * 0.07)) / 0.72, 0.0, 1.0)
	var cm: float = cm_raw * cm_raw * (3.0 - 2.0 * cm_raw) * ta_eff * calm

	var sc: float = stage_contrast
	var hh: float = hill_height
	var hh_ratio: float = p_hh / maxf(0.1, hh) if _has_stage_mix else 1.0
	var cr: float = cliff_relief
	var spike_delta: float = (hill_spikiness - 0.50) * 2.0
	var r_eps: float = maxf(0.002, 0.14 - minf(spike_delta, 1.0) * 0.134) if spike_delta >= 0.0 else (0.14 - spike_delta * 0.28)
	var rs: float = ridge_sharpness * hh * (1.0 + spike_delta * 0.85) * (1.0 - rnd_lo * 0.85)
	var sr: float = surface_roughness * ((1.0 - rnd_lo) + rnd_hi * 2.4)
	var bh: float = bastion_height * hh * (1.0 + minf(0.0, spike_delta) * 0.42)
	var bs: float = boulder_strength * hh * (1.0 + (hill_variation - 0.50) * 0.85) * (1.0 - rnd_lo * 0.85 + rnd_hi * 0.65)
	var rg_damp_m: float = clampf(0.68 * pass_flatness, 0.0, 0.82)
	var rg_damp_b: float = clampf(0.82 * pass_flatness, 0.0, 0.92)
	var rg_damp_c2: float = clampf(0.90 * pass_flatness, 0.0, 0.96)
	var rg_damp_c3: float = clampf(0.76 * pass_flatness, 0.0, 0.88)
	var rg_damp_c4: float = clampf(0.62 * pass_flatness, 0.0, 0.78)

	var bp: float = clampf((bld + 0.40) / 0.90, 0.0, 1.0)
	var rp: float = clampf((0.74 - sqrt(r * r + r_eps)) / 0.56, 0.0, 1.0)
	if _curve_spikiness != null:
		var rpu: float = clampf(0.5 + 0.534 * (rp - 0.38) / sqrt((rp - 0.38) * (rp - 0.38) + 0.045), 0.0, 1.0)
		rp = _curve_spikiness.sample_baked(rpu)

	var v_spread_raw: float = 0.72 * (hill_variation / 0.50)
	var v_base: float = maxf(0.08, 0.98 - 0.5 * v_spread_raw)
	var v_spread: float = (0.98 + 0.5 * v_spread_raw) - v_base
	var vu: float = clampf(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0) if _curve_variation != null else clampf((st + 0.40) / 0.80, 0.0, 1.0)
	if _curve_variation != null:
		vu = _curve_variation.sample_baked(vu)
	var pi: float = v_base + v_spread * vu

	var dyn_sep: float = clampf(absf(hill_variation - 0.50) * 2.0 + maxf(0.0, hill_height - 1.0) * 0.85 + maxf(0.0, hill_scale - 1.0) * 0.65 + absf(hill_spacing - 1.0) * 0.90, 0.0, 1.0)
	var wide_w: float = 0.0
	if dyn_sep > 0.001 and ta_eff > 0.0001:
		var mw: float = noise_macro_wide.get_noise_2d(x, z)
		wide_w = clampf((pi - 0.62) / 0.72, 0.0, 1.0) * dyn_sep * ta_eff
		m = (1.0 - wide_w * 0.82) * m + (wide_w * 0.82) * mw

	if (absf(hill_spacing - 1.0) > 0.005 or _curve_spacing != null) and ta_eff > 0.0001:
		var sp_gap: float = clampf((hill_spacing - 1.0) * 0.65, -0.35, 0.80)
		var sp_u: float = clampf(0.5 - 0.537 * m / sqrt(m * m + 0.080), 0.0, 1.0) if _curve_spacing != null else clampf((0.60 - m) / 1.20, 0.0, 1.0)
		var sp_c: float = _curve_spacing.sample_baked(sp_u) if _curve_spacing != null else sp_u
		var gap_thr: float = clampf(0.18 + sp_gap * 0.42, 0.02, 0.62)
		var gap_den: float = maxf(0.25, 1.0 - gap_thr)
		m = m * (1.0 - ta_eff) + (0.28 - clampf((sp_c - gap_thr) / gap_den, 0.0, 1.0) * 0.96) * ta_eff

	var sz_macro_w: float = 1.0
	var sz_bld_w: float = 1.0
	if _curve_scale != null:
		var sz_c: float = _curve_scale.sample_baked(clampf(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0))
		sz_macro_w = 2.0 * sz_c
		sz_bld_w = 2.0 - 2.0 * sz_c

	var cd: float = 1.0 - ((w1 * rg_damp_c2 if has_s1_mix else 0.0) + w2 * rg_damp_c2 + w3 * rg_damp_c3 + w4 * rg_damp_c4) * rg

	var r_w: float = clampf(p_rl, 0.0, 1.0)
	var rh_raw: float = 0.0
	var real_term: float = 0.0
	var m_real_mult: float = 1.0
	var bast_real_mult: float = 1.0
	var ridge_real_mult: float = 1.0
	var bld_real_mult: float = 1.0
	if _max_realism > 0.001 and ta_eff > 0.0001:
		rh_raw = clampf((0.26 - m) * 0.72 + (zn + 0.22) * 0.58, 0.0, 1.35)
		var rh_prof: float = (0.48 + 0.52 * sqrt(rh_raw + 0.0001)) * rh_raw
		var rc_r: float = 1.0
		if _curve_realism != null:
			var ru_r: float = clampf(0.5 - 0.537 * m / sqrt(m * m + 0.080), 0.0, 1.0)
			rc_r = _curve_realism.sample_baked(ru_r)
		var real_amp: float = 78.0 * p_rl * p_hh
		var crag_amp: float = 2.8 * p_rl * (1.0 - 0.92 * w4)
		var tc_real_d: float = 0.15 if has_s4_mix else 0.35
		real_term = ((0.84 + 0.16 * clampf((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * real_amp + (d * 0.72 + bld * 0.28) * crag_amp) * (1.0 - tc_real_d * w4) * rh_prof * rc_r * ta_eff * cd
		m_real_mult = 1.0 - 0.82 * r_w * ta_eff
		bast_real_mult = 1.0 - 0.58 * r_w * ta_eff
		ridge_real_mult = 1.0 - 0.88 * r_w * ta_eff + clampf(rh_raw * 1.15, 0.0, 1.0) * 0.68 * r_w * ta_eff
		bld_real_mult = 1.0 - 0.85 * r_w * ta_eff + clampf(rh_raw * 1.10, 0.0, 1.0) * 0.50 * r_w * ta_eff

	var massif_term: float = 0.0
	var massif_val_damp: float = 1.0
	if _max_massif > 0.001 and ta_eff > 0.0001:
		var mf: float = noise_massif.get_noise_2d(px, pz)
		var mp: float = clampf((mf + 0.14) / 0.82, 0.0, 1.0)
		var mv: float = clampf((-mf - 0.05) / 0.65, 0.0, 1.0)
		var m_pk: float = (0.82 + 0.18 * clampf((0.72 - sqrt(r * r + 0.080)) / 0.72, 0.0, 1.0)) * (0.52 + 0.48 * sqrt(mp + 0.0001)) * mp * 195.0
		var m_vl: float = (3.0 - 2.0 * mv) * mv * mv * 105.0
		var m_st: float = (0.42 + 0.36 * t3 + 0.32 * t4) * ta_eff * calm
		var mc_m: float = 1.0
		if _curve_massif != null:
			var mu: float = clampf(0.5 + 0.537 * mf / sqrt(mf * mf + 0.080), 0.0, 1.0)
			mc_m = _curve_massif.sample_baked(mu)
		var bio_m: float = (0.12 + 0.88 * cd) if _curve_biome != null else 1.0
		massif_term = (m_pk - m_vl) * (0.65 + 0.35 * p_hh) * p_ms * m_st * mc_m * bio_m
		massif_val_damp = 1.0 - 0.55 * clampf(p_ms, 0.0, 1.0) * mv * ta_eff

	var bsa: float = (0.58 + 0.42 * bp) * (18.5 * cr * bh) * w2
	var bsb: float = (0.50 + 0.50 * rp) * (23.0 * cr * sc * bh) * w3
	var bsc: float = (0.20 + 0.80 * rp) * (7.5 * cr * sc * bh) * w4
	var bast: float = (bsa + bsb + bsc) * bast_real_mult * cd * cm * pi * hh_ratio

	var wa_ma_amp: float = 24.0 if has_s1_mix else 5.8
	var tc_ma_amp: float = 24.0 if has_s4_mix else 12.0
	var ma: float = w1 * (wa_ma_amp * hh) + w2 * (31.0 * hh) + w3 * (36.0 * hh * sc) + w4 * (tc_ma_amp * hh * sc)
	var macro_term: float = (1.0 - rg_damp_m * rg * ta_eff) * m_real_mult * massif_val_damp * (0.72 + 0.36 * pi * ta_eff) * sz_macro_w * ma * m * hh_ratio

	var tc_ra_amp: float = 18.0 if has_s4_mix else 13.5
	var ra: float = (w1 * (12.0 * rs) if has_s1_mix else 0.0) + w2 * (16.5 * rs) + w3 * (22.5 * rs * sc) + w4 * (tc_ra_amp * rs * sc)
	var ridge_sp_scale: float = clampf(0.20 + 1.60 * p_sp, 0.20, 1.80) if _has_stage_mix else 1.0
	var ridge_term: float = (0.35 + 0.65 * cm) * ridge_real_mult * cd * ra * rp * ridge_sp_scale * hh_ratio

	var ba: float = (w1 * (3.5 * cr * bs) if has_s1_mix else 0.0) + w2 * (5.2 * cr * bs) + w3 * (4.8 * cr * bs) + w4 * (0.45 * cr * sc * bs)
	var boulder_term: float = (1.0 - rg_damp_b * rg) * (0.28 + 0.72 * cm) * sz_bld_w * (1.0 - wide_w * 0.65) * bld_real_mult * ba * (maxf(0.0, bld) * 0.57 + bld * 0.15) * hh_ratio

	var da: float = w1 * (1.10 * sr) + w2 * (0.55 * sr) + w3 * (0.50 * sr) + w4 * (0.12 * sr)
	var detail_term: float = da * d * (1.0 - 0.72 * rg * ta_eff) * rnd_mod

	var extra_peak: float = 0.0
	if _max_spike_delta > 0.001:
		var neg_m: float = maxf(0.0, -m)
		var eff_sp_d: float = maxf(0.0, p_sp * 2.0 - 1.0)
		var tc_sp_d: float = 0.15 if has_s4_mix else 0.60
		extra_peak = (1.0 - tc_sp_d * w4) * neg_m * neg_m * (48.0 * eff_sp_d * p_hh) * ta_eff * cd

	var stack_term: float = 0.0
	if _max_stacked > 0.001 and ta_eff > 0.0001:
		var sn: float = noise_stack.get_noise_2d(px, pz)
		var pn: float = noise_pass.get_noise_2d(px, pz)
		var pu: float = clampf(0.5 + 0.537 * pn / sqrt(pn * pn + 0.080), 0.0, 1.0) if _curve_stacked != null else clampf((pn + 0.55) / 1.10, 0.0, 1.0)
		if _curve_stacked != null:
			pu = _curve_stacked.sample_baked(pu)
		var bg: float = clampf(maxf((-m - 0.06) / 0.42, cm * 0.92), 0.0, 1.0)
		var bg_s: float = (3.0 - 2.0 * bg) * bg * bg
		var p_mask: float = pu if _curve_stacked != null else clampf((pu - maxf(0.0, 1.0 - p_st)) / 0.28, 0.0, 1.0)
		var st_gate: float = clampf(p_st * 4.0, 0.0, 1.0) if _has_stage_mix else 1.0
		var tc_st_d: float = 0.25 if has_s4_mix else 0.88
		stack_term = (1.0 - tc_st_d * w4) * bg_s * p_mask * maxf(0.0, sn + 0.14) * st_gate * (34.0 * p_hh * maxf(1.0, p_st)) * ta_eff * calm

	var canyon_term: float = 0.0
	if canyon_strength > 0.01 and t2 > 0.0001:
		var cn: float = noise_canyon.get_noise_2d(px, pz)
		var cw_in: float = 0.036 * canyon_width
		var cw_fade: float = maxf(0.02, 0.065 * canyon_width)
		var c_mask: float = 1.0 - clampf((absf(cn) - cw_in) / cw_fade, 0.0, 1.0)
		canyon_term = c_mask * (1.0 - t4 * 0.65) * (19.0 * canyon_strength) * t2 * maxf(0.0, 1.0 - sqrt(db * db + 16.0) / 36.0)

	var body_rl: float = macro_term - bast - ridge_term - boulder_term - extra_peak - stack_term - real_term - massif_term
	var cliff_hw_term: float = 0.0
	if _max_cliff > 0.001 and ta_eff > 0.0001:
		var step_h: float = 180.0 * clampf(hill_scale, 0.50, 2.20)
		var ph: float = (-body_rl * 0.35 + x * 0.24 + z * 0.18 + wx_n * 18.0) / step_h
		var sw: float = maxf(0.0, sin(ph * 6.283185)) * 0.65
		var bm: float = _curve_cliff.sample_baked(clampf(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)) if _curve_cliff != null else clampf((st + 0.34) / 0.72, 0.0, 1.0)
		var eff_cl: float = clampf(p_cl, 0.0, 1.0) + maxf(0.0, p_cl - 1.0) * 0.35
		var cl_amp: float = 8.5 * eff_cl * clampf(hill_scale, 0.65, 1.85)
		var tc_cl_d: float = 0.15 if has_s4_mix else 0.68
		cliff_hw_term = (1.0 - tc_cl_d * w4) * clampf((-body_rl - 20.0) / 110.0, 0.0, 1.0) * sw * bm * cl_amp * ta_eff * calm

	var gully_term: float = 0.0
	if _max_gully > 0.001 and ta_eff > 0.0001:
		var gn: float = noise_gully.get_noise_2d(px * 0.85, pz * 0.16)
		var gv: float = clampf((0.36 - sqrt(gn * gn + 0.045)) / 0.32, 0.0, 1.0)
		var ge: float = gv * gv * 0.55
		var gc_g: float = _curve_gully.sample_baked(clampf(0.5 + 0.537 * st / sqrt(st * st + 0.080), 0.0, 1.0)) if _curve_gully != null else 1.0
		var tc_gl_d: float = 0.20 if has_s4_mix else 0.55
		gully_term = (1.0 - tc_gl_d * w4) * clampf((-body_rl - 24.0) / 110.0, 0.0, 1.0) * ge * gc_g * cd * (7.5 * p_gl * (0.65 + 0.35 * p_hh)) * ta_eff * calm

	var all_rl: float = body_rl - cliff_hw_term + gully_term
	var raw_surf: float
	if _curve_height != null:
		raw_surf = (1.0 - t2 + t2 * hc_val) * all_rl + (1.0 - t2 + (0.12 + 0.88 * hc_val) * t2) * detail_term
	else:
		raw_surf = all_rl + detail_term
	if _curve_steepness != null and t2 > 0.0001:
		var su: float = clampf(0.5 + 0.537 * reg_n / sqrt(reg_n * reg_n + 0.080), 0.0, 1.0)
		var sc_v: float = _curve_steepness.sample_baked(su)
		raw_surf = (1.0 - t2 + (0.35 + 1.30 * sc_v) * t2) * raw_surf - (sc_v - 0.5) * (145.0 * steepness) * t2 * calm
	var soft_cap_hi: float = 76.0 + _max_spike_delta * 46.0 + maxf(0.0, _max_hh - 1.0) * 65.0 + _max_realism * 85.0 + _max_massif * 260.0 + _max_cliff * 40.0 + (95.0 * steepness if _curve_steepness != null else 0.0)
	var soft_cap: float = 76.0 + (soft_cap_hi - 76.0) * ta_eff
	var surf: float = raw_surf / (1.0 + absf(raw_surf) / soft_cap)
	return surf * calm + canyon_term + db


func eval_normal(x: float, y: float, z: float, eps: float = 0.65) -> Vector3:
	var dx: float = eval_sdf(x + eps, y, z) - eval_sdf(x - eps, y, z)
	var dy: float = eval_sdf(x, y + eps, z) - eval_sdf(x, y - eps, z)
	var dz: float = eval_sdf(x, y, z + eps) - eval_sdf(x, y, z - eps)
	var n := Vector3(dx, dy, dz)
	return n.normalized() if n.length_squared() > 1e-8 else Vector3.UP


# 3-sample forward-difference normal when s0 = eval_sdf(x, y, z) is already known (50% fewer SDF calls than eval_normal)
func eval_normal_fast(x: float, y: float, z: float, s0: float = NAN, eps: float = 0.55) -> Vector3:
	var base_s: float = eval_sdf(x, y, z) if is_nan(s0) else s0
	var dx: float = eval_sdf(x + eps, y, z) - base_s
	var dy: float = eval_sdf(x, y + eps, z) - base_s
	var dz: float = eval_sdf(x, y, z + eps) - base_s
	var n := Vector3(dx, dy, dz)
	return n.normalized() if n.length_squared() > 1e-8 else Vector3.UP


# Live terrain property readout for the F4 Terrain Diagnostic Inspector HUD
func eval_debug_info(x: float, y: float, z: float) -> Dictionary:
	var t2: float = AscentMath.smoothstep_val(bounds.II - 5.0, bounds.II + 95.0, y)
	var t3: float = AscentMath.smoothstep_val(bounds.III - 24.0, bounds.III + 48.0, y)
	var t4: float = AscentMath.smoothstep_val(bounds.IV - 28.0, bounds.IV + 56.0, y)
	var bz: float = compute_base_z_core(y)
	var s_loc: float = compute_local_slope_s(y)
	var db: float = (z - bz) / sqrt(1.0 + s_loc * s_loc)
	var calm: float = clampf((sqrt(x * x + (z - _spawn_z) * (z - _spawn_z)) - 14.0) / 28.0, 0.0, 1.0)
	var rg: float = 0.0
	var zn: float = 0.0
	if t2 > 0.0001:
		var wx_n: float = noise_warp_x.get_noise_2d(x, z)
		var wz_n: float = noise_warp_y.get_noise_2d(x, z)
		var px: float = x + wx_n * (32.0 * warp_strength)
		var pz: float = z + wz_n * (32.0 * warp_strength)
		var reg_n: float = noise_region.get_noise_2d(x, z)
		var gentle_floor: float = 0.80 if (steepness <= 0.85 and cliff_coverage <= 0.80) else 0.0
		var rg_off: float = 0.06 - 0.28 * biome_balance + 0.16 * (pass_width - 1.0)
		var rg_lin: float = maxf(gentle_floor, clampf((reg_n + rg_off) / 0.44, 0.0, 1.0))
		rg = rg_lin * rg_lin * (3.0 - 2.0 * rg_lin)
		zn = noise_zone.get_noise_2d(px, pz)
	var sep_lift: float = (hill_spacing - 1.0) * 0.24
	var cov_shift: float = 0.20 * (cliff_coverage - 1.0)
	var zn_base: float = -0.02 - cov_shift - 0.14 * biome_balance + sep_lift
	var cm_raw: float = clampf((zn - (zn_base + 0.22 * rg - t3 * 0.07 - t4 * 0.07)) / 0.72, 0.0, 1.0)
	var cm: float = cm_raw * cm_raw * (3.0 - 2.0 * cm_raw) * t2 * calm
	var sdf_val: float = eval_sdf(x, y, z)
	var n: Vector3 = eval_normal(x, y, z, 0.65)
	var slope_deg: float = rad_to_deg(acos(clampf(n.y, -1.0, 1.0)))
	var stage_num: int = 1
	if y >= bounds.IV:
		stage_num = 4
	elif y >= bounds.III:
		stage_num = 3
	elif y >= bounds.II:
		stage_num = 2
	return {
		"sdf": sdf_val,
		"db": db,
		"normal": n,
		"slope_deg": slope_deg,
		"overhang": n.y < 0.08,
		"cm": cm,
		"ip": rg * t2,
		"rg": rg,
		"cave": 0.0,
		"stage": stage_num,
	}


# High-precision downward SDF trace for exact (<4mm) prop, grass, and tree ground seating
func find_surface_y_at(x: float, z: float, y_hint: float = NAN) -> float:
	if not is_nan(y_hint):
		var h_hi: float = y_hint + 4.0
		var h_lo: float = y_hint - 4.0
		if eval_sdf(x, h_hi, z) > 0.0 and eval_sdf(x, h_lo, z) <= 0.0:
			for _bi_fast in 11:
				var mid_f: float = (h_lo + h_hi) * 0.5
				if eval_sdf(x, mid_f, z) <= 0.0:
					h_lo = mid_f
				else:
					h_hi = mid_f
				if h_hi - h_lo < 0.004:
					break
			return (h_lo + h_hi) * 0.5

	var by: float = compute_base_y(z) if is_nan(y_hint) else y_hint
	var y_pad: float = 95.0 + maxf(0.0, _max_hh - 1.0) * 65.0 + _max_realism * 55.0 + _max_massif * 260.0 + _max_cliff * 45.0
	var y_hi: float = by + y_pad
	var y_lo: float = by - y_pad
	var y_cur: float = y_hi
	var prev_y: float = y_hi
	var prev_sdf: float = eval_sdf(x, y_hi, z)
	if prev_sdf <= 0.0:
		y_hi += maxf(120.0, y_pad * 0.5)
		prev_y = y_hi
		prev_sdf = eval_sdf(x, y_hi, z)
		y_cur = y_hi

	var max_it: int = 160 if y_pad > 160.0 else 96
	var max_step: float = 14.0 if y_pad > 160.0 else 8.0
	for _it in max_it:
		var step: float = clampf(prev_sdf * 0.65, 1.5, max_step)
		y_cur = prev_y - step
		if y_cur < y_lo:
			break
		var cur_sdf: float = eval_sdf(x, y_cur, z)
		if cur_sdf <= 0.0:
			var lo: float = y_cur
			var hi: float = prev_y
			for _bi in 14:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, mid, z) <= 0.0:
					lo = mid
				else:
					hi = mid
				if hi - lo < 0.004:
					break
			return (lo + hi) * 0.5
		prev_y = y_cur
		prev_sdf = cur_sdf
	return by


# Ultra-fast local vertical SDF trace around a wheel/chassis hint Y (2-3 SDF calls when grounded, returns -INF if airborne)
func find_wheel_surface_y_fast(x: float, y_hint: float, z: float, ny_hint: float = 0.85) -> float:
	var s_cur: float = eval_sdf(x, y_hint, z)
	if absf(s_cur) < 0.015:
		return y_hint

	# Fast-path local secant solver: grounded wheels are almost always within ~1.2m of the surface,
	# so 1 slope-adjusted step + 1 secant interpolation converges to <1cm in just 2-3 eval_sdf calls!
	if absf(s_cur) <= 1.35:
		var slope_div: float = maxf(0.32, ny_hint)
		var y1: float = y_hint - clampf(s_cur / slope_div, -1.75, 1.75)
		var s1: float = eval_sdf(x, y1, z)
		if absf(s1) < 0.018:
			return y1
		var ds: float = s1 - s_cur
		if absf(ds) > 1e-4:
			var y2: float = y1 - s1 * (y1 - y_hint) / ds
			var crossed: bool = (s_cur > 0.0 and s1 <= 0.0) or (s_cur <= 0.0 and s1 > 0.0)
			if crossed:
				var b_lo: float = minf(y_hint, y1)
				var b_hi: float = maxf(y_hint, y1)
				y2 = clampf(y2, b_lo, b_hi)
				if b_hi - b_lo < 0.22 and ny_hint >= 0.72:
					return y2
				var s2: float = eval_sdf(x, y2, z)
				if absf(s2) < 0.022:
					return y2
				# 1 final linear interpolation on the narrower half-bracket
				var y3: float
				if (s_cur > 0.0 and s2 <= 0.0) or (s_cur <= 0.0 and s2 > 0.0):
					var d_a: float = s2 - s_cur
					y3 = y2 - s2 * (y2 - y_hint) / d_a if absf(d_a) > 1e-4 else (y2 + y_hint) * 0.5
				else:
					var d_b: float = s1 - s2
					y3 = y1 - s1 * (y1 - y2) / d_b if absf(d_b) > 1e-4 else (y1 + y2) * 0.5
				return clampf(y3, b_lo, b_hi)
			elif absf(y2 - y1) < 1.15 and y2 >= y_hint - 3.8 and y2 <= y_hint + 3.2:
				var s2b: float = eval_sdf(x, y2, z)
				if absf(s2b) < 0.024:
					return y2
				if (s1 > 0.0 and s2b <= 0.0) or (s1 <= 0.0 and s2b > 0.0):
					var d_c: float = s2b - s1
					return y2 - s2b * (y2 - y1) / d_c if absf(d_c) > 1e-4 else (y1 + y2) * 0.5

	# Fallback vertical march for airborne drops or steep overhangs (short march + 4-step bisection + linear lerp)
	if s_cur > 0.0:
		var prev_y: float = y_hint
		var prev_s: float = s_cur
		var min_y: float = y_hint - 3.8
		for _i in 9:
			var step: float = clampf(prev_s * 0.84, 0.32, 1.55)
			var y_next: float = maxf(min_y, prev_y - step)
			var s_next: float = eval_sdf(x, y_next, z)
			if s_next <= 0.0:
				var lo: float = y_next
				var hi: float = prev_y
				var s_lo: float = s_next
				var s_hi: float = prev_s
				for _bi in 4:
					var mid: float = (lo + hi) * 0.5
					var sm: float = eval_sdf(x, mid, z)
					if sm <= 0.0:
						lo = mid
						s_lo = sm
					else:
						hi = mid
						s_hi = sm
					if hi - lo < 0.025:
						break
				var den: float = s_hi - s_lo
				return lo + (hi - lo) * clampf(-s_lo / den, 0.0, 1.0) if absf(den) > 1e-4 else (lo + hi) * 0.5
			if y_next <= min_y:
				return -INF
			prev_y = y_next
			prev_s = s_next
		return -INF
	else:
		var prev_y2: float = y_hint
		var prev_s2: float = s_cur
		var max_y: float = y_hint + 3.2
		for _j in 8:
			var y_up: float = minf(max_y, prev_y2 + clampf(absf(prev_s2) * 0.84, 0.35, 1.45))
			var s_up: float = eval_sdf(x, y_up, z)
			if s_up > 0.0:
				var lo2: float = prev_y2
				var hi2: float = y_up
				var s_lo2: float = prev_s2
				var s_hi2: float = s_up
				for _bi2 in 4:
					var mid2: float = (lo2 + hi2) * 0.5
					var sm2: float = eval_sdf(x, mid2, z)
					if sm2 <= 0.0:
						lo2 = mid2
						s_lo2 = sm2
					else:
						hi2 = mid2
						s_hi2 = sm2
					if hi2 - lo2 < 0.025:
						break
				var den2: float = s_hi2 - s_lo2
				return lo2 + (hi2 - lo2) * clampf(-s_lo2 / den2, 0.0, 1.0) if absf(den2) > 1e-4 else (lo2 + hi2) * 0.5
			if y_up >= max_y:
				return -INF
			prev_y2 = y_up
			prev_s2 = s_up
		return -INF


# High-precision -Z SDF trace from outside mountain to find outermost surface Z at altitude y
func find_surface_z_at(x: float, y: float) -> float:
	var bz: float = compute_base_z(y)
	var z_pad: float = 120.0 + maxf(0.0, _max_hh - 1.0) * 75.0 + _max_realism * 75.0 + _max_massif * 300.0 + _max_cliff * 55.0
	var prev_z: float = bz + z_pad
	var prev_sdf: float = eval_sdf(x, y, prev_z)
	var z_min: float = bz - z_pad
	var max_it: int = 160 if z_pad > 160.0 else 96
	var max_step: float = 14.0 if z_pad > 160.0 else 8.0
	for _it in max_it:
		var step: float = clampf(prev_sdf * 0.65, 1.5, max_step)
		var z_cur: float = prev_z - step
		if z_cur < z_min:
			break
		var cur_sdf: float = eval_sdf(x, y, z_cur)
		if cur_sdf <= 0.0:
			var lo: float = z_cur
			var hi: float = prev_z
			for _bi in 14:
				var mid: float = (lo + hi) * 0.5
				if eval_sdf(x, y, mid) <= 0.0:
					lo = mid
				else:
					hi = mid
				if hi - lo < 0.004:
					break
			return (lo + hi) * 0.5
		prev_z = z_cur
		prev_sdf = cur_sdf
	return bz


# Raycast directly against the C++ SDF (instant fallback when collider hasn't uploaded yet after warp)
func raycast_sdf(orig: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var d_norm: Vector3 = dir.normalized()
	var t: float = 0.0
	var prev_t: float = 0.0
	var prev_s: float = eval_sdf(orig.x, orig.y, orig.z)
	if prev_s <= 0.0:
		return {"pos": orig, "normal": eval_normal(orig.x, orig.y, orig.z), "dist": 0.0}
	for _i in 36:
		var step: float = clampf(prev_s * 0.72, 0.22, 4.0)
		t = prev_t + step
		if t > max_dist:
			t = max_dist
		var p: Vector3 = orig + d_norm * t
		var s: float = eval_sdf(p.x, p.y, p.z)
		if s <= 0.0:
			var lo: float = prev_t
			var hi: float = t
			for _bi in 8:
				var mid: float = (lo + hi) * 0.5
				var pm: Vector3 = orig + d_norm * mid
				if eval_sdf(pm.x, pm.y, pm.z) <= 0.0:
					hi = mid
				else:
					lo = mid
			var hit_t: float = (lo + hi) * 0.5
			var hp: Vector3 = orig + d_norm * hit_t
			return {"pos": hp, "normal": eval_normal(hp.x, hp.y, hp.z), "dist": hit_t}
		if t >= max_dist:
			break
		prev_t = t
		prev_s = s
	return {}
