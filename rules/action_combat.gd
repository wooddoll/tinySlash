## 실시간 액션 전투 (docs/rules.md 10장). 던전 위를 자유롭게 움직이는 크리처들의 공격·구르기·투사체·AI.
## 화면과 떨어져 있어 테스트에서 tick(delta)만으로 돌릴 수 있습니다. 수치는 D&D 그대로:
## 공격이 닿으면 d20 + 공격 보너스 vs AC를 굴려 맞으면 무기 피해, 못 넘기면 절반(막음), 20은 치명타.
class_name ActionCombat
extends RefCounted

const STR := Rules.Ability.STR
const DEX := Rules.Ability.DEX
const CON := Rules.Ability.CON
const WIS := Rules.Ability.WIS

## 이벤트: {"type": "swing"|"hit"|"dodge"|"shot"|"down"|"death"|"heal"|"wake"|"text", ...}
signal event(ev: Dictionary)

const RADIUS := 0.3
## D&D 속도(칸/라운드)를 초당 유닛으로: 6칸 → 4.5
const PC_SPEED := 0.75
const MONSTER_SPEED := 0.52
## 공격 시간 (초): 휘두르기 전 준비, 휘두른 뒤 회복. 몬스터는 준비가 길어 보고 피할 수 있음
const PC_WINDUP := 0.16
const PC_RECOVER := 0.26
const HEAVY_EXTRA := 0.12
## 몬스터 공격 준비 기본값. 화면에서는 모델 공격 동작이 닿는 순간에 맞춰 몸마다 바꿈 (Actor.windup)
const MONSTER_WINDUP := 0.65
const MONSTER_RECOVER := 0.85
## 몬스터가 한 번 공격하고 다음 공격까지 더 기다리는 시간 (무작위)
const MONSTER_WAIT_MIN := 1.0
const MONSTER_WAIT_MAX := 2.0
## 구르기: 시간, 속도, 무적 시간, 다시 쓸 때까지
const DODGE_TIME := 0.34
const DODGE_SPEED := 7.5
const DODGE_IFRAME := 0.3
const DODGE_COOLDOWN := 0.45
## 구르기 입력을 이만큼 기억했다가 할 수 있게 되면 구름 (공격 중에 눌러도 놓치지 않게)
const DODGE_BUFFER := 0.3
## 맞으면 잠깐 굳음
const HITSTUN := 0.22
## 몬스터는 맞으면 더 오래 휘청임 (타격감, 2026-12-01)
const MONSTER_HITSTUN := 0.34
## 근접 공격 범위: 기본 + 칸당 거리, 앞쪽 부채꼴 (cos)
const MELEE_BASE := 0.85
const MELEE_PER_REACH := 0.6
const ARC_COS := 0.3
## 투사체 속도, 크기
const SHOT_SPEED := 13.0
const SHOT_RADIUS := 0.35
## 자동 조준: 바라보는 방향에서 이만큼(cos) 안의 가장 가까운 적
const AIM_COS := 0.82
## AI: 한 대상을 동시에 공격 준비할 수 있는 근접 몬스터 수, 대상 다시 고르는 간격(초), 둘러쌀 때 서로 거리
const MAX_MELEE_ATTACKERS := 2
const RETHINK := 0.6
const SPREAD_DIST := 1.1
## 몬스터 개인 공간: 두 몸 둘레 사이에 이만큼은 비워 두려 함 (대상이 달라도)
const PERSONAL_GAP := 0.9
## 다른 몬스터와 몸 둘레 사이가 이보다 가까우면 비좁아서 싸움이 서툶
const CROWD_GAP := 0.45
## 비좁게 붙은 몬스터 하나마다 명중 -2, 피해 -20% (최대 둘까지 셈)
const CROWD_HIT := 2
const CROWD_DMG := 0.2
## 대상 점수: 거리 1유닛당, 잃은 HP 비율, 시전자·집중(MonsterAI.priority 비율), 지금 대상 유지, 이미 노리는 몬스터 1마리당, (동료) 리더·나를 노리는 적
const T_DIST := 10.0
const T_HURT := 15.0
const T_PRIORITY := 0.5
const T_STICK := 12.0
const T_CROWD := 6.0
const T_GUARD := 10.0
## 겁쟁이 도망 확률, 시간
const FLEE_CHANCE := 0.3
const FLEE_TIME := 4.0
## 동료 구르기: 예고를 보고 반응하는 시간, 구를 확률
const ALLY_REACTION := 0.25
const ALLY_DODGE := 0.7
## 몬스터가 깨어나는 거리
const WAKE_RANGE := 6.5
## 깨기 전: 이만큼 더 먼 적은 쳐다보기만, 처음 자리에서 거니는 거리, 거닐 때 빠르기(비율)
const NOTICE_EXTRA := 3.0
const IDLE_WANDER := 1.4
const IDLE_PACE := 0.3
## 순찰: 잠든 몬스터가 제자리와 순찰 끝을 오가는 빠르기(속도 배수)와 양 끝에서 쉬는 시간
const PATROL_PACE := 0.4
const PATROL_REST_MIN := 2.0
const PATROL_REST_MAX := 4.5
## 동료가 플레이어 곁에 머무는 거리
const FOLLOW_DIST := 1.4


class Actor:
	var c: Creature
	var pos := Vector2.ZERO
	var facing := Vector2(0, 1)
	## idle, windup, recover, dodge, stun, down, dead
	var state := "idle"
	var t := 0.0
	var cooldown := 0.0
	var dodge_cd := 0.0
	var iframe := 0.0
	## 원하는 이동 방향 (입력이나 AI). 길이 0~1
	var move := Vector2.ZERO
	var want_attack := false
	var want_dodge := false
	var dodge_buf := 0.0
	var dodge_dir := Vector2.ZERO
	var weapon: WeaponData
	## 조종: "player", "ally", "monster"
	var brain := "monster"
	var awake := false
	var room := -1
	var target: Actor = null
	var knock := Vector2.ZERO
	## 몬스터가 다음 공격까지 기다리는 시간
	var wait := 0.0
	## 시간이 정해진 효과: 효과 이름 → 남은 초 (끝나면 크리처에서 지움)
	var timers := {}
	## 클래스 기술을 다시 쓸 수 있을 때까지
	var skill_cd := 0.0
	## AI: 대상을 다시 고를 때까지, 도망 남은 시간, 도망 판정을 했는지, 기다릴 때 도는 방향
	var think_t := 0.0
	var flee := 0.0
	var flee_checked := false
	var orbit := 1.0 if randf() < 0.5 else -1.0
	## 동료가 이미 반응한 공격 예고 (몬스터 id)
	var reacted := {}
	## 날기 (낮은 장애물 위로 지나감), 비실체 (벽·문을 지나감, 그 안에서는 절반 속도)
	var fly := false
	var ghost := false
	## 몸 반지름 (유닛). 중형 이하 RADIUS, 대형 0.45 (한 칸에 겨우 들어감), 거대 0.7
	var radius := RADIUS
	## 보스 기술을 다시 쓸 수 있을 때까지, 쓰는 중인 기술 {sk, center, dir}
	var ability_cd := 0.0
	var ab := {}
	## 로그 Sneak Attack을 다시 넣을 수 있을 때까지
	var sneak_cd := 0.0
	## 워락 Hellish Rebuke에 쓴 슬롯 레벨
	var rebuke_slot := 1
	## 깨기 전 어슬렁거리기: 처음 자리, 다음 행동까지, 걸어갈 곳(없으면 INF), 돌아볼 방향
	var home := Vector2.INF
	var idle_t := 0.0
	var idle_goal := Vector2.INF
	var look := Vector2.ZERO
	## 이 몬스터의 공격 준비 시간 (0이면 MONSTER_WINDUP). 공격 동작이 닿는 순간과 맞춤
	var windup := 0.0
	## 순찰 끝 (INF면 순찰 안 함): 잠든 동안 home과 이곳을 오감
	var patrol := Vector2.INF
	var patrol_out := true
	var patrol_rest := 0.0

	func _init(cr: Creature, p: Vector2) -> void:
		c = cr
		pos = p

	func alive() -> bool:
		return c.is_alive() and c.hp > 0

	func busy() -> bool:
		return state in ["windup", "ability", "dash", "recover", "dodge", "stun", "down", "dead"]


var dungeon: Dungeon
var dice: Dice
var actors: Array[Actor] = []
## {pos, vel, owner, weapon, left (남은 거리), hostile_to_team}
var shots: Array[Dictionary] = []
## 지나갈 수 없는 칸 (텐트, 상인)
var blocked := {}
## 쓰러뜨린 몬스터 XP (나눠 주기 전)
var xp_pool := 0
var _shot_id := 0
## 길 찾기: 목표 칸 → {칸: 걸음 수}. 한 걸음마다 새로 만듦
var _flow := {}
var _stench_t := 0.0
## 클레릭 Spiritual Weapon: {id, owner, pos, t (남은 초), cd (다음 공격까지), slot}
var spirits: Array[Dictionary] = []
var _spirit_id := 0
const FLOW_LIMIT := 40
## [변경] 실시간 전투의 몬스터 HP 배율 (D&D 그대로면 싸움이 3~4초로 너무 짧음). XP는 그대로
## 1.5 → 2.0 (2026-11-28 M7: 1.5에서도 2~3초)
const MONSTER_HP_K := 2.0


func _init(d: Dungeon, dc: Dice = null) -> void:
	dungeon = d
	dice = dc if dc else Dice.new()


func add(c: Creature, p: Vector2, brain: String, room := -1) -> Actor:
	var a := Actor.new(c, p)
	a.brain = brain
	a.room = room
	a.weapon = primary_weapon(c)
	a.awake = brain != "monster"
	a.home = p
	a.idle_t = randf_range(0.5, 3.0)
	if brain == "monster" and not c.stats.is_pc:
		c.stats = c.stats.duplicate()  # 다른 크리처와 나눠 쓰는 능력치는 건드리지 않음
		c.stats.max_hp = ceili(c.stats.max_hp * MONSTER_HP_K)
		c.hp = ceili(c.hp * MONSTER_HP_K)
	a.fly = c.stats.has_feature("flying")
	a.ghost = c.stats.has_feature("incorporeal")
	a.radius = body_radius(c.stats.size)
	if not boss_skill(a).is_empty():
		a.ability_cd = BOSS_FIRST_CD
	actors.append(a)
	return a


