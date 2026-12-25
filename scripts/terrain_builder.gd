class_name TerrainBuilder
## Builds ground meshes as plain data. Safe to run on worker threads.
##
## Two kinds of ground overlap:
##  * road chunks: the land you can walk on, STRIP metres each side, with
##    collision. Everything on it is placed with point(), so it sits exactly.
##  * rings: square grids around the wagon, each coarser and wider than the
##    last, reaching 38 km. These are the real USGS skyline.

const CHUNK := 200.0
## Nearly every bend on the trail is wider than this, so the strip rarely folds.
const STRIP := 170.0
const ROWS := 20
## Dense, flat-ish land near the road. Further out, grass comes from Meadow.
const NEAR := 53.0
const COLUMNS: Array[float] = [-174.0, -170.0, -156.0, -140.0, -123.0, -106.0, -89.0, -72.0, -57.0, -43.0, -32.0, -24.0, -17.0, -11.0, -7.0, -4.2, -2.4, -0.8,
	0.8, 2.4, 4.2, 7.0, 11.0, 17.0, 24.0, 32.0, 43.0, 57.0, 72.0, 89.0, 106.0, 123.0, 140.0, 156.0, 170.0, 174.0]
const RING_CELLS: Array[float] = [25.0, 75.0, 250.0, 800.0]
const RING_SIZE := 96
## Metres of road beyond which a ring point is untouched by the road.
const REACH := 285.0


static func chunk(index: int) -> Dictionary:
	var from := index * CHUNK
	var mid := Trail.at(from + CHUNK * 0.5)
	var ground_a := Biomes.color(from, "a")
	var ground_b := Biomes.color(from, "b")
	var dirt := ground_b.lerp(Color("8f6a48").srgb_to_linear(), 0.7)
	var sites := Sites.near(index)
	var levels := sites.map(func(site: Dictionary) -> float: return Trail.ground_at(site.s, site.d))
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for r in ROWS + 1:
		var s := from + r * CHUNK / ROWS
		var c := Trail.at(s)
		var t := Trail.direction(s)
		for d in COLUMNS:
			var x := c[0] + t.y * d
			var y := c[1] - t.x * d
			var a := absf(d)
			# The last column hangs down to hide the join with the ring below.
			var h := Trail.ground(x, y, c[2], d)
			var worn := 0.0
			for n in sites.size():  # places stand on a level patch of trodden earth
				var gap: float = Vector2(s - sites[n].s, d - sites[n].d).length() - sites[n].pad
				if gap < 40.0:
					h = lerpf(levels[n], h, smoothstep(20.0, 40.0, gap))
					worn = maxf(worn, 0.55 * (1.0 - smoothstep(-2.0, 12.0, gap)))
			verts.append(Vector3(x - mid[0], h - (12.0 if a > STRIP else 0.0), mid[1] - y))
			var col := ground_a.lerp(ground_b, Trail.patch(x, y)).lerp(dirt, worn)
			var road := 1.0 - smoothstep(2.4, 5.0, a)
			col = col.lerp(dirt, road)
			col.a = 1.0 - road
			colors.append(col)
	var index_data := PackedInt32Array()
	var faces := PackedVector3Array()
	var w := COLUMNS.size()
	for r in ROWS:
		for c in w - 1:
			var i := r * w + c
			for k: int in [i, i + 1, i + w, i + 1, i + w + 1, i + w]:
				index_data.append(k)
				faces.append(verts[k])
	var scatter := _scatter(index, verts, sites)
	return {"index": index, "x": mid[0], "y": mid[1], "verts": verts, "colors": colors,
		"indices": index_data, "faces": faces, "scatter": scatter, "packed": _pack_all(scatter), "sites": Sites.in_chunk(index)}


## The spot on a chunk's surface at (s, d), relative to the chunk. Reads the
## mesh itself, so it is exact, and cheap enough to call every frame.
static func point(verts: PackedVector3Array, index: int, s: float, d: float) -> Vector3:
	var v := clampf((s - index * CHUNK) / CHUNK * ROWS, 0.0, ROWS - 0.0001)
	var r := int(v)
	v -= r
	var w := COLUMNS.size()
	var c := clampi(COLUMNS.bsearch(d, false) - 1, 1, w - 3)
	var u := clampf((d - COLUMNS[c]) / (COLUMNS[c + 1] - COLUMNS[c]), 0.0, 1.0)
	var i := r * w + c
	if u + v < 1.0:  # the same two triangles the mesh is made of
		return verts[i] + (verts[i + 1] - verts[i]) * u + (verts[i + w] - verts[i]) * v
	var far := verts[i + w + 1]
	return far + (verts[i + w] - far) * (1.0 - u) + (verts[i + 1] - far) * (1.0 - v)


