extends SceneTree
## v3.0 M1 关卡框架自检（headless，无 UI）。
##
## 用法：
##   godot --headless --path . -s res://tools/level_check.gd
##
## 覆盖：8 种目标判定与 0–3 印、未知类型拒绝、30% 结转公式、关前快照与重试、
## 重玩旧关不覆盖主进度、品项隔离、存档读写与损坏回退。

var fails: Array = []
var checks := 0


func _initialize() -> void:
	var main_script = load("res://src/main.gd")
	var balance: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/balance.json"))
	var content: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/content.json"))

	var g = _new_game(main_script, balance, content)
	_check_goals()
	_check_m2_goals()
	_check_stamps()
	_check_carryover()
	_check_stock_carryover(g)
	_check_level_config(g)
	_check_level_guests(main_script, balance, content)
	_check_item_isolation(g)
	_check_snapshot_and_retry(g)
	_check_replay_keeps_progress(g)
	_check_unknown_type(main_script, balance, content)
	_check_m2_mechanics(main_script, balance, content)
	_check_old_save_compat(main_script, balance, content)
	_check_save_roundtrip()
	_check_corrupt_save()

	g.free()
	print("")
	if fails.is_empty():
		print("[level_check] PASS · %d 项检查" % checks)
		quit(0)
	else:
		for f in fails:
			printerr("[level_check] FAIL · %s" % f)
		print("[level_check] FAIL · %d / %d 项检查未通过" % [fails.size(), checks])
		quit(1)


func _new_game(main_script: GDScript, balance: Dictionary, content: Dictionary) -> Node:
	var g = main_script.new()
	g.balance = balance
	g.save_enabled = false
	g._apply_content(content)
	g.run_seed = 1
	g.reset_run()
	g.rng.seed = 1
	return g


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		fails.append(what)


func eq(a, b, what: String) -> void:
	checks += 1
	if a != b:
		fails.append("%s（期望 %s，实际 %s）" % [what, str(b), str(a)])


func _base_summary() -> Dictionary:
	return {
		"rent_paid": true,
		"end_cash": 6000,
		"rep": 3.4,
		"total_sold": 26,
		"total_gross": 9000,
		"nostock_days": 2,
		"nostock_streak_max": 1,
		"daily_commit_done": 2,
		"guest_fulfilled": ["wang"],
		"guest_broken": [],
		"guests_met": [],
		"guests_lost": [],
		"event_days": {},
		"bankrupt": false,
	}


func _check_goals() -> void:
	var s := _base_summary()
	var cases := [
		[{"type": "rent_paid", "target": 1}, true],
		[{"type": "total_sold", "target": 24}, true],
		[{"type": "total_sold", "target": 27}, false],
		[{"type": "min_rep", "target": 3.3}, true],
		[{"type": "min_rep", "target": 3.401}, false],
		[{"type": "min_end_cash", "target": 6000}, true],
		[{"type": "min_end_cash", "target": 6001}, false],
		[{"type": "nostock_days_min", "target": 2}, true],
		[{"type": "nostock_days_min", "target": 3}, false],
		[{"type": "guest_specific_fulfilled", "guest_id": "wang", "target": 1}, true],
		[{"type": "guest_specific_fulfilled", "guest_id": "zhou", "target": 1}, false],
		[{"type": "guest_zero_breach_and_min", "target": 1}, true],
		[{"type": "guest_zero_breach_and_min", "target": 2}, false],
		[{"type": "daily_commit_done_min", "target": 2}, true],
		[{"type": "daily_commit_done_min", "target": 3}, false],
	]
	for c in cases:
		eq(bool(LevelGoals.evaluate(c[0], s)["done"]), bool(c[1]),
			"目标 %s=%s 判定" % [c[0]["type"], str(c[0].get("target", ""))])
	ok(LevelGoals.M1_TYPES.size() == 8, "M1 目标类型应为 8 种")
	ok(LevelGoals.is_known("daily_commit_done_min"), "daily_commit_done_min 应已实现")
	ok(not LevelGoals.is_known("not_a_type"), "未知类型不应通过 is_known")
	var text: String = LevelGoals.format_progress({"type": "total_sold", "target": 24}, s)
	eq(text, "Sold 26 / 24 items", "进度文本 total_sold")


