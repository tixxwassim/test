class_name WorldBuilder
extends Node3D
## Builds the whole game world procedurally at load time (terrain, roads,
## town, gas station, chapel, props, forest, pickups, doors).
## Conventions: +Z is south, a building's FRONT faces local -Z.

const WORLD_CELLS := 128
const CELL := 8.0
const FLAT_RADIUS := 185.0
const BOUNDARY_RADIUS := 300.0

const SPAWN_POS := Vector3(44.0, 0.2, 10.0)
const CAR_POS := Vector3(38.0, 0.9, 7.0)
const CAR_YAW := PI * 0.5    # car faces east (the car's front is local +Z)

var noise_a: FastNoiseLite
var noise_b: FastNoiseLite
var rng := RandomNumberGenerator.new()

var _prop_mbs: Dictionary = {}         # Vector2i chunk -> MeshBuilder (small props, world space)
var _pbody: StaticBody3D
var _rects: Array = []                 # Rect2 no-spawn zones (x,z)
var _circles: Array = []               # Vector3(x, z, radius) no-spawn zones
var _coin_slots: Array = []


func build() -> void:
	rng.seed = 20260101
	noise_a = FastNoiseLite.new()
	noise_a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_a.frequency = 0.006
	noise_a.seed = 11
	noise_b = FastNoiseLite.new()
	noise_b.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_b.frequency = 0.0045
	noise_b.seed = 77
	noise_b.fractal_octaves = 3
	_pbody = StaticBody3D.new()
	_pbody.name = "PropsBody"
	add_child(_pbody)

	_build_terrain()
	await get_tree().process_frame
	_build_roads()
	_build_town()
	await get_tree().process_frame
	_build_gas_station()
	_build_chapel()
	_build_bus_stop()
	_build_props()
	await get_tree().process_frame
	_build_forest()
	_build_boundary()
	_finish_props()
	apply_quality(GameState.quality)