## Places plants, rocks and things to find. Seeded by chunk, so every visit
## (and later, every player) sees the same land.
static func _scatter(index: int, verts: PackedVector3Array, sites: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([1850, index])
	var out := {}
	var biome := Biomes.at((index + 0.5) * CHUNK)
	for kind: String in biome.scatter:
		var amount: int = biome.scatter[kind]
		_sow(out, rng, verts, index, sites, kind, amount, 3.0 if kind == "grass" else 7.0, NEAR)
		if kind != "grass":
			_sow(out, rng, verts, index, sites, kind, roundi(amount * 1.8), NEAR, STRIP - 3.0)
	for kind: String in biome.forage:
		_sow(out, rng, verts, index, sites, kind, biome.forage[kind], 8.0, STRIP - 20.0)
	# Beyond the roadside, the same woods as the distant hills: so many trees
	# to each 25 m square, but here they are solid.
	for kind: String in biome.woods:
		_sow(out, rng, verts, index, sites, kind, roundi(biome.woods[kind] * 74.0), NEAR, STRIP - 2.0)
	return out


static func _sow(out: Dictionary, rng: RandomNumberGenerator, verts: PackedVector3Array, index: int,
		sites: Array, kind: String, amount: int, from: float, to: float) -> void:
	if not out.has(kind):
		out[kind] = [] as Array[Transform3D]
	var grassy := kind == "grass"
	var mid := Trail.at((index + 0.5) * CHUNK)
	for i in amount:
		var s := (index + rng.randf()) * CHUNK
		var d := rng.randf_range(from, to) * (1.0 if rng.randf() < 0.5 else -1.0)
		var size := rng.randf_range(0.75, 1.3)
		var spin := rng.randf() * TAU
		var at := point(verts, index, s, d)
		if grassy and Trail.patch(mid[0] + at.x, mid[1] - at.z) < rng.randf() * 0.7:
			continue
		if sites.any(func(site: Dictionary) -> bool: return Vector2(s - site.s, d - site.d).length() < site.pad + (0.0 if grassy else 3.0)):
			continue
		at.y -= 0.05
		out[kind].append(Transform3D(Basis(Vector3.UP, spin).scaled(Vector3.ONE * size), at))


## Packs transforms the way MultiMesh stores them. Doing it here, off the main
## thread, is what lets the land stream past without a stutter.
static func pack(list: Array[Transform3D]) -> PackedFloat32Array:
	var buffer := PackedFloat32Array()
	buffer.resize(list.size() * 12)
	var k := 0
	for xf in list:
		for row in 3:
			buffer[k] = xf.basis.x[row]
			buffer[k + 1] = xf.basis.y[row]
			buffer[k + 2] = xf.basis.z[row]
			buffer[k + 3] = xf.origin[row]
			k += 4
	return buffer


static func _pack_all(scatter: Dictionary) -> Dictionary:
	var out := {}
	for kind: String in scatter:
		out[kind] = pack(scatter[kind])
	return out


## Grass and flowers for one patch of open land, for Meadow.
static func patch(verts: PackedVector3Array, index: int, s: float, d: float, size: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([roundi(s), roundi(d), "meadow"])
	var biome := Biomes.at(s)
	var sites := Sites.near(index)
	var out := {}
	var mid := Trail.at((index + 0.5) * CHUNK)
	var plants := {"grass": roundi(biome.scatter.grass / (CHUNK * 2.0 * NEAR) * size * size)}
	for kind: String in biome.flowers:  # flowers keep company
		if rng.randf() < 0.45:
			plants[kind] = roundi(biome.flowers[kind] * rng.randf_range(0.4, 1.6))
	for kind: String in plants:
		var list: Array[Transform3D] = []
		var middle := Vector2(rng.randf(), rng.randf()) * size
		for i in plants[kind]:
			var ps := s + rng.randf() * size
			var pd := d + rng.randf() * size
			if kind != "grass":
				ps = clampf(s + rng.randfn(middle.x, size * 0.16), index * CHUNK, (index + 1) * CHUNK)
				pd = d + rng.randfn(middle.y, size * 0.16)
			if absf(pd) < (NEAR if kind == "grass" else 5.0) or absf(pd) > STRIP - 1.0:
				continue
			if sites.any(func(site: Dictionary) -> bool: return Vector2(ps - site.s, pd - site.d).length() < site.pad):
				continue
			var at := point(verts, index, ps, pd) - Vector3(0, 0.05, 0)
			if kind == "grass" and Trail.patch(mid[0] + at.x, mid[1] - at.z) < rng.randf() * 0.7:
				continue
			list.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.75, 1.3)), at))
		if not list.is_empty():
			out[kind] = {"count": list.size(), "buffer": pack(list)}
	return out