static func body_radius(size: int) -> float:
	match size:
		Rules.Size.LARGE: return 0.45
		Rules.Size.HUGE, Rules.Size.GARGANTUAN: return 0.7
	return RADIUS


## a가 b를 근접으로 맞힐 수 있는 중심 거리 (무기 거리 + 두 몸 크기)
static func melee_dist(a: Actor, b: Actor) -> float:
	return reach_of(a.weapon) + b.radius + (a.radius - RADIUS)


## 기본 공격 무기: 공격 굴림을 하는 소마법이 있으면 그것(주문 화살), 아니면 첫 무기
static func primary_weapon(c: Creature) -> WeaponData:
	if c.stats.is_pc:
		for id in c.stats.spells:
			if Spells.DMG.has(id) and Spells.DATA[id].level == 0 and Spells.DMG[id].kind == "attack" \
					and Spells.DMG[id].get("ranged", true):
				return Spells.spell_weapon(c, id, 0)
	if c.stats.weapons.is_empty():
		return null
	return c.stats.weapons[0]


static func speed_of(a: Actor) -> float:
	var k := PC_SPEED if a.c.stats.is_pc else MONSTER_SPEED
	if a.c.has_effect("dashing"):
		k *= 1.6
	return a.c.speed() * k


## 근접 무기가 닿는 거리 (유닛)
static func reach_of(w: WeaponData) -> float:
	return MELEE_BASE + MELEE_PER_REACH * (w.melee_reach() if w else 1)


static func is_ranged(w: WeaponData) -> bool:
	return w != null and w.ranged


func party() -> Array[Actor]:
	return actors.filter(func(a: Actor) -> bool: return a.c.team == 0)


func foes_of(a: Actor) -> Array[Actor]:
	return actors.filter(func(b: Actor) -> bool: return b.alive() and b.c.is_hostile_to(a.c))


func can_stand(p: Vector2, who: Actor = null) -> bool:
	var r := who.radius if who != null else RADIUS
	for sx in [-r, 0.0, r]:
		for sy in [-r, 0.0, r]:
			if not passable(Vector2i(floori(p.x + sx), floori(p.y + sy)), who):
				return false
	return true


## 이 칸을 지날 수 있는가. who가 날면 낮은 장애물(높이 1 이하) 위로, 비실체면 벽·문·장애물도 지남
## (Incorporeal Movement [SRD]. 날기는 combat_grid.step_cost와 같은 규칙)
func passable(cc: Vector2i, who: Actor = null) -> bool:
	if who != null and who.ghost:
		return dungeon.in_bounds(cc)
	if blocked.has(cc):
		return false
	if dungeon.is_walkable(cc):
		return true
	return who != null and who.fly and dungeon.is_floor(cc) and float(dungeon.obstacles.get(cc, 99.0)) <= 1.001


## a에서 b까지 벽에 막히지 않았는지 (칸을 따라 걸음). who를 주면 그 크리처가 지날 수 있는지로 봄
func clear_line(a: Vector2, b: Vector2, who: Actor = null) -> bool:
	var n := ceili(a.distance_to(b) / 0.35)
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		var cc := Vector2i(floori(p.x), floori(p.y))
		if (who == null and not dungeon.is_walkable(cc)) or (who != null and not passable(cc, who)):
			return false
	return true


# =====================================================================
# 한 걸음
# =====================================================================

func tick(delta: float) -> void:
	_flow.clear()
	for a in actors:
		_think(a, delta)
	for a in actors:
		_step(a, delta)
	_separate()
	_fly(delta)
	_stench(delta)
	_spirits_tick(delta)


func _step(a: Actor, delta: float) -> void:
	a.cooldown = maxf(0.0, a.cooldown - delta)
	a.skill_cd = maxf(0.0, a.skill_cd - delta)
	a.sneak_cd = maxf(0.0, a.sneak_cd - delta)
	if a.awake:
		a.ability_cd = maxf(0.0, a.ability_cd - delta)
	for k in a.timers.keys():
		a.timers[k] -= delta
		if a.timers[k] <= 0.0:
			a.timers.erase(k)
			a.c.remove_effects(k)
			event.emit({"type": "text", "actor": a, "text": "%s 끝" % EFFECT_NAMES.get(k, k)})
	a.dodge_cd = maxf(0.0, a.dodge_cd - delta)
	a.iframe = maxf(0.0, a.iframe - delta)
	if a.state == "dead":
		return
	if a.c.hp <= 0 and a.state != "down":
		_fall(a)
		return
	if a.state == "down":
		if a.c.hp > 0:
			a.state = "idle"
		return
	if a.c.has_effect("paralyzed") and a.state != "stun":
		a.state = "stun"
	if a.c.has_effect("paralyzed"):
		a.t = maxf(a.t, 0.05)
	a.t -= delta
	if a.want_dodge:
		a.dodge_buf = DODGE_BUFFER
	else:
		a.dodge_buf = maxf(0.0, a.dodge_buf - delta)
	var dodge_ok: bool = a.dodge_buf > 0.0 and a.dodge_cd <= 0.0 and a.c.speed() > 0
	var vel := Vector2.ZERO
	# [변경] 파티는 공격 뒤 회복 동작을 구르기로 끊을 수 있음
	if a.state == "recover" and a.c.stats.is_pc and dodge_ok:
		a.state = "idle"
	match a.state:
		"dodge":
			vel = a.dodge_dir * DODGE_SPEED
			if a.t <= 0.0:
				a.state = "idle"
				a.dodge_cd = DODGE_COOLDOWN
		"windup":
			if a.t <= 0.0:
				_release(a)
				a.state = "recover"
				a.t = PC_RECOVER if a.c.stats.is_pc else MONSTER_RECOVER
				if a.c.has_effect("surging"):
					a.t *= SURGE_K
		"ability":
			if a.t <= 0.0:
				if a.ab.sk.has("dash"):
					a.state = "dash"
					a.t = DASH_MAX
					event.emit({"type": "dash", "actor": a})
				else:
					_boss_release(a)
			a.knock = Vector2.ZERO
		"dash":
			var to: Vector2 = a.ab.center - a.pos
			if to.length() < 0.2 or a.t <= 0.0:
				a.ab.center = a.pos
				_boss_release(a)
			else:
				vel = to.normalized() * minf(DASH_SPEED, to.length() / delta)
				a.facing = to.normalized()
			a.knock = Vector2.ZERO
		"recover", "stun":
			if a.t <= 0.0:
				a.state = "idle"
		_:
			if dodge_ok:
				a.dodge_buf = 0.0
				_dodge(a)
			elif a.want_attack and a.cooldown <= 0.0 and a.weapon != null:
				_swing(a)
			else:
				var m := a.move.limit_length(1.0)
				vel = m * speed_of(a)
				if a.ghost and not dungeon.is_walkable(Vector2i(floori(a.pos.x), floori(a.pos.y))):
					vel *= 0.5  # 물체 속은 험지처럼
				if m.length() > 0.1:
					a.facing = m.normalized()
	a.want_dodge = false
	a.want_attack = false
	vel += a.knock
	a.knock = a.knock.move_toward(Vector2.ZERO, 12.0 * delta)
	_move(a, vel * delta)


func _move(a: Actor, step: Vector2) -> void:
	if step == Vector2.ZERO:
		return
	var p := a.pos
	if can_stand(p + Vector2(step.x, 0), a):
		p.x += step.x
	if can_stand(p + Vector2(0, step.y), a):
		p.y += step.y
	a.pos = p


## 겹치지 않게 서로 밀어냄
func _separate() -> void:
	for i in actors.size():
		var a := actors[i]
		if not a.alive():
			continue
		for j in range(i + 1, actors.size()):
			var b := actors[j]
			if not b.alive():
				continue
			var d := b.pos - a.pos
			var dist := d.length()
			var need := a.radius + b.radius
			if dist < need and dist > 0.0001:
				var push := d / dist * (need - dist) * 0.5
				_move(a, -push)
				_move(b, push)


func _dodge(a: Actor) -> void:
	a.state = "dodge"
	a.t = DODGE_TIME
	a.iframe = DODGE_IFRAME
	a.dodge_dir = (a.move if a.move.length() > 0.2 else a.facing).normalized()
	a.facing = a.dodge_dir
	event.emit({"type": "dodge", "actor": a})


func _swing(a: Actor) -> void:
	# 자동 조준: 바라보는 쪽 가까운 적에게 몸을 돌림
	var t := aim_target(a)
	if t:
		a.facing = (t.pos - a.pos).normalized()
	a.state = "windup"
	var w := a.weapon
	if a.c.stats.is_pc:
		a.t = PC_WINDUP + (HEAVY_EXTRA if w.heavy else 0.0)
		a.cooldown = a.t + PC_RECOVER
		if a.c.has_effect("surging"):
			a.t *= SURGE_K
			a.cooldown *= SURGE_K
	else:
		a.t = windup_of(a)
		a.cooldown = a.t + MONSTER_RECOVER
	event.emit({"type": "swing", "actor": a, "ranged": is_ranged(w), "windup": a.t})


static func windup_of(a: Actor) -> float:
	return a.windup if a.windup > 0.0 else MONSTER_WINDUP


## 바라보는 방향 부채꼴 안에서 가장 가까운 적 (사거리 안). 없으면 null
func aim_target(a: Actor) -> Actor:
	var w := a.weapon
	var max_d := float(w.range_normal) if is_ranged(w) else reach_of(w) + 1.2
	var best: Actor = null
	var best_d := INF
	for b in foes_of(a):
		var d := b.pos - a.pos
		var dist := d.length()
		if dist > max_d or dist < 0.001:
			continue
		var cosv := d.normalized().dot(a.facing)
		var lim := AIM_COS if is_ranged(w) else ARC_COS - 0.4
		if cosv < lim:
			continue
		if not clear_line(a.pos, b.pos):
			continue
		if dist < best_d:
			best_d = dist
			best = b
	return best


