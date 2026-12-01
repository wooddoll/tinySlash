## 쓰러진 몬스터의 시체. 종류에 따라 다르게 남고, 한동안 있다가 서서히 사라짐
##  - 뼈(해골): 뼈마디별 조각으로 쪼개져 흩어짐
##  - 쇠(갑옷 등 구조물), 나무(식물): 덩어리로 쪼개져 무너짐
##  - 살(사람형, 짐승, 괴물): 래그돌. 뼈대에 물리 몸통을 이어 붙여 맞은 방향으로 쓰러지고, 피 웅덩이
##  - 실체 없음(섀도, 스펙터): 흐려지며 떠올라 사라짐 (시체 없음)
##  - 떼: 쓰러지는 동작 그대로 누워 있음
## 물리는 Godot 내장 물리(RigidBody3D, 관절)를 씀. 몸통은 늘이지 않은(스케일 없는) 월드 공간에 따로 두고
## 매 물리 프레임 뼈대 자세를 몸통에서 읽어 오므로, 모델 크기나 뼈대 축척과 상관없이 동작함
class_name Corpse
extends Node3D

const CharacterModel = preload("res://scripts/character_model.gd")

## 시체가 남아 있는 시간 (초), 사라지는 데 걸리는 시간
const LINGER := 20.0
const FADE := 2.0
## 물리를 돌리는 시간. 그 뒤로는 굳힘 (계산 아낌)
const SETTLE := 3.5
## 시체 전용 충돌 층: 바닥 층, 몸통 층. 몸통은 바닥과만 부딪힘 (서로 겹쳐 시작해도 튀지 않게)
const FLOOR := 1 << 9
const LAYER := 1 << 10

var _bodies: Array[RigidBody3D] = []
var _drive: Array = []  # [뼈 번호, 몸통, 오프셋] (래그돌)
var _sk: Skeleton3D
var _sk_inv := Transform3D.IDENTITY
var _fades: Array[GeometryInstance3D] = []
var _age := 0.0
var _settled := false
var _model: Node3D
var _ground := Callable()
## 둘레 몇 칸까지 바닥·벽을 세우나
const REACH := 2


## 크리처 종류 → 시체 방식
static func kind_of(c: Creature) -> String:
	var s := c.stats
	if s.has_feature("incorporeal") or s.id in ["shadow", "specter"]:
		return "fade"
	if s.model.contains("*"):
		return "lie"
	if s.id.begins_with("skeleton") or s.model == "dark/skeleton":
		return "bones"
	if s.creature_type == "construct":
		return "scrap"
	if s.creature_type == "plant":
		return "splinter"
	return "ragdoll"


## 모델 m을 시체로 바꿈. push = 맞은 방향 (XZ, 길이 1 이하). 시체 노드를 parent에 붙여 돌려줌.
## ground(칸: Vector2i) -> 그 칸 바닥 높이, 벽이면 INF. 주면 둘레 칸마다 바닥·벽을 세움 (없으면 평평한 바닥)
static func make(parent: Node3D, m: CharacterModel, c: Creature, push: Vector2, ground := Callable()) -> Corpse:
	var k := kind_of(c)
	var cp := Corpse.new()
	cp.name = "Corpse"
	parent.add_child(cp)
	cp._model = m
	cp._ground = ground
	var dir := Vector3(push.x, 0, push.y)
	match k:
		"bones" when m.skeleton:
			cp._shatter(m, dir, k, 2.0, 2.0)
		"scrap" when m.skeleton:
			cp._shatter(m, dir, k, 1.2, 1.0)
		"splinter" when m.skeleton:
			cp._shatter(m, dir, k, 1.0, 1.2)
		"ragdoll" when m.skeleton:
			if not cp._ragdoll(m, dir, c):
				m.hold("die")
				cp._fade_model(m)
		"fade":
			cp._dissolve(m)
		_:
			m.hold("die")
			cp._fade_model(m)
	return cp