## One ring of far terrain, centred on (cx, cy) and following the road near s.
static func ring(level: int, cx: float, cy: float, s: float) -> Dictionary:
	var cell := RING_CELLS[level]
	var n := RING_SIZE + 1
	var half := RING_SIZE / 2
	var dist := PackedFloat32Array()
	var road := PackedFloat32Array()
	dist.resize(n * n)
	dist.fill(INF)
	road.resize(n * n)
	if level < 2:
		_stamp_road(dist, road, cx, cy, s, cell, n, half)
	var a := Biomes.color(s, "a")
	var b := Biomes.color(s, "b")
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var woods: Dictionary = Biomes.at(s).woods if level == 0 else {}
	var trees := {}
	for kind: String in woods:
		trees[kind] = [] as Array[Transform3D]
	var sink := 0.0 if level == 0 else cell * 0.03
	for j in n:
		for i in n:
			var x := cx + (i - half) * cell
			var y := cy + (j - half) * cell
			var k := j * n + i
			var d := dist[k]
			var h := Trail.dem(x, y) if d > REACH else Trail.ground(x, y, road[k], d)
			if d > REACH and level < 2:
				h = Trail.ground(x, y, h, INF)
			var v := Vector3((i - half) * cell, h - sink, (half - j) * cell)
			if level < 2 and d < STRIP + 5.0:
				v.y -= 6.0  # tuck under the road chunk
			elif not woods.is_empty() and d > STRIP + 12.0:
				_plant(trees, woods, x, y, v)
			if i == 0 or j == 0 or i == n - 1 or j == n - 1:
				v.y -= cell * 0.25
			verts.append(v)
			colors.append(a.lerp(b, Trail.patch(x, y)))
	# Leave out the middle, which the next finer ring covers.
	var hole := 0.0
	if level > 0:
		hole = (half * 0.5 + 4.0) * RING_CELLS[level - 1]
	var indices := PackedInt32Array()
	for j in n - 1:
		for i in n - 1:
			if absf((i - half + 0.5) * cell) + cell * 0.5 < hole and absf((j - half + 0.5) * cell) + cell * 0.5 < hole:
				continue
			var k := j * n + i
			indices.append_array([k, k + n, k + 1, k + 1, k + n, k + n + 1])
	return {"level": level, "x": cx, "y": cy, "s": s, "verts": verts, "colors": colors,
		"indices": indices, "scatter": trees, "packed": _pack_all(trees)}


## Marks every grid point near the road with its distance and road height.
static func _stamp_road(dist: PackedFloat32Array, road: PackedFloat32Array, cx: float, cy: float,
		s: float, cell: float, n: int, half: int) -> void:
	var span := half * cell * 1.6
	var reach := ceili(REACH / cell)
	var p := maxf(s - span, 0.0)
	while p < minf(s + span, Trail.length):
		var c := Trail.at(p)
		var gi := roundi((c[0] - cx) / cell) + half
		var gj := roundi((c[1] - cy) / cell) + half
		for j in range(maxi(gj - reach, 0), mini(gj + reach + 1, n)):
			var dy := cy + (j - half) * cell - c[1]
			for i in range(maxi(gi - reach, 0), mini(gi + reach + 1, n)):
				var dx := cx + (i - half) * cell - c[0]
				var d := sqrt(dx * dx + dy * dy)
				if d < dist[j * n + i]:
					dist[j * n + i] = d
					road[j * n + i] = c[2]
		p += 20.0


static func _plant(trees: Dictionary, woods: Dictionary, x: float, y: float, at: Vector3) -> void:
	var roll := absi(hash([roundi(x), roundi(y)]))
	var chance := (roll % 1000) / 1000.0 / (0.35 + 1.3 * Trail.patch(x * 0.4, y * 0.4))
	for kind: String in woods:
		chance -= woods[kind]
		if chance < 0.0:
			var spin := (roll / 1000 % 628) / 100.0
			var size := 0.8 + (roll / 7000 % 100) / 140.0
			# Sunk a little: the tree stands on a corner of sloping ground.
			trees[kind].append(Transform3D(Basis(Vector3.UP, spin).scaled(Vector3.ONE * size), at - Vector3(0, 0.4, 0)))
			return