func _check_m2_goals() -> void:
	var s := _base_summary()
	s["nostock_streak_max"] = 2
	s["total_gross"] = 16500
	s["guests_met"] = ["chen"]
	s["event_days"] = {"rush_hour": {"survived": false, "stockouts": 3}}
	var cases := [
		[{"type": "nostock_streak", "target": 2}, true],
		[{"type": "nostock_streak", "target": 3}, false],
		[{"type": "total_gross", "target": 16500}, true],
		[{"type": "total_gross", "target": 16501}, false],
		[{"type": "guest_fulfilled_min", "target": 1}, true],
		[{"type": "guest_fulfilled_min", "target": 2}, false],
		[{"type": "event_survived", "event_id": "rush_hour", "max_stockouts": 3, "target": 1}, true],
		[{"type": "event_survived", "event_id": "rush_hour", "max_stockouts": 2, "target": 1}, false],
		[{"type": "event_survived", "event_id": "rain", "max_stockouts": 3, "target": 1}, false],
		[{"type": "guest_zero_breach_and_met", "guest_id": "chen", "target": 1}, true],
		[{"type": "guest_zero_breach_and_met", "guest_id": "wang", "target": 1}, false],
	]
	for c in cases:
		eq(bool(LevelGoals.evaluate(c[0], s)["done"]), bool(c[1]),
			"M2 目标 %s 判定" % c[0]["type"])
	var broken := s.duplicate(true)
	broken["guest_broken"] = ["wang"]
	ok(not bool(LevelGoals.evaluate(
		{"type": "guest_zero_breach_and_met", "guest_id": "chen", "target": 1}, broken)["done"]),
		"有违约时小陈印不成立")
	var lost := s.duplicate(true)
	lost["guests_met"] = []
	ok(not bool(LevelGoals.evaluate(
		{"type": "guest_zero_breach_and_met", "guest_id": "chen", "target": 1}, lost)["done"]),
		"小陈流失时小陈印不成立")
	eq(LevelGoals.M2_TYPES.size(), 5, "M2 目标类型应为 5 种")
	eq(LevelGoals.known_types().size(), 13, "M1+M2 目标类型应为 13 种")
	ok(LevelGoals.validate_goal({"type": "event_survived", "target": 1}).size() == 2,
		"event_survived 缺 event_id / max_stockouts 应报错")
	eq(LevelGoals.format_progress({"type": "nostock_streak", "target": 2}, s),
		"Zero-stockout streak 2 / 2 days", "进度文本 nostock_streak")
	eq(LevelGoals.format_progress({"type": "total_gross", "target": 16500}, s),
		"Gross $165.00 / $165.00", "进度文本 total_gross")


func _check_stamps() -> void:
	var s := _base_summary()
	var lv := {
		"primary_goals": [{"type": "total_sold", "target": 24}],
		"stamp_rules": {
			"stamp2": {"type": "min_end_cash", "target": 5500},
			"stamp3": {"type": "nostock_days_min", "target": 1},
		},
	}
	var f := LevelGoals.stamp_flags(lv, s)
	eq(int(f["count"]), 3, "三印全达成")
	# 主目标失败：固定 0 印，第 2/3 印不发放。
	var bad := s.duplicate(true)
	bad["total_sold"] = 10
	var f0 := LevelGoals.stamp_flags(lv, bad)
	eq(int(f0["count"]), 0, "主目标失败应为 0 印")
	ok(not bool(f0["stamp2"]) and not bool(f0["stamp3"]), "主目标失败不发第 2/3 印")
	# 第 2/3 印独立：只缺第 2 印。
	var s1 := s.duplicate(true)
	s1["end_cash"] = 1000
	var f1 := LevelGoals.stamp_flags(lv, s1)
	eq(int(f1["count"]), 2, "只缺第 2 印应为 2 印")
	ok(bool(f1["stamp3"]), "第 3 印独立成立")
	# 只缺第 3 印。
	var s2 := s.duplicate(true)
	s2["nostock_days"] = 0
	var f2 := LevelGoals.stamp_flags(lv, s2)
	eq(int(f2["count"]), 2, "只缺第 3 印应为 2 印")
	ok(bool(f2["stamp2"]), "第 2 印独立成立")


func _check_carryover() -> void:
	var cfg := {"cash_ratio": 0.30}
	var lv12 := {"start_money_base": 4000, "start_money_min": 3800, "start_money_max": 6500}
	eq(LevelGoals.carryover_cash(lv12, 0, cfg), 4000, "无前关余钱用 base")
	eq(LevelGoals.carryover_cash(lv12, -500, cfg), 4000, "负余钱不加成")
	eq(LevelGoals.carryover_cash(lv12, 4200, cfg), 5260, "4000+floor(4200*0.3)=5260")
	eq(LevelGoals.carryover_cash(lv12, 8000, cfg), 6400, "4000+2400=6400")
	eq(LevelGoals.carryover_cash(lv12, 10000, cfg), 6500, "封顶 6500")
	var lv13 := {"start_money_base": 4000, "start_money_min": 3800, "start_money_max": 6800}
	eq(LevelGoals.carryover_cash(lv13, 1, cfg), 4000, "floor(1*0.3)=0")


