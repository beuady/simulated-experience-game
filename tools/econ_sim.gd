extends SceneTree
## Headless 经济模拟 / 方案对比器：直接驱动 src/main.gd 的规则，不画图、不建 UI。
##
## 用法：
##   godot --headless --path . -s res://tools/econ_sim.gd -- [runs] [选项]
##
## 选项（全部可省略；只传 runs 时输出与旧版一致）：
##   --runs=N              每个策略的局数（默认 200；位置参数同样生效）
##   --seed-from=N         起始种子（默认 1）
##   --seed-to=N           结束种子（含）；给了就覆盖 runs
##   --balance=<路径>      数值表，相对 res:// 或绝对路径；逗号分隔多个即做方案对比
##                         （相对默认表合并，缺失键沿用默认值并给出提示）
##   --strategies=<路径>   策略 CSV：name,egg,meat,egg_price,meat_price,mixed_price
##                         （价格单位元；缺省用内置 5 个策略）
##   --gaps=0,2            出餐节奏（秒/份）；空字符串表示不跑节奏对比
##   --daily-costs=0,3,5   出摊成本扫描（第一个策略、最后一个 gaps 节奏）；空字符串关闭
##   --out=<路径>          结果 TSV；不传则只打印到 stdout
##
## 输出：一张 TSV。section=summary 为每策略汇总，section=day 为按天明细；
## 两段共用同一组列，不适用的格子留空，便于 diff。

const RUNS_DEFAULT := 200
const DEFAULT_BALANCE := "res://data/balance.json"
const DEFAULT_GAPS := "0,2"
const DEFAULT_DAILY_COSTS := "0,3,5"

const BUILTIN_STRATEGIES := [
	{"name": "默认(备8/6 价5/5/6)", "egg": 8, "meat": 6, "prices": [5, 5, 6]},
	{"name": "充足(备12/10 价5/5/6)", "egg": 12, "meat": 10, "prices": [5, 5, 6]},
	{"name": "低价走量(备10/8 价4/4/5)", "egg": 10, "meat": 8, "prices": [4, 4, 5]},
	{"name": "高价少备(备8/6 价6/6/7)", "egg": 8, "meat": 6, "prices": [6, 6, 7]},
	{"name": "均衡(备10/8 价5/5/6)", "egg": 10, "meat": 8, "prices": [5, 5, 6]},
]

const COLUMNS := [
	"section", "strategy", "scheme", "tag", "runs", "day",
	"rent_pct", "fold_pct", "survive_pct", "belong_pct",
	"goal_pct", "bonus_pct",
	"avg_money", "avg_income", "avg_cost", "avg_gross",
	"avg_sold", "avg_sold_total", "egg_sold", "meat_sold", "mixed_sold",
	"stockout_avg", "protect_pct",
]

var main_script: GDScript
var strategies: Array = []
var balance_paths: Array = []
var gaps: Array = []
var daily_costs: Array = []
var seed_lo := 1
var seed_hi := RUNS_DEFAULT
var out_path := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_parse_args(args)
	main_script = load("res://src/main.gd")
	var t0 := Time.get_ticks_msec()
	var rows: Array = []
	for path in balance_paths:
		var bal := _merged_balance(path)
		var scheme := _scheme_name(path)
		rows.append_array(_run_scheme(bal, scheme))
	var text := _to_tsv(rows)
	print(text)
	if out_path != "":
		var err := _write_text(out_path, text)
		if err == OK:
			print("[econ_sim] 已写入 %s" % out_path)
		else:
			push_error("[econ_sim] 写入失败 %s（错误 %d）" % [out_path, err])
	var n_runs := seed_hi - seed_lo + 1
	print("[econ_sim] %d 行 · 种子 %d..%d · %d 方案 × %d 策略 · %.2fs" % [
		rows.size(), seed_lo, seed_hi, balance_paths.size(), strategies.size(),
		float(Time.get_ticks_msec() - t0) / 1000.0,
	])
	quit()

# ---- Arguments ---------------------------------------------------------------------------

