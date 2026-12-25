@tool
class_name AscentSettings
extends RefCounted

const BUILD_VERSION: String = "v0.76"
const CONFIG_VERSION: int = 3
const SETTINGS_PATH: String = "user://ascent_settings.json"
const EXPORT_PATH: String = "user://ascent-settings.json"
const CUSTOM_PRESETS_PATH: String = "user://ascent_terrain_presets.json"

# Terrain generation
var overall_steepness: float = 1.0
var stage1_steepness: float = 1.0
var stage2_steepness: float = 1.0
var stage3_steepness: float = 1.0
var stage4_steepness: float = 1.0
var cliff_coverage: float = 1.0
var pass_width: float = 1.0
var cliff_relief: float = 1.0
var stage_length_scale: float = 1.0
var stage1_length: float = 192.0
var stage2_length: float = 1408.0
var stage3_length: float = 1600.0
var stage4_length: float = 1200.0
var stage1_snow: float = 0.00
var stage2_snow: float = 0.00
var stage3_snow: float = 0.55
var stage4_snow: float = 0.60
var poly_faceting: float = 0.85
var terrain_seed: int = 101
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
# Per-slider rarity/distribution remap curves: key -> Array of [x, y] pairs in [0, 1]
# Default empty / [[0.0, 0.0], [1.0, 1.0]] = exact linear identity (zero change to default terrain)
var terrain_curves: Dictionary = {}
# Per-stage multi-preset altitude zones: "s1".."s4" -> Array of {name, weight, strength, params, biomes?}
# Empty = use global terrain sliders (exact 0.0 drift at default!)
var stage_biome_mixes: Dictionary = {}
# Per-stage progression ramps (kept for backward compatibility)
var stage_mix_ramps: Dictionary = {}
# Per-stage 2D biome patches toggle: "s1".."s4" -> "biomes" (enables 2D biome circles inside each altitude zone card)
var stage_mix_modes: Dictionary = {}
# Per-stage smooth gradual transition toggle: "s1".."s4" -> true (wide organic crossfade between presets instead of sharp cut)
var stage_mix_smooth: Dictionary = {}
# Per-stage smooth transition half-width (fraction of stage, 0.06..0.45; default 0.20 when smooth is ON)
var stage_mix_smooth_width: Dictionary = {}
# Optional extra smooth transition half-width (meters) across stage boundaries: "s2" (S1<->S2), "s3" (S2<->S3), "s4" (S3<->S4)
var stage_border_smooth: Dictionary = {}
# Last selected Terrain Lab preset (persisted across sessions so reopening remembers your selection)
var active_preset_name: String = "Eternity"
var active_preset_is_custom: bool = false

# Fog & FOV curve
var fog_density: float = 1.0
var side_fog_amount: float = 0.35
var side_fog_pulse: float = 0.45
var side_fog_start_angle: float = 0.36
var fov_curve: float = 0.0
var base_fov: float = 72.0

var stage1_fog_mode: int = 0
var stage2_fog_mode: int = 0

# Rendering & controls
var render_distance: float = 1000.0
var mouse_sensitivity: float = 1.0
var master_volume: float = 1.0
var vsync_enabled: bool = true
var terrain_texture_enabled: bool = true
var rover_texture_enabled: bool = true
var voxel_lods_enabled: bool = true
var show_distant_silhouette: bool = true
var vehicle_model: int = 2  # 0 = Original 4x4, 1 = Arctic 6x6 Expedition, 2 = Arctic 6x6 Armored
var hud_style: int = 0


class StageBounds:
	var I: float = 0.0
	var II: float = 192.0
	var III: float = 1600.0
	var IV: float = 3200.0

	func _init(p_ii: float, p_iii: float, p_iv: float) -> void:
		I = 0.0
		II = p_ii
		III = p_iii
		IV = p_iv


func _init(p_use_eternity_default: bool = true) -> void:
	if p_use_eternity_default:
		apply_eternity_terrain_defaults()


func clone() -> AscentSettings:
	var s := AscentSettings.new(false)
	s.overall_steepness = overall_steepness
	s.stage1_steepness = stage1_steepness
	s.stage2_steepness = stage2_steepness
	s.stage3_steepness = stage3_steepness
	s.stage4_steepness = stage4_steepness
	s.cliff_coverage = cliff_coverage
	s.pass_width = pass_width
	s.cliff_relief = cliff_relief
	s.stage_length_scale = stage_length_scale
	s.stage1_length = stage1_length
	s.stage2_length = stage2_length
	s.stage3_length = stage3_length
	s.stage4_length = stage4_length
	s.stage1_snow = stage1_snow
	s.stage2_snow = stage2_snow
	s.stage3_snow = stage3_snow
	s.stage4_snow = stage4_snow
	s.poly_faceting = poly_faceting
	s.terrain_seed = terrain_seed
	s.hill_height = hill_height
	s.hill_scale = hill_scale
	s.ridge_sharpness = ridge_sharpness
	s.terrace_strength = terrace_strength
	s.surface_roughness = surface_roughness
	s.pass_flatness = pass_flatness
	s.canyon_strength = canyon_strength
	s.canyon_width = canyon_width
	s.canyon_winding = canyon_winding
	s.cave_frequency = cave_frequency
	s.stage_contrast = stage_contrast
	s.warp_strength = warp_strength
	s.biome_balance = biome_balance
	s.boulder_strength = boulder_strength
	s.bastion_height = bastion_height
	s.hill_variation = hill_variation
	s.hill_randomness = hill_randomness
	s.hill_spikiness = hill_spikiness
	s.stacked_hill_chance = stacked_hill_chance
	s.hill_spacing = hill_spacing
	s.terrain_realism = terrain_realism
	s.massif_architecture = massif_architecture
	s.cliff_headwalls = cliff_headwalls
	s.erosion_gullies = erosion_gullies
	s.terrain_curves = _clone_curves_dict(terrain_curves)
	s.stage_biome_mixes = _clone_stage_mixes(stage_biome_mixes)
	s.stage_mix_ramps = _clone_stage_mix_ramps(stage_mix_ramps)
	s.stage_mix_modes = _clone_stage_mix_modes(stage_mix_modes)
	s.stage_mix_smooth = _clone_stage_mix_smooth(stage_mix_smooth)
	s.stage_mix_smooth_width = _clone_stage_float_map(stage_mix_smooth_width, 0.05, 0.45)
	s.stage_border_smooth = _clone_stage_float_map(stage_border_smooth, 0.0, 500.0)
	s.active_preset_name = active_preset_name
	s.active_preset_is_custom = active_preset_is_custom
	s.fog_density = fog_density
	s.side_fog_amount = side_fog_amount
	s.side_fog_pulse = side_fog_pulse
	s.side_fog_start_angle = side_fog_start_angle
	s.fov_curve = fov_curve
	s.base_fov = base_fov
	s.render_distance = render_distance
	s.mouse_sensitivity = mouse_sensitivity
	s.master_volume = master_volume
	s.vsync_enabled = vsync_enabled
	s.terrain_texture_enabled = terrain_texture_enabled
	s.rover_texture_enabled = rover_texture_enabled
	s.voxel_lods_enabled = voxel_lods_enabled
	s.show_distant_silhouette = show_distant_silhouette
	s.vehicle_model = vehicle_model
	s.stage1_fog_mode = stage1_fog_mode
	s.stage2_fog_mode = stage2_fog_mode
	s.hud_style = 0
	return s