## 준비가 끝나 실제로 휘두름 / 쏨
func _release(a: Actor) -> void:
	var w := a.weapon
	if is_ranged(w):
		_shot_id += 1
		shots.append({"id": _shot_id, "pos": a.pos + a.facing * 0.4, "vel": a.facing * SHOT_SPEED, "owner": a, "weapon": w,
			"left": float(w.range_long)})
		event.emit({"type": "shot", "actor": a, "weapon": w})
		return
	var reach := reach_of(w)
	var hits: Array[Actor] = []
	for b in foes_of(a):
		var d := b.pos - a.pos
		var dist := d.length()
		if dist > reach + b.radius + (a.radius - RADIUS) or dist < 0.001:
			continue
		if d.normalized().dot(a.facing) < ARC_COS:
			continue
		hits.append(b)
	event.emit({"type": "slash", "actor": a, "reach": reach + (a.radius - RADIUS), "heavy": w.heavy, "hit": not hits.is_empty()})
	hits.sort_custom(func(x: Actor, y: Actor) -> bool: return a.pos.distance_to(x.pos) < a.pos.distance_to(y.pos))
	# [변경] 무거운 무기(Heavy)는 부채꼴 안 모두를 벰. 나머지는 가장 가까운 하나
	if not w.heavy and hits.size() > 1:
		hits.resize(1)
	# 몬스터의 여러 번 공격(Multiattack)은 한 번 휘두를 때 같은 대상에게 그만큼 굴림
	var times := maxi(1, a.c.stats.multiattack) if not a.c.stats.is_pc else 1
	for b in hits:
		for i in times:
			if b.alive():
				strike(a, b, w)


func _fly(delta: float) -> void:
	for s in shots.duplicate():
		var step: Vector2 = s.vel * delta
		s.pos += step
		s.left -= step.length()
		var owner: Actor = s.owner
		var hit: Actor = null
		for b in actors:
			if b.alive() and b.c.is_hostile_to(owner.c) and (s.pos as Vector2).distance_to(b.pos) <= SHOT_RADIUS + b.radius:
				hit = b
				break
		var wall := not dungeon.is_walkable(Vector2i(floori(s.pos.x), floori(s.pos.y)))
		if hit:
			strike(owner, hit, s.weapon)
		if hit or wall or s.left <= 0.0:
			shots.erase(s)


# =====================================================================
# 맞히기 (D&D 굴림)
# =====================================================================

## 공격 보너스와 능력 수정치
static func attack_mods(c: Creature, w: WeaponData) -> Dictionary:
	var am := c.mod(DEX) if w.ranged else c.mod(STR)
	if w.finesse:
		am = maxi(c.mod(STR), c.mod(DEX))
	if w.ability >= 0:
		am = c.mod(w.ability)
	return {"mod": am, "bonus": am + c.pb()}


## a의 무기 w가 b에게 닿음. 구르는 중(무적)이면 피함
func strike(a: Actor, b: Actor, w: WeaponData) -> Dictionary:
	if b.iframe > 0.0:
		event.emit({"type": "text", "actor": b, "text": "회피!"})
		return {"dodged": true}
	var m := attack_mods(a.c, w)
	# 중독되면 공격 불리점 [SRD]. 무모한 공격: 내 근접 공격 이점, 나를 노리는 공격도 이점. Patient Defense: 나를 노리는 공격 불리점
	var adv := -1 if a.c.has_effect("poisoned") else 0
	if a.c.has_effect("reckless") and not w.ranged:
		adv += 1
	if b.c.has_effect("reckless"):
		adv += 1
	if b.c.has_effect("patient"):
		adv -= 1
	var r := dice.d20(signi(adv))
	var nat: int = r.value
	# 비좁게 붙어 싸우는 몬스터는 서툶 (활개를 못 침)
	var cramp := crowded(a) if not w.ranged else 0
	var total: int = nat + m.bonus - cramp * CROWD_HIT
	var full: bool = nat == 20 or (nat != 1 and total >= b.c.ac())
	var crit: bool = nat >= a.c.crit_threshold()
	# 마비된 대상을 바로 옆에서 맞히면 치명타 [SRD]
	if full and b.c.has_effect("paralyzed") and a.pos.distance_to(b.pos) <= 1.6:
		crit = true
	var count := w.dice_count
	if a.c.stats.has_feature("swarm") and a.c.is_bloodied():
		count = maxi(1, count / 2)  # 떼: HP가 절반 이하면 주사위 절반 [SRD]
	count *= 2 if crit else 1
	var dmg: int = Dice.sum(dice.roll(count, w.dice_sides)) + (m.mod if w.add_mod else 0)
	if a.c.has_effect("raging") and not w.ranged:
		dmg += ClassFeatures.rage_damage(a.c.stats.level)
	var mark := b.c.find_effect("marked")
	if not mark.is_empty() and mark.owner == a.c:
		dmg += Dice.sum(dice.roll(2 if crit else 1, 6))
	var sneak := 0
	if full and can_sneak(a, b, w):
		# [변경] Sneak Attack: 턴에 한 번 대신 SNEAK_CD초에 한 번
		sneak = Dice.sum(dice.roll(ClassFeatures.sneak_dice(a.c.stats.level) * (2 if crit else 1), 6))
		dmg += sneak
		a.sneak_cd = SNEAK_CD
	if cramp > 0:
		dmg = int(round(dmg * (1.0 - CROWD_DMG * cramp)))
	dmg = maxi(1, dmg)
	if not full:
		# [변경] 파티의 공격은 닿았지만 AC를 못 넘기면 절반, 몬스터의 공격은 막혀서 0
		dmg = maxi(1, dmg / 2) if a.c.team == 0 else 0
	if dmg <= 0:
		event.emit({"type": "text", "actor": b, "text": "막음"})
		return {"blocked": true, "damage": 0}
	var res := Damage.apply(b.c, dmg, w.damage_type, crit)
	if sneak > 0:
		event.emit({"type": "text", "actor": b, "text": "급소 +%d" % sneak})
	if full and not w.ranged and a.c.has_effect("smite_ready") and b.c.hp > 0:
		_smite(a, b, crit)
	if b.c.has_effect("rebuke") and res.dealt > 0 and a.alive() and a.c.is_hostile_to(b.c):
		_rebuke(b, a)
	if b.timers.has("turned") and res.dealt > 0:
		b.timers.erase("turned")  # Turn Undead: 피해를 입으면 풀림 [SRD]
		b.flee = 0.0
	if res.killed and b.c.stats.has_feature("undead_fortitude") and w.damage_type != "radiant" and not crit:
		# Undead Fortitude [SRD]: 광휘 피해나 치명타가 아니면 CON 내성 DC 5+피해로 HP 1로 버팀
		if save(b.c, Rules.Ability.CON, 5 + res.dealt):
			b.c.dead = false
			b.c.hp = 1
			res.killed = false
			event.emit({"type": "text", "actor": b, "text": "버팀!"})
	if full and res.dealt >= 0 and b.c.is_alive():
		_on_hit(a, b, w, res.dealt)
	b.awake = true
	if b.target == null:
		b.target = a
	# 맞으면 밀리고 굳음 (큰 크리처는 덜)
	# [변경] 몬스터는 공격 준비 중에 버팀 (치명타만 끊음): 계속 때려서 공격을 막을 수 없고, 예고를 보고 굴러야 함
	var armored: bool = b.state in ["windup", "ability", "dash"] and not b.c.stats.is_pc and not crit
	var push := (b.pos - a.pos).normalized()
	b.knock = push * (0.5 if armored else 2.5 if b.c.stats.size <= Rules.Size.MEDIUM else 0.8)
	if not armored and b.state in ["idle", "windup", "recover"] and res.dealt > 0 and (b.c.stats.size <= Rules.Size.MEDIUM or crit):
		b.state = "stun"
		b.t = HITSTUN if b.c.stats.is_pc else MONSTER_HITSTUN
	var ev := {"type": "hit", "actor": a, "target": b, "damage": res.dealt, "crit": crit, "blocked": not full, "ranged": w.ranged,
		"roll": total, "ac": b.c.ac()}
	event.emit(ev)
	if b.c.hp <= 0:
		_fall(b)
	return ev


## 내성 굴림 (마비·기절이면 STR·DEX 자동 실패, Bless +1d4)
func save(c: Creature, ability: int, dc: int) -> bool:
	if c.has_effect("paralyzed") and (ability == STR or ability == DEX):
		return false
	var r := dice.d20(signi(ClassFeatures.save_adv(c, ability)))
	var total: int = r.value + c.save_bonus(ability)
	if c.has_effect("blessed"):
		total += dice.roll_die(4)
	return total >= dc


## 몬스터 공격의 추가 효과 (턴제 Combat._apply_on_hit과 같음): 구울 마비, 섀도 근력 흡수, 스펙터 생명 흡수
func _on_hit(a: Actor, b: Actor, w: WeaponData, dealt: int) -> void:
	var eff := w.on_hit_always
	if w.on_hit_save >= 0 and w.on_hit_effect != "":
		if w.on_hit_effect == "paralyzed" and (b.c.stats.creature_type == "undead" or b.c.stats.condition_immunities.has("paralyzed")):
			return
		if save(b.c, w.on_hit_save, w.on_hit_dc):
			return
		eff = w.on_hit_effect
	match eff:
		"paralyzed":
			# [변경] 마비는 1라운드 대신 PARALYZE_TIME초
			b.c.remove_effects("paralyzed")
			b.c.add_effect("paralyzed", a.c, "never")
			b.timers["paralyzed"] = PARALYZE_TIME
			event.emit({"type": "text", "actor": b, "text": "마비!"})
		"drain_max":
			if dealt <= 0:
				return
			b.c.max_hp_loss += dealt
			b.c.stats.max_hp = maxi(0, b.c.stats.max_hp - dealt)
			b.c.hp = mini(b.c.hp, b.c.stats.max_hp)
			event.emit({"type": "text", "actor": b, "text": "최대 HP -%d" % dealt})
			if b.c.stats.max_hp <= 0:
				Damage._kill(b.c)
				_fall(b)
		"poisoned":
			if b.c.stats.condition_immunities.has("poisoned"):
				return
			b.c.remove_effects("poisoned")
			b.c.add_effect("poisoned", a.c, "never")
			b.timers["poisoned"] = ROUND
			event.emit({"type": "text", "actor": b, "text": "중독!"})
		"str_drain":
			var loss := dice.roll_die(4)
			b.c.str_loss += loss
			event.emit({"type": "text", "actor": b, "text": "근력 -%d" % loss})
			if b.c.stats.scores[STR] - b.c.str_loss <= 0:
				Damage._kill(b.c)
				_fall(b)


