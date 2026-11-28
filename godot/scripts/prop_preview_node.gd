@tool
class_name AscentPropPrefab
extends Node3D

@export_enum("PineTree", "Boulder", "ExpeditionFlag", "MonolithRuin", "CaveOutcrop") var prop_type: String = "PineTree":
	set(value):
		prop_type = value
		if is_inside_tree():
			_rebuild()


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()

	if prop_type == "PineTree":
		var trunk := MeshInstance3D.new()
		trunk.name = "Trunk"
		trunk.mesh = AscentPropMeshes.build_pine_trunk_mesh()
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = Color.html("#3b2c22")
		tmat.roughness = 0.95
		tmat.vertex_color_use_as_albedo = true
		trunk.material_override = tmat
		add_child(trunk)

		var crown := MeshInstance3D.new()
		crown.name = "FoliageCrown"
		crown.mesh = AscentPropMeshes.build_pine_foliage_mesh(false)
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color.html("#1c3d2a")
		fmat.roughness = 0.9
		fmat.vertex_color_use_as_albedo = true
		crown.material_override = fmat
		add_child(crown)

	elif prop_type == "Boulder":
		var rock := MeshInstance3D.new()
		rock.name = "BoulderMesh"
		rock.mesh = AscentPropMeshes.build_boulder_mesh(0)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color.html("#4f555e")
		rmat.roughness = 0.92
		rmat.vertex_color_use_as_albedo = true
		rock.material_override = rmat
		add_child(rock)

	elif prop_type == "ExpeditionFlag":
		var pole := MeshInstance3D.new()
		pole.name = "Pole"
		pole.mesh = AscentPropMeshes.build_flag_pole_mesh()
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color.html("#3b2c22")
		pmat.roughness = 0.9
		pmat.vertex_color_use_as_albedo = true
		pole.material_override = pmat
		add_child(pole)

		var cloth := MeshInstance3D.new()
		cloth.name = "Pennant"
		cloth.mesh = AscentPropMeshes.build_flag_pennant_mesh()
		cloth.position = Vector3(0.0, 3.15, 0.0)
		var cmat := StandardMaterial3D.new()
		cmat.albedo_color = Color.html("#b8332a")
		cmat.roughness = 0.8
		cmat.vertex_color_use_as_albedo = true
		cloth.material_override = cmat
		add_child(cloth)

	elif prop_type == "MonolithRuin":
		var mono := MeshInstance3D.new()
		mono.name = "Obelisk"
		mono.mesh = AscentPropMeshes.build_monolith_mesh()
		mono.scale = Vector3(3.2, 12.0, 3.2)
		var mmat := StandardMaterial3D.new()
		mmat.albedo_color = Color.html("#2d323e")
		mmat.roughness = 0.85
		mmat.vertex_color_use_as_albedo = true
		mono.material_override = mmat
		add_child(mono)

	elif prop_type == "CaveOutcrop":
		var cave := MeshInstance3D.new()
		cave.name = "Cave"
		cave.mesh = AscentPropMeshes.build_cave_preview_mesh()
		var cvmat := StandardMaterial3D.new()
		cvmat.roughness = 0.93
		cvmat.vertex_color_use_as_albedo = true
		cave.material_override = cvmat
		add_child(cave)