func _physics_process(delta: float) -> void:
	_age += delta
	if not _settled:
		for d in _drive:
			var b: int = d[0]
			var w: Transform3D = (d[1] as RigidBody3D).global_transform * (d[2] as Transform3D)
			_sk.set_bone_global_pose(b, _sk_inv * w)
		if _age >= SETTLE:
			_settled = true
			for body in _bodies:
				body.freeze = true
	if _age >= LINGER:
		set_physics_process(false)
		var tw := create_tween()
		tw.set_parallel(true)
		for g in _fades:
			if is_instance_valid(g):
				tw.tween_property(g, "transparency", 1.0, FADE)
		tw.chain().tween_callback(_gone)


## 다 사라짐: 원래 모델도 치움
func _gone() -> void:
	if is_instance_valid(_model):
		_model.queue_free()
	queue_free()


## 원래 모델의 메시를 사라질 목록에 넣음
func _fade_model(m: Node3D) -> void:
	for g in m.find_children("*", "GeometryInstance3D", true, false):
		if (g as Node3D).is_visible_in_tree():
			_fades.append(g)


## 바닥: ground가 있으면 둘레 칸마다 (바닥 칸 = 윗면이 그 높이인 상자, 벽 칸 = 높은 상자), 없으면 높이 y의 무한 평면
func _floor(y: float) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = FLOOR
	sb.collision_mask = 0
	add_child(sb)
	if not _ground.is_valid():
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		sb.add_child(cs)
		sb.global_position = Vector3(0, y, 0)
		return
	var p := _model.global_position
	var c0 := Vector2i(floori(p.x), floori(p.z))
	for dy in range(-REACH, REACH + 1):
		for dx in range(-REACH, REACH + 1):
			var cell := c0 + Vector2i(dx, dy)
			var h: float = _ground.call(cell)
			var wall := is_inf(h)
			var top := y + 3.0 if wall else h
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(1, 4, 1)
			cs.shape = box
			cs.position = Vector3(cell.x + 0.5, top - 2.0, cell.y + 0.5)
			sb.add_child(cs)


func _body(xf: Transform3D, size: Vector3) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.collision_layer = LAYER
	rb.collision_mask = FLOOR
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size.max(Vector3.ONE * 0.04)
	cs.shape = box
	rb.add_child(cs)
	var vol := box.size.x * box.size.y * box.size.z
	rb.mass = clampf(vol * 80.0, 0.3, 5.0)
	rb.linear_damp = 0.4
	rb.angular_damp = 1.5
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.15
	rb.physics_material_override = pm
	add_child(rb)
	rb.global_transform = xf
	_bodies.append(rb)
	return rb


# =====================================================================
# 메시를 뼈마디별로 나눔 (모델 종류마다 한 번만 계산해 두고 다시 씀)
# =====================================================================

## 모델 경로|방식 → 미리 계산한 조각/몸통 정보
static var _cache := {}
## 메시 → 면마다 정점별 가장 크게 묶인 바인드 번호
static var _dom := {}


## 몬스터가 나타날 때 미리 계산해 둠 (쓰러지는 순간 끊기지 않게)
static func warm(m: CharacterModel, c: Creature) -> void:
	if m == null or m.skeleton == null:
		return
	var k := kind_of(c)
	match k:
		"bones", "scrap", "splinter":
			_shatter_data(m, k)
		"ragdoll":
			_rag_data(m)


## 방식별 쪼갬 정도: [최대 조각 수, 이보다 작은 조각은 합침(전체 비율)]
const SPLIT := {"bones": [18, 0.012], "scrap": [9, 0.03], "splinter": [8, 0.03], "ragdoll": [14, 0.02]}


## 모델 안의 보이는 메시들 (순서가 늘 같음)
static func _meshes(m: CharacterModel) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for mi in m.model.find_children("*", "MeshInstance3D", true, false):
		var mm := mi as MeshInstance3D
		if mm.mesh != null and mm.visible:
			out.append(mm)
	return out


