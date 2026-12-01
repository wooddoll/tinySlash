## 실시간 액션 전투 테스트 (docs/rules.md 10장)
extends RefCounted

var failures: Array[String] = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func eq(actual, expected, msg: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [msg, str(expected), str(actual)])


## 12x8 빈 방 (가장자리는 벽)
func arena() -> ActionCombat:
	var d := Dungeon.new(12, 8)
	for y in range(1, 7):
		for x in range(1, 11):
			d.set_tile(Vector2i(x, y), Dungeon.Tile.FLOOR)
	return ActionCombat.new(d, Dice.new(1))


func pc(cls: String, level := 1) -> Creature:
	return Creature.new(Catalog.pc(cls, level), 0)


func foe(id := "goblin_warrior") -> Creature:
	return Creature.new(Catalog.monster(id), 1)


func run(ac: ActionCombat, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		ac.tick(1.0 / 60.0)
		t += 1.0 / 60.0


func test_move_and_walls() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(2.5, 2.5), "player")
	p.move = Vector2(1, 0)
	run(ac, 1.0)
	check(p.pos.x > 6.0, "moves about 4.5 units per second (got %.2f)" % p.pos.x)
	p.move = Vector2(1, 0)
	run(ac, 3.0)
	check(p.pos.x <= 10.71, "stops at the wall (got %.2f)" % p.pos.x)


func test_melee_hit_uses_dnd_roll() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	p.facing = Vector2(1, 0)
	ac.dice.forced = [15, 6]  # d20 15 + 5 = 20 vs AC 15 → 맞음, 1d8? greatsword 2d6 → 6 + ...
	var hits: Array = []
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "hit":
			hits.append(ev))
	p.want_attack = true
	run(ac, 0.5)
	eq(hits.size(), 1, "one hit")
	check(not hits[0].blocked, "beat AC")
	check(g.c.hp < 99, "took damage")
	check(g.awake, "wakes when hit")


func test_blocked_hit_does_half() -> void:
	var ac := arena()
	var p := ac.add(pc("wizard"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	p.weapon = Catalog.weapon("dagger")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	ac.dice.forced = [2, 4]  # 2 + 4 = 6 < AC 15 → 막힘: (4 + 1) / 2 = 2
	var ev := ac.strike(p, g, p.weapon)
	check(ev.blocked, "blocked")
	eq(ev.damage, 2, "half damage")


func test_dodge_iframes() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	p.move = Vector2(0, 1)
	p.want_dodge = true
	ac.tick(1.0 / 60.0)
	eq(p.state, "dodge", "rolling")
	var hp := p.c.hp
	var ev := ac.strike(g, p, g.weapon)
	check(ev.has("dodged"), "attack passes through the roll")
	eq(p.c.hp, hp, "no damage")
	run(ac, 0.5)
	check(p.pos.y > 4.5, "rolled away (y %.2f)" % p.pos.y)


func test_monster_telegraphs_then_hits() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(6.0, 3.5), "monster")
	p.c.stats.max_hp = 200
	p.c.hp = 200
	var swings: Array = []
	var hits: Array = []
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "swing" and ev.actor == g:
			swings.append(ev)
		elif ev.type == "hit" and ev.actor == g:
			hits.append(ev))
	run(ac, 0.2)
	check(g.awake, "wakes when the party is close")
	run(ac, 3.0)
	check(not swings.is_empty(), "monster swings")
	check(swings[0].windup >= 0.5, "slow, visible windup")
	check(not hits.is_empty(), "and hits a standing target")


func test_ranged_shot_travels() -> void:
	var ac := arena()
	var p := ac.add(pc("wizard"), Vector2(2.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(8.0, 3.5), "monster")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	eq(p.weapon.id, "fire_bolt", "wizard's basic attack is Fire Bolt")
	p.facing = Vector2(1, 0)
	ac.dice.forced = [18]
	p.want_attack = true
	run(ac, 0.25)
	eq(ac.shots.size(), 1, "bolt in the air")
	run(ac, 1.0)
	eq(ac.shots.size(), 0, "bolt landed")
	check(g.c.hp < 99, "goblin burned")


func test_kill_gives_xp_and_clears_room() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster", 2)
	g.c.hp = 1
	ac.dice.forced = [15]
	ac.strike(p, g, p.weapon)
	eq(g.state, "dead", "dead")
	eq(ac.xp_pool, g.c.stats.xp, "xp pooled")
	check(ac.room_clear(2), "room clear")
	check(not ac.fighting(), "fight over")


func test_party_down_and_revive() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	p.c.hp = 1
	ac.dice.forced = [15, 5]
	ac.strike(g, p, g.weapon)
	eq(p.state, "down", "PC goes down, not dead")
	check(ac.party_down(), "whole party down")
	g.c.hp = 0
	ac.revive_party()
	eq(p.c.hp, 1, "back up at 1 HP")
	eq(p.state, "idle", "standing")


func test_ally_follows_and_fights() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(2.5, 2.5), "player")
	var a := ac.add(pc("cleric"), Vector2(8.5, 5.5), "ally")
	run(ac, 2.0)
	check(a.pos.distance_to(p.pos) < 2.2, "ally walks to the leader (%.2f)" % a.pos.distance_to(p.pos))
	var g := ac.add(foe(), Vector2(5.0, 2.5), "monster")
	g.awake = true
	g.c.stats.max_hp = 999
	g.c.hp = 999
	run(ac, 3.0)
	check(g.c.hp < 999, "ally (and goblin fight) deal damage")