func _check_stock_carryover(g: Node) -> void:
	# 配置：生料继承单独封顶 10 蛋 / 10 肉。
	var caps = g.carryover_cfg.get("carry_stock_max", {})
	eq(int((caps as Dictionary).get("egg", 0)), 10, "继承封顶 蛋 10")
	eq(int((caps as Dictionary).get("meat", 0)), 10, "继承封顶 肉 10")
	eq(bool(g.carryover_cfg.get("carry_raw_stock", false)), true, "开启生料跨关继承")
	eq(bool(g.carryover_cfg.get("reset_packed", false)), true, "打包区关末清零")

	g.campaign = {"last_end_cash": 9000, "rep": 2.5, "guest_relations": {}}
	g.level_records = {}
	g.current_level_id = "1-1"
	g.unlocked_levels = ["1-1"]
	ok(g.start_level("1-1"), "1-1 可开始（生料继承用例）")
	eq(g.inherited_egg, 0, "首关没有继承生料（用默认起始备货）")
	eq(g.stock_egg, 8, "首关默认 8 蛋")

	# 末日夜收摊：剩 14 蛋 / 3 肉，打包区还有 2 份蛋肠未售。
	g.money = 9000
	g.run_sold = 40
	g.run_income = 60000
	g.run_cost = 25000
	g.level_day_stockouts = [0, 0, 0]
	g.stock_egg = 14
	g.stock_meat = 3
	g.packed = {"egg": 2}
	g.accepted = []
	g._finish_level()
	ok(bool(g.level_result["cleared"]), "1-1 通关（生料继承用例）")
	eq(int(g.level_result["next_stock_egg"]), 10, "生料继承封顶 10 蛋（剩 14）")
	eq(int(g.level_result["next_stock_meat"]), 3, "肉生料继承 3")
	eq(int(g.campaign["carry_stock_egg"]), 10, "campaign 写入继承蛋")
	eq(int(g.campaign["carry_stock_meat"]), 3, "campaign 写入继承肉")
	eq(int(g.waste_units), 2, "关末打包区未售结算为 waste")
	ok(g.packed.is_empty(), "打包区关末清零")
	eq(g.current_level_id, "1-2", "通关推进到 1-2")

	# 下一关开局：继承生料直接可用、不重复扣款、写进 pre_snapshot。
	ok(g.start_level("1-2"), "1-2 可开始（继承生料）")
	eq(g.inherited_egg, 10, "1-2 继承蛋 10")
	eq(g.inherited_meat, 3, "1-2 继承肉 3")
	eq(g.stock_egg, 10, "1-2 开局库存 10 蛋")
	eq(g.stock_meat, 3, "1-2 开局库存 3 肉")
	eq(g._prep_cost(), 0, "纯继承库存不重复扣款")
	var snap: Dictionary = g.level_records["1-2"]["pre_snapshot"]
	eq(bool(snap.get("stock_from_carry", false)), true, "pre_snapshot 标记继承")
	eq(int(snap["stock_egg"]), 10, "pre_snapshot 含继承蛋")
	eq(int(snap["stock_meat"]), 3, "pre_snapshot 含继承肉")
	# 在继承基础上加买 2 蛋：只为多出的 2 份付钱。
	g.stock_egg = 12
	eq(g._prep_cost(), 2 * int(g._unit_cost("egg")), "超出继承部分才扣款")

	# 失败重打：恢复到关前快照里的生料。
	g.money = 100
	g.rep = 1.0
	g.level_bankrupt = true
	g._finish_level()
	ok(g.start_level("1-2"), "1-2 重打")
	eq(g.inherited_egg, 10, "重打恢复关前继承蛋")
	eq(g.stock_egg, 10, "重打恢复关前生料库存")


