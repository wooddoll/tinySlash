## 던전 위의 실시간 액션 전투 화면 (docs/rules.md 10장).
## ActionCombat(규칙)을 돌리고, 크리처 모델·HP 바·피해 숫자·공격 예고·투사체를 그립니다.
## 플레이어 입력(키보드·게임패드)도 여기서 읽습니다. 던전 탐험(dungeon_view)이 만들어 씁니다.
extends Node3D

const CharacterModel = preload("res://scripts/character_model.gd")
const Sfx = preload("res://scripts/sfx.gd")
## 카메라가 함께 담으려는 적의 거리 (유닛)
const CAMERA_FRAME_RANGE := 9.0

signal message(text: String)
## 파티원 HP·자원이 바뀜
signal party_changed
## 깨어 있는 적이 모두 쓰러짐 (xp: 나눌 XP)
signal fight_over(xp: int)
## 파티가 모두 쓰러짐
signal defeated

var ac: ActionCombat
var dungeon: Dungeon
var player: ActionCombat.Actor
## 입력 방향을 카메라 회전에 맞추기 위한 참조
var camera_rig: Node3D
## 멈춤 (창이 떠 있을 때)
var paused := false
## Actor → {"model", "bar", "fill"}
var views := {}
## 투사체 id → 노드
var shot_views := {}
## 보스 기술 예고 (Actor → 바닥 표시 노드)
var telegraphs := {}
## Spiritual Weapon id → 노드
var spirit_views := {}
var _was_fighting := false
var _sync_in := 0.0
var _lost := false


func setup(d: Dungeon, blocked: Dictionary) -> void:
	dungeon = d
	ac = ActionCombat.new(d)
	ac.blocked = blocked
	ac.event.connect(_on_event)


## 시체 물리용: 칸의 바닥 높이, 벽이면 INF
func _ground(cell: Vector2i) -> float:
	return dungeon.get_height(cell) if dungeon.is_walkable(cell) else INF


func _cell_pos(p: Vector2) -> Vector3:
	return Vector3(p.x, dungeon.get_height(Vector2i(floori(p.x), floori(p.y))), p.y)


## 파티원 추가. model이 있으면 그 모델을 쓰고(탐험자 몸), 없으면 새로 만듦
func add_member(c: Creature, cell: Vector2i, brain: String, model: CharacterModel = null) -> ActionCombat.Actor:
	var a := ac.add(c, Vector2(cell.x + 0.5, cell.y + 0.5), brain)
	if brain == "player":
		player = a
	if model == null:
		model = _new_model(c.stats)
		model.position = _cell_pos(a.pos)
	_attach(a, model, false)
	return a


## 몬스터 추가. stats를 주면 그것(시나리오 전용 몬스터), 아니면 카탈로그에서
func add_foe(id: String, cell: Vector2i, room: int, stats: CreatureStats = null) -> Node3D:
	var c := Creature.new(stats if stats else Catalog.monster(id), 1)
	var a := ac.add(c, Vector2(cell.x + 0.5, cell.y + 0.5), "monster", room)
	a.facing = Vector2.from_angle(randf() * TAU)
	var m := _new_model(c.stats)
	m.position = _cell_pos(a.pos)
	m.face(Vector3(a.facing.x, 0, a.facing.y), true)
	_attach(a, m, true)
	return m


func _new_model(s: CreatureStats) -> CharacterModel:
	var m := CharacterModel.new()
	add_child(m)
	m.setup(s.model, s.sprite_scale, s.weapon_model)
	m.tint(s.tint)
	if s.has_feature("flying"):
		m.set_hover(0.9)
	return m


## 몬스터 공격 동작의 닿는 순간이 이보다 이르면 동작을 느리게 틀어 이 시간에 맞춤 (보고 피할 틈)
const TELL := 0.6
const ATK_SPEED_MIN := 0.4
const ATK_SPEED_MAX := 1.3


## 이 크리처가 지금 무기로 공격할 때 트는 동작
static func attack_anim(a: ActionCombat.Actor) -> String:
	if a.weapon and Spells.DMG.has(a.weapon.id):
		return "cast"
	return "holding-right-shoot" if a.weapon and ActionCombat.is_ranged(a.weapon) else "attack-melee-right"