func reset_classic_terrain_defaults() -> void:
	overall_steepness = 1.0
	stage1_steepness = 1.0
	stage2_steepness = 1.0
	stage3_steepness = 1.0
	stage4_steepness = 1.0
	cliff_coverage = 1.0
	pass_width = 1.0
	cliff_relief = 1.0
	stage_length_scale = 1.0
	stage1_length = 192.0
	stage2_length = 1408.0
	stage3_length = 1600.0
	stage4_length = 1200.0
	stage1_snow = 0.00
	stage2_snow = 0.00
	stage3_snow = 0.55
	stage4_snow = 0.60
	poly_faceting = 0.85
	terrain_seed = 101
	hill_height = 1.0
	hill_scale = 1.0
	ridge_sharpness = 1.0
	terrace_strength = 0.45
	surface_roughness = 1.0
	pass_flatness = 1.0
	canyon_strength = 0.0
	canyon_width = 1.0
	canyon_winding = 1.0
	cave_frequency = 0.75
	stage_contrast = 1.0
	warp_strength = 1.0
	biome_balance = 0.0
	boulder_strength = 1.0
	bastion_height = 1.0
	hill_variation = 0.50
	hill_randomness = 0.50
	hill_spikiness = 0.50
	stacked_hill_chance = 0.0
	hill_spacing = 1.0
	terrain_realism = 0.0
	massif_architecture = 0.0
	cliff_headwalls = 0.0
	erosion_gullies = 0.0
	terrain_curves = {}
	stage_biome_mixes = {}
	stage_mix_ramps = {}
	stage_mix_modes = {}
	stage_mix_smooth = {}
	stage_mix_smooth_width = {}
	stage_border_smooth = {}
	active_preset_name = "Classic"
	active_preset_is_custom = false


static func _make_classic_obj() -> AscentSettings:
	var s := AscentSettings.new(false)
	s.reset_classic_terrain_defaults()
	return s


static func build_eternity_stage_mixes() -> Dictionary:
	var builtins: Dictionary = _get_archetype_presets()
	var p_classic: Dictionary = (builtins["Classic"] as Dictionary).duplicate(true)
	var p_ridge: Dictionary = (builtins["Alpine Ridge"] as Dictionary).duplicate(true)
	var p_alpine: Dictionary = (builtins["True Alpine"] as Dictionary).duplicate(true)

	return _sanitize_stage_mixes({
		"s2": [
			{"name": "Classic", "weight": 50.0, "strength": 1.00, "params": p_classic},
			{"name": "Alpine Ridge", "weight": 50.0, "strength": 1.00, "params": p_ridge},
		],
		"s3": [
			{"name": "Alpine Ridge", "weight": 50.0, "strength": 1.00, "params": p_ridge.duplicate(true)},
			{"name": "True Alpine", "weight": 50.0, "strength": 1.00, "params": p_alpine},
		],
		"s4": [
			{"name": "True Alpine", "weight": 100.0, "strength": 1.00, "params": p_alpine.duplicate(true)},
		],
	})


func apply_eternity_terrain_defaults() -> void:
	reset_classic_terrain_defaults()
	stage1_snow = 0.00
	stage2_snow = 0.00
	stage3_snow = 0.55
	stage4_snow = 0.60
	stage_biome_mixes = build_eternity_stage_mixes()
	stage_mix_ramps = {}
	stage_mix_modes = {}
	stage_mix_smooth = {}
	stage_mix_smooth_width = {}
	stage_border_smooth = {}
	active_preset_name = "Eternity"
	active_preset_is_custom = false


func reset_terrain_defaults() -> void:
	apply_eternity_terrain_defaults()


func reset_defaults() -> void:
	reset_terrain_defaults()
	fog_density = 1.0
	side_fog_amount = 0.35
	side_fog_pulse = 0.45
	side_fog_start_angle = 0.36
	fov_curve = 0.0
	base_fov = 72.0
	stage1_fog_mode = 0
	stage2_fog_mode = 0
	render_distance = 1000.0
	mouse_sensitivity = 1.0
	master_volume = 1.0
	vsync_enabled = true
	terrain_texture_enabled = true
	rover_texture_enabled = true
	voxel_lods_enabled = true
	show_distant_silhouette = true
	vehicle_model = 2
	hud_style = 0


func is_classic_terrain_untouched() -> bool:
	return (
		is_equal_approx(overall_steepness, 1.0)
		and is_equal_approx(stage1_steepness, 1.0)
		and is_equal_approx(stage2_steepness, 1.0)
		and is_equal_approx(stage3_steepness, 1.0)
		and is_equal_approx(stage4_steepness, 1.0)
		and is_equal_approx(hill_height, 1.0)
		and is_equal_approx(hill_scale, 1.0)
		and is_equal_approx(biome_balance, 0.0)
		and is_equal_approx(hill_variation, 0.50)
		and is_equal_approx(hill_randomness, 0.50)
		and is_equal_approx(hill_spikiness, 0.50)
		and is_equal_approx(stacked_hill_chance, 0.0)
		and is_equal_approx(hill_spacing, 1.0)
		and is_equal_approx(terrain_realism, 0.0)
		and is_equal_approx(massif_architecture, 0.0)
		and is_equal_approx(cliff_headwalls, 0.0)
		and is_equal_approx(erosion_gullies, 0.0)
		and is_equal_approx(stage1_length, 192.0)
		and is_equal_approx(stage2_length, 1408.0)
		and is_equal_approx(stage3_length, 1600.0)
		and is_equal_approx(stage4_length, 1200.0)
		and is_equal_approx(stage1_snow, 0.00)
		and is_equal_approx(stage2_snow, 0.00)
		and is_equal_approx(stage3_snow, 0.55)
		and is_equal_approx(stage4_snow, 0.60)
		and not has_any_custom_curve()
		and not has_any_stage_mix()
		and stage_mix_ramps.is_empty()
		and stage_mix_modes.is_empty()
		and stage_mix_smooth.is_empty()
	)


func is_eternity_preset_active() -> bool:
	if (
		not is_equal_approx(overall_steepness, 1.0)
		or not is_equal_approx(stage1_length, 192.0)
		or not is_equal_approx(stage2_length, 1408.0)
		or not is_equal_approx(stage3_length, 1600.0)
		or not is_equal_approx(stage4_length, 1200.0)
		or not is_equal_approx(stage1_snow, 0.00)
		or not is_equal_approx(stage2_snow, 0.00)
		or not is_equal_approx(stage3_snow, 0.55)
		or not is_equal_approx(stage4_snow, 0.60)
		or not is_equal_approx(hill_height, 1.0)
		or not is_equal_approx(hill_scale, 1.0)
		or not is_equal_approx(hill_spacing, 1.0)
		or not is_equal_approx(hill_variation, 0.50)
		or not is_equal_approx(hill_randomness, 0.50)
		or not is_equal_approx(hill_spikiness, 0.50)
		or not is_equal_approx(stacked_hill_chance, 0.0)
		or not is_equal_approx(biome_balance, 0.0)
		or not is_equal_approx(terrain_realism, 0.0)
		or not is_equal_approx(massif_architecture, 0.0)
		or not is_equal_approx(cliff_headwalls, 0.0)
		or not is_equal_approx(erosion_gullies, 0.0)
		or has_any_custom_curve()
		or not stage_mix_ramps.is_empty()
		or not stage_mix_modes.is_empty()
		or not stage_mix_smooth.is_empty()
	):
		return false
	if stage_biome_mixes.has("s1") and not (stage_biome_mixes["s1"] as Array).is_empty():
		return false
	var expected_names := {
		"s2": ["Classic", "Alpine Ridge"],
		"s3": ["Alpine Ridge", "True Alpine"],
		"s4": ["True Alpine"],
	}
	for sk in expected_names.keys():
		var arr: Array = get_stage_mix(sk)
		var exp: Array = expected_names[sk]
		if arr.size() != exp.size():
			return false
		for i in exp.size():
			var nm_i: String = str((arr[i] as Dictionary).get("name", ""))
			if nm_i != str(exp[i]):
				return false
	return true