func _check_level_config(g: Node) -> void:
	eq(g.level_order, ["1-1", "1-2", "1-3", "1-4", "1-5", "1-6"], "章节关卡顺序")
	for lid in ["1-1", "1-2", "1-3"]:
		var cfg: Dictionary = g.level_by_id[lid]
		eq(cfg["unlocked_items"], ["egg", "meat", "mixed"], "%s 仅 3 基础品项" % lid)
		eq(int(cfg["days"]), 3, "%s 三天" % lid)
	eq(g.level_by_id["1-4"]["unlocked_items"], ["egg", "meat", "mixed", "double_egg"],
		"1-4 解锁双蛋肠")
	eq(g.level_by_id["1-5"]["unlocked_items"], ["egg", "meat", "mixed", "double_egg", "double_meat"],
		"1-5 解锁双肉肠")
	eq(g.level_by_id["1-6"]["unlocked_items"], ["egg", "meat", "mixed", "double_egg", "double_meat"],
		"1-6 全 5 品项")
	eq(int(g.level_by_id["1-1"]["rent"]), 0, "1-1 免租")
	eq(int(g.level_by_id["1-2"]["rent"]), 8000, "1-2 房租 ¥80")
	eq(int(g.level_by_id["1-3"]["rent"]), 6000, "1-3 软租 ¥60")
	eq(int(g.level_by_id["1-4"]["rent"]), 8500, "1-4 房租 ¥85")
	eq(int(g.level_by_id["1-5"]["rent"]), 9500, "1-5 房租 ¥95")
	eq(int(g.level_by_id["1-6"]["rent"]), 11500, "1-6 房租 ¥115")
	eq(bool(g.level_by_id["1-3"]["enable_daily_commitments"]), true, "1-3 启用每日承诺")
	eq(String(g.level_by_id["1-3"]["stamp_rules"]["stamp2"]["type"]),
		"daily_commit_done_min", "1-3 第 2 印为每日承诺")
	eq(String(g.level_by_id["1-4"]["primary_goals"][0]["type"]), "nostock_days_min",
		"1-4 主目标为至少 1 天零断货")
	eq(int(g.level_by_id["1-4"]["primary_goals"][0]["target"]), 1, "1-4 零断货天数为 1")
	var ev5: Dictionary = g.level_by_id["1-5"]["primary_goals"][0]
	eq(String(ev5["type"]), "event_survived", "1-5 主目标含早高峰事件")
	eq(String(ev5["event_id"]), "rush_hour", "1-5 事件为 rush_hour")
	eq(int(ev5["max_stockouts"]), 3, "1-5 早高峰失客上限 3")
	eq(g.level_by_id["1-5"]["event_pools"]["2"], ["rush_hour"], "1-5 第 2 天固定早高峰")
	eq(String(g.level_by_id["1-6"]["stamp_rules"]["stamp3"]["type"]),
		"guest_zero_breach_and_met", "1-6 第 3 印含小陈")
	eq(String(g.level_by_id["1-6"]["stamp_rules"]["stamp3"]["guest_id"]), "chen", "1-6 第 3 印绑定小陈")
	eq(g.level_by_id["1-1"]["event_pools"]["1"], ["clear"], "1-1 全晴天")