func test_skills() -> void:
	var ac := arena()
	var f := ac.add(pc("fighter"), Vector2(2.5, 2.5), "player")
	f.c.hp = 3
	var sw: int = f.c.resources.second_wind
	eq(ac.use_skill(f), "", "second wind")
	check(f.c.hp > 3, "healed")
	eq(f.c.resources.second_wind, sw - 1, "spent")
	var b := ac.add(pc("barbarian"), Vector2(4.5, 2.5), "ally")
	eq(ac.use_skill(b), "", "rage")
	check(b.c.has_effect("raging"), "raging")
	run(ac, 31.0)
	check(not b.c.has_effect("raging"), "rage times out")
	var w := ac.add(pc("wizard"), Vector2(2.5, 5.5), "ally")
	var g := ac.add(foe(), Vector2(6.5, 5.5), "monster")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	w.facing = Vector2(1, 0)
	eq(ac.use_skill(w), "", "magic missile")
	check(g.c.hp < 99, "darts hit")


func test_potion() -> void:
	var ac := arena()
	var c := pc("fighter")
	c.resources["potion"] = 1
	var p := ac.add(c, Vector2(2.5, 2.5), "player")
	eq(ac.use_potion(p), "HP가 가득 찼어요", "not when full")
	p.c.hp = 2
	eq(ac.use_potion(p), "", "drink")
	check(p.c.hp > 2, "healed")
	eq(ac.use_potion(p), "물약이 없어요", "none left")


func test_monster_miss_is_blocked() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	var hp := p.c.hp
	ac.dice.forced = [2, 6]
	var ev := ac.strike(g, p, g.weapon)
	check(ev.blocked, "blocked")
	eq(p.c.hp, hp, "no damage from a monster miss")


func test_monster_windup_not_interrupted() -> void:
	# 몬스터는 준비 중에 맞아도 공격이 끊기지 않음 (치명타 제외)
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	g.awake = true
	g.state = "windup"
	g.t = 0.5
	p.facing = Vector2(1, 0)
	ac.dice.forced = [15, 4, 4]
	ac.strike(p, g, p.weapon)
	eq(g.state, "windup", "still winding up after a normal hit")
	ac.dice.forced = [20, 4, 4, 4, 4]
	ac.strike(p, g, p.weapon)
	eq(g.state, "stun", "a crit interrupts")


func test_dodge_cancels_recover_and_buffers() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	p.want_attack = true
	ac.tick(1.0 / 60.0)
	eq(p.state, "windup", "swinging")
	# 준비 중에 누른 구르기는 기억했다가 회복 동작에 들어가면 바로 구름
	p.want_dodge = true
	var t := 0.0
	while p.state != "dodge" and t < 0.5:
		ac.tick(1.0 / 60.0)
		t += 1.0 / 60.0
	eq(p.state, "dodge", "buffered dodge fires")
	check(t < ActionCombat.PC_WINDUP + HEAVY_PAD + 0.05, "dodge cancels recovery (%.2f s)" % t)


const HEAVY_PAD := ActionCombat.HEAVY_EXTRA


func test_multiattack_rolls_each() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe("ghoul"), Vector2(4.0, 3.5), "monster")
	p.c.stats.max_hp = 99
	p.c.hp = 99
	g.facing = Vector2(-1, 0)
	var hits := [0]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type in ["hit", "text"] and ev.get("target", ev.actor) == p:
			hits[0] += 1)
	ac._release(g)
	eq(hits[0], 2, "ghoul swings two claws")


func test_monster_walks_around_pillar() -> void:
	var ac := arena()
	for y in range(2, 6):
		ac.dungeon.set_tile(Vector2i(5, y), Dungeon.Tile.WALL)
	var p := ac.add(pc("fighter"), Vector2(8.5, 3.5), "player")
	var g := ac.add(foe(), Vector2(2.5, 3.5), "monster")
	g.awake = true
	p.c.stats.max_hp = 999
	p.c.hp = 999
	run(ac, 6.0)
	check(g.pos.distance_to(p.pos) < 2.0, "reached the player around the wall (dist %.2f)" % g.pos.distance_to(p.pos))


func test_ally_cleric_heals() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var cl := ac.add(pc("cleric"), Vector2(3.0, 4.5), "ally")
	var g := ac.add(foe(), Vector2(9.0, 6.0), "monster")
	g.awake = true
	p.c.hp = 2
	ac.tick(1.0 / 60.0)
	check(p.c.hp > 2, "ally cleric used Healing Word")


func test_max_two_melee_attackers() -> void:
	# 한 대상을 동시에 공격 준비하는 근접 몬스터는 최대 2마리
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(5.5, 4.0), "player")
	p.c.stats.max_hp = 999
	p.c.hp = 999
	for i in 4:
		var g := ac.add(foe(), p.pos + Vector2.from_angle(i * PI / 2) * 1.0, "monster")
		g.awake = true
	var most := 0
	for f in 300:
		ac.tick(1.0 / 60.0)
		most = maxi(most, ac.actors.filter(func(b: ActionCombat.Actor) -> bool: return b.state == "windup").size())
	check(most <= ActionCombat.MAX_MELEE_ATTACKERS, "at most 2 wind up together (got %d)" % most)
	check(most >= 1, "they still attack")