## 가스트 Stench [SRD]: 1.6유닛 안에 있으면 6초(1라운드)마다 CON DC 10. 실패하면 6초 중독, 성공하면 그 가스트에 면역
func _stench(delta: float) -> void:
	_stench_t -= delta
	if _stench_t > 0.0:
		return
	_stench_t = ROUND
	for g in actors:
		if not g.alive() or not g.c.stats.has_feature("stench"):
			continue
		for b in actors:
			if b == g or not b.alive() or not b.c.is_hostile_to(g.c) or b.pos.distance_to(g.pos) > 1.6:
				continue
			if b.c.has_effect("poisoned") or b.c.stats.condition_immunities.has("poisoned") 					or not b.c.find_effect("stench_immune", g.c).is_empty():
				continue
			if save(b.c, Rules.Ability.CON, 10):
				b.c.add_effect("stench_immune", b.c, "never", 0, g.c)
			else:
				b.c.add_effect("poisoned", b.c, "never")
				b.timers["poisoned"] = ROUND
				event.emit({"type": "text", "actor": b, "text": "악취: 중독!"})


func _fall(b: Actor) -> void:
	if b.state in ["down", "dead"]:
		return
	if b.c.stats.is_pc and b.c.is_alive():
		b.state = "down"
		event.emit({"type": "down", "actor": b})
	else:
		b.state = "dead"
		if not b.c.stats.is_pc:
			xp_pool += b.c.stats.xp
		event.emit({"type": "death", "actor": b})


# =====================================================================
# 생각 (AI)
# =====================================================================

func _think(a: Actor, delta: float) -> void:
	if not a.alive() or a.brain == "player":
		return
	if a.brain == "monster":
		_think_monster(a, delta)
	else:
		_think_ally(a)


func _nearest(a: Actor, list: Array[Actor]) -> Actor:
	var best: Actor = null
	var bd := INF
	for b in list:
		var d := a.pos.distance_to(b.pos)
		if d < bd:
			bd = d
			best = b
	return best


func _think_monster(a: Actor, delta: float) -> void:
	a.move = Vector2.ZERO
	var foes := foes_of(a)
	if foes.is_empty():
		return
	var near := _nearest(a, foes)
	if not a.awake:
		var nd := a.pos.distance_to(near.pos)
		if nd <= WAKE_RANGE and clear_line(a.pos, near.pos):
			wake_room(a.room)
		else:
			_idle(a, near, nd, delta)
		return
	if a.state in ["ability", "dash"]:
		return  # 보스 기술 중에는 방향도 고정
	a.wait = maxf(0.0, a.wait - delta)
	# 겁쟁이(cowardly): 처음 반 넘게 다치면 30% 확률로 몇 초 도망
	if a.c.stats.has_feature("cowardly") and not a.flee_checked and a.c.is_bloodied():
		a.flee_checked = true
		if randf() < FLEE_CHANCE:
			a.flee = FLEE_TIME
			event.emit({"type": "text", "actor": a, "text": "도망!"})
	if a.flee > 0.0:
		a.flee -= delta
		var away := (a.pos - near.pos).normalized()
		a.move = steer(a, a.pos + away * 3.0)
		return
	# 대상: 가끔 점수로 다시 고름 (가까움, 다친 정도, 시전자, 이미 몰린 대상은 덜)
	a.think_t -= delta
	if a.target == null or not a.target.alive() or a.think_t <= 0.0:
		a.think_t = RETHINK
		var best: Actor = null
		var bv := -INF
		for b in foes:
			var v := monster_target_score(a, b)
			if v > bv:
				bv = v
				best = b
		a.target = best
	var t := a.target
	var to := t.pos - a.pos
	var dist := to.length()
	if _try_boss_skill(a, t, dist):
		return
	var spread := _spread(a, t)
	if is_ranged(a.weapon):
		# 궁수: 4~7 유닛 거리를 두고 쏨
		if dist < 3.5:
			a.move = (-to.normalized() + spread).limit_length(1.0)
		elif dist > minf(7.0, a.weapon.range_normal) or not clear_line(a.pos, t.pos):
			a.move = (steer(a, t.pos) + spread).limit_length(1.0)
		else:
			if a.wait <= 0.0 and a.cooldown <= 0.0:
				a.facing = to.normalized()
				a.want_attack = true
				a.wait = randf_range(MONSTER_WAIT_MIN + 0.2, MONSTER_WAIT_MAX + 0.2)
			elif a.state == "idle":
				a.move = spread.limit_length(0.6)
		return
	var reach := melee_dist(a, t) - RADIUS
	if dist > reach * 0.85:
		a.move = (steer(a, t.pos) + spread).limit_length(1.0)
		return
	a.facing = to.normalized()
	# 동시에 공격 준비하는 몬스터 수 제한: 차례가 아니면 둘레를 돌며 기다림
	if a.wait <= 0.0 and a.cooldown <= 0.0:
		if _attackers_on(t, a) < MAX_MELEE_ATTACKERS:
			a.want_attack = true
			a.wait = randf_range(MONSTER_WAIT_MIN, MONSTER_WAIT_MAX)
			return
		a.wait = randf_range(0.15, 0.35)
	if a.state == "idle":
		a.move = (to.normalized().orthogonal() * a.orbit * 0.45 + spread).limit_length(0.6)


## 몬스터가 대상 b를 노릴 가치
func monster_target_score(a: Actor, b: Actor) -> float:
	var v := -a.pos.distance_to(b.pos) * T_DIST
	v += (1.0 - float(b.c.hp) / maxf(1.0, b.c.stats.max_hp)) * T_HURT
	v += MonsterAI.priority(b.c) * T_PRIORITY
	if b == a.target:
		v += T_STICK
	v -= _attackers_on(b, a, true) * T_CROWD
	return v


## b를 노리는 다른 근접 몬스터 수. all이면 노리기만 해도, 아니면 지금 공격 준비 중인 것만
func _attackers_on(b: Actor, me: Actor, all := false) -> int:
	var n := 0
	for o in actors:
		if o == me or o.brain != "monster" or not o.alive() or o.target != b or is_ranged(o.weapon):
			continue
		# 같은 걸음에 이미 공격하기로 한 몬스터(want_attack)도 셈
		if all or o.state == "windup" or o.want_attack:
			n += 1
	return n


## 다른 몬스터에게서 비켜나는 힘: 개인 공간 (몸 둘레 사이 PERSONAL_GAP)을 지키려 함.
## 같은 대상을 노리면 더 세게 (한쪽에 몰리지 않고 둘러쌈)
func _spread(a: Actor, t: Actor) -> Vector2:
	var push := Vector2.ZERO
	for o in actors:
		if o == a or o.brain != "monster" or not o.alive() or o.c.team != a.c.team:
			continue
		var d := a.pos - o.pos
		var l := d.length()
		var want := a.radius + o.radius + PERSONAL_GAP
		if l < want and l > 0.001:
			push += d / l * (want - l) / want * (3.0 if o.target == t else 2.2)
	return push


## a 곁에 비좁게 붙은 같은 편 몬스터 수 (몸 둘레 사이 CROWD_GAP 안, 최대 2)
func crowded(a: Actor) -> int:
	if a.brain != "monster":
		return 0
	var n := 0
	for o in actors:
		if o == a or o.brain != "monster" or not o.alive() or o.c.team != a.c.team:
			continue
		if a.pos.distance_to(o.pos) < a.radius + o.radius + CROWD_GAP:
			n += 1
	return mini(n, 2)


## 동료: 깨어 있는 적이 있으면 싸우고, 없으면 플레이어를 따라감
func _think_ally(a: Actor) -> void:
	a.move = Vector2.ZERO
	var foes := foes_of(a).filter(func(b: Actor) -> bool: return b.awake and a.pos.distance_to(b.pos) < 12.0)
	var leader: Actor = null
	for b in actors:
		if b.brain == "player":
			leader = b
	if foes.is_empty():
		if leader and a.pos.distance_to(leader.pos) > FOLLOW_DIST:
			a.move = steer(a, leader.pos) * minf(1.0, (a.pos.distance_to(leader.pos) - FOLLOW_DIST) + 0.3)
		return
	# 나를 노린 공격 예고를 보면 (반응 시간 뒤) 확률로 구름
	if _ally_dodge(a, foes):
		return
	# 회복 기술이 있으면 많이 다친 동료(쓰러진 동료 먼저)를 고침
	if a.c.stats.id in HEALERS and a.skill_cd <= 0.0 and not a.busy():
		var hurt := _most_hurt(a)
		if hurt and (hurt.c.hp <= 0 or hurt.c.hp < hurt.c.stats.max_hp * 0.4):
			if use_skill(a) == "":
				return
	if a.skill_cd <= 0.0 and not a.busy() and auto_skill2(a):
		return
	# 대상: 가까운 적, 리더나 나를 노리는 적, 다친 적
	var t: Actor = null
	var bv := -INF
	for b in foes:
		var v := -a.pos.distance_to(b.pos) * T_DIST + (1.0 - float(b.c.hp) / maxf(1.0, b.c.stats.max_hp)) * T_HURT
		if b.target == leader or b.target == a:
			v += T_GUARD
		if b == a.target:
			v += T_STICK
		if v > bv:
			bv = v
			t = b
	a.target = t
	var to := t.pos - a.pos
	var dist := to.length()
	if is_ranged(a.weapon):
		if dist < 2.5:
			a.move = -to.normalized()
		elif dist > minf(8.0, a.weapon.range_normal) or not clear_line(a.pos, t.pos):
			a.move = steer(a, t.pos)
		elif a.cooldown <= 0.0:
			a.facing = to.normalized()
			a.want_attack = true
		return
	if dist > (melee_dist(a, t) - RADIUS) * 0.85:
		a.move = steer(a, t.pos)
	elif a.cooldown <= 0.0:
		a.facing = to.normalized()
		a.want_attack = true