func _parse_args(args: PackedStringArray) -> void:
	var runs := RUNS_DEFAULT
	var gap_spec := DEFAULT_GAPS
	var cost_spec := DEFAULT_DAILY_COSTS
	var strat_path := ""
	var bal_spec := ""
	var seed_to_given := false
	for a in args:
		if a.begins_with("--runs="):
			runs = int(a.substr(7))
		elif a.begins_with("--seed-from="):
			seed_lo = int(a.substr(12))
		elif a.begins_with("--seed-to="):
			seed_hi = int(a.substr(10))
			seed_to_given = true
		elif a.begins_with("--balance="):
			bal_spec = a.substr(10)
		elif a.begins_with("--strategies="):
			strat_path = a.substr(13)
		elif a.begins_with("--gaps="):
			gap_spec = a.substr(7)
		elif a.begins_with("--daily-costs="):
			cost_spec = a.substr(14)
		elif a.begins_with("--out="):
			out_path = _resolve(a.substr(6))
		elif a.begins_with("--"):
			push_warning("[econ_sim] 未知参数，忽略：%s" % a)
		elif a.is_valid_int():
			runs = int(a)
	if seed_lo < 0:
		seed_lo = 0
	if not seed_to_given:
		seed_hi = seed_lo + runs - 1
	if seed_hi < seed_lo:
		push_error("[econ_sim] 种子区间为空：%d..%d" % [seed_lo, seed_hi])
		quit(1)
		return

	balance_paths = []
	for p in bal_spec.split(",", false):
		var path := p.strip_edges()
		if path != "":
			balance_paths.append(path)
	if balance_paths.is_empty():
		balance_paths.append(DEFAULT_BALANCE)

	strategies = BUILTIN_STRATEGIES.duplicate(true)
	if strat_path != "":
		var loaded := _read_strategies(strat_path)
		if loaded.is_empty():
			push_error("[econ_sim] 策略 CSV 为空或读不到：%s" % strat_path)
			quit(1)
			return
		strategies = loaded

	gaps = []
	for g in gap_spec.split(",", false):
		if g.strip_edges() != "":
			gaps.append(float(g))
	daily_costs = []
	for c in cost_spec.split(",", false):
		if c.strip_edges() != "":
			daily_costs.append(float(c))

func _resolve(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://") or path.is_absolute_path():
		return path
	return "res://" + path

func _scheme_name(path: String) -> String:
	if path == DEFAULT_BALANCE:
		return "default"
	return _resolve(path).get_file().get_basename()

func _merged_balance(path: String) -> Dictionary:
	var real := _resolve(path)
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_BALANCE))
	var out: Dictionary = base.duplicate()
	if real == DEFAULT_BALANCE:
		return out
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(real))
	if not (parsed is Dictionary):
		push_error("[econ_sim] 读不到数值表：%s（回退默认表）" % real)
		return out
	for k in base:
		if not parsed.has(k):
			push_warning("[econ_sim] %s 缺少键 %s，沿用默认值" % [path, k])
	for k in parsed:
		out[k] = parsed[k]
	return out

func _read_strategies(path: String) -> Array:
	var real := _resolve(path)
	if not FileAccess.file_exists(real):
		return []
	var out: Array = []
	for line in FileAccess.get_file_as_string(real).split("\n", false):
		var l := line.strip_edges()
		if l == "" or l.begins_with("#"):
			continue
		var cells := l.split(",", false)
		if cells.size() < 6:
			push_warning("[econ_sim] 策略行字段不足 6 个，跳过：%s" % l)
			continue
		if cells[0].strip_edges().to_lower() == "name":
			continue
		out.append({
			"name": cells[0].strip_edges(),
			"egg": int(cells[1].strip_edges()),
			"meat": int(cells[2].strip_edges()),
			"prices": [
				int(cells[3].strip_edges()),
				int(cells[4].strip_edges()),
				int(cells[5].strip_edges()),
			],
		})
	return out

func _gap_tag(gap: float) -> String:
	if gap == 0.0:
		return "完美"
	var gs := String.num(gap)
	if gs.ends_with(".0"):
		gs = gs.substr(0, gs.length() - 2)
	return "%s秒1份" % gs

# ---- Simulation --------------------------------------------------------------------------