func is_modified() -> bool:
	return (
		not is_equal_approx(overall_steepness, 1.0)
		or not is_equal_approx(stage1_steepness, 1.0)
		or not is_equal_approx(stage2_steepness, 1.0)
		or not is_equal_approx(stage3_steepness, 1.0)
		or not is_equal_approx(stage4_steepness, 1.0)
		or not is_equal_approx(cliff_coverage, 1.0)
		or not is_equal_approx(pass_width, 1.0)
		or not is_equal_approx(cliff_relief, 1.0)
		or not is_equal_approx(stage_length_scale, 1.0)
		or not is_equal_approx(stage1_length, 192.0)
		or not is_equal_approx(stage2_length, 1408.0)
		or not is_equal_approx(stage3_length, 1600.0)
		or not is_equal_approx(stage4_length, 1200.0)
		or not is_equal_approx(stage1_snow, 0.00)
		or not is_equal_approx(stage2_snow, 0.00)
		or not is_equal_approx(stage3_snow, 0.55)
		or not is_equal_approx(stage4_snow, 0.60)
		or not is_equal_approx(poly_faceting, 0.85)
		or terrain_seed != 101
		or not is_equal_approx(hill_height, 1.0)
		or not is_equal_approx(hill_scale, 1.0)
		or not is_equal_approx(ridge_sharpness, 1.0)
		or not is_equal_approx(terrace_strength, 0.45)
		or not is_equal_approx(surface_roughness, 1.0)
		or not is_equal_approx(pass_flatness, 1.0)
		or not is_equal_approx(canyon_strength, 0.0)
		or not is_equal_approx(canyon_width, 1.0)
		or not is_equal_approx(canyon_winding, 1.0)
		or not is_equal_approx(cave_frequency, 0.75)
		or not is_equal_approx(stage_contrast, 1.0)
		or not is_equal_approx(warp_strength, 1.0)
		or not is_equal_approx(biome_balance, 0.0)
		or not is_equal_approx(boulder_strength, 1.0)
		or not is_equal_approx(bastion_height, 1.0)
		or not is_equal_approx(hill_variation, 0.50)
		or not is_equal_approx(hill_randomness, 0.50)
		or not is_equal_approx(hill_spikiness, 0.50)
		or not is_equal_approx(stacked_hill_chance, 0.0)
		or not is_equal_approx(hill_spacing, 1.0)
		or not is_equal_approx(terrain_realism, 0.0)
		or not is_equal_approx(massif_architecture, 0.0)
		or not is_equal_approx(cliff_headwalls, 0.0)
		or not is_equal_approx(erosion_gullies, 0.0)
		or has_any_custom_curve()
		or JSON.stringify(stage_biome_mixes) != JSON.stringify(build_eternity_stage_mixes())
		or not stage_mix_ramps.is_empty()
		or not stage_mix_modes.is_empty()
		or not stage_mix_smooth.is_empty()
		or not is_equal_approx(fog_density, 1.0)
		or not is_equal_approx(side_fog_amount, 0.35)
		or not is_equal_approx(side_fog_pulse, 0.45)
		or not is_equal_approx(side_fog_start_angle, 0.36)
		or not is_equal_approx(fov_curve, 0.0)
		or not is_equal_approx(base_fov, 72.0)
		or stage1_fog_mode != 0
		or stage2_fog_mode != 0
		or not is_equal_approx(render_distance, 1000.0)
		or not is_equal_approx(mouse_sensitivity, 1.0)
		or not is_equal_approx(master_volume, 1.0)
		or vsync_enabled != true
		or terrain_texture_enabled != true
		or rover_texture_enabled != true
		or voxel_lods_enabled != true
		or show_distant_silhouette != true
		or vehicle_model != 2
	)


func get_stage_length(stage_key: String) -> float:
	match stage_key:
		"s1":
			return stage1_length
		"s2":
			return stage2_length
		"s3":
			return stage3_length
		"s4":
			return stage4_length
	return stage2_length


func set_stage_length(stage_key: String, meters: float) -> void:
	var v: float = clampf(roundf(meters), 80.0, 5000.0)
	match stage_key:
		"s1":
			stage1_length = v
		"s2":
			stage2_length = v
		"s3":
			stage3_length = v
		"s4":
			stage4_length = v


func get_total_mountain_length() -> float:
	var s: float = stage_length_scale
	return roundf(stage1_length * s) + roundf(stage2_length * s) + roundf(stage3_length * s) + roundf(stage4_length * s)


func get_stage_snow(stage_key: String) -> float:
	match stage_key:
		"s1":
			return stage1_snow
		"s2":
			return stage2_snow
		"s3":
			return stage3_snow
		"s4":
			return stage4_snow
	return stage3_snow


func set_stage_snow(stage_key: String, amt: float) -> void:
	var v: float = clampf(amt, 0.0, 1.0)
	match stage_key:
		"s1":
			stage1_snow = v
		"s2":
			stage2_snow = v
		"s3":
			stage3_snow = v
		"s4":
			stage4_snow = v


func get_stage_snow_vec4() -> Vector4:
	return Vector4(
		clampf(stage1_snow, 0.0, 1.0),
		clampf(stage2_snow, 0.0, 1.0),
		clampf(stage3_snow, 0.0, 1.0),
		clampf(stage4_snow, 0.0, 1.0)
	)


func get_stage_bounds() -> StageBounds:
	var s: float = stage_length_scale
	var ii: float = roundf(stage1_length * s)
	var iii: float = roundf(ii + stage2_length * s)
	var iv: float = roundf(iii + stage3_length * s)
	return StageBounds.new(ii, iii, iv)