func _ally_dodge(a: Actor, foes: Array[Actor]) -> bool:
	# 보스 기술 예고: 범위 안이면 (반응 시간 뒤, 확률로) 굴러서 빠져나가고, 끝날 때까지 범위 밖으로 걸음
	for f in foes:
		var key := -f.get_instance_id()
		if f.state != "ability":
			a.reacted.erase(key)
			continue
		if f.ab.sk.windup - f.t < ALLY_REACTION or not skill_area_has(f, a.pos, a.radius + 0.3):
			continue
		if not a.reacted.has(key):
			a.reacted[key] = randf() < ALLY_DODGE
			if a.reacted[key]:
				a.move = skill_escape(f, a.pos)
				a.want_dodge = true
				return true
		if a.reacted[key]:
			a.move = skill_escape(f, a.pos)
			return true
	for f in foes:
		if f.state != "windup":
			a.reacted.erase(f.get_instance_id())
			continue
		if windup_of(f) - f.t < ALLY_REACTION or a.reacted.has(f.get_instance_id()):
			continue
		var ranged := is_ranged(f.weapon)
		var threat := (ranged and f.facing.dot((a.pos - f.pos).normalized()) > 0.9) 			or (not ranged and f.target == a and a.pos.distance_to(f.pos) <= reach_of(f.weapon) + 0.8)
		if not threat:
			continue
		a.reacted[f.get_instance_id()] = true
		if randf() < ALLY_DODGE:
			var away := (a.pos - f.pos).normalized()
			a.move = away.orthogonal() if ranged else away
			a.want_dodge = true
			return true
	return false


## 목표로 가는 이동 방향. 몸 너비로 곧장 갈 수 있으면 곧장, 막혔으면 칸 길 찾기 (기둥·벽 돌아가기)
func steer(a: Actor, goal: Vector2) -> Vector2:
	var to := goal - a.pos
	if to.length() < 0.01:
		return Vector2.ZERO
	if a.ghost or _clear_wide(a.pos, goal, a):
		return to.normalized()  # 비실체는 벽을 지나 곧장
	var gc := Vector2i(floori(goal.x), floori(goal.y))
	var key := Vector3i(gc.x, gc.y, 1 if a.fly else 0)
	if not _flow.has(key):
		_flow[key] = _bfs(gc, a)
	var field: Dictionary = _flow[key]
	var here := Vector2i(floori(a.pos.x), floori(a.pos.y))
	var best := here
	var bd: int = field.get(here, 1 << 20)
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var n := here + Vector2i(dx, dy)
			if n == here or not field.has(n):
				continue
			# 대각선은 양옆이 모두 비었을 때만 (모서리 끼임 방지)
			if dx != 0 and dy != 0 and not (field.has(here + Vector2i(dx, 0)) and field.has(here + Vector2i(0, dy))):
				continue
			if field[n] < bd:
				bd = field[n]
				best = n
	if best == here:
		return to.normalized()
	return (Vector2(best) + Vector2(0.5, 0.5) - a.pos).normalized()


func _bfs(goal: Vector2i, who: Actor = null) -> Dictionary:
	var dist := {goal: 0}
	var queue: Array[Vector2i] = [goal]
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		var dc: int = dist[c]
		if dc >= FLOW_LIMIT:
			continue
		for n in [c + Vector2i.RIGHT, c + Vector2i.LEFT, c + Vector2i.UP, c + Vector2i.DOWN]:
			if dist.has(n) or not passable(n, who):
				continue
			dist[n] = dc + 1
			queue.append(n)
	return dist


## 깨기 전: 가끔 두리번거리고 처음 자리 둘레(IDLE_WANDER)를 천천히 거닒.
## 깨는 거리보다 조금 먼 곳에 적이 보이면 걸음을 멈추고 그쪽을 봄 (곧 깬다는 신호)
func _idle(a: Actor, near: Actor, nd: float, delta: float) -> void:
	if a.state != "idle" or a.c.speed() <= 0:
		return
	if nd <= WAKE_RANGE + NOTICE_EXTRA and clear_line(a.pos, near.pos):
		a.idle_goal = Vector2.INF
		a.facing = a.facing.slerp((near.pos - a.pos).normalized(), 1.0 - exp(-4.0 * delta))
		return
	if a.patrol != Vector2.INF:
		_patrol(a, delta)
		return
	a.idle_t -= delta
	if a.idle_t <= 0.0:
		a.idle_t = randf_range(2.5, 5.5)
		if randf() < 0.45:
			var g := a.home + Vector2.from_angle(randf() * TAU) * randf_range(0.4, IDLE_WANDER)
			if dungeon.is_walkable(Vector2i(floori(g.x), floori(g.y))) and _clear_wide(a.pos, g, a):
				a.idle_goal = g
		else:
			a.look = Vector2.from_angle(randf() * TAU)
	if a.idle_goal != Vector2.INF:
		var to := a.idle_goal - a.pos
		if to.length() < 0.15:
			a.idle_goal = Vector2.INF
		else:
			a.move = to.normalized() * IDLE_PACE
	elif a.look != Vector2.ZERO:
		a.facing = a.facing.slerp(a.look, 1.0 - exp(-2.5 * delta)).normalized()


## 순찰: 제자리 ↔ 순찰 끝을 천천히 오가고, 양 끝에서 잠깐 두리번거림
func _patrol(a: Actor, delta: float) -> void:
	if a.patrol_rest > 0.0:
		a.patrol_rest -= delta
		if a.look != Vector2.ZERO:
			a.facing = a.facing.slerp(a.look, 1.0 - exp(-2.5 * delta)).normalized()
		return
	var goal := a.patrol if a.patrol_out else a.home
	if a.pos.distance_to(goal) < 0.35:
		a.patrol_out = not a.patrol_out
		a.patrol_rest = randf_range(PATROL_REST_MIN, PATROL_REST_MAX)
		a.look = Vector2.from_angle(randf() * TAU)
		return
	a.move = steer(a, goal) * PATROL_PACE


## 몸 너비(양옆 RADIUS)로 막히지 않고 곧장 갈 수 있는지
func _clear_wide(a: Vector2, b: Vector2, who: Actor = null) -> bool:
	var side := (b - a).normalized().orthogonal() * ((who.radius if who != null else RADIUS) + 0.02)
	return clear_line(a, b, who) and clear_line(a + side, b + side, who) and clear_line(a - side, b - side, who)


func wake_room(room: int) -> void:
	for b in actors:
		if b.brain == "monster" and not b.awake and b.alive() and (room < 0 or b.room == room):
			b.awake = true
			event.emit({"type": "wake", "actor": b})


## 깨어 있는 적이 남았는가
func fighting() -> bool:
	for b in actors:
		if b.brain == "monster" and b.awake and b.alive():
			return true
	return false


## 방의 몬스터가 모두 쓰러졌는가
func room_clear(room: int) -> bool:
	for b in actors:
		if b.brain == "monster" and b.room == room and b.alive():
			return false
	return true


## 파티가 모두 쓰러졌는가
func party_down() -> bool:
	for b in party():
		if b.alive():
			return false
	return true


## 싸움이 끝난 뒤 쓰러진 파티원을 HP 1로 일으킴 [변경]
func revive_party() -> void:
	for b in party():
		if b.c.is_alive() and b.c.hp <= 0:
			b.c.hp = 1
			b.c.remove_condition("unconscious")
			b.c.remove_condition("prone")
			b.state = "idle"
			event.emit({"type": "heal", "actor": b, "amount": 1})


# =====================================================================
# 보스 고유 기술 [변경] (docs/rules.md 9.2, 10장)
# =====================================================================

## 보스 몬스터 id → 기술. 예고 동안 바닥에 범위가 보이고, 끝나면 범위 안 모두가 내성 굴림.
## 실패하면 전부 + 추가 효과, 성공하면 절반. 구르기 무적이거나 범위 밖이면 안 맞음.
##   shape: circle(center 둘레 radius) / cone(앞쪽 length, cos 이상). dash: 대상 자리로 돌진한 뒤 그 둘레를 침.
##   at_target: 자기 둘레 대신 대상 발밑 둘레 (돌진 없이)
const BOSS_SKILLS := {
	"bellwarden": {"id": "toll", "name": "종소리", "shape": "circle", "radius": 2.6, "windup": 1.2, "cooldown": 8.0,
		"range": 2.2, "save": CON, "dc": 12, "dice": [2, 8], "type": "thunder", "push": 5.0, "anim": "cast"},
	"cantor": {"id": "sonar", "name": "함성", "shape": "cone", "length": 5.0, "cos": 0.6, "windup": 1.0, "cooldown": 9.0,
		"range": 4.5, "save": WIS, "dc": 12, "dice": [2, 6], "type": "psychic", "stun": 1.5, "anim": "holding-right-shoot"},
	"regent": {"id": "dive", "name": "급강하", "shape": "circle", "radius": 1.3, "windup": 1.0, "cooldown": 9.0,
		"range": 7.0, "min_range": 2.0, "save": DEX, "dc": 13, "dice": [3, 6], "type": "piercing", "dash": true, "anim": "cast"},
	"burrwheel": {"id": "roll", "name": "굴러 들이받기", "shape": "circle", "radius": 1.2, "windup": 1.0, "cooldown": 8.0,
		"range": 6.0, "min_range": 2.0, "save": DEX, "dc": 12, "dice": [2, 8], "type": "bludgeoning", "dash": true, "push": 4.0,
		"anim": "cast"},
	"heron": {"id": "rain", "name": "빗줄기", "shape": "cone", "length": 4.5, "cos": 0.7, "windup": 1.0, "cooldown": 8.0,
		"range": 4.0, "save": DEX, "dc": 12, "dice": [2, 8], "type": "cold", "anim": "cast"},
	"silkgrafter": {"id": "web", "name": "실 그물", "shape": "circle", "radius": 1.5, "windup": 1.1, "cooldown": 9.0,
		"range": 6.0, "save": DEX, "dc": 13, "dice": [2, 6], "type": "slashing", "at_target": true, "stun": 2.0, "anim": "cast"},
	"winterscion": {"id": "frost", "name": "서리 장막", "shape": "circle", "radius": 3.0, "windup": 1.3, "cooldown": 9.0,
		"range": 2.6, "save": CON, "dc": 14, "dice": [3, 8], "type": "cold", "stun": 1.0, "anim": "cast"},
	"aurochs": {"id": "charge", "name": "돌진", "shape": "circle", "radius": 1.6, "windup": 1.1, "cooldown": 8.0,
		"range": 7.0, "min_range": 2.5, "save": DEX, "dc": 14, "dice": [3, 10], "type": "piercing", "dash": true, "push": 6.0,
		"anim": "cast"},
}
## 깨어난 뒤 첫 기술까지
const BOSS_FIRST_CD := 3.0
const DASH_SPEED := 9.0
const DASH_MAX := 1.2