func _run_scheme(bal: Dictionary, scheme: String) -> Array:
	var rows: Array = []
	for s in strategies:
		for gap in gaps:
			rows.append_array(_run_strategy(s, bal, scheme, gap, _gap_tag(gap)))
	if not daily_costs.is_empty() and not strategies.is_empty() and not gaps.is_empty():
		var gap: float = gaps[gaps.size() - 1]
		for c in daily_costs:
			var swept := bal.duplicate()
			swept["daily_cost"] = c
			rows.append_array(_run_strategy(strategies[0], swept, scheme, gap, "出摊费%.0f" % c))
	return rows

func _new_game(seed_value: int, bal: Dictionary) -> Node:
	var g = main_script.new()
	g.balance = bal
	g.run_seed = seed_value
	g.reset_run()
	g.rng.seed = seed_value
	g._prepare_day()
	return g

func _apply(g, s: Dictionary) -> void:
	g.egg_price = int(s["prices"][0]) * 100
	g.meat_price = int(s["prices"][1]) * 100
	g.mixed_price = int(s["prices"][2]) * 100
	g.stock_egg = int(s["egg"])
	g.stock_meat = int(s["meat"])
	var cap: int = int(g.money) - int(g._daily_cost())
	while int(g._prep_cost()) > cap and (g.stock_meat > 0 or g.stock_egg > 0):
		if g.stock_meat > 0:
			g.stock_meat -= 1
		elif g.stock_egg > 0:
			g.stock_egg -= 1