func _check_level_guests(main_script: GDScript, balance: Dictionary, content: Dictionary) -> void:
	# 回归：content.json 的数字被 Godot 解析成 float，[2.0].has(2) 为 false，
	# 曾导致街坊永远不按 appear.days 出现（1-2 王阿姨的请求/预留落不了地）。
	var g = _new_game(main_script, balance, content)
	var days = g._guest_def("wang").get("appear", {}).get("days", [])
	ok(not days.is_empty() and typeof(days[0]) == TYPE_INT,
		"appear.days 在数据边界归一化为 int")
	ok(g._guest_appears("wang", 1) and g._guest_appears("wang", 2) and g._guest_appears("wang", 3),
		"王阿姨第 1/2/3 天都出现")
	ok(g._guest_appears("student", 2) and not g._guest_appears("student", 3),
		"学生小妹按 appear.days 只在第 1/2 天出现")

	# 1-1 不启用任何街坊。
	g.campaign = {"last_end_cash": 6000, "rep": 2.5, "guest_relations": {}}
	g.level_records = {}
	g.current_level_id = "1-1"
	g.unlocked_levels = ["1-1", "1-2", "1-3"]
	ok(g.start_level("1-1", {"sim": true}), "1-1 可开始（街坊隔离用例）")
	eq(g._active_guest_defs().size(), 0, "1-1 没有启用街坊")
	g.money = 8000
	g._do_open_shop()
	var k1: Array = g.arrivals.map(func(a): return String(a.get("kind", "")))
	ok(not k1.has("wang") and not k1.has("student"), "1-1 队伍里没有街坊")
	g._end_service()

	# 1-2 第 2 天：王阿姨的请求可答应，预留 1 蛋且不可蒸/不可卖。
	ok(g.start_level("1-2", {"sim": true}), "1-2 可开始（王阿姨预留用例）")
	eq(g._active_guest_defs().map(func(x): return String(x["id"])), ["wang"], "1-2 启用街坊仅 wang")
	g.money = 8000
	g._do_open_shop()
	g._end_service()
	g._after_settle()
	eq(g.day, 2, "1-2 第 1 天收摊后进入第 2 天")
	ok(g.is_guest_enabled("wang"), "1-2 第 2 天王阿姨请求可见（enabled_guests）")
	ok(g.accept_commitment("wang_keep_egg"), "1-2 第 2 天可答应王阿姨")
	eq(g.commitment_status("wang_keep_egg"), "accepted", "答应后承诺状态 accepted")
	eq(g.reserved_egg, 1, "答应后预留 1 蛋")
	g.stock_egg = 1
	g.stock_meat = 0
	g._refresh_reserves()
	eq(g.sellable_egg(), 0, "预留蛋不可卖（可卖 0）")
	eq(g._can_make("egg"), 0, "预留蛋不可蒸（可蒸 0 份）")
	ok(not g._can_steam("egg"), "预留蛋上笼被拦住")

	# 库存掉到预留以下：开门前必须确认「回去补货 / 照常开门（违约）」。
	g.stock_egg = 0
	g._refresh_reserves()
	eq(g.reserve_shortfall().size(), 1, "库存不足时提示还差预留")
	g._open_shop()
	eq(String(g.choice.get("kind", "")), "reserve", "缺预留时开门弹出承诺预留提示")

	# 补回 1 蛋后确认开门：王阿姨进入队伍，收摊兑现并满足主目标与 stamp3。
	g.stock_egg = 1
	g._refresh_reserves()
	g._choose(1)
	eq(g.phase, g.Phase.SERVICE, "确认预留提示后进入营业")
	var k2: Array = g.arrivals.map(func(a): return String(a.get("kind", "")))
	ok(k2.has("wang"), "1-2 第 2 天队伍里有王阿姨")
	g._end_service()
	eq(int(g._accepted_entry("wang_keep_egg").get("days_done", 0)), 1, "兑现计入 guest 记录")
	ok(g._fulfilled_guests().has("wang"), "本关 guest_fulfilled 含 wang")
	var goal: Dictionary = {}
	for x in g.level_cfg.get("primary_goals", []):
		if String(x.get("type", "")) == "guest_specific_fulfilled":
			goal = x
	ok(not goal.is_empty(), "1-2 配置了 guest_specific_fulfilled(wang)")
	ok(bool(LevelGoals.evaluate(goal, g.level_live_summary())["done"]), "兑现后主目标达成")
	var st3: Dictionary = g.level_cfg["stamp_rules"]["stamp3"]
	ok(bool(LevelGoals.evaluate(st3, g.level_live_summary())["done"]), "0 违约且兑现 ≥1 时 stamp3 成立")

	# 违约路径：答应后不留蛋，照常开门，收摊记违约。
	var gb = _new_game(main_script, balance, content)
	gb.campaign = {"last_end_cash": 6000, "rep": 2.5, "guest_relations": {}}
	gb.level_records = {}
	gb.current_level_id = "1-2"
	gb.unlocked_levels = ["1-1", "1-2"]
	ok(gb.start_level("1-2", {"sim": true}), "1-2 可开始（违约用例）")
	gb.money = 8000
	gb._do_open_shop()
	gb._end_service()
	gb._after_settle()
	ok(gb.accept_commitment("wang_keep_egg"), "违约用例：答应王阿姨")
	gb.stock_egg = 0
	gb._refresh_reserves()
	gb._open_shop()
	gb._choose(1)
	eq(gb.phase, gb.Phase.SERVICE, "违约用例：照常开门进入营业")
	gb._end_service()
	eq(int(gb._accepted_entry("wang_keep_egg").get("days_broken", 0)), 1, "违约计入 guest 记录")
	ok(gb._broken_guests().has("wang"), "本关 guest_broken 含 wang")
	ok(not bool(LevelGoals.evaluate(goal, gb.level_live_summary())["done"]), "违约后主目标不达成")
	ok(not bool(LevelGoals.evaluate(st3, gb.level_live_summary())["done"]), "有违约时 stamp3 不成立")
	gb.free()

	# 1-3 同时启用王阿姨与学生小妹，第 2 天两人的请求都在。
	ok(g.start_level("1-3", {"sim": true}), "1-3 可开始（街坊请求可见用例）")
	ok(g.is_guest_enabled("wang") and g.is_guest_enabled("student"), "1-3 启用 wang + student")
	g.money = 8000
	g._do_open_shop()
	g._end_service()
	g._after_settle()
	eq(g.day, 2, "1-3 进入第 2 天")
	ok(g.is_guest_enabled("wang") and g.is_guest_enabled("student"), "1-3 第 2 天两个请求都可见")
	ok(g.accept_commitment("wang_keep_egg"), "1-3 可答应王阿姨")
	ok(g.accept_commitment("student_exam_discount"), "1-3 可答应学生小妹")
	eq(g.accepted.size(), 2, "1-3 同时答应两条街坊承诺")
	g.money = 8000
	g.stock_egg = 8
	g.stock_meat = 6
	g._refresh_reserves()
	g._do_open_shop()
	var k3: Array = g.arrivals.map(func(a): return String(a.get("kind", "")))
	ok(k3.has("wang") and k3.has("student"), "1-3 第 2 天队伍里有王阿姨与学生小妹")
	g.free()