func test_target_score_prefers_hurt_caster() -> void:
	var ac := arena()
	var g := ac.add(foe(), Vector2(5.0, 4.0), "monster")
	var f := ac.add(pc("fighter"), Vector2(6.0, 4.0), "player")
	var w := ac.add(pc("wizard"), Vector2(5.0, 5.3), "ally")
	w.c.hp = 1
	check(ac.monster_target_score(g, w) > ac.monster_target_score(g, f), "a hurt caster a bit farther away is preferred")


func test_cowardly_flees() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 4.0), "player")
	var g := ac.add(foe("goblin_minion"), Vector2(4.0, 4.0), "monster")
	g.awake = true
	g.c.stats.features.append("cowardly")
	g.c.hp = 1
	seed(3)
	var fled := false
	for i in 40:
		g.flee_checked = false
		g.flee = 0.0
		ac._think_monster(g, 0.016)
		if g.flee > 0.0:
			fled = true
			check(g.move.dot(g.pos - p.pos) > 0.0, "runs away from the player")
			break
	check(fled, "a bloodied cowardly goblin sometimes flees")


func test_ally_dodges_telegraph() -> void:
	var ac := arena()
	ac.add(pc("fighter"), Vector2(2.0, 2.0), "player")
	var cl := ac.add(pc("cleric"), Vector2(5.0, 4.0), "ally")
	var g := ac.add(foe(), Vector2(6.0, 4.0), "monster")
	g.awake = true
	g.target = cl
	g.state = "windup"
	g.t = ActionCombat.MONSTER_WINDUP - 0.3
	seed(1)
	var dodged := 0
	for i in 20:
		cl.reacted.clear()
		cl.want_dodge = false
		ac._think_ally(cl)
		if cl.want_dodge:
			dodged += 1
	check(dodged >= 8 and dodged <= 19, "ally dodges about 70%% of the time (%d/20)" % dodged)


func test_ghoul_paralyzes_then_wears_off() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe("ghoul"), Vector2(4.0, 3.5), "monster")
	p.c.stats.max_hp = 99
	p.c.hp = 99
	ac.dice.forced = [20, 3, 3, 1]  # 맞힘(치명타), 피해, 내성 1 → 실패
	ac.strike(g, p, g.weapon)
	check(p.c.has_effect("paralyzed"), "fighter paralyzed")
	p.want_attack = true
	ac.tick(1.0 / 60.0)
	eq(p.state, "stun", "can't act while paralyzed")
	run(ac, ActionCombat.PARALYZE_TIME + 0.2)
	check(not p.c.has_effect("paralyzed"), "paralysis wears off")


func test_zombie_undead_fortitude() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var z := ac.add(foe("zombie"), Vector2(4.0, 3.5), "monster")
	z.c.hp = 3
	ac.dice.forced = [15, 2, 2, 20]  # 맞힘, 피해 2+2+3=7 (치명타 아님), CON 내성 20 → 버팀
	ac.strike(p, z, p.weapon)
	eq(z.c.hp, 1, "zombie stays at 1 HP")
	check(z.alive(), "still up")


func test_ghast_stench_poisons() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	ac.add(foe("ghast"), Vector2(4.0, 3.5), "monster")
	ac.dice.forced = [1]
	ac._stench(0.0)
	check(p.c.has_effect("poisoned"), "failed CON save → poisoned")


func test_shadow_drains_strength() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var s := ac.add(foe("shadow"), Vector2(4.0, 3.5), "monster")
	p.c.stats.max_hp = 99
	p.c.hp = 99
	ac.dice.forced = [19, 3, 1, 2]
	ac.strike(s, p, s.weapon)
	check(p.c.str_loss > 0, "strength drained (%d)" % p.c.str_loss)


func test_flyer_crosses_low_obstacle() -> void:
	# 날면 높이 1 이하 장애물 위로 지나가고, 걷는 몬스터는 못 지남. 높은 장애물은 둘 다 못 지남
	var ac := arena()
	ac.dungeon.obstacles[Vector2i(5, 3)] = 1.0
	ac.dungeon.obstacles[Vector2i(6, 3)] = 3.0
	var bat := ac.add(foe("swarm_bats"), Vector2(2.5, 3.5), "monster")
	var g := ac.add(foe(), Vector2(2.5, 5.5), "monster")
	check(bat.fly and not g.fly, "flying feature read")
	check(ac.passable(Vector2i(5, 3), bat), "bat over the low obstacle")
	check(not ac.passable(Vector2i(5, 3), g), "walker blocked by the low obstacle")
	check(not ac.passable(Vector2i(6, 3), bat), "tall obstacle blocks the bat")
	check(not ac.passable(Vector2i(0, 3), bat), "wall blocks the bat")