func _attach(a: ActionCombat.Actor, m: CharacterModel, enemy: bool) -> void:
	var v := {"model": m}
	# 몬스터: 공격 동작이 닿는 순간 = 실제로 맞는 순간 (준비 시간과 동작 빠르기를 함께 맞춤)
	if enemy:
		Corpse.warm(m, a.c)
		var s := m.strike_time(attack_anim(a))
		if s > 0.0:
			var k := clampf(s / TELL, ATK_SPEED_MIN, ATK_SPEED_MAX)
			v.atk_speed = k
			# 느리게 틀어도 너무 이르면 (활 쏘기 등) 동작을 늦게 시작해 맞는 순간은 그대로 맞춤
			a.windup = maxf(s / k, TELL)
			v.atk_delay = a.windup - s / k
	# HP 바 (머리 위, 늘 카메라를 봄)
	var bar := Node3D.new()
	bar.position.y = m.height + m.hover + 0.25
	m.add_child(bar)
	var bg := _quad(Vector2(0.8, 0.09), Color(0, 0, 0, 0.6))
	bar.add_child(bg)
	var fill := _quad(Vector2(0.78, 0.07), Color(0.85, 0.15, 0.12) if enemy else Color(0.25, 0.8, 0.3))
	fill.position.z = 0.001
	bar.add_child(fill)
	bar.visible = not enemy
	v.bar = bar
	v.fill = fill
	views[a] = v