func boss_skill(a: Actor) -> Dictionary:
	return BOSS_SKILLS.get(a.c.stats.id, {})


func _try_boss_skill(a: Actor, t: Actor, dist: float) -> bool:
	var sk := boss_skill(a)
	if sk.is_empty() or a.ability_cd > 0.0 or a.busy():
		return false
	if dist > sk.range or dist < sk.get("min_range", 0.0) or not clear_line(a.pos, t.pos, a):
		return false
	start_boss_skill(a, t)
	return true


## 기술 예고 시작 (대상 t 쪽으로)
func start_boss_skill(a: Actor, t: Actor) -> void:
	var sk := boss_skill(a)
	a.facing = (t.pos - a.pos).normalized()
	a.state = "ability"
	a.t = sk.windup
	a.ab = {"sk": sk, "center": t.pos if sk.has("dash") or sk.has("at_target") else a.pos, "dir": a.facing}
	a.ability_cd = sk.cooldown
	a.cooldown = maxf(a.cooldown, sk.windup + MONSTER_RECOVER)
	a.move = Vector2.ZERO
	event.emit({"type": "ability", "actor": a, "skill": sk, "center": a.ab.center, "dir": a.facing, "windup": sk.windup})


## 점 p(몸 반지름 r)가 a가 쓰는 기술의 범위 안인지
func skill_area_has(a: Actor, p: Vector2, r: float) -> bool:
	if a.ab.is_empty() or a.state not in ["ability", "dash", "recover"]:
		return false
	var sk: Dictionary = a.ab.sk
	var center: Vector2 = a.ab.center
	if sk.shape == "cone":
		var d := p - center
		var dist := d.length()
		if dist <= a.radius + r:
			return true
		return dist <= sk.length + r and d.normalized().dot(a.ab.dir) >= sk.cos
	return p.distance_to(center) <= sk.radius + r


## 범위에서 빠져나가는 방향
func skill_escape(a: Actor, p: Vector2) -> Vector2:
	var sk: Dictionary = a.ab.sk
	var center: Vector2 = a.ab.center
	if sk.shape == "cone":
		var side: Vector2 = (a.ab.dir as Vector2).orthogonal()
		return side if (p - center).dot(side) >= 0.0 else -side
	var away := p - center
	return away.normalized() if away.length() > 0.01 else (a.ab.dir as Vector2).orthogonal()


func _boss_release(a: Actor) -> void:
	var sk: Dictionary = a.ab.sk
	var center: Vector2 = a.ab.center
	a.state = "recover"
	a.t = MONSTER_RECOVER
	event.emit({"type": "ability_hit", "actor": a, "skill": sk, "center": center, "dir": a.ab.dir})
	for b in foes_of(a):
		if not b.alive() or not skill_area_has(a, b.pos, b.radius) or not clear_line(center, b.pos):
			continue
		if b.iframe > 0.0:
			event.emit({"type": "text", "actor": b, "text": "회피!"})
			continue
		var ok := save(b.c, sk.save, sk.dc)
		var dmg := Dice.sum(dice.roll(sk.dice[0], sk.dice[1]))
		if ok:
			dmg = maxi(1, dmg / 2)
		var res := Damage.apply(b.c, dmg, sk.type, false)
		event.emit({"type": "hit", "actor": a, "target": b, "damage": res.dealt, "crit": false, "blocked": ok,
			"roll": 0, "ac": 0, "skill": sk.id})
		if b.c.hp <= 0:
			_fall(b)
			continue
		if not ok:
			if sk.has("push"):
				var away := b.pos - center
				b.knock = (away.normalized() if away.length() > 0.01 else a.facing) * sk.push
			if sk.has("stun"):
				b.state = "stun"
				b.t = sk.stun
				event.emit({"type": "text", "actor": b, "text": "기절!"})
	a.ab = {}


# =====================================================================
# 물약과 클래스 기술 (rules 10.4)
# =====================================================================

const EFFECT_NAMES := {"raging": "분노", "dashing": "질주", "marked": "표식", "paralyzed": "마비", "poisoned": "중독",
	"surging": "Action Surge", "turned": "겁먹음", "reckless": "무모한 공격", "smite_ready": "Divine Smite",
	"rebuke": "Hellish Rebuke", "patient": "Patient Defense"}
## 실시간에서 D&D 1라운드로 치는 시간, 구울 마비 시간 (초)
const ROUND := 6.0
const PARALYZE_TIME := 2.0
const SKILL_COOLDOWN := 1.0
## 동료 AI가 회복 기술을 쓰는 클래스
const HEALERS := ["cleric", "bard", "druid", "paladin"]
## 클래스 기술 이름과 설명
const SKILLS := {
	"fighter": ["Second Wind", "1d10 + 레벨 회복 (짧은 휴식마다)"],
	"barbarian": ["분노", "30초 동안 근접 피해 +2, 베기·찌르기·때리기 피해 절반 (긴 휴식마다 몇 번)"],
	"cleric": ["Healing Word", "가장 다친 아군 2d4 + WIS 회복, 쓰러진 아군도 일으킴 (1레벨 슬롯)"],
	"bard": ["Healing Word", "가장 다친 아군 2d4 + CHA 회복, 쓰러진 아군도 일으킴 (1레벨 슬롯)"],
	"druid": ["Healing Word", "가장 다친 아군 2d4 + WIS 회복, 쓰러진 아군도 일으킴 (1레벨 슬롯)"],
	"paladin": ["Lay on Hands", "가장 다친 아군을 치유 풀로 회복"],
	"wizard": ["Magic Missile", "빗나가지 않는 다트 3개, 하나에 1d4+1 (1레벨 슬롯)"],
	"sorcerer": ["Magic Missile", "빗나가지 않는 다트 3개, 하나에 1d4+1 (1레벨 슬롯)"],
	"warlock": ["Hex", "조준한 적을 저주: 맞힐 때마다 1d6 추가 (계약 슬롯)"],
	"ranger": ["Hunter's Mark", "조준한 적에 표식: 맞힐 때마다 1d6 추가 (무료 횟수, 다음은 슬롯)"],
	"rogue": ["질주", "3초 동안 빠르게 움직임 (6초마다)"],
	"monk": ["연타", "조준한 적에게 맨손 타격 두 번 (집중 1)"],
}


# =====================================================================
# 두 번째 기술 (rules 10.4): 파이터 Action Surge, 클레릭 Turn Undead·Spiritual Weapon, 위저드·소서러 Burning Hands
# 로그 Sneak Attack은 저절로 들어감
# =====================================================================

const SKILLS2 := {
	"fighter": ["Action Surge", "6초 동안 공격 준비·회복이 절반 (짧은 휴식마다)"],
	"cleric": ["Turn Undead / Spiritual Weapon", "언데드가 6 안에 있으면 Turn Undead(Channel Divinity), 아니면 Spiritual Weapon(2레벨 슬롯)"],
	"wizard": ["Burning Hands", "앞쪽 부채꼴(길이 3) 안 적이 DEX 내성: 실패 3d6 화염, 성공 절반 (1레벨 슬롯)"],
	"sorcerer": ["Burning Hands", "앞쪽 부채꼴(길이 3) 안 적이 DEX 내성: 실패 3d6 화염, 성공 절반 (1레벨 슬롯)"],
	"barbarian": ["무모한 공격", "6초 동안 내 근접 공격에 이점, 나를 노리는 공격도 이점"],
	"paladin": ["Divine Smite", "8초 안에 다음 근접 공격이 맞으면 2d8 광휘 추가, 언데드·악마 +1d8 (무료 횟수, 다음은 슬롯)"],
	"bard": ["Thunderwave", "내 둘레(반지름 1.6) 적이 CON 내성: 실패 2d8 천둥과 밀려남, 성공 절반 (1레벨 슬롯)"],
	"druid": ["Thunderwave", "내 둘레(반지름 1.6) 적이 CON 내성: 실패 2d8 천둥과 밀려남, 성공 절반 (1레벨 슬롯)"],
	"warlock": ["Hellish Rebuke", "10초 안에 나를 다치게 한 적이 DEX 내성: 실패 2d10 화염, 성공 절반 (계약 슬롯)"],
	"ranger": ["Cure Wounds", "가까운(2 안) 가장 다친 아군·자신 2d8 + WIS 회복 (1레벨 슬롯)"],
	"monk": ["Patient Defense", "6초 동안 나를 노리는 공격에 불리점 (Focus 1)"],
}
const RECKLESS_TIME := 6.0
const SMITE_TIME := 8.0
const REBUKE_TIME := 10.0
const PATIENT_TIME := 6.0
const WAVE_SHAPE := {"name": "Thunderwave", "shape": "circle", "radius": 1.6}
const CURE_RANGE := 2.0
const SURGE_TIME := 6.0
const SURGE_K := 0.5
const SNEAK_CD := 2.0
const TURN_RANGE := 6.0
const TURN_TIME := 6.0
const SPIRIT_TIME := 60.0
const SPIRIT_SPEED := 6.0
const SPIRIT_COOLDOWN := 2.0
const SPIRIT_RANGE := 12.0
## Burning Hands 부채꼴
const BURN_SHAPE := {"name": "Burning Hands", "shape": "cone", "length": 3.0, "cos": 0.7}