static func _bind_bone(sk: Skeleton3D, skin: Skin, i: int) -> int:
	var b := skin.get_bind_bone(i)
	return b if b >= 0 else sk.find_bone(skin.get_bind_name(i))


## 면 si의 정점마다 가장 크게 묶인 바인드 번호 (붙지 않은 메시면 빈 배열)
static func _dominant(mm: MeshInstance3D, si: int) -> PackedInt32Array:
	var key := "%d:%d" % [mm.mesh.get_instance_id(), si]
	if _dom.has(key):
		return _dom[key]
	var out := PackedInt32Array()
	if mm.skin != null:
		var arr := mm.mesh.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if arr[Mesh.ARRAY_BONES] != null and v.size() > 0:
			var bi: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var bw: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var per := bi.size() / v.size()
			out.resize(v.size())
			for i in v.size():
				var best := bi[i * per]
				var bwv := bw[i * per]
				for j in range(1, per):
					if bw[i * per + j] > bwv:
						bwv = bw[i * per + j]
						best = bi[i * per + j]
				out[i] = best
	_dom[key] = out
	return out


## 정점 수가 적은 뼈를 가장 가까운 윗뼈로 합쳐 덩어리를 max_n개 이하로 (전체의 min_frac 미만도 합침).
## 돌려주는 것: 뼈 → 합쳐진 대표 뼈
static func _merge(sk: Skeleton3D, counts: Dictionary, max_n: int, min_frac: float) -> Dictionary:
	var total := 0
	for b in counts:
		total += counts[b]
	var remap := {}
	for b in counts:
		remap[b] = b
	var live := counts.duplicate()
	var stuck := {}
	while true:
		var small := -1
		var sc := 1 << 30
		for b in live:
			if stuck.has(b):
				continue
			if live[b] < sc:
				sc = live[b]
				small = b
		if small < 0 or (live.size() <= max_n and sc >= total * min_frac):
			break
		var up := sk.get_bone_parent(small)
		while up >= 0 and not live.has(up):
			up = sk.get_bone_parent(up)
		if up < 0:
			stuck[small] = true
			continue
		live[up] += live[small]
		live.erase(small)
		for b in remap:
			if remap[b] == small:
				remap[b] = up
	return remap


## 뼈마다 붙은 정점 수 (모든 메시 합)
static func _counts(m: CharacterModel) -> Dictionary:
	var sk := m.skeleton
	var counts := {}
	for mm in _meshes(m):
		if mm.skin == null:
			continue
		var bones := []
		for i in mm.skin.get_bind_count():
			bones.append(_bind_bone(sk, mm.skin, i))
		for si in mm.mesh.get_surface_count():
			for d in _dominant(mm, si):
				var b: int = bones[d]
				counts[b] = counts.get(b, 0) + 1
	return counts


## 쪼갤 조각들: [{subs: [{mi: 메시 순번, bind: 기준 바인드(-1 = 붙지 않은 메시 통째), mesh, surfs: [원래 면 번호], aabb}]}]
## 조각의 메시는 원래 메시 공간 그대로. 놓을 때 '메시 전역 변환 × 기준 뼈 자세 × 기준 바인드'를 씌우면 제자리
static func _shatter_data(m: CharacterModel, kind: String) -> Array:
	var key := m._path + "|" + kind
	if _cache.has(key):
		return _cache[key]
	var sk := m.skeleton
	var split: Array = SPLIT[kind]
	var remap := _merge(sk, _counts(m), split[0], split[1])
	var pieces := {}  # 조각 열쇠 → {메시 순번 → {면 → 삼각형 정점 번호들}}
	var meshes := _meshes(m)
	for mi in meshes.size():
		var mm := meshes[mi]
		if mm.skin == null:
			pieces["m%d" % mi] = {mi: {}}
			continue
		var bones := []
		for i in mm.skin.get_bind_count():
			bones.append(_bind_bone(sk, mm.skin, i))
		for si in mm.mesh.get_surface_count():
			if mm.mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var dom := _dominant(mm, si)
			if dom.is_empty():
				continue
			var idx: PackedInt32Array = mm.mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
			var n := idx.size() if idx.size() > 0 else dom.size()
			var lut := {}
			for d in mm.skin.get_bind_count():
				var b: int = bones[d]
				lut[d] = remap.get(b, b)
			var lists := {}
			for t in range(0, n - 2, 3):
				var i0 := idx[t] if idx.size() > 0 else t
				var k: int = lut[dom[i0]]
				var l: PackedInt32Array = lists.get(k, PackedInt32Array())
				if idx.size() > 0:
					l.append(idx[t])
					l.append(idx[t + 1])
					l.append(idx[t + 2])
				else:
					l.append(t)
					l.append(t + 1)
					l.append(t + 2)
				lists[k] = l
			for k in lists:
				if not pieces.has(k):
					pieces[k] = {}
				if not pieces[k].has(mi):
					pieces[k][mi] = {}
				pieces[k][mi][si] = lists[k]
	var out := []
	for k in pieces:
		var subs := []
		for mi in pieces[k]:
			var mm := meshes[mi]
			if mm.skin == null:
				subs.append({"mi": mi, "bind": -1, "mesh": mm.mesh, "surfs": range(mm.mesh.get_surface_count()), "aabb": mm.mesh.get_aabb()})
				continue
			# 기준 바인드 = 이 조각에서 정점이 가장 많이 묶인 바인드
			var votes := {}
			var mesh := ArrayMesh.new()
			var surfs := []
			var aabb := AABB()
			var first := true
			for si in pieces[k][mi]:
				var tri: PackedInt32Array = pieces[k][mi][si]
				var arr := mm.mesh.surface_get_arrays(si)
				var dom := _dominant(mm, si)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var nr: Variant = arr[Mesh.ARRAY_NORMAL]
				var uv: Variant = arr[Mesh.ARRAY_TEX_UV]
				# 쓰는 정점만 모아 번호를 새로 매김
				var map := PackedInt32Array()
				map.resize(v.size())
				map.fill(-1)
				var v2 := PackedVector3Array()
				var n2 := PackedVector3Array()
				var u2 := PackedVector2Array()
				var i2 := PackedInt32Array()
				i2.resize(tri.size())
				for j in tri.size():
					var o := tri[j]
					if map[o] < 0:
						map[o] = v2.size()
						v2.append(v[o])
						if nr != null:
							n2.append((nr as PackedVector3Array)[o])
						if uv != null:
							u2.append((uv as PackedVector2Array)[o])
						votes[dom[o]] = votes.get(dom[o], 0) + 1
						if first:
							aabb = AABB(v[o], Vector3.ZERO)
							first = false
						else:
							aabb = aabb.expand(v[o])
					i2[j] = map[o]
				var a2 := []
				a2.resize(Mesh.ARRAY_MAX)
				a2[Mesh.ARRAY_VERTEX] = v2
				if nr != null:
					a2[Mesh.ARRAY_NORMAL] = n2
				if uv != null:
					a2[Mesh.ARRAY_TEX_UV] = u2
				a2[Mesh.ARRAY_INDEX] = i2
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
				surfs.append(si)
			var bind := -1
			var bv := -1
			for d in votes:
				if votes[d] > bv:
					bv = votes[d]
					bind = d
			subs.append({"mi": mi, "bind": bind, "mesh": mesh, "surfs": surfs, "aabb": aabb})
		out.append({"subs": subs})
	_cache[key] = out
	return out


# =====================================================================
# 쪼개져 흩어짐 (뼈, 쇠, 나무)
# =====================================================================

func _shatter(m: CharacterModel, dir: Vector3, kind: String, burst: float, lift: float) -> void:
	var data := _shatter_data(m, kind)
	var sk := m.skeleton
	var meshes := _meshes(m)
	var layers := meshes[0].layers if meshes.size() > 0 else 1
	_floor(m.global_position.y)
	var origin := m.global_position
	for piece in data:
		# 조각마다 메시를 제자리에 놓을 변환과 월드 테두리
		var placed := []
		var box := AABB()
		var first := true
		for sub in piece.subs:
			var mm := meshes[sub.mi]
			var xf := mm.global_transform
			if sub.bind >= 0:
				xf = mm.global_transform * sk.get_bone_global_pose(maxi(_bind_bone(sk, mm.skin, sub.bind), 0)) * mm.skin.get_bind_pose(sub.bind)
			var wb: AABB = xf * (sub.aabb as AABB)
			box = wb if first else box.merge(wb)
			first = false
			placed.append([sub, xf, mm])
		var c := box.get_center()
		var rb := _body(Transform3D(Basis.IDENTITY, c), box.size * 0.8)
		var inv := rb.global_transform.affine_inverse()
		for p in placed:
			var sub: Dictionary = p[0]
			var mm: MeshInstance3D = p[2]
			var mi := MeshInstance3D.new()
			mi.mesh = sub.mesh
			mi.layers = layers
			var surfs: Array = sub.surfs
			for k in surfs.size():
				mi.set_surface_override_material(k, mm.get_active_material(surfs[k]))
			rb.add_child(mi)
			mi.transform = inv * (p[1] as Transform3D)
			_fades.append(mi)
		# 맞은 방향으로 튀고, 몸 가운데서 바깥으로 조금, 위로 살짝, 제멋대로 돎
		var out := Vector3(c.x - origin.x, 0, c.z - origin.z)
		rb.linear_velocity = dir * burst * randf_range(0.5, 1.0) + out.normalized() * randf_range(0.2, 0.8) \
			+ Vector3.UP * lift * randf_range(0.3, 1.0)
		rb.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 7.0
	m.visible = false


# =====================================================================
# 래그돌 (살)
# =====================================================================

## 래그돌 몸통들: [{bone: 대표 뼈, aabb: 그 뼈의 쉼 자세 좌표에서 붙은 정점들의 테두리}] (뼈 번호 순)
static func _rag_data(m: CharacterModel) -> Array:
	var key := m._path + "|ragdoll"
	if _cache.has(key):
		return _cache[key]
	var sk := m.skeleton
	var split: Array = SPLIT["ragdoll"]
	var remap := _merge(sk, _counts(m), split[0], split[1])
	var rest_inv := {}
	var boxes := {}
	for mm in _meshes(m):
		if mm.skin == null:
			continue
		var to_rep := []  # 바인드 → [대표 뼈, 메시 정점을 대표 뼈의 쉼 자세 좌표로 옮기는 변환]
		for i in mm.skin.get_bind_count():
			var b := _bind_bone(sk, mm.skin, i)
			var r: int = remap.get(b, b)
			if not rest_inv.has(r):
				rest_inv[r] = sk.get_bone_global_rest(maxi(r, 0)).affine_inverse()
			to_rep.append([r, (rest_inv[r] as Transform3D) * sk.get_bone_global_rest(maxi(b, 0)) * mm.skin.get_bind_pose(i)])
		for si in mm.mesh.get_surface_count():
			var dom := _dominant(mm, si)
			if dom.is_empty():
				continue
			var v: PackedVector3Array = mm.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			for i in range(0, v.size(), 3):
				var e: Array = to_rep[dom[i]]
				var q: Vector3 = (e[1] as Transform3D) * v[i]
				var r: int = e[0]
				boxes[r] = AABB(q, Vector3.ZERO) if not boxes.has(r) else (boxes[r] as AABB).expand(q)
	var out := []
	var keys := boxes.keys()
	keys.sort()
	for r in keys:
		out.append({"bone": r, "aabb": boxes[r]})
	_cache[key] = out
	return out


func _ragdoll(m: CharacterModel, dir: Vector3, c: Creature) -> bool:
	var sk := m.skeleton
	var data := _rag_data(m)
	if data.size() < 2:
		return false
	# 동작을 멈추고 지금 자세에서 시작
	if m.anim:
		m.anim.pause()
	m.set_process(false)
	m.stop_plant()
	_sk = sk
	_sk_inv = sk.global_transform.affine_inverse()
	_floor(m.global_position.y)
	var body_of := {}
	for g in data:
		var b: int = g.bone
		var bw := sk.global_transform * sk.get_bone_global_pose(b)
		var basis := bw.basis.orthonormalized()
		var sc := bw.basis.get_scale().abs()
		var ab: AABB = g.aabb
		var rb := _body(Transform3D(basis, bw * ab.get_center()), ab.size * sc * 0.8)
		body_of[b] = rb
		_drive.append([b, rb, rb.global_transform.affine_inverse() * bw])
	# 관절: 대표 뼈마다 가장 가까운 윗 대표 뼈의 몸통과 이음 (자기 뼈 뿌리 자리에서)
	for g in data:
		var b: int = g.bone
		var up := sk.get_bone_parent(b)
		while up >= 0 and not body_of.has(up):
			up = sk.get_bone_parent(up)
		if up < 0:
			continue
		var j := ConeTwistJoint3D.new()
		add_child(j)
		var pivot := (sk.global_transform * sk.get_bone_global_pose(b)).origin
		var axis := ((body_of[b] as RigidBody3D).global_position - pivot)
		if axis.length() < 0.001:
			axis = Vector3.UP
		j.global_transform = Transform3D(_basis_x(axis.normalized()), pivot)
		j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(55))
		j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(25))
		j.node_a = j.get_path_to(body_of[up])
		j.node_b = j.get_path_to(body_of[b])
	# 맞은 방향으로 밀어 넘어뜨림: 위쪽 몸통일수록 세게
	var base_y := m.global_position.y
	var top := maxf(m.height, 0.3)
	for b in body_of:
		var rb: RigidBody3D = body_of[b]
		var h := clampf((rb.global_position.y - base_y) / top, 0.0, 1.0)
		rb.linear_velocity = dir * (0.6 + 2.2 * h) + Vector3.UP * 0.4
	_blood(m, dir, c)
	_fade_model(m)
	return true


## x축을 a로 맞춘 기저
static func _basis_x(a: Vector3) -> Basis:
	var up := Vector3.UP if absf(a.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	var z := a.cross(up).normalized()
	var y := z.cross(a).normalized()
	return Basis(a, y, z)


func _blood(m: CharacterModel, dir: Vector3, c: Creature) -> void:
	var col := Color(0.35, 0.02, 0.02, 0.85)
	if c.stats.creature_type == "undead":
		col = Color(0.12, 0.14, 0.05, 0.85)
	elif c.stats.creature_type == "monstrosity":
		col = Color(0.15, 0.22, 0.05, 0.85)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.orientation = PlaneMesh.FACE_Y
	mi.mesh = q
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mat.roughness = 0.15
	mat.metallic_specular = 0.8
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.6, Color(1, 1, 1, 0.9))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	mat.albedo_texture = tex
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var size := maxf(m.height, 0.5) * 0.9
	mi.global_position = m.global_position + dir * m.height * 0.45 + Vector3.UP * 0.012
	mi.rotation.y = randf() * TAU
	mi.scale = Vector3.ONE * 0.05
	var tw := mi.create_tween()
	tw.tween_interval(0.5)
	tw.tween_property(mi, "scale", Vector3(size, 1, size * randf_range(0.7, 1.0)), 2.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_fades.append(mi)


# =====================================================================
# 흐려지며 사라짐 (실체 없음)
# =====================================================================

func _dissolve(m: CharacterModel) -> void:
	m.hold("die")
	var tw := m.create_tween()
	tw.set_parallel(true)
	tw.tween_property(m, "position:y", m.position.y + 0.6, 1.2).set_ease(Tween.EASE_IN)
	for g in m.find_children("*", "GeometryInstance3D", true, false):
		tw.tween_property(g, "transparency", 1.0, 1.2)
	tw.chain().tween_callback(_gone)
	set_physics_process(false)