func _quad(size: Vector2, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.no_depth_test = true
	mat.render_priority = 1
	mat.albedo_color = col
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# =====================================================================
# 매 프레임
# =====================================================================

func _physics_process(delta: float) -> void:
	if ac == null or paused or _lost:
		return
	_read_input()
	ac.tick(delta)
	for a in views:
		_sync_view(a, delta)
	_sync_shots()
	_sync_spirits(delta)
	_frame_camera()
	var fighting := ac.fighting()
	if _was_fighting and not fighting:
		ac.revive_party()
		var xp := ac.xp_pool
		ac.xp_pool = 0
		fight_over.emit(xp)
	_was_fighting = fighting
	_sync_in -= delta
	if _sync_in <= 0.0:
		_sync_in = 0.25
		party_changed.emit()
	if ac.party_down() and not _lost:
		_lost = true
		defeated.emit()


## 싸울 때 카메라: 가까운 깨어난 적 쪽으로 조금 비켜 보고, 조금 넓게 (공격 예고 고리가 화면 밖에 있지 않게)
func _frame_camera() -> void:
	if camera_rig == null or player == null or not ("look_offset" in camera_rig):
		return
	var sum := Vector2.ZERO
	var n := 0
	var far := 0.0
	for b in ac.actors:
		if b.brain == "monster" and b.awake and b.alive() and b.pos.distance_to(player.pos) < CAMERA_FRAME_RANGE:
			sum += b.pos
			n += 1
			far = maxf(far, b.pos.distance_to(player.pos))
	if n == 0:
		camera_rig.look_offset = Vector3.ZERO
		camera_rig.zoom_bonus = 0.0
		return
	var off := ((sum / n - player.pos) * 0.4).limit_length(2.5)
	camera_rig.look_offset = Vector3(off.x, 0, off.y)
	camera_rig.zoom_bonus = clampf(far * 0.35, 1.0, 3.0)


func _read_input() -> void:
	if player == null:
		return
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if camera_rig:
		v = v.rotated(-camera_rig.global_rotation.y)
	player.move = v
	if Input.is_action_just_pressed("dodge"):
		player.want_dodge = true
	if Input.is_action_pressed("attack"):
		player.want_attack = true  # 누르고 있으면 계속 휘두름
	if Input.is_action_just_pressed("skill"):
		var why := ac.use_skill(player)
		if why != "":
			message.emit(why)
	if Input.is_action_just_pressed("skill2"):
		var why2 := ac.use_skill2(player)
		if why2 != "":
			message.emit(why2)
	if Input.is_action_just_pressed("potion"):
		var why := ac.use_potion(player)
		if why != "":
			message.emit(why)
		else:
			message.emit("물약을 마셨어요 (남은 %d)" % player.c.resources.get("potion", 0))


func _sync_view(a: ActionCombat.Actor, delta: float) -> void:
	var v: Dictionary = views[a]
	var m: CharacterModel = v.model
	# 죽은 몸은 연출(밀려 넘어짐, 시체)이 위치를 맡음
	if a != player and a.state != "dead":
		var target := _cell_pos(a.pos)
		m.position.x = a.pos.x
		m.position.z = a.pos.y
		m.position.y = lerpf(m.position.y, target.y, 1.0 - exp(-14.0 * delta))
	if a.state in ["down", "dead"]:
		(v.bar as Node3D).visible = false
		return
	m.face(Vector3(a.facing.x, 0, a.facing.y))
	var moving := a.state == "idle" and a.move.length() > 0.1
	if a.state == "idle" or a.state == "stun":
		# 체력 절반 이하로 서 있으면 다친 자세 (모델에 없으면 보통 서 있기)
		m.set_base(("walk" if a.move.length() < 0.5 else "sprint") if moving else ("hurt" if a.c.hp * 2 <= a.c.stats.max_hp else "idle"))
	var ratio := clampf(float(a.c.hp) / a.c.stats.max_hp, 0.0, 1.0)
	var fill: MeshInstance3D = v.fill
	fill.scale.x = maxf(ratio, 0.001)
	fill.position.x = -0.39 * (1.0 - ratio)
	if a.c.team != 0:
		(v.bar as Node3D).visible = a.awake and ratio < 1.0


func _sync_shots() -> void:
	var live := {}
	for s in ac.shots:
		live[s.id] = true
		if not shot_views.has(s.id):
			shot_views[s.id] = _shot_node(s)
		var n: Node3D = shot_views[s.id]
		n.position = _cell_pos(s.pos) + Vector3(0, 0.75, 0)
	for id in shot_views.keys():
		if not live.has(id):
			(shot_views[id] as Node3D).queue_free()
			shot_views.erase(id)


func _shot_node(s: Dictionary) -> Node3D:
	var w: WeaponData = s.weapon
	var col: Color = {"fire": Color(1, 0.5, 0.1), "cold": Color(0.5, 0.8, 1), "force": Color(0.8, 0.5, 1),
		"radiant": Color(1, 0.95, 0.6), "necrotic": Color(0.4, 0.9, 0.4), "lightning": Color(0.6, 0.7, 1)}.get(
			w.damage_type, Color(0.9, 0.85, 0.7))
	var mi := MeshInstance3D.new()
	var sph := SphereMesh.new()
	var magic := Spells.DMG.has(w.id)
	sph.radius = 0.14 if magic else 0.06
	sph.height = sph.radius * 2.0
	mi.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mi.material_override = mat
	if magic:
		var light := OmniLight3D.new()
		light.light_color = col
		light.omni_range = 2.5
		light.light_energy = 1.5
		mi.add_child(light)
	add_child(mi)
	return mi


# =====================================================================
# 이벤트 → 연출
# =====================================================================

func _on_event(ev: Dictionary) -> void:
	var a: ActionCombat.Actor = ev.get("actor")
	var m: CharacterModel = views[a].model if a != null and views.has(a) else null
	match ev.type:
		"swing":
			if m:
				var k: float = views[a].get("atk_speed", 1.0)
				var wait: float = views[a].get("atk_delay", 0.0)
				if wait > 0.01:
					get_tree().create_timer(wait).timeout.connect(func() -> void:
						if is_instance_valid(m) and a.state == "windup":
							m.play_once(attack_anim(a), k))
				else:
					m.play_once(attack_anim(a), k)
			if not ev.ranged:
				Sfx.play(self, "swing", -4.0)
			if a.brain == "monster":
				_reveal(a)
		"ability":
			if m:
				m.play_once(ev.skill.get("anim", "cast"))
				_popup(m, ev.skill.name + "!", Color(1, 0.6, 0.2), 1.2)
			_reveal(a)
			_clear_telegraph(a)
			telegraphs[a] = _telegraph(ev)
			Sfx.play(self, "cast")
		"area":
			var n := _area_node(ev.shape, Color(ev.color, 0.55))
			add_child(n)
			n.position = _cell_pos(ev.center) + Vector3(0, 0.07, 0)
			n.rotation.y = -(ev.dir as Vector2).angle()
			var tw := n.create_tween()
			tw.tween_property(n.material_override, "albedo_color:a", 0.0, 0.5)
			tw.tween_callback(n.queue_free)
			if m:
				m.play_once("cast")
			Sfx.play(self, "cast")
		"spirit_swing":
			if spirit_views.has(ev.id):
				var sv: Node3D = spirit_views[ev.id]
				var tw := sv.create_tween()
				tw.tween_property(sv, "rotation:z", -1.6, 0.12)
				tw.tween_property(sv, "rotation:z", 0.0, 0.25)
		"dash":
			if m:
				m.play_once("dodge")
			Sfx.play(self, "swing")
		"ability_hit":
			_clear_telegraph(a)
			_blast(ev)
			Sfx.play(self, "crit")
			if camera_rig and camera_rig.has_method("shake") and player and player.pos.distance_to(ev.center) < 7.0:
				camera_rig.shake(0.2)
		"dodge":
			if m:
				m.play_once("dodge")
			Sfx.play(self, "step")
		"shot":
			Sfx.play(self, "shoot" if not Spells.DMG.has(ev.weapon.id) else "cast")
		"slash":
			_slash(a, ev)
		"hit":
			var t: ActionCombat.Actor = ev.target
			var tm: CharacterModel = views[t].model if views.has(t) else null
			var ours: bool = a != null and a.c.team == 0 and t.c.team != 0
			if a != null and t.pos.distance_to(a.pos) > 0.01:
				_hit_dir[t] = (t.pos - a.pos).normalized()
			if tm:
				# 파티가 때리면 흰 번쩍임 + 몸이 움찔(크기), 맞으면 붉은 번쩍임
				tm.flash(Color(1, 1, 1) if ours else Color(1, 0.15, 0.1))
				if ev.damage > 0:
					_punch(tm, 1.18 if ev.crit else 1.1)
					# 경직: 맞은 몸은 잠깐 멈춰 떨고, 때린 몸도 같이 멈칫 (근접만, 둘만 멈추고 세상은 그대로)
					var stop := HITSTOP_CRIT if ev.crit else HITSTOP
					tm.freeze(stop, 0.035 if ev.crit else 0.022)
					if m and not ev.get("ranged", false) and a.pos.distance_to(t.pos) < 3.0:
						m.freeze(stop * 0.8)
					_spark(tm.global_position + Vector3(0, 0.7, 0), Color(1, 0.85, 0.3) if ev.crit else Color(1, 0.95, 0.8), 0.9 if ev.crit else 0.6)
				if t.state == "stun":
					tm.play_once("hit")
				_popup(tm, str(ev.damage) + ("!" if ev.crit else ""),
					Color(1, 0.85, 0.2) if ev.crit else (Color(0.75, 0.75, 0.75) if ev.blocked else
						(Color(1, 0.35, 0.3) if t.c.team == 0 else Color(1, 1, 1))), 1.4 if ev.crit else 1.0)
			_hit_sound(t, ev)
			if ev.damage > 0 and not ev.blocked:
				_groan(t, ev.crit or t.c.hp <= 0)
			if camera_rig and camera_rig.has_method("shake"):
				if t == player and ev.damage > 0:
					camera_rig.shake(0.25)
				elif ev.crit and a == player:
					camera_rig.shake(0.12)
			if t.c.team != 0:
				_reveal(t)
		"text":
			if m:
				_popup(m, ev.text, Color(0.7, 0.9, 1.0), 0.8)
		"heal":
			if m:
				_popup(m, "+%d" % ev.amount, Color(0.4, 1, 0.5), 1.0)
				if a.state == "idle":
					m.set_base("idle")
			Sfx.play(self, "heal")
		"skill":
			if m and ev.text != "":
				_popup(m, ev.text, Color(1, 0.9, 0.5), 0.9)
		"down":
			if m:
				m.hold("die")
			message.emit("%s 쓰러짐!" % a.c.display_name)
		"death":
			_clear_telegraph(a)
			var kd: Vector2 = _hit_dir.get(a, Vector2.ZERO)
			if m and a.c.team != 0:
				# 몬스터는 종류에 맞는 시체를 남김 (corpse.gd). 모델은 시체가 맡고 이 화면의 관리에서 뺌
				(views[a].bar as Node3D).visible = false
				views.erase(a)
				Corpse.make(self, m, a.c, kd, _ground)
				match Corpse.kind_of(a.c):
					"bones": Sfx.play(self, "bone")
					"scrap": Sfx.play(self, "plate")
			elif m:
				m.hold("die")
				# 마지막 일격 방향으로 몸이 밀려 넘어짐
				if kd != Vector2.ZERO:
					var kt := create_tween()
					kt.tween_property(m, "position", m.position + Vector3(kd.x, 0, kd.y) * DEATH_SLIDE, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
			if a.c.team != 0 and not ac.fighting():
				_finish_slowmo()
			Sfx.play(self, "death")
		"wake":
			_reveal(a)
			if m:
				m.set_base("idle")


## 마지막 적이 쓰러지면 잠깐 느리게 (실제 시간 FINISH_TIME초 동안 FINISH_SCALE배)
const FINISH_SCALE := 0.3
const FINISH_TIME := 0.45
const DEATH_SLIDE := 0.55
var _hit_dir := {}


func _finish_slowmo() -> void:
	Engine.time_scale = FINISH_SCALE
	get_tree().create_timer(FINISH_TIME, true, false, true).timeout.connect(func() -> void: Engine.time_scale = 1.0)
	if camera_rig and camera_rig.has_method("shake"):
		camera_rig.shake(0.18)


## 근접으로 휘두른 자리에 칼길: 앞쪽 부채꼴 초승달이 번쩍 빛나고 사라짐 (파티 흰빛, 적 붉은빛)
const SLASH_HALF := 1.25  # 반각 (라디안, 약 72도 = 근접 부채꼴)
static var _slash_mesh: ArrayMesh = null


func _slash(a: ActionCombat.Actor, ev: Dictionary) -> void:
	if not views.has(a):
		return
	if _slash_mesh == null:
		_slash_mesh = _make_slash_mesh()
	var mi := MeshInstance3D.new()
	mi.mesh = _slash_mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = false
	var ours := a.c.team == 0
	mat.albedo_color = (Color(1, 0.97, 0.85) if ours else Color(1, 0.45, 0.35)) * (1.25 if ev.heavy else 1.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var m: CharacterModel = views[a].model
	mi.global_position = _cell_pos(a.pos) + Vector3(0, m.height * 0.55, 0)
	mi.rotation.y = -a.facing.angle()
	# 휘두르는 쪽으로 살짝 기울임 (평평하면 위에서 보는 카메라에 잘 안 보임)
	mi.rotation.z = 0.25
	var r: float = maxf(0.8, float(ev.reach))
	mi.scale = Vector3(r, 1, r)
	var tw := mi.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.16).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(mi, "scale", Vector3(r * 1.08, 1, r * 1.08), 0.16)
	tw.tween_callback(mi.queue_free)


## 반지름 1짜리 가는 초승달 (0.8~1.0 띠, 바깥 가장자리 조금 안쪽이 가장 밝고, 양 끝으로 갈수록 옅어지고 가늘어짐)
static func _make_slash_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 20
	for i in n:
		var a0 := lerpf(-SLASH_HALF, SLASH_HALF, float(i) / n)
		var a1 := lerpf(-SLASH_HALF, SLASH_HALF, float(i + 1) / n)
		var e0 := sin(PI * float(i) / n)
		var e1 := sin(PI * float(i + 1) / n)
		var d0 := Vector3(cos(a0), 0, -sin(a0))
		var d1 := Vector3(cos(a1), 0, -sin(a1))
		# 안쪽 (투명) → 가운데 (밝음) → 바깥 (투명): 두 띠
		var rows := [[1.0 - 0.2 * e0, 1.0 - 0.2 * e1, 0.0], [0.96, 0.96, 0.8], [1.0, 1.0, 0.0]]
		for b in 2:
			var ra: Array = rows[b]
			var rb: Array = rows[b + 1]
			var q := [
				[d0 * ra[0], Color(1, 1, 1, ra[2] * e0)],
				[d0 * rb[0], Color(1, 1, 1, rb[2] * e0)],
				[d1 * rb[1], Color(1, 1, 1, rb[2] * e1)],
				[d1 * ra[1], Color(1, 1, 1, ra[2] * e1)],
			]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(q[k][1])
				st.add_vertex(q[k][0])
	return st.commit()


## 장면에서 빠질 때 시간 배율을 되돌림 (예전 히트스톱이 남긴 느린 시간 방지)
func _exit_tree() -> void:
	Engine.time_scale = 1.0


## 맞은 몸이 순간 커졌다 돌아옴
const HITSTOP := 0.07
const HITSTOP_CRIT := 0.12


## 맞은 몸에 따라 소리를 겹침: 살(베임 + 둔탁), 뼈(딱딱), 쇠(철판). 막히면 쇳소리 또는 둔한 소리
func _hit_sound(t: ActionCombat.Actor, ev: Dictionary) -> void:
	var body := body_of(t.c)
	if ev.blocked or ev.damage <= 0:
		Sfx.play(self, "clang" if body != "flesh" or t.c.ac() >= 16 else "miss")
		return
	match body:
		"metal":
			Sfx.play(self, "plate")
		"bone":
			Sfx.play(self, "bone")
		_:
			Sfx.play(self, "flesh")
	Sfx.play(self, "crit" if ev.crit else "thud", -2.0 if body == "flesh" else -6.0)


## 신음 소리 폴더 (CC0 팩을 tools/fetch_voices.sh로 받아 둠. 없으면 소리 없이 넘어감)
const GROAN_PC := "res://assets/oga/hurt"
const GROAN_MONSTER := "res://assets/oga/monster"
## 한 몸이 너무 자주 신음하지 않게 (초)
const GROAN_GAP := 0.7
var _groan_at := {}


## 맞으면 신음: 사람(파티·사람형)은 사람 소리, 나머지는 몬스터 소리. 큰 피해·쓰러짐이면 늘, 아니면 가끔
func _groan(t: ActionCombat.Actor, big: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_groan_at.get(t, -10.0)) < GROAN_GAP:
		return
	if not big and randf() > 0.6:
		return
	_groan_at[t] = now
	var human: bool = t.c.stats.is_pc or t.c.stats.creature_type == "humanoid"
	# 몸집이 작으면 높게, 크면 낮게
	var pitch := 1.0 + (Rules.Size.MEDIUM - t.c.stats.size) * 0.12
	Sfx.play_dir(self, GROAN_PC if human else GROAN_MONSTER, -3.0, 0.08, clampf(pitch, 0.7, 1.3))


## 맞는 소리 재질: 구조물(갑옷 등) = 쇠, 해골 = 뼈, 나머지 = 살
static func body_of(c: Creature) -> String:
	if c.stats.creature_type == "construct":
		return "metal"
	if c.stats.id.begins_with("skeleton") or c.stats.model == "dark/skeleton":
		return "bone"
	return "flesh"


func _punch(m: Node3D, amount: float) -> void:
	var base := Vector3.ONE * (m.get_meta("base_scale", m.scale.x) as float)
	if not m.has_meta("base_scale"):
		m.set_meta("base_scale", m.scale.x)
	var tw := m.create_tween()
	tw.tween_property(m, "scale", base * amount, 0.04)
	tw.tween_property(m, "scale", base, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 맞은 자리에 번쩍이는 불꽃 (납작한 별 두 장이 커지며 사라짐)
func _spark(p: Vector3, col: Color, size: float) -> void:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	for i in 2:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(size, size * 0.18)
		q.mesh = qm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.no_depth_test = true
		mat.albedo_color = col
		q.material_override = mat
		q.rotation.z = randf() * PI + i * PI / 2.0
		n.add_child(q)
	n.scale = Vector3.ONE * 0.3
	var tw := n.create_tween()
	tw.set_parallel(true)
	tw.tween_property(n, "scale", Vector3.ONE * 1.2, 0.16)
	for q in n.get_children():
		tw.tween_property((q as MeshInstance3D).material_override, "albedo_color:a", 0.0, 0.18)
	tw.chain().tween_callback(n.queue_free)


## 깨어난 몬스터는 안개와 상관없이 보이게
func _reveal(a: ActionCombat.Actor) -> void:
	if views.has(a):
		(views[a].model as Node3D).visible = true


func _popup(m: Node3D, text: String, col: Color, size: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = int(56 * size)
	l.pixel_size = 0.006
	l.outline_size = 12
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 3
	add_child(l)
	l.global_position = m.global_position + Vector3(randf_range(-0.2, 0.2), 1.6, 0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 0.8, 0.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


## 파티원 크리처를 HeroState에서 다시 만듦 (휴식, 레벨업, 물약 사기 뒤). 위치와 모델은 그대로
## 빌려 쓴 모델(탐험자 몸)에서 HP 바 등을 떼고 이 화면의 관리에서 뺌 (전투가 끝나 화면을 지우기 전에)
func release_model(a: ActionCombat.Actor) -> void:
	if not views.has(a):
		return
	var v: Dictionary = views[a]
	for k in ["bar"]:
		if v.has(k) and is_instance_valid(v[k]):
			(v[k] as Node).queue_free()
	views.erase(a)


func refresh_member(a: ActionCombat.Actor, c: Creature) -> void:
	a.c = c
	a.weapon = ActionCombat.primary_weapon(c)
	if c.hp > 0 and a.state == "down":
		a.state = "idle"
		(views[a].model as CharacterModel).set_base("idle")


# =====================================================================
# 보스 기술 예고 (바닥의 범위: 바깥 테두리 + 예고 시간 동안 차오르는 안쪽)
# =====================================================================

## 기술 범위 모양의 평평한 메시 (원은 반지름, 부채꼴은 +X 쪽 길이·각도)
func _area_mesh(sk: Dictionary) -> ArrayMesh:
	var pts := PackedVector3Array()
	var cone: bool = sk.shape == "cone"
	var half := acos(float(sk.cos)) if cone else PI
	var r: float = sk.length if cone else sk.radius
	var n := 32
	for i in n:
		var a0 := -half + 2.0 * half * i / n
		var a1 := -half + 2.0 * half * (i + 1) / n
		pts.append(Vector3.ZERO)
		pts.append(Vector3(cos(a1) * r, 0, sin(a1) * r))
		pts.append(Vector3(cos(a0) * r, 0, sin(a0) * r))
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am


func _area_node(sk: Dictionary, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _area_mesh(sk)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _telegraph(ev: Dictionary) -> Node3D:
	var sk: Dictionary = ev.skill
	var root := Node3D.new()
	add_child(root)
	var c: Vector2 = ev.center
	root.position = _cell_pos(c) + Vector3(0, 0.05, 0)
	var dir: Vector2 = ev.dir
	root.rotation.y = -dir.angle()
	root.add_child(_area_node(sk, Color(1, 0.45, 0.1, 0.22)))
	var fill := _area_node(sk, Color(1, 0.2, 0.05, 0.4))
	fill.position.y = 0.01
	fill.scale = Vector3(0.02, 1, 0.02)
	root.add_child(fill)
	var tw := root.create_tween()
	tw.tween_property(fill, "scale", Vector3.ONE, float(ev.windup))
	return root


func _clear_telegraph(a: ActionCombat.Actor) -> void:
	if telegraphs.has(a):
		(telegraphs[a] as Node3D).queue_free()
		telegraphs.erase(a)


## 기술이 터짐: 범위가 밝게 번쩍이고 사라짐
func _blast(ev: Dictionary) -> void:
	var sk: Dictionary = ev.skill
	var n := _area_node(sk, Color(1, 0.85, 0.5, 0.6))
	add_child(n)
	var c: Vector2 = ev.center
	n.position = _cell_pos(c) + Vector3(0, 0.07, 0)
	var dir: Vector2 = ev.dir
	n.rotation.y = -dir.angle()
	var mat := n.material_override as StandardMaterial3D
	var tw := n.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(n.queue_free)


# =====================================================================
# Spiritual Weapon: 떠다니며 빛나는 금빛 칼
# =====================================================================

func _sync_spirits(delta: float) -> void:
	var live := {}
	for sp in ac.spirits:
		live[sp.id] = true
		if not spirit_views.has(sp.id):
			spirit_views[sp.id] = _spirit_node()
		var n: Node3D = spirit_views[sp.id]
		var want := _cell_pos(sp.pos) + Vector3(0, 1.1 + sin(Time.get_ticks_msec() * 0.004) * 0.1, 0)
		n.position = n.position.lerp(want, 1.0 - exp(-18.0 * delta)) if n.position != Vector3.ZERO else want
		n.rotation.y += delta * 1.5
	for id in spirit_views.keys():
		if not live.has(id):
			(spirit_views[id] as Node3D).queue_free()
			spirit_views.erase(id)


func _spirit_node() -> Node3D:
	var root := Node3D.new()
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 1.0, 0.03)
	blade.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 0.9, 0.5, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1, 0.85, 0.4)
	blade.material_override = mat
	root.add_child(blade)
	var guard := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.38, 0.07, 0.07)
	guard.mesh = gm
	guard.material_override = mat
	guard.position.y = -0.42
	root.add_child(guard)
	var light := OmniLight3D.new()
	light.light_color = Color(1, 0.85, 0.5)
	light.omni_range = 2.5
	light.light_energy = 1.2
	root.add_child(light)
	add_child(root)
	return root