func test_ghost_walks_through_wall() -> void:
	# 비실체는 끝까지 막힌 벽을 지나 곧장 다가옴 (벽 속에서는 절반 속도), 걷는 몬스터는 못 지남
	var ac := arena()
	for y in range(1, 7):
		ac.dungeon.set_tile(Vector2i(5, y), Dungeon.Tile.WALL)
	var p := ac.add(pc("fighter"), Vector2(8.5, 3.5), "player")
	p.c.stats.max_hp = 999
	p.c.hp = 999
	var sp := ac.add(foe("specter"), Vector2(2.5, 3.5), "monster")
	var g := ac.add(foe(), Vector2(2.5, 5.5), "monster")
	sp.awake = true
	g.awake = true
	check(sp.ghost and sp.fly, "specter is incorporeal and flies")
	run(ac, 6.0)
	check(sp.pos.distance_to(p.pos) < 2.0, "specter came through the wall (dist %.2f)" % sp.pos.distance_to(p.pos))
	check(g.pos.x < 5.0, "walker stays behind the wall")


func test_monster_hp_scaled_in_action() -> void:
	# 실시간 전투의 몬스터 HP는 MONSTER_HP_K배, 파티와 원래 능력치는 그대로
	var ac := arena()
	var st := Catalog.monster("goblin_warrior")
	var base := st.max_hp
	var g := ac.add(Creature.new(st, 1), Vector2(3.5, 3.5), "monster")
	var p := ac.add(pc("fighter"), Vector2(6.5, 3.5), "player")
	eq(g.c.stats.max_hp, ceili(base * ActionCombat.MONSTER_HP_K), "monster max hp scaled")
	eq(g.c.hp, g.c.stats.max_hp, "monster starts full")
	eq(st.max_hp, base, "shared stats untouched")
	eq(p.c.hp, Catalog.pc("fighter", 1).max_hp, "party hp unchanged")


func test_large_boss_body_and_reach() -> void:
	# 대형 보스는 몸이 커서 더 멀리서 맞고 더 멀리 닿음. 섭정 독 칼날은 중독
	var ac := arena()
	var r := ac.add(foe("regent"), Vector2(3.5, 3.5), "monster")
	eq(r.radius, 0.45, "large radius")
	check(r.fly and r.c.stats.multiattack == 2, "regent flies, two stings")
	var p := ac.add(pc("fighter"), Vector2(3.5 + ActionCombat.melee_dist(p_dummy(ac), r) - 0.05, 3.5), "player")
	p.facing = Vector2.LEFT
	check(ac.aim_target(p) == r, "fighter can reach the big body from farther away")
	var hit := false
	for i in 30:
		var res := ac.strike(r, p, r.weapon)
		if res.get("damage", 0) > 0 and p.c.has_effect("poisoned"):
			hit = true
			break
		p.c.hp = p.c.stats.max_hp
	check(hit, "sting can poison")


func p_dummy(ac: ActionCombat) -> ActionCombat.Actor:
	var a := ActionCombat.Actor.new(pc("fighter"), Vector2.ZERO)
	a.weapon = ActionCombat.primary_weapon(a.c)
	return a


func test_bosses_exist() -> void:
	for id in DungeonGenerator.BOSSES:
		var s := Catalog.monster(id)
		check(s.size >= Rules.Size.LARGE and not s.model.is_empty(), "%s is large with a model" % id)
		check(ActionCombat.BOSS_SKILLS.has(id), "%s has a skill" % id)


## 보스를 세우고 기술 예고 → 끝까지 돌림. 대상들은 움직이지 않음 (brain player는 생각하지 않음)
func boss_skill_run(id: String, targets: Array) -> Array:
	var ac := arena()
	var b := ac.add(foe(id), Vector2(3.5, 4.0), "monster")
	b.awake = true
	var out := []
	for p in targets:
		var a := ac.add(pc("fighter", 5), p, "player")
		a.c.hp = 999
		a.c.stats = a.c.stats.duplicate()
		a.c.stats.max_hp = 999
		out.append(a)
	ac.start_boss_skill(b, out[0])
	return [ac, b, out]


func test_boss_toll_hits_circle_only() -> void:
	var r := boss_skill_run("bellwarden", [Vector2(5.0, 4.0), Vector2(8.5, 4.0)])
	var ac: ActionCombat = r[0]
	var b: ActionCombat.Actor = r[1]
	eq(b.state, "ability", "toll telegraphs")
	check(ac.skill_area_has(b, Vector2(5.0, 4.0), 0.3) and not ac.skill_area_has(b, Vector2(8.5, 4.0), 0.3), "circle area")
	var hits := []
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "hit" and ev.get("skill", "") == "toll":
			hits.append(ev.target))
	run(ac, 1.3)
	eq(hits.size(), 1, "only the near one is hit")
	check(hits[0] == r[2][0] and r[2][0].c.hp < 999, "near one takes thunder damage")
	eq(r[2][1].c.hp, 999, "far one untouched")
	check(b.ability_cd > 5.0, "cooldown started")


func test_boss_skill_dodged_with_iframes() -> void:
	var r := boss_skill_run("bellwarden", [Vector2(5.0, 4.0)])
	var ac: ActionCombat = r[0]
	var p: ActionCombat.Actor = r[2][0]
	run(ac, 1.1)
	p.iframe = 0.3
	run(ac, 0.2)
	eq(p.c.hp, 999, "iframe avoids the toll")