func to_dict() -> Dictionary:
	return {
		"configVersion": CONFIG_VERSION,
		"overallSteepness": overall_steepness,
		"stage1Steepness": stage1_steepness,
		"stage2Steepness": stage2_steepness,
		"stage3Steepness": stage3_steepness,
		"stage4Steepness": stage4_steepness,
		"cliffCoverage": cliff_coverage,
		"passWidth": pass_width,
		"cliffRelief": cliff_relief,
		"stageLengthScale": stage_length_scale,
		"stage1Length": stage1_length,
		"stage2Length": stage2_length,
		"stage3Length": stage3_length,
		"stage4Length": stage4_length,
		"stage1Snow": stage1_snow,
		"stage2Snow": stage2_snow,
		"stage3Snow": stage3_snow,
		"stage4Snow": stage4_snow,
		"polyFaceting": poly_faceting,
		"terrainSeed": terrain_seed,
		"hillHeight": hill_height,
		"hillScale": hill_scale,
		"ridgeSharpness": ridge_sharpness,
		"terraceStrength": terrace_strength,
		"surfaceRoughness": surface_roughness,
		"passFlatness": pass_flatness,
		"canyonStrength": canyon_strength,
		"canyonWidth": canyon_width,
		"canyonWinding": canyon_winding,
		"caveFrequency": cave_frequency,
		"stageContrast": stage_contrast,
		"warpStrength": warp_strength,
		"biomeBalance": biome_balance,
		"boulderStrength": boulder_strength,
		"bastionHeight": bastion_height,
		"hillVariation": hill_variation,
		"hillRandomness": hill_randomness,
		"hillSpikiness": hill_spikiness,
		"stackedHillChance": stacked_hill_chance,
		"hillSpacing": hill_spacing,
		"terrainRealism": terrain_realism,
		"massifArchitecture": massif_architecture,
		"cliffHeadwalls": cliff_headwalls,
		"erosionGullies": erosion_gullies,
		"terrainCurves": _clone_curves_dict(terrain_curves),
		"stageBiomeMixes": _clone_stage_mixes(stage_biome_mixes),
		"stageMixRamps": _clone_stage_mix_ramps(stage_mix_ramps),
		"stageMixModes": _clone_stage_mix_modes(stage_mix_modes),
		"stageMixSmooth": _clone_stage_mix_smooth(stage_mix_smooth),
		"stageMixSmoothWidth": _clone_stage_float_map(stage_mix_smooth_width, 0.05, 0.45),
		"stageBorderSmooth": _clone_stage_float_map(stage_border_smooth, 0.0, 500.0),
		"activePresetName": active_preset_name,
		"activePresetIsCustom": active_preset_is_custom,
		"fogDensity": fog_density,
		"sideFogAmount": side_fog_amount,
		"sideFogPulse": side_fog_pulse,
		"sideFogStartAngle": side_fog_start_angle,
		"fovCurve": fov_curve,
		"baseFov": base_fov,
		"renderDistance": render_distance,
		"mouseSensitivity": mouse_sensitivity,
		"masterVolume": master_volume,
		"vsyncEnabled": vsync_enabled,
		"terrainTextureEnabled": terrain_texture_enabled,
		"roverTextureEnabled": rover_texture_enabled,
		"voxelLodsEnabled": voxel_lods_enabled,
		"showDistantSilhouette": show_distant_silhouette,
		"vehicleModel": vehicle_model,
		"stage1FogMode": stage1_fog_mode,
		"stage2FogMode": stage2_fog_mode,
	}


func to_json_string() -> String:
	return JSON.stringify(to_dict(), "  ")


func apply_dict(data: Dictionary) -> void:
	if data.has("overallSteepness"):
		overall_steepness = clampf(float(data["overallSteepness"]), 0.15, 5.00)
	if data.has("stage1Steepness"):
		stage1_steepness = clampf(float(data["stage1Steepness"]), 0.15, 5.00)
	if data.has("stage2Steepness"):
		stage2_steepness = clampf(float(data["stage2Steepness"]), 0.15, 5.00)
	if data.has("stage3Steepness"):
		stage3_steepness = clampf(float(data["stage3Steepness"]), 0.15, 5.00)
	if data.has("stage4Steepness"):
		stage4_steepness = clampf(float(data["stage4Steepness"]), 0.15, 5.00)
	if data.has("cliffCoverage"):
		cliff_coverage = clampf(float(data["cliffCoverage"]), 0.0, 2.2)
	if data.has("passWidth"):
		pass_width = clampf(float(data["passWidth"]), 0.3, 2.5)
	if data.has("cliffRelief"):
		cliff_relief = clampf(float(data["cliffRelief"]), 0.15, 2.4)
	if data.has("stageLengthScale"):
		stage_length_scale = clampf(float(data["stageLengthScale"]), 0.4, 2.2)
	if data.has("stage1Length"):
		stage1_length = clampf(roundf(float(data["stage1Length"])), 80.0, 5000.0)
	if data.has("stage2Length"):
		stage2_length = clampf(roundf(float(data["stage2Length"])), 80.0, 5000.0)
	if data.has("stage3Length"):
		stage3_length = clampf(roundf(float(data["stage3Length"])), 80.0, 5000.0)
	if data.has("stage4Length"):
		stage4_length = clampf(roundf(float(data["stage4Length"])), 80.0, 5000.0)
	if data.has("stage1Snow"):
		stage1_snow = clampf(float(data["stage1Snow"]), 0.0, 1.0)
	if data.has("stage2Snow"):
		stage2_snow = clampf(float(data["stage2Snow"]), 0.0, 1.0)
	if data.has("stage3Snow"):
		stage3_snow = clampf(float(data["stage3Snow"]), 0.0, 1.0)
	if data.has("stage4Snow"):
		stage4_snow = clampf(float(data["stage4Snow"]), 0.0, 1.0)
	if data.has("polyFaceting"):
		poly_faceting = clampf(float(data["polyFaceting"]), 0.0, 1.0)
	if data.has("terrainSeed"):
		terrain_seed = clampi(int(data["terrainSeed"]), 1, 9999)
	if data.has("hillHeight"):
		hill_height = clampf(float(data["hillHeight"]), 0.1, 5.0)
	if data.has("hillScale"):
		hill_scale = clampf(float(data["hillScale"]), 0.3, 5.0)
	if data.has("ridgeSharpness"):
		ridge_sharpness = clampf(float(data["ridgeSharpness"]), 0.0, 2.5)
	if data.has("terraceStrength"):
		terrace_strength = clampf(float(data["terraceStrength"]), 0.0, 2.0)
	if data.has("surfaceRoughness"):
		surface_roughness = clampf(float(data["surfaceRoughness"]), 0.0, 2.5)
	if data.has("passFlatness"):
		pass_flatness = clampf(float(data["passFlatness"]), 0.0, 1.8)
	if data.has("canyonStrength"):
		canyon_strength = clampf(float(data["canyonStrength"]), 0.0, 2.5)
	if data.has("canyonWidth"):
		canyon_width = clampf(float(data["canyonWidth"]), 0.3, 2.5)
	if data.has("canyonWinding"):
		canyon_winding = clampf(float(data["canyonWinding"]), 0.3, 2.5)
	if data.has("caveFrequency"):
		cave_frequency = clampf(float(data["caveFrequency"]), 0.0, 2.5)
	if data.has("stageContrast"):
		stage_contrast = clampf(float(data["stageContrast"]), 0.3, 2.5)
	if data.has("warpStrength"):
		warp_strength = clampf(float(data["warpStrength"]), 0.0, 2.5)
	if data.has("biomeBalance"):
		biome_balance = clampf(float(data["biomeBalance"]), -2.50, 2.50)
	if data.has("boulderStrength"):
		boulder_strength = clampf(float(data["boulderStrength"]), 0.0, 5.0)
	if data.has("bastionHeight"):
		bastion_height = clampf(float(data["bastionHeight"]), 0.0, 5.0)
	if data.has("hillVariation"):
		hill_variation = clampf(float(data["hillVariation"]), 0.0, 2.50)
	if data.has("hillRandomness"):
		hill_randomness = clampf(float(data["hillRandomness"]), 0.0, 2.50)
	if data.has("hillSpikiness"):
		hill_spikiness = clampf(float(data["hillSpikiness"]), 0.0, 2.50)
	if data.has("stackedHillChance"):
		stacked_hill_chance = clampf(float(data["stackedHillChance"]), 0.0, 2.50)
	if data.has("hillSpacing"):
		hill_spacing = clampf(float(data["hillSpacing"]), 0.25, 5.00)
	if data.has("terrainRealism"):
		terrain_realism = clampf(float(data["terrainRealism"]), 0.0, 2.00)
	if data.has("massifArchitecture"):
		massif_architecture = clampf(float(data["massifArchitecture"]), 0.0, 2.00)
	if data.has("cliffHeadwalls"):
		cliff_headwalls = clampf(float(data["cliffHeadwalls"]), 0.0, 2.00)
	if data.has("erosionGullies"):
		erosion_gullies = clampf(float(data["erosionGullies"]), 0.0, 2.00)
	if data.has("terrainCurves") and data["terrainCurves"] is Dictionary:
		terrain_curves = _sanitize_curves_dict(data["terrainCurves"] as Dictionary)
	if data.has("stageBiomeMixes") and data["stageBiomeMixes"] is Dictionary:
		stage_biome_mixes = _sanitize_stage_mixes(data["stageBiomeMixes"] as Dictionary)
	if data.has("stageMixRamps") and data["stageMixRamps"] is Dictionary:
		stage_mix_ramps = _sanitize_stage_mix_ramps(data["stageMixRamps"] as Dictionary)
	if data.has("stageMixModes") and data["stageMixModes"] is Dictionary:
		stage_mix_modes = _sanitize_stage_mix_modes(data["stageMixModes"] as Dictionary)
	if data.has("stageMixSmooth") and data["stageMixSmooth"] is Dictionary:
		stage_mix_smooth = _sanitize_stage_mix_smooth(data["stageMixSmooth"] as Dictionary)
	if data.has("stageMixSmoothWidth") and data["stageMixSmoothWidth"] is Dictionary:
		stage_mix_smooth_width = _clone_stage_float_map(data["stageMixSmoothWidth"] as Dictionary, 0.05, 0.45)
	if data.has("stageBorderSmooth") and data["stageBorderSmooth"] is Dictionary:
		stage_border_smooth = _clone_stage_float_map(data["stageBorderSmooth"] as Dictionary, 0.0, 500.0)
	if data.has("activePresetName"):
		active_preset_name = str(data["activePresetName"]).strip_edges()
		if active_preset_name == "Walkable" or active_preset_name.to_lower() == "working":
			active_preset_name = "Eternity"
	if data.has("activePresetIsCustom"):
		active_preset_is_custom = bool(data["activePresetIsCustom"])
		if active_preset_name == "Eternity":
			active_preset_is_custom = false
	if data.has("fogDensity"):
		fog_density = float(data["fogDensity"])
	if data.has("sideFogAmount"):
		side_fog_amount = float(data["sideFogAmount"])
	if data.has("sideFogPulse"):
		side_fog_pulse = float(data["sideFogPulse"])
	if data.has("sideFogStartAngle"):
		side_fog_start_angle = float(data["sideFogStartAngle"])
	if data.has("fovCurve"):
		fov_curve = float(data["fovCurve"])
	if data.has("baseFov"):
		base_fov = float(data["baseFov"])
	if data.has("renderDistance"):
		render_distance = float(data["renderDistance"])
	if data.has("mouseSensitivity"):
		mouse_sensitivity = float(data["mouseSensitivity"])
	if data.has("masterVolume"):
		master_volume = clampf(float(data["masterVolume"]), 0.0, 1.0)
	if data.has("vsyncEnabled"):
		vsync_enabled = bool(data["vsyncEnabled"])
	if data.has("terrainTextureEnabled"):
		terrain_texture_enabled = bool(data["terrainTextureEnabled"])
	if data.has("roverTextureEnabled"):
		rover_texture_enabled = bool(data["roverTextureEnabled"])
	if data.has("voxelLodsEnabled"):
		voxel_lods_enabled = bool(data["voxelLodsEnabled"])
	if data.has("showDistantSilhouette"):
		show_distant_silhouette = bool(data["showDistantSilhouette"])
	if data.has("vehicleModel"):
		vehicle_model = clampi(int(data["vehicleModel"]), 0, 2)
	if data.has("stage1FogMode"):
		stage1_fog_mode = clampi(int(data["stage1FogMode"]), 0, 3)
	if data.has("stage2FogMode"):
		stage2_fog_mode = clampi(int(data["stage2FogMode"]), 0, 3)
	hud_style = 0