func _check_item_isolation(g: Node) -> void:
	ok(g.start_level("1-1"), "1-1 可开始")
	eq(g._orderable_items(), ["egg", "meat", "mixed"], "1-1 可点集合")
	var weights: Dictionary = g._menu_weights()
	var total := 0.0
	for id in weights:
		total += float(weights[id])
		ok(["egg", "meat", "mixed"].has(String(id)), "订单池只含 3 基础品项：%s" % id)
	ok(abs(total - 1.0) < 0.0001, "订单权重在子集内归一化")
	eq(int(g.days_total()), 3, "关卡天数读取")
	# 按键 4/5 对未开放品项 no-op。
	g.phase = g.Phase.SERVICE
	g.steamer_slots = []
	for i in range(int(g._slots())):
		g.steamer_slots.append({"state": "empty", "item_id": "", "t_left": 0.0, "t_total": 0.0})
	g.stock_egg = 5
	g.stock_meat = 5
	g._service_key(KEY_4)
	var steaming := 0
	for sl in g.steamer_slots:
		if String(sl["state"]) == "steaming":
			steaming += 1
	eq(steaming, 0, "1-1 按键 4（双蛋肠）no-op")
	g._service_key(KEY_1)
	eq(String(g.steamer_slots[0]["item_id"]), "egg", "1-1 按键 1 可蒸蛋肠")


func _check_snapshot_and_retry(g: Node) -> void:
	g.campaign = {"last_end_cash": 7800, "rep": 2.9, "guest_relations": {}}
	g.level_records = {}
	g.current_level_id = "1-2"
	g.unlocked_levels = ["1-1", "1-2"]
	ok(g.start_level("1-2"), "1-2 可开始")
	eq(g.level_start_cash, 6340, "1-2 开局 = 4000+floor(7800*0.3)")
	eq(g.money, 6340, "1-2 实际现金")
	var snap: Dictionary = g.level_records["1-2"]["pre_snapshot"]
	eq(int(snap["cash"]), 6340, "关前快照现金")
	# 模拟打输后重试：快照必须把资金/口碑完整还原。
	g.money = 100
	g.rep = 1.0
	g.level_bankrupt = true
	g._finish_level()
	ok(not bool(g.level_result["cleared"]), "破产判负")
	ok(g.start_level("1-2"), "重试本关")
	eq(g.money, 6340, "重试恢复关前资金")
	eq(g.level_start_rep, 2.9, "重试恢复关前口碑")


func _check_replay_keeps_progress(g: Node) -> void:
	g.campaign = {"last_end_cash": 5000, "rep": 3.0, "guest_relations": {}}
	g.level_records = {}
	g.current_level_id = "1-2"
	g.unlocked_levels = ["1-1", "1-2"]
	ok(g.start_level("1-1"), "重玩 1-1 可开始")
	g.money = 9000
	g.run_sold = 40
	g.run_income = 60000
	g.run_cost = 25000
	g.level_day_stockouts = [0, 1, 0]
	g.accepted = []
	g._finish_level()
	ok(bool(g.level_result["cleared"]), "重玩 1-1 通关")
	eq(int(g.campaign["last_end_cash"]), 5000, "重玩旧关不覆盖主进度现金")
	eq(g.current_level_id, "1-2", "重玩旧关不倒退当前关卡")
	eq(int(g.level_records["1-1"]["best_stamps"]), 3, "重玩刷新最高印章")


func _check_unknown_type(main_script: GDScript, balance: Dictionary, content: Dictionary) -> void:
	var bad: Dictionary = content.duplicate(true)
	bad["chapters"][0]["levels"][0]["primary_goals"] = [
		{"type": "made_up_goal", "target": 1}]
	var g2 = main_script.new()
	g2.balance = balance
	g2.save_enabled = false
	g2._apply_content(bad)
	ok(not g2.level_errors.is_empty(), "未知目标类型应产生启动错误")
	ok(not g2.start_level("1-1"), "有配置错误的关卡拒绝开始")
	g2.free()