func test_boss_sonar_cone_front_only() -> void:
	# 앞쪽 부채꼴만, 실패하면 기절
	var r := boss_skill_run("cantor", [Vector2(7.0, 4.0), Vector2(1.0, 4.0)])
	var ac: ActionCombat = r[0]
	var front: ActionCombat.Actor = r[2][0]
	var back: ActionCombat.Actor = r[2][1]
	var stunned := [false]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "text" and ev.text == "기절!":
			stunned[0] = true)
	run(ac, 1.05)
	check(front.c.hp < 999, "front takes psychic damage")
	eq(back.c.hp, 999, "behind is safe")
	if stunned[0]:
		eq(front.state, "stun", "failed save stuns")


func test_boss_dive_lands_on_marked_spot() -> void:
	# 급강하: 예고한 자리로 돌진. 대상이 비키면 안 맞음
	var r := boss_skill_run("regent", [Vector2(8.0, 4.0)])
	var ac: ActionCombat = r[0]
	var b: ActionCombat.Actor = r[1]
	var p: ActionCombat.Actor = r[2][0]
	p.pos = Vector2(8.0, 6.8)  # 예고 뒤 비킴
	run(ac, 2.0)
	check(b.pos.distance_to(Vector2(8.0, 4.0)) < 0.4, "regent landed on the marked spot")
	eq(p.c.hp, 999, "moved away, not hit")
	var r2 := boss_skill_run("regent", [Vector2(8.0, 4.0)])
	run(r2[0], 2.0)
	check(r2[2][0].c.hp < 999, "standing still gets hit")


func test_boss_uses_skill_in_fight() -> void:
	var ac := arena()
	var b := ac.add(foe("bellwarden"), Vector2(3.5, 4.0), "monster")
	var p := ac.add(pc("fighter", 3), Vector2(5.5, 4.0), "player")
	ac.wake_room(-1)
	var used := [0]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "ability":
			used[0] += 1)
	p.c.hp = 999
	run(ac, 12.0)
	check(used[0] >= 1, "boss uses its skill within a fight")


func test_boss_web_at_target_stuns() -> void:
	# 실 그물: 돌진 없이 대상 발밑 둘레. 보스 자신 둘레가 아님
	var r := boss_skill_run("silkgrafter", [Vector2(8.0, 4.0), Vector2(4.5, 4.0)])
	var ac: ActionCombat = r[0]
	var b: ActionCombat.Actor = r[1]
	check(ac.skill_area_has(b, Vector2(8.0, 4.0), 0.3) and not ac.skill_area_has(b, Vector2(4.5, 4.0), 0.3), "area at target")
	run(ac, 1.2)
	check(b.pos.distance_to(Vector2(3.5, 4.0)) < 0.3, "grafter stays put")
	check(r[2][0].c.hp < 999 and r[2][1].c.hp == 999, "only the target spot is hit")


func test_action_surge_halves_swing() -> void:
	var ac := arena()
	var f := ac.add(pc("fighter", 2), Vector2(3.5, 3.5), "player")
	eq(ac.use_skill2(f), "", "action surge works")
	check(f.c.has_effect("surging"), "surging")
	f.want_attack = true
	run(ac, 1.0 / 60.0)
	var full_w := ActionCombat.PC_WINDUP + (ActionCombat.HEAVY_EXTRA if f.weapon.heavy else 0.0)
	check(f.t < full_w * ActionCombat.SURGE_K + 0.02, "windup halved")
	f.skill_cd = 0.0
	check(ac.use_skill2(f) != "", "only once per rest")
	run(ac, ActionCombat.SURGE_TIME + 0.2)
	check(not f.c.has_effect("surging"), "wears off")


func test_sneak_attack_with_ally_adjacent() -> void:
	var ac := arena()
	var r := ac.add(pc("rogue", 3), Vector2(3.5, 3.5), "player")
	var g := ac.add(foe("goblin_warrior"), Vector2(4.4, 3.5), "monster")
	g.c.hp = 999
	g.target = r
	var w := r.weapon
	check(w.finesse or w.ranged, "rogue weapon finesse")
	check(not ac.can_sneak(r, g, w), "alone and targeted: no sneak")
	var ally := ac.add(pc("fighter", 1), Vector2(4.4, 4.4), "ally")
	check(ac.can_sneak(r, g, w), "ally next to target: sneak")
	var got := [false]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "text" and str(ev.text).begins_with("급소"):
			got[0] = true)
	for i in 40:
		r.sneak_cd = 0.0
		ac.strike(r, g, w)
		if got[0]:
			break
	check(got[0] and r.sneak_cd > 0.0, "sneak lands and goes on cooldown")
	check(not ac.can_sneak(r, g, w), "cooldown blocks the next")
	ally.pos = ally.pos


func test_turn_undead_makes_flee() -> void:
	var ac := arena()
	var c := ac.add(pc("cleric", 2), Vector2(3.5, 3.5), "player")
	var z := ac.add(foe("skeleton"), Vector2(6.0, 3.5), "monster")
	z.awake = true
	var turned := false
	for i in 30:
		c.c.resources["channel"] = 1
		c.skill_cd = 0.0
		z.timers.erase("turned")
		z.flee = 0.0
		eq(ac.use_skill2(c), "", "turn undead used")
		if z.timers.has("turned"):
			turned = true
			break
	check(turned and z.flee > 0.0, "skeleton flees")
	var d0 := z.pos.distance_to(c.pos)
	run(ac, 1.0)
	check(z.pos.distance_to(c.pos) > d0, "runs away")


