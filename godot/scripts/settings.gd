@tool
class_name AscentSettings
extends RefCounted

const BUILD_VERSION: String = "v0.66"
const SETTINGS_PATH: String = "user://ascent_settings.json"
const EXPORT_PATH: String = "user://ascent-settings.json"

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
# Per-slider rarity/distribution remap curves: key -> Array of [x, y] pairs in [0, 1]
# Default empty / [[0.0, 0.0], [1.0, 1.0]] = exact linear identity (zero change to default terrain)
var terrain_curves: Dictionary = {}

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
var render_distance: float = 650.0
var mouse_sensitivity: float = 1.0
var master_volume: float = 1.0
var vsync_enabled: bool = true
var terrain_texture_enabled: bool = true
var voxel_lods_enabled: bool = true
var hud_style: int = 0


class StageBounds:
	var I: float = 0.0
	var II: float = 96.0
	var III: float = 800.0
	var IV: float = 1600.0

	func _init(p_ii: float, p_iii: float, p_iv: float) -> void:
		I = 0.0
		II = p_ii
		III = p_iii
		IV = p_iv


func clone() -> AscentSettings:
	var s := AscentSettings.new()
	s.overall_steepness = overall_steepness
	s.stage1_steepness = stage1_steepness
	s.stage2_steepness = stage2_steepness
	s.stage3_steepness = stage3_steepness
	s.stage4_steepness = stage4_steepness
	s.cliff_coverage = cliff_coverage
	s.pass_width = pass_width
	s.cliff_relief = cliff_relief
	s.stage_length_scale = stage_length_scale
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
	s.terrain_curves = _clone_curves_dict(terrain_curves)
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
	s.voxel_lods_enabled = voxel_lods_enabled
	s.stage1_fog_mode = stage1_fog_mode
	s.stage2_fog_mode = stage2_fog_mode
	s.hud_style = 0
	return s


func reset_terrain_defaults() -> void:
	overall_steepness = 1.0
	stage1_steepness = 1.0
	stage2_steepness = 1.0
	stage3_steepness = 1.0
	stage4_steepness = 1.0
	cliff_coverage = 1.0
	pass_width = 1.0
	cliff_relief = 1.0
	stage_length_scale = 1.0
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
	terrain_curves = {}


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
	render_distance = 650.0
	mouse_sensitivity = 1.0
	master_volume = 1.0
	vsync_enabled = true
	terrain_texture_enabled = true
	voxel_lods_enabled = true
	hud_style = 0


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
		or has_any_custom_curve()
		or not is_equal_approx(fog_density, 1.0)
		or not is_equal_approx(side_fog_amount, 0.35)
		or not is_equal_approx(side_fog_pulse, 0.45)
		or not is_equal_approx(side_fog_start_angle, 0.36)
		or not is_equal_approx(fov_curve, 0.0)
		or not is_equal_approx(base_fov, 72.0)
		or stage1_fog_mode != 0
		or stage2_fog_mode != 0
		or not is_equal_approx(render_distance, 650.0)
		or not is_equal_approx(mouse_sensitivity, 1.0)
		or not is_equal_approx(master_volume, 1.0)
		or vsync_enabled != true
		or terrain_texture_enabled != true
		or voxel_lods_enabled != true
	)


func get_stage_bounds() -> StageBounds:
	var s: float = stage_length_scale
	var ii: float = 96.0
	var iii: float = roundf(ii + 704.0 * s)
	var iv: float = roundf(iii + 800.0 * s)
	return StageBounds.new(ii, iii, iv)


func to_dict() -> Dictionary:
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
		"terrainCurves": _clone_curves_dict(terrain_curves),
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
		"voxelLodsEnabled": voxel_lods_enabled,
		"stage1FogMode": stage1_fog_mode,
		"stage2FogMode": stage2_fog_mode,
	}


func to_json_string() -> String:
	return JSON.stringify(to_dict(), "  ")


func apply_dict(data: Dictionary) -> void:
	if data.has("overallSteepness"):
		overall_steepness = clampf(float(data["overallSteepness"]), 0.35, 3.50)
	if data.has("stage1Steepness"):
		stage1_steepness = clampf(float(data["stage1Steepness"]), 0.35, 3.50)
	if data.has("stage2Steepness"):
		stage2_steepness = clampf(float(data["stage2Steepness"]), 0.35, 3.50)
	if data.has("stage3Steepness"):
		stage3_steepness = clampf(float(data["stage3Steepness"]), 0.35, 3.50)
	if data.has("stage4Steepness"):
		stage4_steepness = clampf(float(data["stage4Steepness"]), 0.35, 3.50)
	if data.has("cliffCoverage"):
		cliff_coverage = clampf(float(data["cliffCoverage"]), 0.0, 2.2)
	if data.has("passWidth"):
		pass_width = clampf(float(data["passWidth"]), 0.3, 2.5)
	if data.has("cliffRelief"):
		cliff_relief = clampf(float(data["cliffRelief"]), 0.15, 2.4)
	if data.has("stageLengthScale"):
		stage_length_scale = clampf(float(data["stageLengthScale"]), 0.4, 2.2)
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
		biome_balance = clampf(float(data["biomeBalance"]), -1.0, 1.0)
	if data.has("boulderStrength"):
		boulder_strength = clampf(float(data["boulderStrength"]), 0.0, 2.5)
	if data.has("bastionHeight"):
		bastion_height = clampf(float(data["bastionHeight"]), 0.0, 5.0)
	if data.has("hillVariation"):
		hill_variation = clampf(float(data["hillVariation"]), 0.0, 1.0)
	if data.has("hillRandomness"):
		hill_randomness = clampf(float(data["hillRandomness"]), 0.0, 1.0)
	if data.has("hillSpikiness"):
		hill_spikiness = clampf(float(data["hillSpikiness"]), 0.0, 1.0)
	if data.has("stackedHillChance"):
		stacked_hill_chance = clampf(float(data["stackedHillChance"]), 0.0, 1.0)
	if data.has("hillSpacing"):
		hill_spacing = clampf(float(data["hillSpacing"]), 0.25, 5.00)
	if data.has("terrainRealism"):
		terrain_realism = clampf(float(data["terrainRealism"]), 0.0, 1.0)
	if data.has("terrainCurves") and data["terrainCurves"] is Dictionary:
		terrain_curves = _sanitize_curves_dict(data["terrainCurves"] as Dictionary)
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
	if data.has("voxelLodsEnabled"):
		voxel_lods_enabled = bool(data["voxelLodsEnabled"])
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
		s.apply_dict(parsed as Dictionary)
	return s


func save_to_disk(path: String = SETTINGS_PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(to_json_string())
	f.close()
	return true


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