func _check_m2_mechanics(main_script: GDScript, balance: Dictionary, content: Dictionary) -> void:
	# 1-6：小陈是口头街坊，不占「最多答应 2 件」的正式名额。
	var g = _new_game(main_script, balance, content)
	g.campaign = {"last_end_cash": 6000, "rep": 3.1, "guest_relations": {}}
	g.level_records = {}
	g.current_level_id = "1-6"
	g.unlocked_levels = ["1-1", "1-2", "1-3", "1-4", "1-5", "1-6"]
	ok(g.start_level("1-6", {"sim": true}), "1-6 可开始（小陈用例）")
	eq(g._active_guest_defs().size(), 5, "1-6 启用 5 位街坊（含小陈）")
	ok(g.is_guest_enabled("chen"), "1-6 启用小陈")
	g.day = 2
	g._prepare_day()
	ok(g.verbal_guest_line().find("Nurse Chen") >= 0, "备货页显示小陈的口头承诺")
	ok(g.accept_commitment("wang_keep_egg"), "1-6 第 2 天可答应王阿姨")
	ok(g.accept_commitment("zhou_wholesale"), "1-6 第 2 天可答应老周")
	eq(g.accepted.size(), 2, "正式承诺已满 2 条")
	ok(not g.can_accept_more(), "正式承诺满 2 条后不能再答应")
	ok(not g.is_accepted("chen"), "小陈不占正式承诺名额")
	# 好好接待小陈 -> chen_met。
	g.money = 12000
	g.stock_egg = 10
	g.stock_meat = 10
	g._refresh_reserves()
	g._do_open_shop()
	var chen_c: Dictionary = {}
	for c in g.arrivals:
		if String(c.get("kind", "")) == "chen":
			chen_c = c
			break
	ok(not chen_c.is_empty(), "1-6 第 2 天队伍里有小陈")
	if not chen_c.is_empty():
		g.arrivals.erase(chen_c)
		g.packed["mixed"] = 1
		g._serve_customer(chen_c)
	ok(g.chen_met, "接待小陈后 chen_met 为真")
	ok(g._met_guests().has("chen"), "关末摘要 guests_met 含 chen")
	ok(not g._lost_guests().has("chen"), "接待后 guests_lost 不含 chen")

	# 小陈断货 -> 流失，之后几天不再出现。
	var gl = _new_game(main_script, balance, content)
	gl.campaign = {"last_end_cash": 6000, "rep": 3.1, "guest_relations": {}}
	gl.level_records = {}
	gl.current_level_id = "1-6"
	gl.unlocked_levels = ["1-1", "1-2", "1-3", "1-4", "1-5", "1-6"]
	ok(gl.start_level("1-6", {"sim": true}), "1-6 可开始（小陈流失用例）")
	gl.day = 2
	gl._prepare_day()
	gl.money = 12000
	gl.stock_egg = 10
	gl.stock_meat = 10
	gl._refresh_reserves()
	gl._do_open_shop()
	var chen_l: Dictionary = {}
	for c in gl.arrivals:
		if String(c.get("kind", "")) == "chen":
			chen_l = c
			break
	ok(not chen_l.is_empty(), "流失用例：第 2 天小陈在队伍里")
	if not chen_l.is_empty():
		gl._leave_customer(chen_l)
	ok(gl.chen_lost, "小陈没等到 -> chen_lost")
	ok(not gl.chen_met, "流失后 chen_met 为假")
	ok(gl._lost_guests().has("chen"), "关末摘要 guests_lost 含 chen")
	gl.day = 3
	gl._prepare_day()
	gl._build_customers()
	var kinds: Array = gl.arrivals.map(func(a): return String(a.get("kind", "")))
	ok(not kinds.has("chen"), "小陈流失后第 3 天不再出现")
	gl.free()
	g.free()

	# 1-5 早高峰：第 2 天固定 rush_hour，客流间隔乘数 0.75。
	var g5 = _new_game(main_script, balance, content)
	g5.campaign = {"last_end_cash": 6000, "rep": 3.0, "guest_relations": {}}
	g5.level_records = {}
	g5.current_level_id = "1-5"
	g5.unlocked_levels = ["1-1", "1-2", "1-3", "1-4", "1-5"]
	ok(g5.start_level("1-5", {"sim": true}), "1-5 可开始（早高峰用例）")
	g5.day = 2
	g5.pending_event_id = "rush_hour"
	g5._prepare_day()
	eq(String(g5.morning_event.get("id", "")), "rush_hour", "1-5 第 2 天固定早高峰")
	eq(g5.gap_mul, 0.75, "rush_hour gap_mul=0.75")
	eq(float(g5.morning_event.get("cust", 0.0)), 1.35, "rush_hour 客流 1.35")
	g5.free()


func _check_old_save_compat(main_script: GDScript, balance: Dictionary, content: Dictionary) -> void:
	# 旧档（M1：只解锁 1-1~1-3，当前 1-3）升级后能继续：进度、印章保留，
	# 自动把当前关卡推进到新补的 1-4。
	var path := "user://level_check_old_save.json"
	var old := {
		"save_version": 1,
		"updated_at": "",
		"current_chapter": "ch1",
		"current_level_id": "1-3",
		"unlocked_levels": ["1-1", "1-2", "1-3"],
		"campaign_state": {
			"last_end_cash": 5000,
			"rep": 3.0,
			"guest_relations": {"wang": {"status": "fulfilled", "fulfilled_count": 2, "broken_count": 0}},
		},
		"level_records": {
			"1-1": {"cleared": true, "best_stamps": 3, "best_cash": 7800,
				"pre_snapshot": {"cash": 4500, "rep": 2.5, "guest_relations": {}}},
			"1-2": {"cleared": true, "best_stamps": 2, "best_cash": 5000,
				"pre_snapshot": {"cash": 5500, "rep": 2.8, "guest_relations": {}}},
			"1-3": {"cleared": true, "best_stamps": 3, "best_cash": 6100,
				"pre_snapshot": {"cash": 4300, "rep": 3.0, "guest_relations": {}}},
		},
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old, "\t", false) + "\n")
	f.close()
	var g = _new_game(main_script, balance, content)
	g.save_path = path
	g.current_level_id = ""
	g.unlocked_levels = []
	g.level_records = {}
	g.campaign = {}
	g._init_save_and_campaign()
	eq(g.current_level_id, "1-4", "旧档升级后当前关卡推进到 1-4")
	ok(g.unlocked_levels.has("1-4"), "旧档升级后 1-4 已解锁")
	eq(int(g.level_records["1-1"]["best_stamps"]), 3, "旧档印章保留")
	eq(int(g.campaign["last_end_cash"]), 5000, "旧档余钱保留")
	ok(g.start_level("1-4", {"sim": true}), "旧档可直接开始 1-4")
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _check_save_roundtrip() -> void:
	var sm = SaveManager.new()
	var path := "user://level_check_save.json"
	var state := sm.default_state(2.5)
	state["current_chapter"] = "ch1"
	state["current_level_id"] = "1-2"
	state["unlocked_levels"] = ["1-1", "1-2"]
	state["campaign_state"] = {
		"last_end_cash": 4567, "rep": 3.2,
		"carry_stock_egg": 10, "carry_stock_meat": 3,
		"guest_relations": {"wang": {"status": "fulfilled", "fulfilled_count": 2, "broken_count": 0}},
	}
	state["level_records"] = {
		"1-1": {"cleared": true, "best_stamps": 3, "best_cash": 7800,
			"pre_snapshot": {"cash": 4500, "rep": 2.5, "guest_relations": {}}},
		"1-2": {"cleared": false, "best_stamps": 0, "best_cash": 0,
			"pre_snapshot": {"cash": 5300, "rep": 2.9, "stock_from_carry": true,
				"stock_egg": 10, "stock_meat": 3, "guest_relations": {}}},
	}
	eq(sm.save_state(path, state), OK, "存档写入")
	var back: Dictionary = sm.load_state(path, 2.5)
	eq(int(back["campaign_state"]["last_end_cash"]), 4567, "存档余钱往返")
	eq(back["unlocked_levels"], ["1-1", "1-2"], "存档解锁关卡往返")
	eq(int(back["level_records"]["1-1"]["best_stamps"]), 3, "存档印章往返")
	eq(int(back["level_records"]["1-1"]["pre_snapshot"]["cash"]), 4500, "存档快照往返")
	eq(int(back["campaign_state"]["carry_stock_egg"]), 10, "存档继承蛋往返")
	eq(int(back["campaign_state"]["carry_stock_meat"]), 3, "存档继承肉往返")
	eq(int(back["level_records"]["1-2"]["pre_snapshot"]["stock_egg"]), 10, "存档快照继承蛋往返")
	eq(bool(back["level_records"]["1-2"]["pre_snapshot"]["stock_from_carry"]), true, "存档快照继承标记往返")
	sm.clear_state(path)


func _check_corrupt_save() -> void:
	var sm = SaveManager.new()
	var path := "user://level_check_corrupt.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	var back: Dictionary = sm.load_state(path, 2.5)
	eq(int(back["save_version"]), 1, "损坏存档回退默认版本")
	eq(int(back["campaign_state"]["last_end_cash"]), 0, "损坏存档回退默认余钱")
	eq(back["unlocked_levels"], [], "损坏存档回退默认解锁")
	sm.clear_state(path)