func test_spiritual_weapon_attacks() -> void:
	var ac := arena()
	var c := ac.add(pc("cleric", 3), Vector2(2.5, 3.5), "player")
	var g := ac.add(foe("goblin_warrior"), Vector2(7.5, 3.5), "monster")
	g.awake = true
	g.c.hp = 999
	eq(ac.use_skill2(c), "", "no undead → spiritual weapon")
	eq(ac.spirits.size(), 1, "spirit made")
	check(ac.use_skill2(c) != "", "only one at a time")
	var hits := [0]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "hit" and ev.actor == c:
			hits[0] += 1)
	g.c.stats = g.c.stats.duplicate()
	g.c.stats.speed = 0
	run(ac, 4.0)
	check(hits[0] >= 2, "spirit flew over and hit repeatedly")


func test_burning_hands_cone() -> void:
	var ac := arena()
	var w := ac.add(pc("wizard", 1), Vector2(3.5, 3.5), "player")
	w.facing = Vector2.RIGHT
	var a1 := ac.add(foe("goblin_minion"), Vector2(5.0, 3.5), "monster")
	var a2 := ac.add(foe("goblin_minion"), Vector2(5.5, 4.2), "monster")
	var back := ac.add(foe("goblin_minion"), Vector2(1.5, 3.5), "monster")
	check(ac.burn_targets(w).size() == 2, "two in the cone")
	var hp_back := back.c.hp
	eq(ac.use_skill2(w), "", "burning hands")
	check(a1.c.hp < a1.c.stats.max_hp or a1.state == "dead", "front burned")
	eq(back.c.hp, hp_back, "behind safe")
	a2.pos = a2.pos


func test_reckless_gives_advantage_both_ways() -> void:
	var ac := arena()
	var b := ac.add(pc("barbarian", 2), Vector2(3.5, 3.5), "player")
	var g := ac.add(foe("goblin_warrior"), Vector2(4.4, 3.5), "monster")
	eq(ac.use_skill2(b), "", "reckless on")
	check(b.c.has_effect("reckless"), "effect")
	# 이점이면 굴림 두 개: 높은 쪽이 평균적으로 높음
	var hits := [0, 0]
	g.c.hp = 9999
	b.c.hp = 9999
	for i in 200:
		var r1 := ac.strike(b, g, b.weapon)
		if r1.get("damage", 0) > 0 and not r1.get("blocked", false):
			hits[0] += 1
		var r2 := ac.strike(g, b, g.weapon)
		b.iframe = 0.0
		if r2.get("damage", 0) > 0:
			hits[1] += 1
	check(hits[0] > 120 and hits[1] > 100, "both sides hit more often (%d, %d)" % hits)


func test_divine_smite_adds_radiant() -> void:
	var ac := arena()
	var p := ac.add(pc("paladin", 2), Vector2(3.5, 3.5), "player")
	var z := ac.add(foe("skeleton"), Vector2(4.4, 3.5), "monster")
	z.c.hp = 9999
	eq(ac.use_skill2(p), "", "smite ready")
	var got := [false]
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "text" and str(ev.text).begins_with("강타"):
			got[0] = true)
	for i in 30:
		ac.strike(p, z, p.weapon)
		if got[0]:
			break
	check(got[0] and not p.c.has_effect("smite_ready"), "smite lands once and is spent")


func test_thunderwave_pushes() -> void:
	var ac := arena()
	var d := ac.add(pc("druid", 1), Vector2(5.5, 3.5), "player")
	var g1 := ac.add(foe("goblin_minion"), Vector2(6.4, 3.5), "monster")
	var g2 := ac.add(foe("goblin_minion"), Vector2(4.6, 3.5), "monster")
	var far := ac.add(foe("goblin_minion"), Vector2(9.5, 3.5), "monster")
	var hp_far := far.c.hp
	eq(ac.use_skill2(d), "", "thunderwave")
	check((g1.c.hp < g1.c.stats.max_hp or g1.state == "dead") and (g2.c.hp < g2.c.stats.max_hp or g2.state == "dead"), "both near hit")
	eq(far.c.hp, hp_far, "far untouched")


func test_hellish_rebuke_burns_attacker() -> void:
	var ac := arena()
	var w := ac.add(pc("warlock", 1), Vector2(3.5, 3.5), "player")
	var g := ac.add(foe("goblin_warrior"), Vector2(4.4, 3.5), "monster")
	g.c.hp = 999
	w.c.hp = 999
	eq(ac.use_skill2(w), "", "rebuke ready")
	for i in 40:
		ac.strike(g, w, g.weapon)
		if not w.c.has_effect("rebuke"):
			break
	check(not w.c.has_effect("rebuke") and g.c.hp < 999, "attacker burned")


func test_ranger_cure_and_monk_patient() -> void:
	var ac := arena()
	var r := ac.add(pc("ranger", 2), Vector2(3.5, 3.5), "player")
	var f := ac.add(pc("fighter", 2), Vector2(4.5, 3.5), "ally")
	f.c.hp = 3
	eq(ac.use_skill2(r), "", "cure wounds")
	check(f.c.hp > 3, "ally healed")
	var m := ac.add(pc("monk", 2), Vector2(6.5, 3.5), "ally")
	eq(ac.use_skill2(m), "", "patient defense")
	check(m.c.has_effect("patient"), "dodging")


func test_sleeping_monster_idles_and_notices() -> void:
	var d := Dungeon.new(30, 8)
	for y in range(1, 7):
		for x in range(1, 29):
			d.set_tile(Vector2i(x, y), Dungeon.Tile.FLOOR)
	var ac := ActionCombat.new(d, Dice.new(1))
	var p := ac.add(pc("fighter"), Vector2(2.5, 3.5), "player")
	var g := ac.add(foe(), Vector2(20.5, 3.5), "monster")
	var far := 0.0
	var moved := false
	for i in 60 * 30:
		ac.tick(1.0 / 60.0)
		far = maxf(far, g.pos.distance_to(g.home))
		moved = moved or far > 0.2
	check(not g.awake, "far away: still asleep")
	check(moved, "wanders a little before waking")
	check(far <= ActionCombat.IDLE_WANDER + 0.3, "but stays near its spot (%.2f)" % far)
	# 깨는 거리보다 조금 먼 곳: 쳐다보기만
	p.pos = g.pos + Vector2(-(ActionCombat.WAKE_RANGE + 1.5), 0)
	run(ac, 2.0)
	check(not g.awake, "notice range does not wake")
	check(g.facing.dot((p.pos - g.pos).normalized()) > 0.9, "turns to look at the hero")
	p.pos = g.pos + Vector2(-3.0, 0)
	run(ac, 0.2)
	check(g.awake, "closer: wakes")


func test_crowded_monsters_fight_worse() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	p.c.stats.max_hp = 999
	p.c.hp = 999
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	ac.dice.forced = [19, 6]
	var alone: Dictionary = ac.strike(g, p, g.weapon)
	eq(ac.crowded(g), 0, "alone: not crowded")
	var g2 := ac.add(foe(), Vector2(4.0, 4.1), "monster")
	var g3 := ac.add(foe(), Vector2(4.0, 2.9), "monster")
	eq(ac.crowded(g), 2, "two pressed against it")
	eq(ac.crowded(p), 0, "heroes are never cramped")
	ac.dice.forced = [19, 6]
	var cramped: Dictionary = ac.strike(g, p, g.weapon)
	check(cramped.damage < alone.damage, "cramped hits softer (%d < %d)" % [cramped.damage, alone.damage])
	g2.pos = Vector2(6.0, 5.5)
	g3.pos = Vector2(6.0, 1.5)
	eq(ac.crowded(g), 0, "spread out: back to full strength")


func test_monsters_keep_personal_space() -> void:
	var d := Dungeon.new(20, 14)
	for y in range(1, 13):
		for x in range(1, 19):
			d.set_tile(Vector2i(x, y), Dungeon.Tile.FLOOR)
	var ac := ActionCombat.new(d, Dice.new(1))
	var p := ac.add(pc("fighter"), Vector2(3.5, 7.0), "player")
	p.c.stats.max_hp = 999
	p.c.hp = 999
	var gs: Array = []
	for i in 5:
		var g := ac.add(foe(), Vector2(14.0 + (i % 2) * 0.62, 6.0 + i * 0.5), "monster")
		g.awake = true
		gs.append(g)
	var close_t := 0.0
	var t := 0.0
	while t < 6.0:
		ac.tick(1.0 / 60.0)
		t += 1.0 / 60.0
		if t > 1.5:
			for g in gs:
				if ac.crowded(g) > 0:
					close_t += 1.0 / 60.0 / gs.size()
	print("  crowded time per monster: %.2fs / 4.5s" % close_t)
	check(p.c.hp < 999, "but they still close in and fight")
	check(close_t < 1.2, "monsters rarely press together (%.2fs of 4.5s each)" % close_t)


func test_monster_windup_follows_its_attack_animation() -> void:
	var ac := arena()
	ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	g.windup = 0.42
	g.awake = true
	g.want_attack = true
	ac._step(g, 0.0)
	eq(g.state, "windup", "starts winding up")
	check(absf(g.t - 0.42) < 0.001, "uses its own windup (%.2f)" % g.t)
	g.windup = 0.0
	eq(ActionCombat.windup_of(g), ActionCombat.MONSTER_WINDUP, "falls back to the default")
	# 모델에서 잰 닿는 순간 (모델 파일이 있을 때만)
	var m = load("res://scripts/character_model.gd").new()
	m.setup("qhero/puglin_warrior", 1.0, "")
	if m.anim and m.skeleton:
		var s: float = m.strike_time("attack-melee-right")
		var length: float = m.anim.get_animation(m._names["attack-melee-right"]).length
		check(s > 0.2 and s < length * 0.6, "strike lands mid-swing (%.2f of %.2f)" % [s, length])
	m.free()