# ================================================================ terrain
func terrain_height(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	if r < FLAT_RADIUS:
		return 0.0
	var roll_t := smoothstep(FLAT_RADIUS, FLAT_RADIUS + 90.0, r)
	var h := roll_t * noise_a.get_noise_2d(x, z) * 7.0 + roll_t * 4.0
	var m_t := smoothstep(FLAT_RADIUS + 25.0, FLAT_RADIUS + 160.0, r)
	var ridge := 1.0 - absf(noise_b.get_noise_2d(x, z))
	h += m_t * (28.0 + 120.0 * (0.35 + 0.65 * ridge * ridge))
	return h


func _terrain_color(y: float, nrm: Vector3, x: float, z: float) -> Color:
	var r := sqrt(x * x + z * z)
	var slope := 1.0 - nrm.y
	var grass := Color(0.17, 0.26, 0.12)
	var dirt := Color(0.27, 0.22, 0.15)
	var rock := Color(0.3, 0.3, 0.33)
	var snow := Color(0.62, 0.68, 0.8)
	var c := grass.lerp(dirt, clampf(noise_a.get_noise_2d(x * 3.0, z * 3.0) * 0.8 + 0.2, 0.0, 0.7))
	c = c.lerp(Color(0.24, 0.21, 0.15), 1.0 - smoothstep(90.0, 150.0, r))
	c = c.lerp(rock, clampf(smoothstep(0.15, 0.4, slope) + smoothstep(30.0, 60.0, y) * 0.5, 0.0, 1.0))
	c = c.lerp(snow, smoothstep(85.0, 110.0, y))
	return c


func _build_terrain() -> void:
	var n := WORLD_CELLS + 1
	var half := WORLD_CELLS * CELL * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var tangs := PackedFloat32Array()
	verts.resize(n * n)
	norms.resize(n * n)
	cols.resize(n * n)
	uvs.resize(n * n)
	tangs.resize(n * n * 4)
	for j in range(n):
		for i in range(n):
			var x: float = -half + float(i) * CELL
			var z: float = -half + float(j) * CELL
			var y := terrain_height(x, z)
			var idx := j * n + i
			verts[idx] = Vector3(x, y, z)
			uvs[idx] = Vector2(x, z) / 10.0
			var hl := terrain_height(x - CELL, z)
			var hr := terrain_height(x + CELL, z)
			var hd := terrain_height(x, z - CELL)
			var hu := terrain_height(x, z + CELL)
			var nrm := Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			norms[idx] = nrm
			var tn := (Vector3(1, 0, 0) - nrm * nrm.x).normalized()
			tangs[idx * 4] = tn.x
			tangs[idx * 4 + 1] = tn.y
			tangs[idx * 4 + 2] = tn.z
			tangs[idx * 4 + 3] = 1.0
			cols[idx] = _terrain_color(y, nrm, x, z)
	# split into 16x16-cell chunks so the parts of the terrain outside the view are culled
	var cc := 16
	var cn := cc + 1
	var faces := PackedVector3Array()
	var mat := Mats.get_mat("terrain")
	for cj in range(WORLD_CELLS / cc):
		for ci in range(WORLD_CELLS / cc):
			var cv := PackedVector3Array()
			var cnorm := PackedVector3Array()
			var ccol := PackedColorArray()
			var cuv := PackedVector2Array()
			var ctan := PackedFloat32Array()
			var cidx := PackedInt32Array()
			for j in range(cn):
				for i in range(cn):
					var g := (cj * cc + j) * n + (ci * cc + i)
					cv.append(verts[g])
					cnorm.append(norms[g])
					ccol.append(cols[g])
					cuv.append(uvs[g])
					ctan.append_array(PackedFloat32Array([tangs[g * 4], tangs[g * 4 + 1], tangs[g * 4 + 2], tangs[g * 4 + 3]]))
			for j in range(cc):
				for i in range(cc):
					var a := j * cn + i
					var b := a + 1
					var c := a + cn
					var d := c + 1
					cidx.append_array(PackedInt32Array([a, b, d, a, d, c]))
					faces.append_array(PackedVector3Array([cv[a], cv[b], cv[d], cv[a], cv[d], cv[c]]))
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = cv
			arrays[Mesh.ARRAY_NORMAL] = cnorm
			arrays[Mesh.ARRAY_TANGENT] = ctan
			arrays[Mesh.ARRAY_COLOR] = ccol
			arrays[Mesh.ARRAY_TEX_UV] = cuv
			arrays[Mesh.ARRAY_INDEX] = cidx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mi := MeshInstance3D.new()
			mi.name = "Terrain_%d_%d" % [ci, cj]
			mi.mesh = mesh
			mi.material_override = mat
			add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## Called by game.gd when the graphics preset changes: trees only cast shadows on High.
func apply_quality(q: int) -> void:
	for t in get_tree().get_nodes_in_group("tree_mmi"):
		(t as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ================================================================== roads
func _ribbon(a: Vector3, b: Vector3, width: float, y: float, mat_key: String, v_tile: float) -> void:
	var dir := (b - a).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	var seg_len := a.distance_to(b)
	var hw := width * 0.5
	var up := Vector3(0, y, 0)
	var verts := PackedVector3Array([a - right * hw + up, a + right * hw + up, b - right * hw + up, b + right * hw + up])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, seg_len / v_tile), Vector2(1, seg_len / v_tile)])
	var norms := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var indices := PackedInt32Array([0, 2, 3, 0, 3, 1])
	var tg := PackedFloat32Array()
	for i in range(4):
		tg.append_array(PackedFloat32Array([right.x, right.y, right.z, 1.0]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tg
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Mats.get_road_mat() if mat_key == "road" else Mats.get_mat(mat_key)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_roads() -> void:
	var y := 0.06
	_ribbon(Vector3(-165, 0, 0), Vector3(165, 0, 0), 9.0, y, "road", 8.0)
	_ribbon(Vector3(0, 0, -165), Vector3(0, 0, -4.5), 7.0, y, "road", 8.0)
	_ribbon(Vector3(0, 0, 4.5), Vector3(0, 0, 165), 7.0, y, "road", 8.0)
	for zz in [-48.0, 48.0]:
		_ribbon(Vector3(-110, 0, zz), Vector3(-3.5, 0, zz), 7.0, y, "road", 8.0)
		_ribbon(Vector3(3.5, 0, zz), Vector3(110, 0, zz), 7.0, y, "road", 8.0)


func _on_road(x: float, z: float, margin: float) -> bool:
	if absf(z) < 4.5 + margin and absf(x) < 170.0:
		return true
	if absf(x) < 3.5 + margin and absf(z) < 170.0:
		return true
	for zz in [-48.0, 48.0]:
		if absf(z - zz) < 3.5 + margin and absf(x) < 112.0:
			return true
	return false


func _blocked(x: float, z: float, margin: float) -> bool:
	if _on_road(x, z, margin):
		return true
	for r in _rects:
		var rc: Rect2 = r
		if rc.grow(margin).has_point(Vector2(x, z)):
			return true
	for c in _circles:
		var cv: Vector3 = c
		if Vector2(x, z).distance_to(Vector2(cv.x, cv.y)) < cv.z + margin:
			return true
	return false


# ============================================================ building kit
func _solid(mb: MeshBuilder, body: StaticBody3D, key: String, center: Vector3, size: Vector3, bs: Basis = Basis.IDENTITY, collide: bool = true) -> void:
	mb.add_box(key, center, size, bs)
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.transform = Transform3D(bs, center)
		body.add_child(cs)


func _wall_piece(mb: MeshBuilder, body: StaticBody3D, key: String, origin: Vector3, axis: int, a: float, b: float, y0: float, y1: float, thick: float) -> void:
	if b - a < 0.02 or y1 - y0 < 0.02:
		return
	var mid := (a + b) * 0.5
	var yc := (y0 + y1) * 0.5
	if axis == 0:
		_solid(mb, body, key, origin + Vector3(mid, yc, 0.0), Vector3(b - a, y1 - y0, thick))
	else:
		_solid(mb, body, key, origin + Vector3(0.0, yc, mid), Vector3(thick, y1 - y0, b - a))


## Wall with rectangular openings. ops: [[centre, width, y0, y1], ...] measured
## along the wall from its centre. axis 0 = along X, 1 = along Z.
func _wall(mb: MeshBuilder, body: StaticBody3D, key: String, origin: Vector3, axis: int, length: float, height: float, thick: float, ops: Array) -> void:
	var sorted_ops: Array = ops.duplicate()
	sorted_ops.sort_custom(func(p, q): return p[0] < q[0])
	var cursor := -length * 0.5
	for o in sorted_ops:
		var x0: float = maxf(float(o[0]) - float(o[1]) * 0.5, -length * 0.5)
		var x1: float = minf(float(o[0]) + float(o[1]) * 0.5, length * 0.5)
		if x0 > cursor + 0.01:
			_wall_piece(mb, body, key, origin, axis, cursor, x0, 0.0, height, thick)
		if float(o[2]) > 0.01:
			_wall_piece(mb, body, key, origin, axis, x0, x1, 0.0, float(o[2]), thick)
		if float(o[3]) < height - 0.01:
			_wall_piece(mb, body, key, origin, axis, x0, x1, float(o[3]), height, thick)
		cursor = x1
	if cursor < length * 0.5 - 0.01:
		_wall_piece(mb, body, key, origin, axis, cursor, length * 0.5, 0.0, height, thick)


func _roof_gable(mb: MeshBuilder, key: String, wall_key: String, w: float, d: float, h: float, rise: float) -> void:
	var half := d * 0.5
	var ang := atan2(rise, half)
	var slope_len := sqrt(half * half + rise * rise)
	var ov := 0.5
	var size := Vector3(w + 2.0 * ov, 0.14, slope_len + ov)
	var base_f := Vector3(0.0, h + rise * 0.5, -half * 0.5)
	var dir_f := Vector3(0.0, -sin(ang), -cos(ang))
	var nrm_f := Vector3(0.0, cos(ang), -sin(ang))
	mb.add_box(key, base_f + dir_f * ov * 0.5 + nrm_f * 0.07, size, Basis(Vector3.RIGHT, -ang))
	var base_b := Vector3(0.0, h + rise * 0.5, half * 0.5)
	var dir_b := Vector3(0.0, -sin(ang), cos(ang))
	var nrm_b := Vector3(0.0, cos(ang), sin(ang))
	mb.add_box(key, base_b + dir_b * ov * 0.5 + nrm_b * 0.07, size, Basis(Vector3.RIGHT, ang))
	mb.add_box(key, Vector3(0.0, h + rise + 0.08, 0.0), Vector3(w + 2.0 * ov, 0.14, 0.35))
	mb.add_gable_x(wall_key, w * 0.5, h, rise, d, 1.0)
	mb.add_gable_x(wall_key, -w * 0.5, h, rise, d, -1.0)


func _sign(parent: Node3D, text: String, pos: Vector3, rot_y: float, px: float, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 1)
	l.shaded = false
	l.position = pos
	l.rotation.y = rot_y
	parent.add_child(l)


func _omni(pos: Vector3, col: Color, energy: float, rng_m: float, flicker: bool) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.shadow_enabled = false
	l.add_to_group("lod_light")
	l.distance_fade_enabled = true
	l.distance_fade_begin = 70.0
	l.distance_fade_length = 25.0
	add_child(l)
	l.position = pos
	if flicker:
		l.add_to_group("flicker")
		l.set_meta("base_energy", energy)
	return l


func _add_pickup(d: Dictionary, pos: Vector3) -> void:
	if GameState.has_flag("picked_" + str(d["pid"])):
		return
	var p := Pickup.new()
	p.setup(d)
	add_child(p)
	p.position = pos


func _make_building(o: Dictionary) -> Node3D:
	var w: float = o["w"]
	var d: float = o["d"]
	var h: float = o["h"]
	var node := Node3D.new()
	node.name = str(o["id"])
	node.position = Vector3(o["x"], 0.0, o["z"])
	node.rotation.y = o["rot"]
	node.set_meta("w", w)
	node.set_meta("d", d)
	add_child(node)
	var body := StaticBody3D.new()
	node.add_child(body)
	var mb := MeshBuilder.new()
	var t := 0.25
	var wall_key: String = o["wall"]
	var door_cx: float = o.get("door_cx", -w * 0.25)

	var front_ops: Array = [[door_cx, 1.1, 0.0, 2.1]]
	front_ops.append_array(o.get("extra_front", []))
	front_ops.append_array(o.get("front_windows", [[w * 0.25, 1.2, 1.0, 2.1]]))
	var back_ops: Array = o.get("back_windows", [[-w * 0.2, 1.2, 1.0, 2.1], [w * 0.2, 1.2, 1.0, 2.1]])
	var side_ops: Array = o.get("side_windows", [[0.0, 1.2, 1.0, 2.1]])

	_solid(mb, body, "floor", Vector3(0, -0.04, 0), Vector3(w, 0.2, d))
	_solid(mb, body, "plaster_c", Vector3(0, h + 0.07, 0), Vector3(w, 0.15, d), Basis.IDENTITY, false)
	_wall(mb, body, wall_key, Vector3(0, 0, -d * 0.5), 0, w + t, h, t, front_ops)
	_wall(mb, body, wall_key, Vector3(0, 0, d * 0.5), 0, w + t, h, t, back_ops)
	_wall(mb, body, wall_key, Vector3(-w * 0.5, 0, 0), 1, d - t, h, t, side_ops)
	_wall(mb, body, wall_key, Vector3(w * 0.5, 0, 0), 1, d - t, h, t, side_ops)
	if o.has("partition_x"):
		_wall(mb, body, wall_key, Vector3(float(o["partition_x"]), 0, 0), 1, d - t, h, 0.2, [])

	if o.get("type", "gable") == "gable":
		_roof_gable(mb, str(o.get("roof", "roof_red")), wall_key, w, d, h, float(o.get("rise", 1.7)))
	else:
		_solid(mb, body, str(o.get("roof", "roof_metal")), Vector3(0, h + 0.3, 0), Vector3(w + 0.6, 0.3, d + 0.6), Basis.IDENTITY, false)

	if o.get("furnish", true):
		_solid(mb, body, "wood", Vector3(w * 0.5 - 1.4, 0.4, d * 0.5 - 1.0), Vector3(1.3, 0.8, 0.85))
		_solid(mb, body, "wood", Vector3(-0.5, 0.9, d * 0.5 - 0.45), Vector3(1.6, 1.8, 0.4))
		if o.get("bed", true):
			_solid(mb, body, "wood", Vector3(-w * 0.5 + 1.2, 0.3, d * 0.5 - 1.5), Vector3(1.1, 0.6, 2.1))
	for bx in o.get("boxes", []):
		var collide: bool = bx[3] if bx.size() > 3 else true
		_solid(mb, body, str(bx[0]), bx[1], bx[2], Basis.IDENTITY, collide)

	var mi := MeshInstance3D.new()
	mi.mesh = mb.build()
	mi.visibility_range_end = 220.0
	node.add_child(mi)

	# occluder: things hidden behind this building are not drawn (inside the building it is ignored)
	var occ := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = Vector3(w - 0.3, h - 0.1, d - 0.3)
	occ.occluder = bo
	occ.position = Vector3(0, h * 0.5, 0)
	node.add_child(occ)

	# door
	var door := Door.new()
	door.door_id = str(o["id"]) + "_front"
	door.required_item = str(o.get("door_req", ""))
	door.locked_hint = str(o.get("door_hint", "It's locked."))
	door.unlock_flag = str(o.get("unlock_flag", ""))
	node.add_child(door)
	door.position = Vector3(door_cx - 0.55, 0.0, -d * 0.5)
	node.set_meta("door_world", node.transform * Vector3(door_cx, 1.1, -d * 0.5))

	if o.has("sign"):
		_sign(node, str(o["sign"]), Vector3(0, h + 0.9, -d * 0.5 - 0.2), PI, 0.012, Color(0.9, 0.85, 0.7))

	# no-spawn footprint (axis aligned: rot is 0 or PI)
	_rects.append(Rect2(Vector2(float(o["x"]) - w * 0.5 - 1.5, float(o["z"]) - d * 0.5 - 1.5), Vector2(w + 3.0, d + 3.0)))
	return node


func _table_pos(b: Node3D, slot: int) -> Vector3:
	var w: float = b.get_meta("w")
	var d: float = b.get_meta("d")
	return b.transform * Vector3(w * 0.5 - 1.4 + float(slot - 1) * 0.35, 0.82, d * 0.5 - 1.0)


# =================================================================== town
func _build_town() -> void:
	var shops: Array = [
		{"id": "store", "x": -45.0, "z": -13.5, "rot": PI, "w": 12.0, "d": 9.0, "h": 4.4, "wall": "brick", "type": "flat", "roof": "roof_metal", "sign": "GENERAL STORE", "bed": false},
		{"id": "diner", "x": -22.0, "z": -13.5, "rot": PI, "w": 10.0, "d": 8.0, "h": 4.0, "wall": "plaster_b", "type": "flat", "roof": "roof_metal", "sign": "DINER", "bed": false},
		{"id": "hall", "x": 26.0, "z": -14.0, "rot": PI, "w": 16.0, "d": 10.0, "h": 5.5, "wall": "brick", "type": "gable", "roof": "roof_dark", "sign": "TOWN HALL", "bed": false, "rise": 2.4},
		{"id": "post", "x": -46.0, "z": 13.5, "rot": 0.0, "w": 10.0, "d": 8.0, "h": 4.2, "wall": "plaster_c", "type": "flat", "roof": "roof_metal", "sign": "POST OFFICE", "bed": false},
		{"id": "barber", "x": -20.0, "z": 13.5, "rot": 0.0, "w": 8.0, "d": 8.0, "h": 4.0, "wall": "siding_red", "type": "flat", "roof": "roof_metal", "sign": "BARBER", "bed": false},
		{"id": "shop3", "x": 22.0, "z": 13.5, "rot": 0.0, "w": 10.0, "d": 8.0, "h": 4.0, "wall": "plaster_a", "type": "flat", "roof": "roof_metal", "bed": false},
	]
	var shop_nodes: Dictionary = {}
	for s in shops:
		shop_nodes[s["id"]] = _make_building(s)

	# shop loot
	var store: Node3D = shop_nodes["store"]
	var can2_pos := _table_pos(store, 0)
	_add_pickup({"pid": "fuel_can_2", "kind": "can", "item_id": "fuel_can", "name": "Fuel Can", "desc": "A jerry can with some fuel left.", "flags": ["fuel_can_taken"], "glow": true}, can2_pos)
	_add_pickup({"pid": "clue_store", "kind": "note", "item_id": "clue_store", "is_clue": true, "title": "Store ledger", "text": "No deliveries since the bus stopped coming. Everyone buys candles now. Mrs. Okafor swears she hears an engine at night, always from the east. It never arrives."}, _table_pos(store, 2))
	_add_pickup({"pid": "clue_diner", "kind": "note", "item_id": "clue_diner", "is_clue": true, "title": "Diner receipt", "text": "Table 4. Two coffees, one slice of pie. A napkin with the name 'Eli' written on it. 11:58 pm. Underneath, in pencil: LAST STOP."}, _table_pos(shop_nodes["diner"], 1))
	_add_pickup({"pid": "clue_hall", "kind": "note", "item_id": "clue_hall", "is_clue": true, "title": "Evacuation order", "text": "ORDER OF EVACUATION. All residents are to leave by the south road before nightfall. The bridge will be closed. The east road is NOT to be used under any circumstances."}, _table_pos(shop_nodes["hall"], 1))
	_add_pickup({"pid": "clue_post", "kind": "note", "item_id": "clue_post", "is_clue": true, "title": "Undelivered letter", "text": "Dear Eli, I know you went looking for him. Please come home. The porch light is on. Mum. (Return to sender: no such address.)"}, _table_pos(shop_nodes["post"], 1))

	# houses
	var wall_cycle: Array = ["siding_blue", "siding_white", "plaster_a", "siding_green", "plaster_b", "siding_red"]
	var roof_cycle: Array = ["roof_red", "roof_dark"]
	var house_specs: Array = []
	for x in [-85.0, -60.0, -35.0, 35.0, 60.0]:
		house_specs.append([x, -57.5, PI])
	for x in [-75.0, -50.0, 40.0, 70.0]:
		house_specs.append([x, -38.5, 0.0])
	for x in [-70.0, -40.0, 70.0]:
		house_specs.append([x, 38.5, PI])
	for x in [-85.0, -55.0, 35.0, 65.0]:
		house_specs.append([x, 57.5, 0.0])
	var coin_count := 0
	for i in range(house_specs.size()):
		var hs: Array = house_specs[i]
		var is_miller: bool = (is_equal_approx(hs[0], -50.0) and is_equal_approx(hs[1], -38.5))
		var hid := "house_miller" if is_miller else "house_%d" % i
		var b := _make_building({
			"id": hid, "x": hs[0], "z": hs[1], "rot": hs[2], "w": 7.5, "d": 7.0, "h": 3.2,
			"wall": "siding_yellow" if is_miller else wall_cycle[i % wall_cycle.size()],
			"roof": roof_cycle[i % 2], "type": "gable",
		})
		if is_miller:
			var kp := _table_pos(b, 0)
			_add_pickup({"pid": "office_key", "kind": "key", "item_id": "office_key", "name": "Station Office Key", "desc": "Opens the gas station office.", "flags": ["office_key_taken"], "glow": true}, kp)
			GameState.markers["office_key"] = kp
			_add_pickup({"pid": "clue_miller", "kind": "note", "item_id": "clue_miller", "is_clue": true, "title": "Mrs. Miller's letter", "text": "To whoever finds this. The town emptied in nine nights. First the radios, then the lights. A man in a gray coat walked in from the east road asking for the last bus. We told him there hasn't been one since '94. He smiled. I left the key to the station office on the table. Take what you need, but do not wait for the bus."}, _table_pos(b, 2))
		elif coin_count < GameState.COINS_TOTAL:
			_add_pickup({"pid": "coin_%d" % coin_count, "kind": "coin", "item_id": "coin", "name": "Old Coin", "desc": "A tarnished coin stamped with a bus."}, _table_pos(b, 1))
			coin_count += 1
	# remaining coins outdoors
	var outdoor: Array = [Vector3(-12, 0.05, 20), Vector3(90, 0.05, -20), Vector3(-100, 0.05, 40), Vector3(8, 0.05, -70)]
	var oi := 0
	while coin_count < GameState.COINS_TOTAL and oi < outdoor.size():
		_add_pickup({"pid": "coin_%d" % coin_count, "kind": "coin", "item_id": "coin", "name": "Old Coin", "desc": "A tarnished coin stamped with a bus."}, outdoor[oi])
		coin_count += 1
		oi += 1


# ============================================================ gas station
func _build_gas_station() -> void:
	var cx := 60.0
	var cz := 26.5
	var boxes: Array = [
		["wood", Vector3(-6.5, 0.4, 2.5), Vector3(2.2, 0.8, 0.9)],        # office desk
		["wood", Vector3(-8.2, 0.9, 0.0), Vector3(0.5, 1.8, 3.0)],        # office shelf
		["metal", Vector3(6.5, 0.45, 3.5), Vector3(3.0, 0.9, 0.8)],       # workbench
		["metal", Vector3(8.2, 0.6, -1.5), Vector3(0.7, 1.2, 0.7)],       # oil drum
		["rubber", Vector3(2.6, 0.3, 3.8), Vector3(1.0, 0.6, 1.0)],       # tyres
	]
	var st := _make_building({
		"id": "station", "x": cx, "z": cz, "rot": 0.0, "w": 18.0, "d": 9.0, "h": 4.0,
		"wall": "plaster_c", "type": "flat", "roof": "roof_metal", "furnish": false,
		"door_cx": -6.5, "door_req": "office_key", "door_hint": "The office door is locked. You need the Station Office Key.",
		"unlock_flag": "office_open",
		"extra_front": [[4.5, 5.0, 0.0, 3.3]],
		"front_windows": [[-2.8, 2.0, 1.0, 2.2]],
		"back_windows": [[-5.0, 1.2, 1.0, 2.1], [5.0, 1.2, 1.0, 2.1]],
		"partition_x": 0.0, "boxes": boxes, "sign": "LAST STOP",
	})
	var dw: Vector3 = st.get_meta("door_world")
	GameState.markers["office_door"] = dw

	# forecourt, pumps, canopy (world space props)
	var fc := Vector3(cx, 0.0, 14.5)
	_pbox("concrete", fc, Vector3(28.0, 0.12, 16.0))
	for px in [-2.5, 2.5]:
		_pbox("pump", Vector3(cx + px, 0.8, 15.5), Vector3(0.7, 1.6, 0.55))
		_pbox("metal", Vector3(cx + px, 1.25, 15.5), Vector3(0.76, 0.3, 0.6), Basis.IDENTITY, false)
	_pbox("metal", Vector3(cx, 4.8, 15.5), Vector3(14.0, 0.4, 8.0), Basis.IDENTITY, false)
	_pbox("neon", Vector3(cx, 4.8, 11.45), Vector3(10.0, 0.25, 0.1), Basis.IDENTITY, false)
	for sx in [-6.0, 6.0]:
		for sz in [-3.0, 3.0]:
			_pbox("metal", Vector3(cx + sx, 2.3, 15.5 + sz), Vector3(0.4, 4.6, 0.4))
	var sign_holder := Node3D.new()
	add_child(sign_holder)
	_sign(sign_holder, "LAST STOP", Vector3(cx, 5.8, 11.5), PI, 0.02, Color(1.0, 0.35, 0.25))
	_omni(Vector3(cx - 3.0, 4.2, 15.5), Color(1.0, 0.95, 0.8), 2.2, 16.0, true)
	_omni(Vector3(cx + 3.0, 4.2, 15.5), Color(1.0, 0.95, 0.8), 2.0, 16.0, false)
	_omni(st.transform * Vector3(-5.0, 3.2, 0.0), Color(1.0, 0.9, 0.6), 1.2, 9.0, true)
	_omni(st.transform * Vector3(5.0, 3.2, 0.0), Color(0.9, 1.0, 0.95), 1.2, 9.0, true)
	_rects.append(Rect2(Vector2(cx - 15.0, 7.0), Vector2(30.0, 17.0)))

	# loot
	var can_pos: Vector3 = st.transform * Vector3(6.0, 0.95, 3.5)
	_add_pickup({"pid": "fuel_can_1", "kind": "can", "item_id": "fuel_can", "name": "Fuel Can", "desc": "A jerry can with some fuel left.", "flags": ["fuel_can_taken"], "glow": true}, can_pos)
	GameState.markers["fuel_can"] = can_pos
	_add_pickup({"pid": "clue_mechanic", "kind": "note", "item_id": "clue_mechanic", "is_clue": true, "title": "Mechanic's note", "text": "Dale - the Miller boy brought the station office key back to his mum's place on Elm Street. The yellow house. Don't open the office after dark. Not since the bus stopped coming. - Ray"}, st.transform * Vector3(7.3, 0.93, 3.5))
	var ck: Vector3 = st.transform * Vector3(-7.0, 0.85, 2.5)
	_add_pickup({"pid": "chapel_key", "kind": "key", "item_id": "chapel_key", "name": "Chapel Key", "desc": "A heavy iron key tagged 'CHAPEL'.", "flags": ["chapel_key_taken"], "glow": true}, ck)
	GameState.markers["chapel_key"] = ck
	_add_pickup({"pid": "clue_logbook", "kind": "note", "item_id": "clue_logbook", "is_clue": true, "title": "Station logbook", "text": "Oct 14, 11:40 pm. Gray coat bought one coffee and a ticket he didn't need, then walked toward the chapel. Left a young man's backpack on my counter. Said: 'He'll want this.' I moved it to the chapel for safekeeping. The key is in the drawer."}, st.transform * Vector3(-5.8, 0.85, 2.5))


# ================================================================== chapel
func _build_chapel() -> void:
	var pos := Vector3(-118.0, 0.0, -70.0)
	var to_town := Vector3(-pos.x, 0.0, -pos.z)
	var rot := atan2(-to_town.x, -to_town.z)
	var w := 8.0
	var d := 14.0
	var boxes: Array = []
	for k in range(5):
		var pz := -3.5 + float(k) * 1.6
		boxes.append(["wood", Vector3(-1.9, 0.45, pz), Vector3(2.2, 0.9, 0.6)])
		boxes.append(["wood", Vector3(1.9, 0.45, pz), Vector3(2.2, 0.9, 0.6)])
	boxes.append(["concrete", Vector3(0, 0.55, d * 0.5 - 1.3), Vector3(2.4, 1.1, 0.9)])         # altar
	boxes.append(["plaster_c", Vector3(0, 7.2, -d * 0.5 + 2.2), Vector3(3.4, 4.0, 3.4), false])  # tower
	boxes.append(["roof_dark", Vector3(0, 9.5, -d * 0.5 + 2.2), Vector3(3.9, 0.7, 3.9), false])
	var ch := _make_building({
		"id": "chapel", "x": pos.x, "z": pos.z, "rot": rot, "w": w, "d": d, "h": 5.5,
		"wall": "plaster_c", "type": "gable", "roof": "roof_dark", "rise": 2.6, "furnish": false,
		"door_cx": 0.0, "door_req": "chapel_key", "door_hint": "The chapel doors are chained shut. You need the Chapel Key.",
		"unlock_flag": "chapel_open",
		"front_windows": [], "side_windows": [[-3.0, 1.0, 1.6, 3.6], [1.5, 1.0, 1.6, 3.6], [4.2, 1.0, 1.6, 3.6]],
		"back_windows": [[0.0, 1.2, 2.0, 4.0]], "boxes": boxes,
	})
	# chapel is rotated freely: use a circle no-spawn zone instead of the rect
	_rects.pop_back()
	_circles.append(Vector3(pos.x, pos.z, 12.0))
	var dw: Vector3 = ch.get_meta("door_world")
	GameState.markers["chapel_door"] = dw
	var bag := ch.transform * Vector3(0.0, 1.1, d * 0.5 - 1.3)
	_add_pickup({"pid": "backpack", "kind": "bag", "item_id": "backpack", "name": "Eli's Backpack", "desc": "A worn canvas backpack. A bus ticket is tucked in the strap.", "flags": ["found_backpack"], "glow": true}, bag)
	GameState.markers["backpack"] = bag
	_add_pickup({"pid": "clue_journal", "kind": "note", "item_id": "clue_journal", "is_clue": true, "title": "Eli's journal", "text": "I followed the signs. The man in the gray coat said the bus would take me home. If you are reading this, don't come to the east road. Or do. - E."}, ch.transform * Vector3(0.9, 1.15, d * 0.5 - 1.3))
	_omni(ch.transform * Vector3(0.0, 2.2, 3.0), Color(1.0, 0.7, 0.35), 1.0, 8.0, true)


# ============================================================== bus stop
func _build_bus_stop() -> void:
	var bx := 150.0
	for sx in [-1.6, 1.6]:
		_pbox("metal", Vector3(bx + sx, 1.25, 8.0), Vector3(0.12, 2.5, 0.12))
	_pbox("metal", Vector3(bx, 2.55, 8.0), Vector3(3.6, 0.14, 2.0), Basis.IDENTITY, false)
	_pbox("wood", Vector3(bx, 0.45, 8.6), Vector3(2.6, 0.45, 0.5))
	_pbox("metal", Vector3(bx + 3.0, 1.5, 6.0), Vector3(0.1, 3.0, 0.1))
	var holder := Node3D.new()
	add_child(holder)
	_sign(holder, "LAST STOP", Vector3(bx + 3.0, 3.3, 5.9), PI, 0.016, Color(1.0, 0.9, 0.5))
	# abandoned bus
	var bus_c := Vector3(bx + 8.0, 1.6, -7.5)
	_pbox("wreck_c", bus_c, Vector3(9.0, 2.8, 2.6))
	_pbox("car_glass", bus_c + Vector3(0, 0.5, 0), Vector3(8.4, 0.9, 2.64), Basis.IDENTITY, false)
	for wx in [-3.0, 3.0]:
		for wz in [-1.3, 1.3]:
			_pbox("rubber", Vector3(bus_c.x + wx, 0.5, bus_c.z + wz), Vector3(1.0, 1.0, 0.35), Basis.IDENTITY, false)
	_omni(Vector3(bx, 2.3, 8.0), Color(0.7, 0.9, 1.0), 1.4, 10.0, true)
	_rects.append(Rect2(Vector2(bx - 6.0, -14.0), Vector2(26.0, 30.0)))
	GameState.markers["last_stop"] = Vector3(bx + 6.0, 1.0, 0.0)
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 6
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(10.0, 4.0, 10.0)
	cs.shape = bs
	area.add_child(cs)
	add_child(area)
	area.position = Vector3(bx + 6.0, 2.0, 0.0)
	area.body_entered.connect(_on_last_stop_entered)


var _last_hint_time: float = -100.0


func _on_last_stop_entered(body: Node) -> void:
	if not (body.is_in_group("player") or body.is_in_group("vehicle")):
		return
	if GameState.has_flag("found_backpack"):
		GameState.set_flag("reached_last_stop")
	else:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _last_hint_time > 8.0:
			_last_hint_time = now
			GameState.message.emit("The sign reads LAST STOP. Something tells you to search the town first.")


# ================================================================== props
func _prop_mb(center: Vector3) -> MeshBuilder:
	var k := Vector2i(int(floor(center.x / 90.0)), int(floor(center.z / 90.0)))
	if not _prop_mbs.has(k):
		_prop_mbs[k] = MeshBuilder.new()
	return _prop_mbs[k]


func _pbox(key: String, center: Vector3, size: Vector3, bs: Basis = Basis.IDENTITY, collide: bool = true) -> void:
	_solid(_prop_mb(center), _pbody, key, center, size, bs, collide)


func _barrier(pos: Vector3, yaw: float, length: float, text: String) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var half := length * 0.5
	for sx in [-half, half]:
		_pbox("metal", pos + bs * Vector3(sx, 0.6, 0), Vector3(0.18, 1.2, 0.18), bs)
	_pbox("barrier", pos + bs * Vector3(0, 1.0, 0), Vector3(length, 0.28, 0.08), bs, false)
	_pbox("barrier", pos + bs * Vector3(0, 0.55, 0), Vector3(length, 0.28, 0.08), bs, false)
	# invisible-ish solid block so nothing drives through
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(length, 1.4, 0.4)
	cs.shape = sh
	cs.transform = Transform3D(bs, pos + Vector3(0, 0.7, 0))
	_pbody.add_child(cs)
	var holder := Node3D.new()
	add_child(holder)
	_sign(holder, text, pos + bs * Vector3(0, 1.9, 0), yaw + PI, 0.012, Color(1.0, 0.5, 0.15))


func _wreck(x: float, z: float, yaw: float, key: String) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var c := Vector3(x, 0.0, z)
	_pbox(key, c + bs * Vector3(0, 0.65, 0), Vector3(1.8, 0.7, 4.2), bs)
	_pbox(key, c + bs * Vector3(0, 1.25, 0.3), Vector3(1.6, 0.6, 2.1), bs)
	_pbox("car_glass", c + bs * Vector3(0, 1.3, 0.3), Vector3(1.64, 0.35, 1.9), bs, false)
	for wx in [-0.9, 0.9]:
		for wz in [-1.3, 1.3]:
			_pbox("rubber", c + bs * Vector3(wx, 0.35, wz), Vector3(0.25, 0.7, 0.7), bs, false)


func _lamp(x: float, z: float, side: float, with_light: bool, flicker: bool) -> void:
	_pbox("metal", Vector3(x, 2.75, z), Vector3(0.16, 5.5, 0.16))
	_pbox("metal", Vector3(x, 5.45, z + side * 0.6), Vector3(0.1, 0.1, 1.2), Basis.IDENTITY, false)
	_pbox("lamp", Vector3(x, 5.35, z + side * 1.1), Vector3(0.5, 0.12, 0.3), Basis.IDENTITY, false)
	if with_light:
		_omni(Vector3(x, 5.0, z + side * 1.1), Color(1.0, 0.76, 0.45), 1.8, 15.0, flicker)


func _build_props() -> void:
	# street lamps along the main street
	for x in [-105.0, -75.0, -45.0, -15.0, 15.0, 45.0, 75.0, 105.0]:
		_lamp(x, -6.3, 1.0, absf(x) <= 45.0, is_equal_approx(x, -45.0))
	# telephone poles on the east road
	for x in [105.0, 130.0, 155.0]:
		_pbox("wood", Vector3(x, 4.5, 6.4), Vector3(0.28, 9.0, 0.28))
		_pbox("wood", Vector3(x, 8.2, 6.4), Vector3(0.15, 0.15, 2.4), Basis.IDENTITY, false)
	# wrecked cars
	_wreck(-30.0, 2.0, PI * 0.5 + 0.1, "wreck_a")
	_wreck(14.0, -2.4, -PI * 0.5 + 0.15, "wreck_b")
	_wreck(95.0, 2.6, PI * 0.5 - 0.1, "wreck_c")
	_wreck(0.5, -32.0, 0.12, "wreck_a")
	_wreck(-62.0, 48.0, PI * 0.5 + 0.2, "wreck_b")
	_wreck(60.0, -48.0, PI * 0.5 - 0.05, "wreck_c")
	# road closures
	_barrier(Vector3(0, 0, -163.0), 0.0, 8.0, "BRIDGE OUT")
	_barrier(Vector3(0, 0, 163.0), 0.0, 8.0, "ROAD CLOSED")
	_barrier(Vector3(-163.0, 0, 0), PI * 0.5, 10.0, "ROCKFALL")
	for i in range(7):
		var rs := Vector3(rng.randf_range(1.8, 3.4), rng.randf_range(1.4, 2.8), rng.randf_range(1.8, 3.4))
		var rb := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, PI), rng.randf_range(-0.4, 0.4)))
		_pbox("rock", Vector3(-168.0 + rng.randf_range(-1.5, 1.5), rs.y * 0.4, -5.0 + float(i) * 1.7), rs, rb)
	# bushes in town
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.7
	bush_mesh.height = 1.0
	bush_mesh.radial_segments = 6
	bush_mesh.rings = 3
	bush_mesh.material = Mats.get_mat("bush")
	var xs: Array = []
	var tries := 0
	while xs.size() < 220 and tries < 2000:
		tries += 1
		var bx := rng.randf_range(-115.0, 115.0)
		var bz := rng.randf_range(-78.0, 78.0)
		if _blocked(bx, bz, 1.5):
			continue
		var sc := rng.randf_range(0.7, 1.7)
		xs.append(Transform3D(Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.7, 1.1), sc)), Vector3(bx, 0.3 * sc, bz)))
	_spawn_multimesh(bush_mesh, xs, 110.0)