static func apply_master_volume(vol: float) -> void:
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx < 0:
		bus_idx = 0
	var v: float = clampf(vol, 0.0, 1.0)
	AudioServer.set_bus_mute(bus_idx, v <= 0.001)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(0.0001, v)))


static func load_from_disk() -> AscentSettings:
	var s := AscentSettings.new()
	if not FileAccess.file_exists(SETTINGS_PATH):
		return s
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return s
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var pd: Dictionary = parsed as Dictionary
		var ver: int = int(pd.get("configVersion", 1))
		s.reset_classic_terrain_defaults()
		s.apply_dict(pd)
		if not pd.has("activePresetName"):
			if s.is_eternity_preset_active():
				s.active_preset_name = "Eternity"
				s.active_preset_is_custom = false
			elif s.is_classic_terrain_untouched():
				s.active_preset_name = "Classic"
				s.active_preset_is_custom = false
			else:
				s.active_preset_name = ""
				s.active_preset_is_custom = false
		if ver < CONFIG_VERSION:
			# One-time migration to v3: promote "working" into Eternity & delete "working" custom preset
			delete_custom_preset("working")
			delete_custom_preset("Working")
			var raw_preset_nm: String = str(pd.get("activePresetName", "")).strip_edges()
			if (
				raw_preset_nm == ""
				or raw_preset_nm == "Eternity"
				or raw_preset_nm.to_lower() == "working"
				or s.is_classic_terrain_untouched()
			):
				s.apply_eternity_terrain_defaults()
			if is_equal_approx(s.render_distance, 650.0):
				s.render_distance = 1000.0
			s.save_to_disk()
	return s