func _run_strategy(s: Dictionary, bal: Dictionary, scheme: String, gap: float, tag: String) -> Array:
	var runs := seed_hi - seed_lo + 1
	var days := int(bal.get("days", 3))
	var rent_paid := 0
	var fold := 0
	var belong := 0
	var survive := 0
	var protect := 0
	var money_sum := 0
	var income_sum := 0
	var cost_sum := 0
	var gross_sum := 0
	var sold_sum := 0
	var sold_total := 0
	var egg_sum := 0
	var meat_sum := 0
	var mixed_sum := 0
	var stockout_sum := 0
	var goal_days := 0
	var bonus_days := 0
	var day_runs := 0
	var per_day: Array = []
	for d in range(days):
		per_day.append({"reached": 0, "gross": 0, "sold": 0, "goal": 0, "bonus": 0, "stockouts": 0, "egg": 0, "meat": 0, "mixed": 0})

	for r in range(seed_lo, seed_hi + 1):
		var g = _new_game(r, bal)
		var blocked := false
		for d in range(days):
			_apply(g, s)
			g._open_shop()
			if int(g.phase) != g.Phase.SERVICE:
				blocked = true
				break
			var guard := 0
			var serve_t := 0.0
			while int(g.phase) == g.Phase.SERVICE and guard < 20000:
				serve_t -= 0.1
				if not g.choice.is_empty():
					g._choose(0)
				elif serve_t <= 0.0 and not g.queue.is_empty():
					var c: Dictionary = g.queue[0]
					var serv: Dictionary = c["served"]
					var order: Dictionary = c["order"]
					if int(serv["egg"]) < int(order["egg"]):
						g._serve("egg")
					elif int(serv["meat"]) < int(order["meat"]):
						g._serve("meat")
					elif int(serv["mixed"]) < int(order["mixed"]):
						g._serve("mixed")
					else:
						g.queue.pop_front()
					serve_t = gap
				g._service_update(0.1)
				guard += 1
			if int(g.phase) == g.Phase.SERVICE:
				blocked = true
				break
			# 该天的账在 _after_settle() 推进前读取（注意各字段按天重置）。
			var st: Dictionary = per_day[d]
			st["reached"] += 1
			st["gross"] += int(g.income) - int(g.cost)
			st["sold"] += int(g.sold)
			st["stockouts"] += int(g.stockouts)
			st["egg"] += int(g.sold_egg)
			st["meat"] += int(g.sold_meat)
			st["mixed"] += int(g.sold_mixed)
			st["goal"] += 1 if bool(g.goal_done) else 0
			st["bonus"] += 1 if bool(g.bonus_done) else 0
			day_runs += 1
			if bool(g.goal_done):
				goal_days += 1
			if bool(g.bonus_done):
				bonus_days += 1
			sold_total += int(g.sold)
			egg_sum += int(g.sold_egg)
			meat_sum += int(g.sold_meat)
			mixed_sum += int(g.sold_mixed)
			stockout_sum += int(g.stockouts)
			income_sum += int(g.income)
			cost_sum += int(g.cost)
			gross_sum += int(g.income) - int(g.cost)
			g._after_settle()
			if int(g.phase) == g.Phase.ENDING:
				break
		var end := String(g.ending)
		if bool(g.rent_paid):
			rent_paid += 1
		if end == "belong":
			belong += 1
		elif end == "survive":
			survive += 1
		else:
			fold += 1
		if int(g.protection) > 0:
			protect += 1
		money_sum += int(g.money)
		sold_sum += int(g.sold)
		g.free()

	var rows: Array = []
	rows.append({
		"section": "summary", "strategy": s["name"], "scheme": scheme, "tag": tag,
		"runs": str(runs), "day": "",
		"rent_pct": _pct(rent_paid, runs), "fold_pct": _pct(fold, runs),
		"survive_pct": _pct(survive, runs), "belong_pct": _pct(belong, runs),
		"goal_pct": _pct(goal_days, day_runs), "bonus_pct": _pct(bonus_days, day_runs),
		"avg_money": _yuan_avg(money_sum, runs), "avg_income": _yuan_avg(income_sum, runs),
		"avg_cost": _yuan_avg(cost_sum, runs), "avg_gross": _yuan_avg(gross_sum, runs),
		"avg_sold": _num(sold_sum, runs, 1), "avg_sold_total": _num(sold_total, runs, 1),
		"egg_sold": _num(egg_sum, runs, 1), "meat_sold": _num(meat_sum, runs, 1),
		"mixed_sold": _num(mixed_sum, runs, 1), "stockout_avg": _num(stockout_sum, runs, 2),
		"protect_pct": _pct(protect, runs),
	})
	for d in range(days):
		var st: Dictionary = per_day[d]
		if int(st["reached"]) == 0:
			continue
		var n: int = int(st["reached"])
		rows.append({
			"section": "day", "strategy": s["name"], "scheme": scheme, "tag": tag,
			"runs": str(n), "day": str(d + 1),
			"rent_pct": "", "fold_pct": "", "survive_pct": "", "belong_pct": "",
			"goal_pct": _pct(int(st["goal"]), n), "bonus_pct": _pct(int(st["bonus"]), n),
			"avg_money": "", "avg_income": "", "avg_cost": "",
			"avg_gross": _yuan_avg(int(st["gross"]), n),
			"avg_sold": _num(int(st["sold"]), n, 1), "avg_sold_total": "",
			"egg_sold": _num(int(st["egg"]), n, 1), "meat_sold": _num(int(st["meat"]), n, 1),
			"mixed_sold": _num(int(st["mixed"]), n, 1), "stockout_avg": _num(int(st["stockouts"]), n, 2),
			"protect_pct": "",
		})
	return rows

func _pct(n: int, d: int) -> String:
	return "%.1f" % (100.0 * float(n) / float(d)) if d > 0 else ""

func _num(n: int, d: int, decimals: int) -> String:
	if d <= 0:
		return ""
	return ("%." + str(decimals) + "f") % (float(n) / float(d))

## 金额内部以分存储，输出沿用旧表的“元”。
func _yuan_avg(fen: int, d: int) -> String:
	if d <= 0:
		return ""
	return "%.2f" % (float(fen) / float(d) / 100.0)

# ---- Output ------------------------------------------------------------------------------

func _to_tsv(rows: Array) -> String:
	var lines: Array = ["\t".join(COLUMNS)]
	for row in rows:
		var cells: Array = []
		for col in COLUMNS:
			cells.append(String(row.get(col, "")))
		lines.append("\t".join(cells))
	return "\n".join(lines) + "\n"

func _write_text(path: String, text: String) -> int:
	var dir := path.get_base_dir()
	if dir != "" and dir != "res://":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK
