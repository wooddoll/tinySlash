## 캐릭터 모델 하나. 애니메이션, 방향 돌리기, 맞았을 때 번쩍임, 무기 붙이기.
## 모델 경로는 "팩/이름":
##   "kaykit/Knight"          KayKit 캐릭터 (assets/kaykit/characters, CC0)
##   "quaternius/orc"         Quaternius 몬스터 (assets/quaternius/monsters, CC0)
##   "animals/wolf"           Quaternius 동물 (assets/quaternius/animals, CC0)
##   끝에 "*3"을 붙이면 작은 몸 셋을 한 칸에 모아 세웁니다 (떼: "animals/rat*3")
##   "qhero/ranger"           Quaternius 옷+기본 몸 (tools/bake_heroes.gd, assets/quaternius/heroes)
##   "dark/knight"            다크 판타지 (Fab Bento Pack을 tools/bake_dark.gd로 줄인 것, assets/dark)
##   "mini-characters/..."    Kenney 모델 (옛 캐릭터 이름은 ALIASES로 새 모델에 연결)
## 무기: Kenney는 "팩/이름" 하나를 오른팔에 붙입니다.
##   KayKit은 "+"로 이은 이름들: 모델 안에 든 장비(예: "2H_Sword")는 보이게 하고,
##   없으면 assets/kaykit/items/<이름>.gltf를 손에 쥐어 줍니다 (방패는 왼손)
extends Node3D

const Kenney = preload("res://scripts/kenney.gd")
const KAYKIT := "res://assets/kaykit/characters/%s.glb"
const KAYKIT_ITEM := "res://assets/kaykit/items/%s.gltf"
const QUATERNIUS := "res://assets/quaternius/monsters/%s.glb"
const ANIMALS := "res://assets/quaternius/animals/%s.glb"
const DARK := "res://assets/dark/%s/%s.scn"
## Quaternius 옷+기본 몸 캐릭터 (tools/bake_heroes.gd)
const QHERO := "res://assets/quaternius/heroes/%s/%s.scn"
## 떼의 몸들 자리 (칸 안, 월드 유닛)
## 나는 떼의 몸마다 더하는 높이 (월드 유닛). 같은 높이로 붙어 다니지 않게
const SWARM_LIFT := [0.14, -0.1, 0.24, 0.02, -0.14]
const SWARM_SPOTS := [Vector3(-0.2, 0, -0.12), Vector3(0.22, 0, -0.05), Vector3(0.0, 0, 0.22), Vector3(-0.15, 0, 0.2), Vector3(0.2, 0, 0.24)]
const LOOPING := ["idle", "walk", "sprint", "crouch", "hurt"]
const CHAR_LAYER := 2
## Kenney 모델 원래 키는 약 0.8 유닛. 1칸(1 유닛)에 맞게 키웁니다.
const BASE_SCALE := 1.6
## 다른 팩 모델은 이 키(유닛)에 맞춰 크기를 정합니다 (Kenney 0.8 x 1.6과 같음)
const TARGET_HEIGHT := 1.28
## 잰 키가 실제와 다른 모델(뼈대 바깥까지 잡히는 것)은 직접 적은 키를 씁니다
const RAW_HEIGHT := {
	"quaternius/blue_demon": 2.1,
	"animals/rat": 4.0,
	"dark/zombie": 1.81,
	"dark/skeleton": 1.8,
	"dark/ghost": 0.028,
	# 보스는 키 대신 너비로 크기를 맞춤 (대형 = 약 2칸 너비)
	"dark/bellwarden": 4.5,
	"dark/cantor": 2.4,
	"dark/regent": 4.8,
	"dark/burrwheel": 1.6,
	"dark/heron": 2.2,
	"dark/silkgrafter": 2.4,
	"dark/winterscion": 2.1,
	"dark/aurochs": 1.9,
}
## 옛 Kenney 캐릭터 이름 → 새 모델 (예전 시나리오 팩도 그대로 돌아가게)
const ALIASES := {
	"mini-characters/character-knight": "qhero/ranger",
	"mini-characters/character-female-a": "qhero/villager_f",
	"mini-characters/character-female-b": "qhero/cleric",
	"mini-characters/character-female-c": "qhero/rogue",
	"mini-characters/character-female-d": "qhero/villager_f",
	"mini-characters/character-female-e": "qhero/bard",
	"mini-characters/character-female-f": "qhero/villager_f",
	"mini-characters/character-male-a": "qhero/villager_m",
	"mini-characters/character-male-b": "qhero/barbarian",
	"mini-characters/character-male-c": "qhero/villager_m",
	"mini-characters/character-male-d": "qhero/rogue",
	"mini-characters/character-male-e": "qhero/monk",
	"mini-characters/character-male-f": "qhero/druid",
	"mini-characters/character-worker": "qhero/villager_m",
	"mini-characters/character-raider": "qhero/rogue",
	"mini-characters/character-zombie": "quaternius/zombie",
	"mini-dungeon/character-orc": "quaternius/orc",
	"mini-dungeon/character-human": "qhero/ranger",
	# 예전 KayKit 모험가 (저장 파일·시나리오 팩이 아직 가리킬 수 있음)
	"kaykit/Knight": "qhero/ranger",
	"kaykit/Barbarian": "qhero/barbarian",
	"kaykit/Mage": "qhero/cleric",
	"kaykit/Rogue": "qhero/rogue",
	"kaykit/Rogue_Hooded": "qhero/rogue",
	"kaykit/Skeleton_Warrior": "dark/skeleton",
	"kaykit/Skeleton_Minion": "dark/skeleton",
	"kaykit/Skeleton_Rogue": "dark/skeleton",
	"kaykit/Skeleton_Mage": "dark/skeleton",
}
## 엔진이 부르는 동작 이름 → 팩마다 다른 실제 이름 후보 (앞에서부터 있는 것)
## Quaternius 이름은 "CharacterArmature|Idle"처럼 뼈대 이름이 앞에 붙어 있어 끝부분으로 찾습니다
const ANIMS := {
	"idle": ["Idle", "Flying_Idle", "Rat_Idle"],
	# 체력 절반 이하일 때 서 있는 자세 (없는 모델은 보통 서 있기)
	"hurt": ["Idle", "Flying_Idle", "Rat_Idle"],
	"walk": ["Walking_A", "Walk", "Fast_Flying", "Flying_Idle", "Rat_Walk"],
	"sprint": ["Running_A", "Run", "Gallop", "Walk", "Fast_Flying", "Rat_Run"],
	"crouch": ["Lie_Idle", "Duck", "Idle_2_HeadLow", "Idle_Headlow", "Idle", "Flying_Idle", "Rat_Idle"],
	"die": ["Death_A", "Death", "Rat_Death"],
	"jump": ["Jump_Full_Short", "Jump", "Gallop_Jump", "Rat_Jump"],
	"hit": ["Hit_A", "HitReact", "HitRecieve", "Idle_HitReact_Left"],
	"attack-melee-right": ["1H_Melee_Attack_Chop", "Punch", "Bite_Front", "Headbutt", "Attack_Headbutt", "Attack", "Rat_Attack"],
	"holding-right-shoot": ["1H_Ranged_Shoot", "Punch", "Bite_Front", "Headbutt", "Attack_Kick", "Attack", "Rat_Attack"],
	"dodge": ["Dodge_Forward", "Roll", "Jump_Full_Short", "Jump", "Gallop_Jump", "Rat_Jump"],
	"cast": ["Spellcast_Shoot", "Spellcasting", "1H_Ranged_Shoot", "Punch", "Attack_Kick", "Attack"],
}
const ONCE := ["die", "hit", "jump", "attack-melee-right", "holding-right-shoot", "dodge", "cast"]

var model: Node3D
var anim: AnimationPlayer
var skeleton: Skeleton3D
## 높이 (월드 유닛). 이름표 위치에 씁니다.
var height := 1.25
var _base := "idle"
var _yaw := 0.0
var _flash_mat: StandardMaterial3D
var _weapon: Node3D
var _held := ""
## 공중에 떠 있는 높이 (비행 크리처). 0이면 바닥에 섬
var hover := 0.0
var _bob := 0.0
var _shadow: MeshInstance3D
## 엔진 동작 이름 → 이 모델의 실제 애니메이션 이름
var _names := {}
var _path := ""
## 떼처럼 몸이 여럿일 때 나머지 몸들의 애니메이션 (anim은 첫 몸)
var _extra_anims: Array[AnimationPlayer] = []
## 떼의 몸들 (하나뿐이면 비어 있음)
var _bodies: Array[Node3D] = []


## 벽이 가리면 그 벽을 반투명하게 (wall_fade.gd)
func _enter_tree() -> void:
	add_to_group("wall_fade_target")


func setup(path: String, size := 1.0, weapon := "") -> void:
	path = ALIASES.get(path, path)
	var copies := 1
	if path.contains("*"):
		copies = clampi(int(path.get_slice("*", 1)), 1, SWARM_SPOTS.size())
		path = path.get_slice("*", 0)
	_path = path
	var parts := path.split("/")
	var kenney := not parts[0] in ["kaykit", "quaternius", "animals", "dark", "qhero"]
	var scene: PackedScene = null
	match parts[0]:
		"kaykit": scene = load(KAYKIT % parts[1])
		"quaternius": scene = load(QUATERNIUS % parts[1])
		"animals": scene = load(ANIMALS % parts[1])
		"dark": scene = load(DARK % [parts[1], parts[1]])
		"qhero": scene = load(QHERO % [parts[1], parts[1]])
	if scene:
		model = scene.instantiate() as Node3D
	else:
		model = Kenney.instance(parts[1], parts[0])
	if copies > 1:
		# 떼: 빈 그릇 노드 아래에 몸 여럿. 크기는 그릇에, 자리는 아래에서 정함
		var holder := Node3D.new()
		holder.add_child(model)
		for i in copies - 1:
			holder.add_child(scene.instantiate() if scene else Kenney.instance(parts[1], parts[0]))
		model = holder
	add_child(model)
	# 맨 위에 있는 것을 먼저 (dark/zombie처럼 모델 안의 빈 플레이어 위에 동작을 덧붙인 경우)
	anim = model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim == null:
		anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	var gear: PackedStringArray = []
	if parts[0] == "kaykit" and skeleton:
		gear = _kaykit_gear(weapon)
	if kenney:
		var s := BASE_SCALE * size
		model.scale = Vector3.ONE * s
		height = 0.8 * s
	else:
		var raw: float = RAW_HEIGHT.get(path, 0.0)
		if raw <= 0.0:
			raw = maxf(_visible_aabb(model, Transform3D.IDENTITY).size.y, 0.01)
		height = TARGET_HEIGHT * size
		model.scale = Vector3.ONE * (height / raw)
	if copies > 1:
		var bodies := model.get_children()
		for i in bodies.size():
			var b := bodies[i] as Node3D
			_bodies.append(b)
			b.position = SWARM_SPOTS[i] / model.scale.x
			b.rotation.y = (i * 1.7) - 0.8
			if i > 0:
				var ap := b.find_child("AnimationPlayer", true, false) as AnimationPlayer
				if ap:
					ap.speed_scale = 0.85 + 0.12 * i
					_extra_anims.append(ap)
	# 렌더 층 2: 어두운 던전에서 캐릭터만 비추는 보조광(dungeon_view._set_mood)이 이 층만 비춤
	for m in _meshes(model):
		m.layers |= CHAR_LAYER
	if anim:
		_map_anims(gear)
		for a in LOOPING + ONCE:
			var real: String = _names.get(a, a)
			if anim.has_animation(real):
				anim.get_animation(real).loop_mode = Animation.LOOP_LINEAR if a in LOOPING else Animation.LOOP_NONE
		anim.animation_finished.connect(_on_finished)
	if kenney and weapon.contains("/") and skeleton:
		_attach_weapon(weapon)
	if skeleton and anim and _bodies.is_empty():
		_setup_plant()
	set_base("idle")


## 동작 이름 대응표. KayKit은 쥔 무기에 따라 양손·맨손 공격, 쇠뇌·주문 동작을 고릅니다
func _map_anims(gear: PackedStringArray) -> void:
	var list := anim.get_animation_list()
	var two := false
	var bow := false
	var magic := false
	for g in gear:
		var lg := g.to_lower()
		two = two or g.begins_with("2H_") or lg.contains("2handed") or lg.contains("staff")
		bow = bow or lg.contains("bow")
		magic = magic or lg.contains("staff") or lg.contains("wand") or lg.contains("spellbook")
	var extra := {}
	if anim.has_animation("Unarmed_Idle"):
		if gear.is_empty():
			extra["attack-melee-right"] = ["Unarmed_Melee_Attack_Punch_A"]
		elif two:
			extra["attack-melee-right"] = ["2H_Melee_Attack_Chop"]
		if magic:
			extra["holding-right-shoot"] = ["Spellcast_Shoot"]
		elif bow:
			extra["holding-right-shoot"] = ["2H_Ranged_Shoot" if two else "1H_Ranged_Shoot"]
	for key in ANIMS:
		var cands: Array = [key] + extra.get(key, []) + ANIMS[key]
		for c in cands:
			var found := _find_anim(list, c)
			if found != "":
				_names[key] = found
				break


static func _find_anim(list: PackedStringArray, n: String) -> String:
	for a in list:
		if a == n or a.ends_with("|" + n):
			return a
	return ""


## KayKit 손 장비: 원하는 것만 보이게 하고, 모델에 없는 것은 items 폴더에서 가져와 쥐어 줍니다
func _kaykit_gear(weapon: String) -> PackedStringArray:
	var want: PackedStringArray = []
	if weapon != "" and not weapon.contains("/"):
		want = weapon.split("+", false)
	var have := {}
	for ba in skeleton.find_children("*", "BoneAttachment3D", false, false):
		var b := ba as BoneAttachment3D
		if not b.bone_name.begins_with("handslot"):
			continue
		for mi in b.get_children():
			if mi is MeshInstance3D:
				mi.visible = want.has(String(mi.name))
				have[String(mi.name)] = true
	for w in want:
		if have.has(w):
			continue
		var res := load(KAYKIT_ITEM % w) as PackedScene
		if res == null:
			push_error("KayKit 장비 없음: " + w)
			continue
		var holder := BoneAttachment3D.new()
		holder.bone_name = "handslot.l" if w.to_lower().contains("shield") else "handslot.r"
		skeleton.add_child(holder)
		holder.add_child(res.instantiate())
	return want


## 보이는 메시만 합친 상자 (장비를 숨긴 뒤 키를 잽니다)
func _visible_aabb(n: Node, xf: Transform3D) -> AABB:
	var t := xf
	if n is Node3D:
		if not (n as Node3D).visible:
			return AABB()
		t = xf * (n as Node3D).transform
	var box := AABB()
	var has := false
	if n is MeshInstance3D:
		box = t * (n as MeshInstance3D).get_aabb()
		has = true
	for c in n.get_children():
		var b := _visible_aabb(c, t)
		if b.size != Vector3.ZERO:
			box = b if not has else box.merge(b)
			has = true
	return box


## 계속 반복할 기본 동작 (idle, walk, crouch)
func set_base(n: String) -> void:
	if _base == n and anim and anim.current_animation == n:
		return
	_held = ""
	_once = ""
	_base = n
	_play(n, 0.15)


## 한 번만 하고 기본 동작으로 돌아감 (공격 등). speed: 재생 빠르기 (몬스터 공격을 맞는 순간에 맞춤)
func play_once(n: String, speed := 1.0) -> void:
	if _held != "":
		return
	_once = n if anim and anim.has_animation(_names.get(n, n)) else ""
	_play(n, 0.06, speed)


static var _strike_cache := {}
## 자동으로 잰 닿는 순간이 화면과 어긋나는 동작: 모델 → {동작: 초} (프레임을 찍어 보고 맞춤)
const STRIKE_FIX := {
	"dark/skeleton": {"attack-melee-right": 0.29},  # 칼을 들어 올리는 게 가장 빠름, 내려치는 건 그 뒤
	"animals/wolf": {"attack-melee-right": 0.87},  # 가장 빠른 건 물고 나서 물러날 때
	"quaternius/orc": {"attack-melee-right": 0.46},
}

## 한 번 하는 동작(공격 등)에서 실제로 닿는 순간 (원래 빠르기로 몇 초째). 모르면 -1.
## 동작 트랙으로 뼈 위치를 직접 계산해, 몸 전체 움직임이 가장 빠른 때 바로 뒤를 닿는 순간으로 봄
func strike_time(n: String) -> float:
	var real: String = _names.get(n, n)
	if anim == null or skeleton == null or not anim.has_animation(real):
		return -1.0
	if STRIKE_FIX.has(_path) and STRIKE_FIX[_path].has(n):
		return STRIKE_FIX[_path][n]
	var A := anim.get_animation(real)
	var key := A.get_instance_id()
	if _strike_cache.has(key):
		return _strike_cache[key]
	var bones := skeleton.get_bone_count()
	var tracks := _tracks(A)
	var prev := PackedVector3Array()
	var best := 0.0
	var best_t := A.length * 0.4
	var steps := maxi(2, int(A.length * 60.0))
	for f in steps + 1:
		var t := A.length * f / steps
		var glob := _globals(A, tracks, t)
		var pts := PackedVector3Array()
		pts.resize(bones)
		for b in bones:
			pts[b] = glob[b].origin
		if f > 0:
			var e := 0.0
			for b in bones:
				e += (pts[b] - prev[b]).length()
			if e > best:
				best = e
				best_t = t
		prev = pts
	var hit := clampf(best_t + 0.03, 0.1, A.length)
	_strike_cache[key] = hit
	return hit


## 동작의 트랙: 뼈 번호 → {트랙 종류 → 트랙 번호}
func _tracks(A: Animation) -> Dictionary:
	var tracks := {}
	for i in A.get_track_count():
		var bi := skeleton.find_bone(str(A.track_get_path(i).get_subname(0)))
		if bi < 0:
			continue
		if not tracks.has(bi):
			tracks[bi] = {}
		tracks[bi][A.track_get_type(i)] = i
	return tracks


## 동작 A의 t초 자세에서 뼈 b의 부모 기준 변환 (트랙이 없으면 쉼 자세)
func _local(A: Animation, tracks: Dictionary, b: int, t: float) -> Transform3D:
	var rest := skeleton.get_bone_rest(b)
	var pos := rest.origin
	var rot := rest.basis.get_rotation_quaternion()
	var sc := rest.basis.get_scale()
	if tracks.has(b):
		var d: Dictionary = tracks[b]
		if d.has(Animation.TYPE_POSITION_3D):
			pos = A.position_track_interpolate(d[Animation.TYPE_POSITION_3D], t)
		if d.has(Animation.TYPE_ROTATION_3D):
			rot = A.rotation_track_interpolate(d[Animation.TYPE_ROTATION_3D], t)
		if d.has(Animation.TYPE_SCALE_3D):
			sc = A.scale_track_interpolate(d[Animation.TYPE_SCALE_3D], t)
	return Transform3D(Basis(rot).scaled(sc), pos)


## 동작 A의 t초 자세에서 뼈마다 뼈대 기준 변환 (애니메이션을 틀지 않고 트랙으로 직접 계산)
func _globals(A: Animation, tracks: Dictionary, t: float) -> Array[Transform3D]:
	var glob: Array[Transform3D] = []
	glob.resize(skeleton.get_bone_count())
	for b in glob.size():
		var local := _local(A, tracks, b, t)
		var par := skeleton.get_bone_parent(b)
		glob[b] = local if par < 0 else glob[par] * local
	return glob


# --- 발과 땅: 걷는 동작 빠르기를 실제 이동에 맞추고, 제자리 동작에서는 하체를 서 있는 자세로 고정 ---

## 발 뼈 이름 (Quaternius 동물은 다리 끝 IK 뼈가 발 자리)
const FOOT_RE := "(?i)(foot|shoe|paw|hoof|^ik.*leg)"
## 이 동작들은 제자리에서 할 때 하체를 고정 (발을 앞뒤로 구르는 빙판 걸음을 막음)
const PLANT := ["attack-melee-right", "holding-right-shoot", "cast", "hit"]
## 걷는 동작 빠르기 한계 (실제 속도 / 동작 속도)
const LOCO_MIN := 0.5
const LOCO_MAX := 3.0

static var _gait_cache := {}
var _once := ""
var _plant: FootPlant
var _last_pos := Vector3.INF
## 실제로 움직이는 빠르기 (월드 유닛/초, 부드럽게 거른 값)
var speed := 0.0


## 발 뼈들
func _find_feet() -> PackedInt32Array:
	var re := RegEx.create_from_string(FOOT_RE)
	var out := PackedInt32Array()
	for b in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(b)
		var l := n.to_lower()
		if re.search(n) and not l.contains("end") and not l.contains("pole") and not l.contains("leaf"):
			out.append(b)
	return out


## 뼈대 공간 → 이 노드 공간 (모델 크기 포함)
func _skel_to_self() -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = skeleton
	while n != null and n != self:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## 걷는 동작이 땅을 딛고 나아가는 빠르기 (이 노드 공간 유닛/초, 원래 재생 빠르기). 모르면 -1.
## 제자리 걷는 동작에서 딛은 발은 몸 아래를 뒤로 지나감: 발이 뒤로 가는 동안의 평균 빠르기 = 몸이 앞으로 가는 빠르기
func gait_speed(n: String) -> float:
	var real: String = _names.get(n, n)
	if anim == null or skeleton == null or not anim.has_animation(real):
		return -1.0
	var A := anim.get_animation(real)
	var key := "%s|%d" % [_path, A.get_instance_id()]
	if _gait_cache.has(key):
		return _gait_cache[key]
	var feet := _find_feet()
	var out := -1.0
	if feet.size() > 0 and A.length > 0.05:
		var tracks := _tracks(A)
		var to := _skel_to_self()
		var steps := maxi(8, int(A.length * 60.0))
		var dt := A.length / steps
		var path := []  # 발마다 위치들
		for f in feet:
			path.append(PackedVector3Array())
		for i in steps + 1:
			var g := _globals(A, tracks, dt * i)
			for k in feet.size():
				var arr: PackedVector3Array = path[k]
				arr.append(to * g[feet[k]].origin)
				path[k] = arr
		# 발마다: 뒤로(-Z, 몸은 +Z를 봄) 간 거리 합 / 뒤로 가는 데 쓴 시간
		var sum := 0.0
		var cnt := 0
		for arr in path:
			var back := 0.0
			var tb := 0.0
			for i in steps:
				var dz: float = (arr[i + 1] as Vector3).z - (arr[i] as Vector3).z
				if dz < 0.0:
					back -= dz
					tb += dt
			if tb > 0.0:
				sum += back / tb
				cnt += 1
		if cnt > 0:
			out = sum / cnt
			if out < 0.05:
				out = -1.0
	_gait_cache[key] = out
	return out


## 걷는 중이면 동작 빠르기를 실제 이동 빠르기에 맞춤 (발이 미끄러지지 않게). 아니면 1
func _loco_scale() -> float:
	if _held != "" or _once != "" or not _base in ["walk", "sprint"]:
		return 1.0
	var g := gait_speed(_base)
	if g <= 0.0:
		return 1.0
	return clampf(speed / g, LOCO_MIN, LOCO_MAX)


func _track_speed(delta: float) -> void:
	var p := global_position
	if _last_pos != Vector3.INF and delta > 0.0:
		var v := Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length() / delta
		speed = lerpf(speed, v, 1.0 - exp(-10.0 * delta))
	_last_pos = p
	if anim and _freeze_t <= 0.0:
		anim.speed_scale = _loco_scale()
	if _plant:
		var want := 1.0 if _once in PLANT and _held == "" and speed < 0.3 else 0.0
		_plant.weight = move_toward(_plant.weight, want, delta * 10.0)


## 두 발 달린 몸: 두 발의 공통 조상(골반)부터 발끝까지를 서 있는 자세(idle 첫 프레임)로 고정할 준비
func _setup_plant() -> void:
	var feet := _find_feet()
	var idle: String = _names.get("idle", "idle")
	if feet.size() != 2 or not anim.has_animation(idle):
		return
	var up := {}
	var b := feet[0]
	while b >= 0:
		up[b] = true
		b = skeleton.get_bone_parent(b)
	var hips := feet[1]
	while hips >= 0 and not up.has(hips):
		hips = skeleton.get_bone_parent(hips)
	if hips < 0:
		return
	var lower := {hips: true}
	for f in feet:
		var c := f
		while c != hips:
			lower[c] = true
			c = skeleton.get_bone_parent(c)
		# 발 아래 (발가락)
		var stack := [f]
		while not stack.is_empty():
			var x: int = stack.pop_back()
			lower[x] = true
			for ch in skeleton.get_bone_children(x):
				stack.append(ch)
	var A := anim.get_animation(idle)
	var tracks := _tracks(A)
	var fp := FootPlant.new()
	fp.hips = hips
	for x in lower:
		fp.pose[x] = _local(A, tracks, x, 0.0)
		if x != hips:
			fp.bones.append(x)
	for ch in skeleton.get_bone_children(hips):
		if not lower.has(ch):
			fp.upper.append(ch)
	skeleton.add_child(fp)
	_plant = fp


## 시체가 뼈대를 맡을 때 하체 고정을 끔
func stop_plant() -> void:
	if _plant:
		_plant.weight = 0.0
		_plant.active = false


## 하체 고정: 동작이 적용된 뒤 골반·다리를 서 있는 자세 쪽으로 섞음. 골반이 바뀐 만큼 윗몸(척추)을 되돌려
## 윗몸 동작은 그대로 두고 발만 땅에 붙임
class FootPlant extends SkeletonModifier3D:
	var hips := -1
	var bones: PackedInt32Array = []
	var upper: PackedInt32Array = []
	var pose := {}
	var weight := 0.0

	func _process_modification_with_delta(_delta: float) -> void:
		if weight <= 0.001:
			return
		var sk := get_skeleton()
		var h_old := sk.get_bone_pose(hips)
		var h_new := h_old.interpolate_with(pose[hips], weight)
		sk.set_bone_pose(hips, h_new)
		var fix := h_new.affine_inverse() * h_old
		for c in upper:
			sk.set_bone_pose(c, fix * sk.get_bone_pose(c))
		for b in bones:
			sk.set_bone_pose(b, sk.get_bone_pose(b).interpolate_with(pose[b], weight))


## 한 번 하고 마지막 자세로 멈춤 (쓰러짐)
func hold(n: String) -> void:
	if _held == n:
		return
	_held = n
	_base = ""
	_once = ""
	_play(n, 0.06)


## 공중에 띄움: 위아래로 살짝 흔들리고 바닥에 그림자를 둠. 쓰러지면(die) 바닥으로 떨어짐
func set_hover(h: float) -> void:
	hover = h
	_bob = randf() * TAU
	if h > 0.0 and _shadow == null:
		_shadow = MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.32
		disc.bottom_radius = 0.32
		disc.height = 0.01
		_shadow.mesh = disc
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0, 0, 0, 0.4)
		_shadow.material_override = mat
		_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shadow.position.y = 0.03
		add_child(_shadow)
	model.position.y = h


func face(dir: Vector3, instant := false) -> void:
	if Vector2(dir.x, dir.z).length() < 0.01:
		return
	_yaw = atan2(dir.x, dir.z)
	if instant:
		rotation.y = _yaw


## 몸 색을 곱해 바꿈 (같은 모델을 쓰는 몬스터 구별). 알파가 1보다 작으면 반투명하게 빛나는 유령
func tint(col: Color) -> void:
	if col == Color.WHITE or model == null:
		return
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for s in m.mesh.get_surface_count():
			var src := m.get_active_material(s)
			if src is BaseMaterial3D:
				var copy: BaseMaterial3D = src.duplicate()
				copy.albedo_color = copy.albedo_color * col
				if col.a < 1.0:
					# 반투명 색(유령류): 비쳐 보이고 그 색으로 은은하게 빛남
					copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					copy.emission_enabled = true
					copy.emission = Color(col.r, col.g, col.b)
					copy.emission_energy_multiplier = 0.8
				m.set_surface_override_material(s, copy)


## 맞았을 때 붉게 번쩍임
func flash(color := Color(1, 0.15, 0.1)) -> void:
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for m in _meshes(model):
			m.material_overlay = _flash_mat
	_flash_mat.albedo_color = Color(color, 0.7)
	var tw := create_tween()
	tw.tween_property(_flash_mat, "albedo_color:a", 0.0, 0.25)


## 맞는 순간 경직: 동작을 t초 멈추고 몸을 잘게 떪 (shake: 떨림 폭). 때린 쪽은 shake 0으로 멈추기만
func freeze(t: float, shake := 0.0) -> void:
	if anim == null:
		return
	_freeze_t = maxf(_freeze_t, t)
	_shake = maxf(_shake, shake)
	anim.speed_scale = 0.0
	for ap in _extra_anims:
		ap.speed_scale = 0.0


var _freeze_t := 0.0
var _shake := 0.0


func _process(delta: float) -> void:
	if _freeze_t > 0.0:
		_freeze_t -= delta
		if _shake > 0.0:
			model.position.x = randf_range(-_shake, _shake)
			model.position.z = randf_range(-_shake, _shake)
		if _freeze_t <= 0.0:
			_shake = 0.0
			model.position.x = 0.0
			model.position.z = 0.0
			anim.speed_scale = _loco_scale()
			for i in _extra_anims.size():
				_extra_anims[i].speed_scale = 0.85 + 0.12 * (i + 1)
	rotation.y = lerp_angle(rotation.y, _yaw, 1.0 - exp(-14.0 * delta))
	_track_speed(delta)
	if _shadow:
		_bob += delta * 2.6
		var target := 0.0 if _held == "die" else hover + sin(_bob) * 0.08
		model.position.y = lerpf(model.position.y, target, 1.0 - exp(-8.0 * delta))
		_shadow.visible = model.position.y > 0.05
		# 나는 떼: 몸마다 다른 높이에서 따로 출렁임. 쓰러지면 모두 바닥으로
		for i in _bodies.size():
			var lift: float = 0.0 if _held == "die" else SWARM_LIFT[i] + sin(_bob * 1.4 + i * 2.1) * 0.07
			var by := lerpf(_bodies[i].position.y, lift / model.scale.x, 1.0 - exp(-8.0 * delta))
			_bodies[i].position.y = by
		var k := clampf(1.0 - model.position.y * 0.25, 0.6, 1.0)
		_shadow.scale = Vector3(k, 1, k)
	if _weapon:
		# 위치는 손을 따라가고, 방향은 몸 기준으로 날이 위·앞을 향하게 고정
		var b := model.global_basis
		_weapon.global_basis = b * Basis(Vector3.RIGHT, deg_to_rad(35.0))


func _play(n: String, blend: float, speed := 1.0) -> void:
	var real: String = _names.get(n, n)
	if anim and anim.has_animation(real):
		anim.play(real, blend, speed)
		for ap in _extra_anims:
			ap.play(real, blend, speed)


func _on_finished(_n: StringName) -> void:
	_once = ""
	if _base != "":
		_play(_base, 0.15)


## 오른팔 뼈에 무기 모델을 붙입니다 (Mini Dungeon / Mini Characters의 weapon-*.glb)
func _attach_weapon(path: String) -> void:
	var parts := path.split("/")
	var holder := BoneAttachment3D.new()
	holder.bone_name = "arm-right"
	skeleton.add_child(holder)
	var w := Kenney.instance(parts[1], parts[0])
	# 뼈 공간: 어깨가 원점이고 손은 아래쪽 바깥
	w.position = Vector3(-0.1, -0.15, 0.04)
	holder.add_child(w)
	_weapon = w


func _meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out
