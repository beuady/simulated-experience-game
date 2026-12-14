extends SceneTree
## v2.2 M-E 死锁回归：队首缺料 + 后排有现成货。
##
## 用法：
##   godot --headless --path . -s res://tools/m_e_deadlock_repro.gd
##
## 退出码 0 = 全部通过；1 = 有失败。
## 三个场景：
##   1. 队首缺料不阻塞后排：队首要蛋肠但没蛋，后排要肉肠且打包区已有 → 后排先出餐。
##   2. 不拆半单：一单两样只到一半时不出餐，两样齐了整单一次出。
##   3. 收摊浪费：打包区未售 + 在笼未蒸完都计入 waste_units / waste_cost。
## 场景 2、3 依赖打包区 API；修复前的旧代码没有 packed，会标 SKIP。

var checks := 0
var failures := 0

func _initialize() -> void:
	var main_script: GDScript = load("res://src/main.gd")
	_case_deadlock_skip(main_script)
	_case_no_half_order(main_script)
	_case_settle_waste(main_script)
	print("[repro] %d 项检查，失败 %d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _check(ok: bool, label: String, detail := "") -> void:
	checks += 1
	var tail := (" · " + detail) if detail != "" else ""
	if ok:
		print("[PASS] %s%s" % [label, tail])
	else:
		failures += 1
		print("[FAIL] %s%s" % [label, tail])

## 构造一局只跑营业阶段的干净现场（不建 UI，不读贴图）。
func _new_game(main_script: GDScript) -> Node:
	var g = main_script.new()
	if not g._load_balance():
		push_error("[repro] 读不到 balance.json")
		return null
	g._load_content()
	g.reset_run()
	g.rng.seed = 7
	g.phase = g.Phase.SERVICE
	g.choice = {}
	g.arrivals = []
	g.queue = []
	g.spawn_t = 9999.0
	g.stockout_reasons = {"no_stock": 0, "steamer_full": 0, "wrong_ready": 0, "late": 0}
	g.stockouts = 0
	g.steamer_slots = []
	for i in range(g._slots()):
		g.steamer_slots.append({"state": "empty", "item_id": "", "t_left": 0.0, "t_total": 0.0})
	return g

func _guest(guest_name: String, order: Dictionary, patience: float) -> Dictionary:
	return {
		"kind": "generic", "sprite": "a", "name": guest_name,
		"order": order, "served": {},
		"patience": patience, "max_patience": patience,
	}

## 把第一份正在蒸的品项直接推进到完成。
func _finish_steam(g, item_id: String) -> void:
	for sl in g.steamer_slots:
		if String(sl.get("state", "")) == "steaming" and String(sl.get("item_id", "")) == item_id:
			sl["t_left"] = 0.0
	g._service_update(0.05)

## 场景 1：队首缺料，后排有现成货。
func _case_deadlock_skip(main_script: GDScript) -> void:
	var g = _new_game(main_script)
	if g == null:
		return
	g.stock_egg = 0       # 甲要蛋肠，但原料不够，永远蒸不出来
	g.stock_meat = 3      # 乙要肉肠，原料充足
	var a: Dictionary = _guest("甲", {"egg": 1}, 12.0)
	var b: Dictionary = _guest("乙", {"meat": 1}, 12.0)
	g.queue = [a, b]
	var started: bool = g._start_steam("meat")
	_check(started, "肉肠上笼", "stock_meat=3")
	_finish_steam(g, "meat")
	_check(int(g.queue.size()) == 1, "队首缺料不阻塞：乙已出餐离队", "queue=%d" % int(g.queue.size()))
	_check(int(g.served_count) == 1, "出餐计数为 1", "served_count=%d" % int(g.served_count))
	_check(int(g.sold) == 1, "卖出 1 份", "sold=%d" % int(g.sold))
	_check(not g.queue.is_empty() and String(g.queue[0].get("name", "")) == "甲",
		"甲仍在队首等待", ("front=%s" % String(g.queue[0].get("name", ""))) if not g.queue.is_empty() else "queue 空")
	g.free()

## 场景 2：一单多样不拆半单。
func _case_no_half_order(main_script: GDScript) -> void:
	var g = _new_game(main_script)
	if g == null:
		return
	if g.get("packed") == null:
		print("[SKIP] 不拆半单：当前代码没有打包区（修复前旧实现）")
		g.free()
		return
	g.stock_egg = 3
	g.stock_meat = 3
	g.queue = [_guest("甲", {"egg": 1, "meat": 1}, 12.0)]
	g._start_steam("egg")
	_finish_steam(g, "egg")
	_check(int(g.served_count) == 0, "只到一半不提前出餐", "served_count=%d" % int(g.served_count))
	_check(int(g.get("packed").get("egg", 0)) == 1, "蛋肠留在打包区", "packed=%s" % str(g.get("packed")))
	g._start_steam("meat")
	_finish_steam(g, "meat")
	_check(int(g.served_count) == 1 and g.queue.is_empty(), "两样齐了整单出餐",
		"served_count=%d queue=%d" % [int(g.served_count), int(g.queue.size())])
	_check(int(g.sold) == 2, "整单卖出 2 份", "sold=%d" % int(g.sold))
	g.free()

## 场景 3：收摊把打包区与在笼未蒸完都算浪费。
func _case_settle_waste(main_script: GDScript) -> void:
	var g = _new_game(main_script)
	if g == null:
		return
	if g.get("packed") == null:
		print("[SKIP] 收摊浪费：当前代码没有打包区（修复前旧实现）")
		g.free()
		return
	g.stock_egg = 6
	g.stock_meat = 6
	g.queue = []
	# 留一位没到店的客人，避免 _service_update 在无人时自动收摊。
	g.arrivals = [{"kind": "generic"}]
	g._start_steam("egg")
	_finish_steam(g, "egg")
	g._start_steam("meat")
	_finish_steam(g, "meat")
	g._start_steam("mixed")   # 不完成，留在笼里
	var expect_units := 3
	g._end_service()
	_check(int(g.waste_units) == expect_units, "打包 2 份 + 在笼 1 份计入浪费",
		"waste_units=%d" % int(g.waste_units))
	var expect_cost: int = g._item_cost("egg") + g._item_cost("meat") + g._item_cost("mixed")
	_check(int(g.waste_cost) == expect_cost, "浪费成本按原料成本合计",
		"waste_cost=%d expect=%d" % [int(g.waste_cost), expect_cost])
	_check(int(g.leftover_cost) >= expect_cost, "剩货成本包含打包区浪费",
		"leftover_cost=%d" % int(g.leftover_cost))
	g.free()