func _finish_props() -> void:
	# one mesh per 90 m chunk, so chunks outside the camera view are culled
	for k in _prop_mbs.keys():
		var mb: MeshBuilder = _prop_mbs[k]
		var mi := MeshInstance3D.new()
		mi.name = "Props_%d_%d" % [k.x, k.y]
		mi.mesh = mb.build()
		mi.visibility_range_end = 220.0
		add_child(mi)


# ================================================================== forest
func _make_tree_mesh(dead: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.26
	cyl.height = 4.2 if dead else 3.4
	cyl.radial_segments = 5
	cyl.rings = 1
	trunk.append_from(cyl, 0, Transform3D(Basis.IDENTITY, Vector3(0, cyl.height * 0.5, 0)))
	if dead:
		var br := CylinderMesh.new()
		br.top_radius = 0.03
		br.bottom_radius = 0.09
		br.height = 1.8
		br.radial_segments = 4
		br.rings = 1
		trunk.append_from(br, 0, Transform3D(Basis(Vector3(0, 0, 1), 0.9), Vector3(0.6, 3.2, 0)))
		trunk.append_from(br, 0, Transform3D(Basis(Vector3(0, 0, 1), -0.8), Vector3(-0.55, 2.6, 0)))
	trunk.set_material(Mats.get_tree_mat("bark"))
	trunk.commit(mesh)
	if not dead:
		var leaf := SurfaceTool.new()
		leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
		var layers: Array = [[1.9, 3.0, 3.2], [1.5, 2.6, 4.8], [1.0, 2.2, 6.3]]
		for ly in layers:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = ly[0]
			cone.height = ly[1]
			cone.radial_segments = 6
			cone.rings = 1
			leaf.append_from(cone, 0, Transform3D(Basis.IDENTITY, Vector3(0, ly[2], 0)))
		leaf.set_material(Mats.get_tree_mat("leaves"))
		leaf.commit(mesh)
	return mesh


func _spawn_multimesh(mesh: Mesh, xforms: Array, vis_end: float, is_tree: bool = false) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_end = vis_end
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_tree:
		mmi.add_to_group("tree_mmi")
	add_child(mmi)


func _build_forest() -> void:
	var pine_mesh := _make_tree_mesh(false)
	var dead_mesh := _make_tree_mesh(true)
	var pine_chunks: Dictionary = {}
	var dead_chunks: Dictionary = {}
	var tbody := StaticBody3D.new()
	tbody.name = "TreeBody"
	add_child(tbody)
	var placed := 0
	var tries := 0
	while placed < 700 and tries < 6000:
		tries += 1
		var x := rng.randf_range(-320.0, 320.0)
		var z := rng.randf_range(-320.0, 320.0)
		var r := sqrt(x * x + z * z)
		if r > 330.0:
			continue
		if absf(x) < 125.0 and absf(z) < 82.0:
			continue
		if _blocked(x, z, 4.0):
			continue
		var y := terrain_height(x, z)
		if y > 55.0:
			continue
		if absf(terrain_height(x + 3.0, z) - y) / 3.0 > 0.75 or absf(terrain_height(x, z + 3.0) - y) / 3.0 > 0.75:
			continue
		var sc := rng.randf_range(0.8, 1.5)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc, sc)), Vector3(x, y - 0.1, z))
		var ck := Vector2i(int(floor(x / 100.0)), int(floor(z / 100.0)))
		var is_dead := rng.randf() < 0.12
		var target: Dictionary = dead_chunks if is_dead else pine_chunks
		if not target.has(ck):
			target[ck] = []
		target[ck].append(xf)
		placed += 1
		if r < 200.0:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(0.55 * sc, 5.0, 0.55 * sc)
			cs.shape = sh
			cs.position = Vector3(x, y + 2.5, z)
			tbody.add_child(cs)
	for k in pine_chunks.keys():
		_spawn_multimesh(pine_mesh, pine_chunks[k], 200.0, true)
	for k in dead_chunks.keys():
		_spawn_multimesh(dead_mesh, dead_chunks[k], 200.0, true)


func _build_boundary() -> void:
	var body := StaticBody3D.new()
	body.name = "Boundary"
	var n := 28
	for i in range(n):
		var th := TAU * float(i) / float(n)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(TAU * BOUNDARY_RADIUS / float(n) + 4.0, 200.0, 2.0)
		cs.shape = sh
		cs.transform = Transform3D(Basis(Vector3.UP, -(th + PI * 0.5)), Vector3(cos(th) * BOUNDARY_RADIUS, 60.0, sin(th) * BOUNDARY_RADIUS))
		body.add_child(cs)
	add_child(body)