func test_sleeping_patroller_walks_out_and_back() -> void:
	var d := Dungeon.new(30, 8)
	for y in range(1, 7):
		for x in range(1, 29):
			d.set_tile(Vector2i(x, y), Dungeon.Tile.FLOOR)
	var ac := ActionCombat.new(d, Dice.new(1))
	ac.add(pc("fighter"), Vector2(2.5, 3.5), "player")
	var g := ac.add(foe(), Vector2(20.5, 3.5), "monster")
	g.patrol = Vector2(26.5, 3.5)
	var reached_end := false
	var back_home := false
	for i in 60 * 40:
		ac.tick(1.0 / 60.0)
		if g.pos.distance_to(g.patrol) < 0.5:
			reached_end = true
		if reached_end and g.pos.distance_to(g.home) < 0.5:
			back_home = true
	check(not g.awake, "still asleep while patrolling")
	check(reached_end, "walks to the end of its beat")
	check(back_home, "and comes back")


func test_hit_sound_body() -> void:
	var AL = load("res://scripts/action_layer.gd")
	eq(AL.body_of(foe("goblin_warrior")), "flesh", "goblin is flesh")
	eq(AL.body_of(foe("skeleton")), "bone", "skeleton is bone")
	eq(AL.body_of(foe("animated_armor")), "metal", "animated armor is metal")


func test_melee_release_emits_slash() -> void:
	var ac := arena()
	var p := ac.add(pc("fighter"), Vector2(3.0, 3.5), "player")
	var g := ac.add(foe(), Vector2(4.0, 3.5), "monster")
	g.c.stats.max_hp = 99
	g.c.hp = 99
	p.facing = Vector2(1, 0)
	var slashes: Array = []
	ac.event.connect(func(ev: Dictionary) -> void:
		if ev.type == "slash":
			slashes.append(ev))
	p.want_attack = true
	run(ac, 0.5)
	eq(slashes.size(), 1, "one slash trail per swing")
	check(slashes[0].hit, "the slash connected")
	check(slashes[0].reach > 0.5, "reach is given")


func test_corpse_kind_by_creature() -> void:
	eq(Corpse.kind_of(foe("skeleton")), "bones", "skeleton scatters into bones")
	eq(Corpse.kind_of(foe("animated_armor")), "scrap", "armor falls apart")
	eq(Corpse.kind_of(foe("winterscion")), "splinter", "plant splinters")
	eq(Corpse.kind_of(foe("goblin_warrior")), "ragdoll", "goblin ragdolls")
	eq(Corpse.kind_of(foe("wolf")), "ragdoll", "wolf ragdolls")
	eq(Corpse.kind_of(foe("specter")), "fade", "specter fades away")
	eq(Corpse.kind_of(foe("shadow")), "fade", "shadow fades away")
	eq(Corpse.kind_of(foe("swarm_rats")), "lie", "swarm just lies down")


func test_corpse_pieces_from_models() -> void:
	var CM = load("res://scripts/character_model.gd")
	var sk = CM.new()
	sk.setup("dark/skeleton")
	if sk.skeleton == null:  # 모델 파일이 없으면 건너뜀
		sk.free()
		return
	var bones: Array = Corpse._shatter_data(sk, "bones")
	check(bones.size() >= 10 and bones.size() <= 20, "skeleton breaks into 10..20 pieces (got %d)" % bones.size())
	sk.free()
	var gb = CM.new()
	gb.setup("qhero/puglin")
	if gb.skeleton == null:
		gb.free()
		return
	var rag: Array = Corpse._rag_data(gb)
	check(rag.size() >= 8 and rag.size() <= Corpse.SPLIT.ragdoll[0], "goblin ragdoll has 8..14 bodies (got %d)" % rag.size())
	var names := []
	for g in rag:
		names.append(gb.skeleton.get_bone_name(g.bone).to_lower())
	check(names.any(func(n: String) -> bool: return n.contains("head")), "ragdoll has a head body")
	check(names.any(func(n: String) -> bool: return n.contains("pelvis") or n.contains("hips")), "ragdoll has a pelvis body")
	gb.free()


func test_gait_speed_and_foot_plant() -> void:
	var CM = load("res://scripts/character_model.gd")
	var m = CM.new()
	m.setup("qhero/fighter")
	if m.skeleton == null:  # 모델 파일이 없으면 건너뜀
		m.free()
		return
	var w: float = m.gait_speed("walk")
	var r: float = m.gait_speed("sprint")
	check(w > 0.3 and w < 1.2, "walk gait speed is human-like (%.2f)" % w)
	check(r > w * 1.5, "sprint gait is faster than walk (%.2f vs %.2f)" % [r, w])
	check(m._plant != null, "two-legged hero gets a foot plant")
	# 걷는 빠르기 맞춤: 실제 빠르기 / 동작 빠르기 (한계 안)
	m.set_base("sprint")
	m.speed = r * 2.0
	check(absf(m._loco_scale() - 2.0) < 0.01, "sprint plays twice as fast when moving twice the gait speed")
	m.speed = r * 10.0
	eq(m._loco_scale(), CM.LOCO_MAX, "playback speed is capped")
	m.play_once("attack-melee-right")
	eq(m._loco_scale(), 1.0, "one-shot actions keep their own speed")
	m.free()
	var wolf = CM.new()
	wolf.setup("animals/wolf")
	check(wolf._plant == null, "four-legged wolf gets no foot plant")
	check(wolf.gait_speed("walk") > 0.0, "wolf walk speed is measured from its leg IK bones")
	wolf.free()