## Sneak Attack [SRD, 변경]: Finesse·원거리 무기로 맞혔고, 대상 옆에 다른 파티원이 있거나 대상이 나를 노리지 않을 때
func can_sneak(a: Actor, b: Actor, w: WeaponData) -> bool:
	if not a.c.stats.has_feature("sneak_attack") or a.sneak_cd > 0.0 or w == null or not (w.finesse or w.ranged):
		return false
	if b.target != a:
		return true
	for x in actors:
		if x != a and x.alive() and x.c.team == a.c.team and x.pos.distance_to(b.pos) <= 1.0 + b.radius + x.radius:
			return true
	return false


func _undead_near(a: Actor) -> Array[Actor]:
	var out: Array[Actor] = []
	for b in foes_of(a):
		if b.alive() and b.c.stats.creature_type == "undead" and a.pos.distance_to(b.pos) <= TURN_RANGE \
				and not b.timers.has("turned"):
			out.append(b)
	return out


func has_spirit(a: Actor) -> bool:
	for sp in spirits:
		if sp.owner == a:
			return true
	return false


## 두 번째 기술. 성공하면 "", 못 쓰면 이유
func use_skill2(a: Actor) -> String:
	if not a.alive() or a.busy():
		return "지금은 못 써요"
	if a.skill_cd > 0.0:
		return "잠깐만요"
	var c := a.c
	var msg := ""
	match c.stats.id:
		"fighter":
			if c.resources.get("action_surge", 0) <= 0:
				return "Action Surge를 다 썼어요"
			if c.has_effect("surging"):
				return "이미 쓰는 중"
			c.resources["action_surge"] -= 1
			c.add_effect("surging", c, "never")
			a.timers["surging"] = SURGE_TIME
			msg = "Action Surge!"
		"cleric":
			var undead := _undead_near(a)
			if not undead.is_empty() and c.resources.get("channel", 0) > 0:
				c.resources["channel"] -= 1
				var n := 0
				for b in undead:
					if b.c.stats.condition_immunities.has("frightened"):
						continue
					if save(b.c, WIS, c.spell_dc()):
						event.emit({"type": "text", "actor": b, "text": "버팀"})
						continue
					b.awake = true
					b.flee = TURN_TIME
					b.timers["turned"] = TURN_TIME
					n += 1
					event.emit({"type": "text", "actor": b, "text": "겁먹음!"})
				event.emit({"type": "area", "actor": a, "shape": {"name": "Turn Undead", "shape": "circle", "radius": TURN_RANGE},
					"center": a.pos, "dir": a.facing, "color": Color(1, 0.95, 0.6)})
				msg = "Turn Undead (%d)" % n
			else:
				if has_spirit(a):
					return "Spiritual Weapon이 이미 있어요"
				var slot := Spells.lowest_slot(c, 2)
				if slot == 0:
					return "언데드가 멀고 2레벨 슬롯도 없어요" if c.stats.level >= 3 else "언데드가 멀어요 (Channel Divinity)"
				c.resources["slot%d" % slot] -= 1
				_spirit_id += 1
				spirits.append({"id": _spirit_id, "owner": a, "pos": a.pos + a.facing * 0.6, "t": SPIRIT_TIME, "cd": 0.3,
					"slot": slot})
				msg = "Spiritual Weapon!"
		"wizard", "sorcerer":
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			c.resources["slot%d" % slot] -= 1
			var t := _skill_target(a, BURN_SHAPE.length + 1.0)
			if t:
				a.facing = (t.pos - a.pos).normalized()
			var n := 0
			for b in burn_targets(a):
				var ok := save(b.c, DEX, c.spell_dc())
				var dmg := Dice.sum(dice.roll(2 + slot, 6))
				if ok:
					dmg = maxi(1, dmg / 2)
				var res := Damage.apply(b.c, dmg, "fire", false)
				b.awake = true
				n += 1
				event.emit({"type": "hit", "actor": a, "target": b, "damage": res.dealt, "crit": false, "blocked": ok,
					"spell": "burning_hands"})
				if b.c.hp <= 0:
					_fall(b)
			event.emit({"type": "area", "actor": a, "shape": BURN_SHAPE, "center": a.pos, "dir": a.facing,
				"color": Color(1, 0.55, 0.15)})
			msg = "Burning Hands"
		"barbarian":
			if c.has_effect("reckless"):
				return "이미 무모하게 싸우는 중"
			c.add_effect("reckless", c, "never")
			a.timers["reckless"] = RECKLESS_TIME
			msg = "무모한 공격!"
		"paladin":
			if c.has_effect("smite_ready"):
				return "이미 준비됨"
			var free: bool = c.resources.get("free_smite", 0) > 0
			if not free and Spells.lowest_slot(c, 1) == 0:
				return "주문 슬롯이 없어요"
			c.add_effect("smite_ready", c, "never")
			a.timers["smite_ready"] = SMITE_TIME
			msg = "Divine Smite 준비"
		"bard", "druid":
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			c.resources["slot%d" % slot] -= 1
			var n := 0
			for b in foes_of(a):
				if not b.alive() or a.pos.distance_to(b.pos) > WAVE_SHAPE.radius + b.radius:
					continue
				var ok := save(b.c, CON, c.spell_dc())
				var dmg := Dice.sum(dice.roll(1 + slot, 8))
				if ok:
					dmg = maxi(1, dmg / 2)
				var res := Damage.apply(b.c, dmg, "thunder", false)
				b.awake = true
				n += 1
				event.emit({"type": "hit", "actor": a, "target": b, "damage": res.dealt, "crit": false, "blocked": ok,
					"spell": "thunderwave"})
				if b.c.hp <= 0:
					_fall(b)
				elif not ok:
					var away := b.pos - a.pos
					b.knock = (away.normalized() if away.length() > 0.01 else a.facing) * (5.0 if b.c.stats.size <= Rules.Size.MEDIUM else 2.5)
			event.emit({"type": "area", "actor": a, "shape": WAVE_SHAPE, "center": a.pos, "dir": a.facing,
				"color": Color(0.6, 0.75, 1.0)})
			msg = "Thunderwave"
		"warlock":
			if c.has_effect("rebuke"):
				return "이미 준비됨"
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			c.resources["slot%d" % slot] -= 1
			c.add_effect("rebuke", c, "never")
			a.rebuke_slot = slot
			a.timers["rebuke"] = REBUKE_TIME
			msg = "Hellish Rebuke 준비"
		"ranger":
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			var t: Actor = null
			for b in party():
				if b.c.team == c.team and b.c.is_alive() and b.c.hp < b.c.stats.max_hp and a.pos.distance_to(b.pos) <= CURE_RANGE \
						and (t == null or float(b.c.hp) / b.c.stats.max_hp < float(t.c.hp) / t.c.stats.max_hp):
					t = b
			if t == null:
				return "가까이 다친 아군이 없어요"
			c.resources["slot%d" % slot] -= 1
			_heal(t, Spells.heal_amount(dice, c, "cure_wounds", slot).amount)
			msg = "Cure Wounds"
		"monk":
			if c.resources.get("focus", 0) <= 0:
				return "집중을 다 썼어요"
			if c.has_effect("patient"):
				return "이미 쓰는 중"
			c.resources["focus"] -= 1
			c.add_effect("patient", c, "never")
			a.timers["patient"] = PATIENT_TIME
			msg = "Patient Defense"
		_:
			return "두 번째 기술이 없어요"
	a.skill_cd = maxf(a.skill_cd, SKILL_COOLDOWN)
	event.emit({"type": "skill", "actor": a, "text": msg})
	return ""


## Burning Hands에 맞을 적 (지금 바라보는 방향)
func burn_targets(a: Actor) -> Array[Actor]:
	var out: Array[Actor] = []
	for b in foes_of(a):
		if not b.alive():
			continue
		var d := b.pos - a.pos
		var dist := d.length()
		if dist <= a.radius + b.radius or (dist <= BURN_SHAPE.length + b.radius and d.normalized().dot(a.facing) >= BURN_SHAPE.cos):
			if clear_line(a.pos, b.pos):
				out.append(b)
	return out


## 동료 AI·시뮬레이션 봇이 두 번째 기술을 쓸 만하면 씀
func auto_skill2(a: Actor) -> bool:
	var c := a.c
	var foes := foes_of(a).filter(func(b: Actor) -> bool: return b.awake and b.alive())
	if foes.is_empty():
		return false
	match c.stats.id:
		"fighter":
			if c.resources.get("action_surge", 0) <= 0 or c.has_effect("surging"):
				return false
			var near := _nearest(a, foes)
			if near.c.stats.cr < 1.0 and foes.size() < 3:
				return false
			if a.pos.distance_to(near.pos) > melee_dist(a, near) + 0.5:
				return false
		"cleric":
			if not _undead_near(a).is_empty() and c.resources.get("channel", 0) > 0:
				pass
			elif has_spirit(a) or Spells.lowest_slot(c, 2) == 0:
				return false
		"wizard", "sorcerer":
			if Spells.lowest_slot(c, 1) == 0:
				return false
			var t := _skill_target(a, BURN_SHAPE.length + 1.0)
			if t == null:
				return false
			var keep := a.facing
			a.facing = (t.pos - a.pos).normalized()
			var n := burn_targets(a).size()
			a.facing = keep
			if n < 2:
				return false
		"barbarian":
			var near := _nearest(a, foes)
			if c.has_effect("reckless") or c.hp < c.stats.max_hp * 0.5 or a.pos.distance_to(near.pos) > melee_dist(a, near) + 0.5:
				return false
		"paladin":
			if c.has_effect("smite_ready") or (c.resources.get("free_smite", 0) <= 0 and Spells.lowest_slot(c, 1) == 0):
				return false
			var near := _nearest(a, foes)
			if a.pos.distance_to(near.pos) > melee_dist(a, near) + 0.5:
				return false
			if near.c.stats.cr < 1.0 and near.c.stats.creature_type != "undead":
				return false
		"bard", "druid":
			if Spells.lowest_slot(c, 1) == 0:
				return false
			var n := 0
			for b in foes:
				if a.pos.distance_to(b.pos) <= WAVE_SHAPE.radius + b.radius:
					n += 1
			if n < 2:
				return false
		"warlock":
			if c.has_effect("rebuke") or Spells.lowest_slot(c, 1) == 0:
				return false
			var near := _nearest(a, foes)
			if near.target != a or a.pos.distance_to(near.pos) > melee_dist(near, a) + 0.5:
				return false
		"ranger":
			if Spells.lowest_slot(c, 1) == 0:
				return false
			var hurt := false
			for b in party():
				if b.c.is_alive() and b.c.hp < b.c.stats.max_hp * 0.4 and a.pos.distance_to(b.pos) <= CURE_RANGE:
					hurt = true
			if not hurt:
				return false
		"monk":
			if c.has_effect("patient") or c.resources.get("focus", 0) <= 1 or c.hp > c.stats.max_hp * 0.5:
				return false
		_:
			return false
	return use_skill2(a) == ""