func save_to_disk(path: String = SETTINGS_PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(to_json_string())
	f.close()
	return true


func to_terrain_preset_dict() -> Dictionary:
	return {
		"overallSteepness": overall_steepness,
		"stage1Steepness": stage1_steepness,
		"stage2Steepness": stage2_steepness,
		"stage3Steepness": stage3_steepness,
		"stage4Steepness": stage4_steepness,
		"cliffCoverage": cliff_coverage,
		"passWidth": pass_width,
		"cliffRelief": cliff_relief,
		"stageLengthScale": stage_length_scale,
		"stage1Length": stage1_length,
		"stage2Length": stage2_length,
		"stage3Length": stage3_length,
		"stage4Length": stage4_length,
		"stage1Snow": stage1_snow,
		"stage2Snow": stage2_snow,
		"stage3Snow": stage3_snow,
		"stage4Snow": stage4_snow,
		"polyFaceting": poly_faceting,
		"terrainSeed": terrain_seed,
		"hillHeight": hill_height,
		"hillScale": hill_scale,
		"ridgeSharpness": ridge_sharpness,
		"terraceStrength": terrace_strength,
		"surfaceRoughness": surface_roughness,
		"passFlatness": pass_flatness,
		"canyonStrength": canyon_strength,
		"canyonWidth": canyon_width,
		"canyonWinding": canyon_winding,
		"caveFrequency": cave_frequency,
		"stageContrast": stage_contrast,
		"warpStrength": warp_strength,
		"biomeBalance": biome_balance,
		"boulderStrength": boulder_strength,
		"bastionHeight": bastion_height,
		"hillVariation": hill_variation,
		"hillRandomness": hill_randomness,
		"hillSpikiness": hill_spikiness,
		"stackedHillChance": stacked_hill_chance,
		"hillSpacing": hill_spacing,
		"terrainRealism": terrain_realism,
		"massifArchitecture": massif_architecture,
		"cliffHeadwalls": cliff_headwalls,
		"erosionGullies": erosion_gullies,
		"terrainCurves": _clone_curves_dict(terrain_curves),
		"stageBiomeMixes": _clone_stage_mixes(stage_biome_mixes),
		"stageMixRamps": _clone_stage_mix_ramps(stage_mix_ramps),
		"stageMixModes": _clone_stage_mix_modes(stage_mix_modes),
		"stageMixSmooth": _clone_stage_mix_smooth(stage_mix_smooth),
		"stageMixSmoothWidth": _clone_stage_float_map(stage_mix_smooth_width, 0.05, 0.45),
		"stageBorderSmooth": _clone_stage_float_map(stage_border_smooth, 0.0, 500.0),
	}


static func _get_archetype_presets() -> Dictionary:
	var out: Dictionary = {}
	var s := _make_classic_obj()
	out["Classic"] = s.to_terrain_preset_dict()

	s.reset_classic_terrain_defaults()
	s.terrain_realism = 0.65
	s.massif_architecture = 0.50
	s.cliff_headwalls = 0.55
	s.erosion_gullies = 0.40
	s.hill_height = 0.95
	s.hill_scale = 1.05
	s.overall_steepness = 0.95
	s.poly_faceting = 0.0
	out["Alpine Ridge"] = s.to_terrain_preset_dict()

	s.reset_classic_terrain_defaults()
	s.terrain_realism = 0.95
	s.massif_architecture = 0.90
	s.cliff_headwalls = 0.60
	s.erosion_gullies = 0.55
	s.hill_height = 1.00
	s.hill_scale = 1.15
	s.overall_steepness = 0.80
	s.poly_faceting = 0.0
	out["True Alpine"] = s.to_terrain_preset_dict()
	return out


static func build_ai_preset_dict() -> Dictionary:
	# Hand-crafted 4-stage mountain balancing drivable gameplay flow, smooth gradual transitions, 2D biome variety & summit drama
	var archs: Dictionary = _get_archetype_presets()
	var p_classic: Dictionary = (archs["Classic"] as Dictionary).duplicate(true)
	var p_ridge: Dictionary = (archs["Alpine Ridge"] as Dictionary).duplicate(true)
	var p_alpine: Dictionary = (archs["True Alpine"] as Dictionary).duplicate(true)

	var p_ridge_flow: Dictionary = p_ridge.duplicate(true)
	p_ridge_flow["overallSteepness"] = 0.96
	p_ridge_flow["biomeBalance"] = -0.05

	var p_alpine_s3: Dictionary = p_alpine.duplicate(true)
	p_alpine_s3["overallSteepness"] = 0.88
	p_alpine_s3["hillHeight"] = 1.04

	var p_alpine_s4: Dictionary = p_alpine.duplicate(true)
	p_alpine_s4["overallSteepness"] = 0.90
	p_alpine_s4["hillHeight"] = 1.08
	p_alpine_s4["cliffHeadwalls"] = 0.72
	p_alpine_s4["erosionGullies"] = 0.62

	var p_summit: Dictionary = p_alpine.duplicate(true)
	p_summit["overallSteepness"] = 0.92
	p_summit["hillHeight"] = 1.24
	p_summit["massifArchitecture"] = 1.05
	p_summit["cliffHeadwalls"] = 0.92
	p_summit["erosionGullies"] = 0.72
	p_summit["hillSpikiness"] = 0.78
	p_summit["biomeBalance"] = 0.25

	var s := _make_classic_obj()
	s.stage1_length = 192.0
	s.stage2_length = 1408.0
	s.stage3_length = 1600.0
	s.stage4_length = 1400.0
	s.stage1_snow = 0.00
	s.stage2_snow = 0.10
	s.stage3_snow = 0.55
	s.stage4_snow = 0.82
	s.stage_mix_smooth = {"s2": true, "s3": true, "s4": true}
	s.stage_mix_modes = {"s2": "biomes", "s3": "biomes", "s4": "biomes"}
	s.stage_biome_mixes = _sanitize_stage_mixes({
		"s2": [
			{
				"name": "Classic",
				"weight": 40.0,
				"strength": 1.0,
				"params": p_classic,
				"biomes": [
					{"name": "Classic", "weight": 75.0, "strength": 1.0, "params": p_classic.duplicate(true)},
					{"name": "Alpine Ridge", "weight": 25.0, "strength": 1.0, "params": p_ridge_flow.duplicate(true)},
				],
			},
			{
				"name": "Alpine Ridge",
				"weight": 60.0,
				"strength": 1.0,
				"params": p_ridge_flow,
				"biomes": [
					{"name": "Alpine Ridge", "weight": 80.0, "strength": 1.0, "params": p_ridge_flow.duplicate(true)},
					{"name": "Classic", "weight": 20.0, "strength": 1.0, "params": p_classic.duplicate(true)},
				],
			},
		],
		"s3": [
			{
				"name": "Alpine Ridge",
				"weight": 45.0,
				"strength": 1.0,
				"params": p_ridge.duplicate(true),
				"biomes": [
					{"name": "Alpine Ridge", "weight": 70.0, "strength": 1.0, "params": p_ridge.duplicate(true)},
					{"name": "True Alpine", "weight": 30.0, "strength": 1.0, "params": p_alpine_s3.duplicate(true)},
				],
			},
			{
				"name": "True Alpine",
				"weight": 55.0,
				"strength": 1.0,
				"params": p_alpine_s3,
				"biomes": [
					{"name": "True Alpine", "weight": 75.0, "strength": 1.0, "params": p_alpine_s3.duplicate(true)},
					{"name": "Alpine Ridge", "weight": 25.0, "strength": 1.0, "params": p_ridge.duplicate(true)},
				],
			},
		],
		"s4": [
			{
				"name": "True Alpine",
				"weight": 55.0,
				"strength": 1.0,
				"params": p_alpine_s4,
			},
			{
				"name": "Summit Peak",
				"weight": 45.0,
				"strength": 1.0,
				"params": p_summit,
				"biomes": [
					{"name": "Summit Peak", "weight": 70.0, "strength": 1.0, "params": p_summit.duplicate(true)},
					{"name": "Alpine Ridge", "weight": 30.0, "strength": 1.0, "params": p_ridge.duplicate(true)},
				],
			},
		],
	})
	return s.to_terrain_preset_dict()


static func get_builtin_presets() -> Dictionary:
	var out: Dictionary = {}
	var s_et := _make_classic_obj()
	s_et.apply_eternity_terrain_defaults()
	out["Eternity"] = s_et.to_terrain_preset_dict()
	var archs: Dictionary = _get_archetype_presets()
	for k in archs.keys():
		out[k] = archs[k]
	return out


static func scale_preset_dict(base_params: Dictionary, strength: float) -> Dictionary:
	var st: float = clampf(strength, 0.0, 2.0)
	var def_s := _make_classic_obj()
	var def_d: Dictionary = def_s.to_terrain_preset_dict()
	var target_s := _make_classic_obj()
	target_s.apply_dict(base_params)
	var tgt_d: Dictionary = target_s.to_terrain_preset_dict()
	var out: Dictionary = def_d.duplicate(true)
	for k in def_d.keys():
		var ks: String = str(k)
		if ks == "terrainSeed" or ks == "stageBiomeMixes" or ks == "stageMixRamps" or ks == "stageMixModes" or ks == "stageMixSmooth" or ks == "stage1Length" or ks == "stage2Length" or ks == "stage3Length" or ks == "stage4Length" or ks == "stage1Snow" or ks == "stage2Snow" or ks == "stage3Snow" or ks == "stage4Snow":
			out[ks] = tgt_d[ks]
		elif ks == "terrainCurves":
			var scaled_curves: Dictionary = {}
			var src_c: Dictionary = tgt_d.get("terrainCurves", {}) as Dictionary
			for ck in src_c.keys():
				var pts: Array = _sanitize_curve_points(src_c[ck])
				var new_pts: Array = []
				for pair in pts:
					var px: float = float(pair[0])
					var py: float = float(pair[1])
					new_pts.append([px, clampf(px + (py - px) * st, 0.0, 1.0)])
				if not _are_points_linear(new_pts):
					scaled_curves[str(ck)] = new_pts
			out["terrainCurves"] = scaled_curves
		elif def_d[ks] is float or def_d[ks] is int:
			var dv: float = float(def_d[ks])
			var tv: float = float(tgt_d.get(ks, dv))
			out[ks] = dv + (tv - dv) * st
	var clamped_s := _make_classic_obj()
	clamped_s.apply_dict(out)
	return clamped_s.to_terrain_preset_dict()


static func _sanitize_mix_entry(item: Variant, allow_biomes: bool) -> Dictionary:
	if not (item is Dictionary):
		return {}
	var d: Dictionary = item as Dictionary
	var nm: String = str(d.get("name", "Custom")).strip_edges()
	if nm == "":
		nm = "Custom"
	var wt: float = clampf(float(d.get("weight", 100.0)), 1.0, 100.0)
	var str_v: float = clampf(float(d.get("strength", 1.0)), 0.0, 2.0)
	var prm: Dictionary = {}
	if d.has("params") and d["params"] is Dictionary:
		var tmp := _make_classic_obj()
		tmp.apply_dict(d["params"] as Dictionary)
		prm = tmp.to_terrain_preset_dict()
		prm.erase("stageBiomeMixes")
		prm.erase("stageMixRamps")
		prm.erase("stageMixModes")
		prm.erase("stageMixSmooth")
	var entry: Dictionary = {
		"name": nm,
		"weight": wt,
		"strength": str_v,
		"params": prm,
	}
	if allow_biomes and d.has("biomes") and d["biomes"] is Array:
		var sub_arr: Array = d["biomes"] as Array
		var clean_sub: Array = []
		for sub in sub_arr:
			var se: Dictionary = _sanitize_mix_entry(sub, false)
			if not se.is_empty():
				clean_sub.append(se)
			if clean_sub.size() >= 3:
				break
		if clean_sub.size() >= 2:
			entry["biomes"] = clean_sub
	return entry


static func _sanitize_stage_mixes(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for sk in ["s1", "s2", "s3", "s4"]:
		if not raw.has(sk) or not (raw[sk] is Array):
			continue
		var arr: Array = raw[sk] as Array
		var clean_entries: Array = []
		for item in arr:
			var ce: Dictionary = _sanitize_mix_entry(item, true)
			if not ce.is_empty():
				clean_entries.append(ce)
			if clean_entries.size() >= 3:
				break
		if not clean_entries.is_empty():
			out[sk] = clean_entries
	return out


static func _clone_stage_mixes(src: Dictionary) -> Dictionary:
	return _sanitize_stage_mixes(src)


func has_any_stage_mix() -> bool:
	for sk in ["s1", "s2", "s3", "s4"]:
		if stage_biome_mixes.has(sk) and (stage_biome_mixes[sk] as Array).size() > 0:
			return true
	return false


func get_stage_mix(stage_key: String) -> Array:
	if stage_biome_mixes.has(stage_key):
		return (stage_biome_mixes[stage_key] as Array).duplicate(true)
	return []


func set_stage_mix(stage_key: String, entries: Array) -> void:
	if stage_key not in ["s1", "s2", "s3", "s4"]:
		return
	var wrapped: Dictionary = {stage_key: entries}
	var clean: Dictionary = _sanitize_stage_mixes(wrapped)
	if clean.has(stage_key):
		stage_biome_mixes[stage_key] = clean[stage_key]
	else:
		stage_biome_mixes.erase(stage_key)


func clear_stage_mix(stage_key: String) -> void:
	stage_biome_mixes.erase(stage_key)
	stage_mix_ramps.erase(stage_key)
	stage_mix_modes.erase(stage_key)
	stage_mix_smooth.erase(stage_key)


static func _sanitize_stage_mix_modes(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for sk in ["s1", "s2", "s3", "s4"]:
		if not raw.has(sk):
			continue
		var m: String = str(raw[sk])
		if m == "biomes" or m == "patches":
			out[sk] = "biomes"
	return out


static func _clone_stage_mix_modes(src: Dictionary) -> Dictionary:
	return _sanitize_stage_mix_modes(src)


func get_stage_mix_mode(stage_key: String) -> String:
	if stage_mix_modes.has(stage_key) and (str(stage_mix_modes[stage_key]) == "biomes" or str(stage_mix_modes[stage_key]) == "patches"):
		return "biomes"
	return "sequence"


func set_stage_mix_mode(stage_key: String, mode: String) -> void:
	if stage_key not in ["s1", "s2", "s3", "s4"]:
		return
	if mode == "biomes" or mode == "patches":
		stage_mix_modes[stage_key] = "biomes"
	else:
		stage_mix_modes.erase(stage_key)


func is_stage_biomes_enabled(stage_key: String) -> bool:
	return get_stage_mix_mode(stage_key) == "biomes"


func set_stage_biomes_enabled(stage_key: String, enabled: bool) -> void:
	set_stage_mix_mode(stage_key, "biomes" if enabled else "sequence")


static func _sanitize_stage_mix_smooth(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for sk in ["s1", "s2", "s3", "s4"]:
		if raw.has(sk) and bool(raw[sk]):
			out[sk] = true
	return out


static func _clone_stage_mix_smooth(src: Dictionary) -> Dictionary:
	return _sanitize_stage_mix_smooth(src)


static func _clone_stage_float_map(src: Dictionary, min_v: float, max_v: float) -> Dictionary:
	var out: Dictionary = {}
	for sk in ["s1", "s2", "s3", "s4"]:
		if src.has(sk):
			var v: float = clampf(float(src[sk]), min_v, max_v)
			if v > 0.0001:
				out[sk] = v
	return out


func get_stage_mix_smooth_width(stage_key: String) -> float:
	if stage_mix_smooth_width.has(stage_key):
		return clampf(float(stage_mix_smooth_width[stage_key]), 0.06, 0.45)
	return 0.20


func set_stage_mix_smooth_width(stage_key: String, half_width: float) -> void:
	if stage_key not in ["s1", "s2", "s3", "s4"]:
		return
	stage_mix_smooth_width[stage_key] = clampf(half_width, 0.06, 0.45)


func get_stage_border_smooth(stage_key: String) -> float:
	if stage_border_smooth.has(stage_key):
		return clampf(float(stage_border_smooth[stage_key]), 0.0, 500.0)
	return 0.0


func set_stage_border_smooth(stage_key: String, extra_meters: float) -> void:
	if stage_key not in ["s2", "s3", "s4"]:
		return
	var v: float = clampf(extra_meters, 0.0, 500.0)
	if v <= 0.5:
		stage_border_smooth.erase(stage_key)
	else:
		stage_border_smooth[stage_key] = v


func is_stage_mix_smooth(stage_key: String) -> bool:
	return stage_mix_smooth.has(stage_key) and bool(stage_mix_smooth[stage_key])


func set_stage_mix_smooth(stage_key: String, enabled: bool) -> void:
	if stage_key not in ["s1", "s2", "s3", "s4"]:
		return
	if enabled:
		stage_mix_smooth[stage_key] = true
	else:
		stage_mix_smooth.erase(stage_key)


static func default_stage_mix_ramp(stage_key: String) -> Dictionary:
	match stage_key:
		"s1":
			return {"start": 0.0, "end": 0.50, "maxBlend": 1.00}
		"s2":
			return {"start": 0.10, "end": 0.57, "maxBlend": 1.00}
		"s3":
			return {"start": 0.0, "end": 0.50, "maxBlend": 0.50}
		"s4":
			return {"start": 0.0, "end": 1.00, "maxBlend": 0.50}
		_:
			return {"start": 0.0, "end": 0.50, "maxBlend": 1.00}


static func _sanitize_stage_mix_ramps(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for sk in ["s1", "s2", "s3", "s4"]:
		if not raw.has(sk) or not (raw[sk] is Dictionary):
			continue
		var d: Dictionary = raw[sk] as Dictionary
		var def_r: Dictionary = default_stage_mix_ramp(sk)
		var st: float = clampf(float(d.get("start", def_r["start"])), 0.0, 0.95)
		var en: float = clampf(float(d.get("end", def_r["end"])), minf(1.0, st + 0.05), 1.0)
		var mb: float = clampf(float(d.get("maxBlend", def_r["maxBlend"])), 0.0, 1.0)
		if (
			absf(st - float(def_r["start"])) > 0.004
			or absf(en - float(def_r["end"])) > 0.004
			or absf(mb - float(def_r["maxBlend"])) > 0.004
		):
			out[sk] = {"start": st, "end": en, "maxBlend": mb}
	return out


static func _clone_stage_mix_ramps(src: Dictionary) -> Dictionary:
	return _sanitize_stage_mix_ramps(src)


func get_stage_mix_ramp(stage_key: String) -> Dictionary:
	if stage_mix_ramps.has(stage_key) and stage_mix_ramps[stage_key] is Dictionary:
		return (stage_mix_ramps[stage_key] as Dictionary).duplicate(true)
	return default_stage_mix_ramp(stage_key)


func set_stage_mix_ramp(stage_key: String, start_frac: float, end_frac: float, max_blend: float) -> void:
	if stage_key not in ["s1", "s2", "s3", "s4"]:
		return
	var clean: Dictionary = _sanitize_stage_mix_ramps({
		stage_key: {"start": start_frac, "end": end_frac, "maxBlend": max_blend}
	})
	if clean.has(stage_key):
		stage_mix_ramps[stage_key] = clean[stage_key]
	else:
		stage_mix_ramps.erase(stage_key)


static func load_custom_presets(path: String = CUSTOM_PRESETS_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	var out: Dictionary = {}
	var raw: Dictionary = parsed as Dictionary
	for k in raw.keys():
		var name_clean: String = str(k).strip_edges()
		if name_clean != "" and raw[k] is Dictionary:
			out[name_clean] = (raw[k] as Dictionary).duplicate(true)
	return out


static func save_custom_presets_dict(presets: Dictionary, path: String = CUSTOM_PRESETS_PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(presets, "  "))
	f.close()
	return true


static func save_custom_preset(preset_name: String, settings_obj: AscentSettings, path: String = CUSTOM_PRESETS_PATH) -> bool:
	var clean: String = preset_name.strip_edges()
	if clean == "" or settings_obj == null:
		return false
	var all_p: Dictionary = load_custom_presets(path)
	all_p[clean] = settings_obj.to_terrain_preset_dict()
	return save_custom_presets_dict(all_p, path)


static func delete_custom_preset(preset_name: String, path: String = CUSTOM_PRESETS_PATH) -> bool:
	var clean: String = preset_name.strip_edges()
	if clean == "":
		return false
	var all_p: Dictionary = load_custom_presets(path)
	if not all_p.has(clean):
		return false
	all_p.erase(clean)
	return save_custom_presets_dict(all_p, path)


static func default_curve_points() -> Array:
	return [[0.0, 0.0], [1.0, 1.0]]


static func _sanitize_curve_points(raw_pts: Variant) -> Array:
	var pts: Array = []
	if raw_pts is Array:
		for item in raw_pts:
			if item is Array and (item as Array).size() >= 2:
				var x: float = clampf(float(item[0]), 0.0, 1.0)
				var y: float = clampf(float(item[1]), 0.0, 1.0)
				pts.append([x, y])
			elif item is Vector2:
				var v: Vector2 = item
				pts.append([clampf(v.x, 0.0, 1.0), clampf(v.y, 0.0, 1.0)])
	if pts.size() < 2:
		return default_curve_points()
	pts.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	pts[0][0] = 0.0
	pts[pts.size() - 1][0] = 1.0
	return pts


static func _clone_curves_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in src.keys():
		var pts: Array = _sanitize_curve_points(src[k])
		var copy_pts: Array = []
		for p in pts:
			copy_pts.append([float(p[0]), float(p[1])])
		out[str(k)] = copy_pts
	return out


static func _sanitize_curves_dict(src: Dictionary) -> Dictionary:
	return _clone_curves_dict(src)


func get_curve_points(key: String) -> Array:
	if terrain_curves.has(key):
		return _sanitize_curve_points(terrain_curves[key])
	return default_curve_points()


func set_curve_points(key: String, pts: Array) -> void:
	var clean: Array = _sanitize_curve_points(pts)
	if _are_points_linear(clean):
		terrain_curves.erase(key)
	else:
		terrain_curves[key] = clean


static func _are_points_linear(pts: Array) -> bool:
	if pts.size() < 2:
		return true
	for p in pts:
		if absf(float(p[1]) - float(p[0])) > 0.008:
			return false
	return true


func is_curve_linear(key: String) -> bool:
	if not terrain_curves.has(key):
		return true
	return _are_points_linear(_sanitize_curve_points(terrain_curves[key]))


func has_any_custom_curve() -> bool:
	for k in terrain_curves.keys():
		if not is_curve_linear(str(k)):
			return true
	return false


# Builds a smooth, zero-overshoot monotone Hermite Godot Curve baked to 128 samples for C++ VoxelGraph + GDScript 1:1 parity
func build_godot_curve(key: String) -> Curve:
	var pts: Array = get_curve_points(key)
	var n: int = pts.size()
	var xs: PackedFloat32Array = PackedFloat32Array()
	var ys: PackedFloat32Array = PackedFloat32Array()
	xs.resize(n)
	ys.resize(n)
	for i in n:
		xs[i] = float(pts[i][0])
		ys[i] = float(pts[i][1])

	# Fritsch-Carlson monotone cubic tangents prevent any overshoot past [0, 1]
	var sec: PackedFloat32Array = PackedFloat32Array()
	sec.resize(maxi(1, n - 1))
	for i in n - 1:
		var dx: float = maxf(0.0001, xs[i + 1] - xs[i])
		sec[i] = (ys[i + 1] - ys[i]) / dx

	var m: PackedFloat32Array = PackedFloat32Array()
	m.resize(n)
	m[0] = sec[0]
	m[n - 1] = sec[n - 2]
	for i in range(1, n - 1):
		if sec[i - 1] * sec[i] <= 0.0:
			m[i] = 0.0
		else:
			m[i] = 2.0 / ((1.0 / sec[i - 1]) + (1.0 / sec[i]))

	for i in n - 1:
		if absf(sec[i]) < 0.0001:
			m[i] = 0.0
			m[i + 1] = 0.0
		else:
			var alpha: float = m[i] / sec[i]
			var beta: float = m[i + 1] / sec[i]
			var mag_sq: float = alpha * alpha + beta * beta
			if mag_sq > 9.0:
				var tau: float = 3.0 / sqrt(mag_sq)
				m[i] = tau * alpha * sec[i]
				m[i + 1] = tau * beta * sec[i]

	var c := Curve.new()
	c.min_value = 0.0
	c.max_value = 1.0
	c.bake_resolution = 128
	for i in n:
		c.add_point(Vector2(xs[i], ys[i]), m[i], m[i], Curve.TANGENT_FREE, Curve.TANGENT_FREE)
	c.bake()
	return c