## Divine Smite가 터짐: 무료 횟수, 없으면 가장 낮은 슬롯
func _smite(a: Actor, b: Actor, crit: bool) -> void:
	var c := a.c
	var slot := 1
	if c.resources.get("free_smite", 0) > 0:
		c.resources["free_smite"] -= 1
	else:
		slot = Spells.lowest_slot(c, 1)
		if slot == 0:
			return
		c.resources["slot%d" % slot] -= 1
	c.remove_effects("smite_ready")
	a.timers.erase("smite_ready")
	var n := 1 + slot + (1 if b.c.stats.creature_type in ["undead", "fiend"] else 0)
	var res := Damage.apply(b.c, Dice.sum(dice.roll(n * (2 if crit else 1), 8)), "radiant", crit)
	event.emit({"type": "text", "actor": b, "text": "강타 +%d" % res.dealt})


## Hellish Rebuke가 터짐: 나(w)를 다치게 한 적(x)이 DEX 내성
func _rebuke(w: Actor, x: Actor) -> void:
	var slot: int = maxi(1, w.rebuke_slot)
	w.c.remove_effects("rebuke")
	w.timers.erase("rebuke")
	var ok := save(x.c, DEX, w.c.spell_dc())
	var dmg := Dice.sum(dice.roll(1 + slot, 10))
	if ok:
		dmg = maxi(1, dmg / 2)
	var res := Damage.apply(x.c, dmg, "fire", false)
	event.emit({"type": "hit", "actor": w, "target": x, "damage": res.dealt, "crit": false, "blocked": ok,
		"spell": "hellish_rebuke"})
	event.emit({"type": "text", "actor": x, "text": "Hellish Rebuke"})
	if x.c.hp <= 0:
		_fall(x)


func _spirits_tick(delta: float) -> void:
	for sp in spirits.duplicate():
		var owner: Actor = sp.owner
		sp.t -= delta
		if sp.t <= 0.0 or not owner.alive():
			spirits.erase(sp)
			event.emit({"type": "spirit_end", "id": sp.id})
			continue
		sp.cd = maxf(0.0, sp.cd - delta)
		# 대상: 주인 가까이 깨어 있는 적 중 무기에서 가장 가까운 것
		var best: Actor = null
		var bd := INF
		for b in foes_of(owner):
			if not b.alive() or not b.awake or owner.pos.distance_to(b.pos) > SPIRIT_RANGE:
				continue
			var d := (sp.pos as Vector2).distance_to(b.pos)
			if d < bd:
				bd = d
				best = b
		var home: Vector2 = owner.pos + Vector2(0.6, -0.4)
		var goal: Vector2 = home if best == null else best.pos
		var reach := 0.0 if best == null else 0.7 + best.radius
		var to: Vector2 = goal - sp.pos
		if to.length() > reach:
			sp.pos += to.normalized() * minf(SPIRIT_SPEED * delta, to.length() - reach)
		elif best and sp.cd <= 0.0:
			sp.cd = SPIRIT_COOLDOWN
			event.emit({"type": "spirit_swing", "id": sp.id})
			strike(owner, best, Spells.spirit_weapon(sp.slot))


func use_potion(a: Actor) -> String:
	if a.c.resources.get("potion", 0) <= 0:
		return "물약이 없어요"
	if not a.alive() or a.state in ["dodge", "down", "dead"]:
		return "지금은 못 마셔요"
	if a.c.hp >= a.c.stats.max_hp:
		return "HP가 가득 찼어요"
	a.c.resources["potion"] -= 1
	_heal(a, Dice.sum(dice.roll(2, 4)) + 2)
	return ""


func _heal(b: Actor, amount: int) -> void:
	var got := Damage.heal(b.c, amount)
	if b.state == "down" and b.c.hp > 0:
		b.state = "idle"
	event.emit({"type": "heal", "actor": b, "amount": got})


## 가장 다친 파티원 (쓰러진 이 먼저)
func _most_hurt(a: Actor) -> Actor:
	var best: Actor = null
	var br := 2.0
	for b in actors:
		if b.c.team != a.c.team or not b.c.is_alive() or b.c.hp >= b.c.stats.max_hp:
			continue
		if a.pos.distance_to(b.pos) > 12.0:
			continue
		var r := float(b.c.hp) / b.c.stats.max_hp
		if r < br:
			br = r
			best = b
	return best


## 조준한 적, 없으면 가까이 깨어 있는 적
func _skill_target(a: Actor, max_d: float) -> Actor:
	var w := a.weapon
	a.weapon = WeaponData.new()
	a.weapon.ranged = true
	a.weapon.range_normal = int(max_d)
	var t := aim_target(a)
	a.weapon = w
	if t == null:
		var cands := foes_of(a).filter(func(b: Actor) -> bool:
			return a.pos.distance_to(b.pos) <= max_d and clear_line(a.pos, b.pos))
		t = _nearest(a, cands)
	return t


## 클래스 기술 (B). 쓰면 "", 못 쓰면 이유
func use_skill(a: Actor) -> String:
	if not a.alive() or a.busy():
		return "지금은 못 써요"
	if a.skill_cd > 0.0:
		return "잠깐만요"
	var c := a.c
	var msg := ""
	match c.stats.id:
		"fighter":
			if c.resources.get("second_wind", 0) <= 0:
				return "Second Wind를 다 썼어요"
			if c.hp >= c.stats.max_hp:
				return "HP가 가득 찼어요"
			c.resources["second_wind"] -= 1
			_heal(a, dice.roll_die(10) + c.stats.level)
		"barbarian":
			if c.has_effect("raging"):
				return "이미 분노 중"
			if c.resources.get("rage", 0) <= 0:
				return "분노를 다 썼어요"
			c.resources["rage"] -= 1
			c.add_effect("raging", c, "never")
			a.timers["raging"] = 30.0
			msg = "분노!"
		"cleric", "bard", "druid":
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			var t := _most_hurt(a)
			if t == null:
				return "다친 아군이 없어요"
			c.resources["slot%d" % slot] -= 1
			_heal(t, Spells.heal_amount(dice, c, "healing_word", slot).amount)
		"paladin":
			var pool: int = c.resources.get("lay_on_hands", 0)
			var t := _most_hurt(a)
			if pool <= 0:
				return "치유 풀이 비었어요"
			if t == null:
				return "다친 아군이 없어요"
			var amount := mini(pool, t.c.stats.max_hp - t.c.hp)
			c.resources["lay_on_hands"] = pool - amount
			_heal(t, amount)
		"wizard", "sorcerer":
			var slot := Spells.lowest_slot(c, 1)
			if slot == 0:
				return "주문 슬롯이 없어요"
			var t := _skill_target(a, 24.0)
			if t == null:
				return "보이는 적이 없어요"
			c.resources["slot%d" % slot] -= 1
			var total := 0
			for i in 2 + slot:
				total += dice.roll_die(4) + 1
			a.facing = (t.pos - a.pos).normalized()
			var res := Damage.apply(t.c, total, "force")
			t.awake = true
			event.emit({"type": "hit", "actor": a, "target": t, "damage": res.dealt, "crit": false, "blocked": false,
				"spell": "magic_missile"})
			if t.c.hp <= 0:
				_fall(t)
		"warlock", "ranger":
			var t := _skill_target(a, 18.0)
			if t == null:
				return "보이는 적이 없어요"
			var free: bool = c.resources.get("free_mark", 0) > 0
			var slot := 0 if free else Spells.lowest_slot(c, 1)
			if not free and slot == 0:
				return "주문 슬롯이 없어요"
			if free:
				c.resources["free_mark"] -= 1
			else:
				c.resources["slot%d" % slot] -= 1
			for b in actors:
				b.c.remove_effects_from(c, ["marked"])
			t.c.add_effect("marked", c, "never")
			t.awake = true
			msg = "%s → %s" % [SKILLS[c.stats.id][0], t.c.display_name]
		"rogue":
			c.add_effect("dashing", c, "never")
			a.timers["dashing"] = 3.0
			a.skill_cd = 6.0
			msg = "질주!"
		"monk":
			if c.resources.get("focus", 0) <= 0:
				return "집중을 다 썼어요"
			var t := _skill_target(a, reach_of(c.unarmed_weapon()) + 0.6)
			if t == null:
				return "가까운 적이 없어요"
			c.resources["focus"] -= 1
			a.facing = (t.pos - a.pos).normalized()
			for i in 2:
				if t.alive():
					strike(a, t, c.unarmed_weapon())
			event.emit({"type": "swing", "actor": a, "ranged": false, "windup": 0.0})
		_:
			return "기술이 없어요"
	a.skill_cd = maxf(a.skill_cd, SKILL_COOLDOWN)
	event.emit({"type": "skill", "actor": a, "text": msg if msg != "" else SKILLS[c.stats.id][0]})
	return ""
