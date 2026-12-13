extends SceneTree
## Headless 经济模拟 / 方案对比器（v2 M-A：5 品项 + 每日承诺）。
## 直接驱动 src/main.gd 的规则，不画图、不建 UI。
##
## 用法：
##   godot --headless --path . -s res://tools/econ_sim.gd -- [runs] [选项]
##
## 选项（全部可省略）：
##   --runs=N              每个策略的局数（默认 200；位置参数同样生效）
##   --seed-from=N         起始种子（默认 1）
##   --seed-to=N           结束种子（含）；给了就覆盖 runs
##   --balance=<路径>      数值表，相对 res:// 或绝对路径；逗号分隔多个即做方案对比
##   --content=<路径>      内容表（默认 res://data/content.json）
##   --strategies=<路径>   策略 CSV，列：
##                         name,egg_price,meat_price,mixed_price,double_egg_price,double_meat_price,
##                         stock_egg,stock_meat,commit1,commit2,commit3,accept
##                         commitN = 第 N 天的每日承诺 id；accept = 用 | 分隔的街坊承诺 id
##                         （如 wang|zhou；最多 2 条，与游戏内上限一致）
##   --gaps=0,2            出餐节奏（秒/份）；空字符串表示不跑节奏对比
##   --daily-costs=0,3,5   出摊成本扫描（第一个策略、最后一个 gaps 节奏）；空字符串关闭
##   --out=<路径>          结果 TSV；不传则只打印到 stdout
##   --scenarios           改用「5 结局触达」场景矩阵（守诺/被留下/精明/撑着/收摊）
##
## 输出：一张 TSV。section=summary 为每策略汇总，section=day 为按天明细。

const RUNS_DEFAULT := 200
const DEFAULT_BALANCE := "res://data/balance.json"
const DEFAULT_CONTENT := "res://data/content.json"
const DEFAULT_GAPS := "0,2"
const DEFAULT_DAILY_COSTS := "0,3,5"

## §5.2 策略矩阵：承诺、5 品项价格、备货、街坊选择。
const BUILTIN_STRATEGIES := [
	{
		"name": "好打法",
		"prices": {"egg": 6.0, "meat": 6.0, "mixed": 7.0, "double_egg": 8.0, "double_meat": 9.0},
		# §5.2 写的是 9/7；M-B1 答应王阿姨+老周后要预留 6 蛋 5 肉，
		# 9/7 只剩 3/2 可卖、零断货几乎必败，故按“好打法会多备”改为 16/14
		# （可卖 10/9，零断货达成率约 81%）。
		"stock": {"egg": 16, "meat": 14},
		"commit": ["margin", "nostock", "margin"],
		"accept": ["wang", "zhou"],
	},
	{
		"name": "中间",
		"prices": {"egg": 5.0, "meat": 5.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 8.0},
		"stock": {"egg": 12, "meat": 10},
		"commit": ["volume", "volume", "volume"],
		"accept": ["zhou"],
	},
	{
		"name": "差打法",
		"prices": {"egg": 3.5, "meat": 3.5, "mixed": 4.0, "double_egg": 5.0, "double_meat": 5.5},
		"stock": {"egg": 3, "meat": 2},
		"commit": ["nostock", "nostock", "nostock"],
		"accept": [],
	},
]

## 5 结局触达场景：每个场景对应一个目标结局（用于验证结局与回读）。
const SCENARIOS := [
	{
		"name": "守诺",
		"prices": {"egg": 6.0, "meat": 6.0, "mixed": 7.0, "double_egg": 8.0, "double_meat": 9.0},
		"stock": {"egg": 14, "meat": 12},
		"commit": ["margin", "nostock", "margin"],
		"accept": ["wang", "zhou"],
	},
	{
		"name": "被留下",
		"prices": {"egg": 3.0, "meat": 3.0, "mixed": 3.5, "double_egg": 4.0, "double_meat": 4.5},
		"stock": {"egg": 8, "meat": 6},
		"commit": ["volume", "volume", "volume"],
		"accept": ["wang", "zhou"],
	},
	{
		"name": "精明",
		# 不备蛋：答应王阿姨的 1 蛋每天必然兑现不了，但只卖肉肠仍能交上房租。
		"prices": {"egg": 5.0, "meat": 12.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 14.0},
		"stock": {"egg": 0, "meat": 8},
		"commit": ["margin", "margin", "margin"],
		"accept": ["wang"],
	},
	{
		"name": "撑着",
		"prices": {"egg": 5.0, "meat": 5.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 8.0},
		"stock": {"egg": 10, "meat": 8},
		"commit": ["volume", "volume", "volume"],
		"accept": [],
	},
	{
		"name": "收摊",
		"prices": {"egg": 3.5, "meat": 3.5, "mixed": 4.0, "double_egg": 5.0, "double_meat": 5.5},
		"stock": {"egg": 3, "meat": 2},
		"commit": ["nostock", "nostock", "nostock"],
		"accept": [],
	},
]

const COLUMNS := [
	"section", "strategy", "scheme", "tag", "runs", "day", "commit_id",
	"rent_pct", "kept_pct", "keep_pct", "shrewd_pct", "survive_pct", "fold_pct",
	"vol_pct", "margin_pct", "nostock_pct", "commit_pct",
	"commit_done", "commit_broken", "guest_done", "guest_broken",
	"avg_money", "avg_income", "avg_cost", "avg_gross",
	"avg_sold", "avg_sold_total",
	"egg_sold", "meat_sold", "mixed_sold", "double_egg_sold", "double_meat_sold",
	"stockout_avg", "protect_pct",
]

var main_script: GDScript
var content_template: Dictionary = {}
var strategies: Array = []
var balance_paths: Array = []
var gaps: Array = []
var daily_costs: Array = []
var seed_lo := 1
var seed_hi := RUNS_DEFAULT
var out_path := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not _parse_args(args):
		quit(1)
		return
	main_script = load("res://src/main.gd")
	var t0 := Time.get_ticks_msec()
	var proto = main_script.new()
	proto.content_path = content_path
	proto._load_content()
	content_template = proto.content
	proto.free()
	var rows: Array = []
	for path in balance_paths:
		var bal := _merged_balance(path)
		rows.append_array(_run_scheme(bal, _scheme_name(path)))
	var text := _to_tsv(rows)
	print(text)
	if out_path != "":
		var err := _write_text(out_path, text)
		if err == OK:
			print("[econ_sim] 已写入 %s" % out_path)
		else:
			push_error("[econ_sim] 写入失败 %s（错误 %d）" % [out_path, err])
	print("[econ_sim] %d 行 · 种子 %d..%d · %d 方案 × %d 策略 · %.2fs" % [
		rows.size(), seed_lo, seed_hi, balance_paths.size(), strategies.size(),
		float(Time.get_ticks_msec() - t0) / 1000.0,
	])
	quit()

# ---- Arguments ---------------------------------------------------------------------------

var content_path := DEFAULT_CONTENT

func _parse_args(args: PackedStringArray) -> bool:
	var runs := RUNS_DEFAULT
	var gap_spec := DEFAULT_GAPS
	var cost_spec := DEFAULT_DAILY_COSTS
	var strat_path := ""
	var bal_spec := ""
	var seed_to_given := false
	var use_scenarios := false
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
		elif a.begins_with("--content="):
			content_path = _resolve(a.substr(10))
		elif a.begins_with("--strategies="):
			strat_path = a.substr(13)
		elif a.begins_with("--gaps="):
			gap_spec = a.substr(7)
		elif a.begins_with("--daily-costs="):
			cost_spec = a.substr(14)
		elif a.begins_with("--out="):
			out_path = _resolve(a.substr(6))
		elif a == "--scenarios":
			use_scenarios = true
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
		return false

	balance_paths = []
	for p in bal_spec.split(",", false):
		var path := p.strip_edges()
		if path != "":
			balance_paths.append(path)
	if balance_paths.is_empty():
		balance_paths.append(DEFAULT_BALANCE)

	strategies = (SCENARIOS if use_scenarios else BUILTIN_STRATEGIES).duplicate(true)
	if strat_path != "":
		var loaded := _read_strategies(strat_path)
		if loaded.is_empty():
			push_error("[econ_sim] 策略 CSV 为空或读不到：%s" % strat_path)
			return false
		strategies = loaded

	gaps = []
	for g in gap_spec.split(",", false):
		if g.strip_edges() != "":
			gaps.append(float(g))
	daily_costs = []
	for c in cost_spec.split(",", false):
		if c.strip_edges() != "":
			daily_costs.append(float(c))
	return true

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
		var cells := l.split(",", true)  # 保留行尾空列（accept 可以为空）
		if cells.size() < 12:
			push_warning("[econ_sim] 策略行字段不足 12 个，跳过：%s" % l)
			continue
		if cells[0].strip_edges().to_lower() == "name":
			continue
		var accept: Array = []
		for x in cells[11].split("|", false):
			if x.strip_edges() != "":
				accept.append(x.strip_edges())
		out.append({
			"name": cells[0].strip_edges(),
			"prices": {
				"egg": float(cells[1].strip_edges()),
				"meat": float(cells[2].strip_edges()),
				"mixed": float(cells[3].strip_edges()),
				"double_egg": float(cells[4].strip_edges()),
				"double_meat": float(cells[5].strip_edges()),
			},
			"stock": {"egg": int(cells[6].strip_edges()), "meat": int(cells[7].strip_edges())},
			"commit": [cells[8].strip_edges(), cells[9].strip_edges(), cells[10].strip_edges()],
			"accept": accept,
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
	g._apply_content(content_template)
	g.run_seed = seed_value
	g.reset_run()
	g.rng.seed = seed_value
	g._prepare_day()
	return g

func _apply(g, s: Dictionary, day_idx: int) -> void:
	if not g.choice.is_empty():
		g._choose(0)  # 事件二选一：取第一项（等货 / 少备）
	if day_idx == 1:
		for cid in s.get("accept", []):
			g.accept_commitment(String(cid))
	var prices: Dictionary = s.get("prices", {})
	for id in g.item_ids:
		if prices.has(id):
			g.prices[id] = int(round(float(prices[id]) * 100.0))
	var stock: Dictionary = s.get("stock", {})
	g.stock_egg = mini(int(stock.get("egg", 0)), int(g.stock_cap.get("egg", 9999)))
	g.stock_meat = mini(int(stock.get("meat", 0)), int(g.stock_cap.get("meat", 9999)))
	var commits: Array = s.get("commit", [])
	g.daily_commitment_id = String(commits[day_idx]) if day_idx < commits.size() else "volume"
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
	var n_kept := 0
	var n_keep := 0
	var n_shrewd := 0
	var n_survive := 0
	var n_fold := 0
	var protect := 0
	var money_sum := 0
	var income_sum := 0
	var cost_sum := 0
	var gross_sum := 0
	var sold_sum := 0
	var sold_total := 0
	var item_sum: Dictionary = {}
	var stockout_sum := 0
	var commit_done := 0
	var commit_broken := 0
	var commit_days: Dictionary = {}
	var commit_ok: Dictionary = {}
	var guest_done := 0
	var guest_broken := 0
	var day_runs := 0
	var per_day: Array = []
	for d in range(days):
		per_day.append({"reached": 0, "gross": 0, "sold": 0, "stockouts": 0, "commit_ok": 0, "commit": "", "items": {}})

	for r in range(seed_lo, seed_hi + 1):
		var g = _new_game(r, bal)
		var blocked := false
		for d in range(days):
			_apply(g, s, d)
			g._open_shop()
			if int(g.phase) != g.Phase.SERVICE and not g.choice.is_empty() and String(g.choice.get("kind", "")) == "reserve":
				g._choose(1)  # 备货不足也照常开门（违约），符合差打法的设定
			if int(g.phase) != g.Phase.SERVICE:
				blocked = true
				break
			var guard := 0
			var serve_t := 0.0
			while int(g.phase) == g.Phase.SERVICE and guard < 20000:
				serve_t -= 0.1
				if not g.choice.is_empty():
					g._choose(int(s.get("guest", 0)))
				elif serve_t <= 0.0 and not g.queue.is_empty():
					var c: Dictionary = g.queue[0]
					var serv: Dictionary = c["served"]
					var order: Dictionary = c["order"]
					var served_one := false
					for id in g.item_ids:
						if int(serv.get(id, 0)) < int(order.get(id, 0)):
							g._serve(String(id))
							served_one = true
							break
					if not served_one:
						g.queue.pop_front()
					serve_t = gap
				g._service_update(0.1)
				guard += 1
			if int(g.phase) == g.Phase.SERVICE:
				blocked = true
				break
			# 该天的账在 _after_settle() 推进前读取（各字段按天重置）。
			var st: Dictionary = per_day[d]
			st["reached"] += 1
			st["gross"] += int(g.income) - int(g.cost)
			st["sold"] += int(g.sold)
			st["stockouts"] += int(g.stockouts)
			st["commit"] = String(g.daily_commitment_id)
			var ok := bool(g.daily_commitment_done)
			st["commit_ok"] += 1 if ok else 0
			for id in g.item_ids:
				st["items"][id] = int(st["items"].get(id, 0)) + int(g.sold_by_item.get(id, 0))
				item_sum[id] = int(item_sum.get(id, 0)) + int(g.sold_by_item.get(id, 0))
			var cid := String(g.daily_commitment_id)
			commit_days[cid] = int(commit_days.get(cid, 0)) + 1
			if ok:
				commit_ok[cid] = int(commit_ok.get(cid, 0)) + 1
				commit_done += 1
			else:
				commit_broken += 1
			day_runs += 1
			sold_total += int(g.sold)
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
		match end:
			"kept_by_street":
				n_kept += 1
			"keep_promise":
				n_keep += 1
			"shrewd":
				n_shrewd += 1
			"survive":
				n_survive += 1
			_:
				n_fold += 1
		if int(g.protection) > 0:
			protect += 1
		guest_done += int(g.commitments_done)
		guest_broken += int(g.commitments_broken)
		money_sum += int(g.money)
		sold_sum += int(g.sold)
		g.free()

	var rows: Array = []
	rows.append({
		"section": "summary", "strategy": s["name"], "scheme": scheme, "tag": tag,
		"runs": str(runs), "day": "", "commit_id": "",
		"rent_pct": _pct(rent_paid, runs),
		"kept_pct": _pct(n_kept, runs), "keep_pct": _pct(n_keep, runs),
		"shrewd_pct": _pct(n_shrewd, runs), "survive_pct": _pct(n_survive, runs),
		"fold_pct": _pct(n_fold, runs),
		"vol_pct": _pct(int(commit_ok.get("volume", 0)), int(commit_days.get("volume", 0))),
		"margin_pct": _pct(int(commit_ok.get("margin", 0)), int(commit_days.get("margin", 0))),
		"nostock_pct": _pct(int(commit_ok.get("nostock", 0)), int(commit_days.get("nostock", 0))),
		"commit_pct": _pct(commit_done, day_runs),
		"commit_done": str(commit_done), "commit_broken": str(commit_broken),
		"guest_done": str(guest_done), "guest_broken": str(guest_broken),
		"avg_money": _yuan_avg(money_sum, runs), "avg_income": _yuan_avg(income_sum, runs),
		"avg_cost": _yuan_avg(cost_sum, runs), "avg_gross": _yuan_avg(gross_sum, runs),
		"avg_sold": _num(sold_sum, runs, 1), "avg_sold_total": _num(sold_total, runs, 1),
		"egg_sold": _num(int(item_sum.get("egg", 0)), runs, 1),
		"meat_sold": _num(int(item_sum.get("meat", 0)), runs, 1),
		"mixed_sold": _num(int(item_sum.get("mixed", 0)), runs, 1),
		"double_egg_sold": _num(int(item_sum.get("double_egg", 0)), runs, 1),
		"double_meat_sold": _num(int(item_sum.get("double_meat", 0)), runs, 1),
		"stockout_avg": _num(stockout_sum, runs, 2), "protect_pct": _pct(protect, runs),
	})
	for d in range(days):
		var st: Dictionary = per_day[d]
		if int(st["reached"]) == 0:
			continue
		var n: int = int(st["reached"])
		var items: Dictionary = st["items"]
		rows.append({
			"section": "day", "strategy": s["name"], "scheme": scheme, "tag": tag,
			"runs": str(n), "day": str(d + 1), "commit_id": String(st["commit"]),
			"rent_pct": "", "kept_pct": "", "keep_pct": "", "shrewd_pct": "", "survive_pct": "", "fold_pct": "",
			"vol_pct": "", "margin_pct": "", "nostock_pct": "",
			"commit_pct": _pct(int(st["commit_ok"]), n),
			"commit_done": "", "commit_broken": "", "guest_done": "", "guest_broken": "",
			"avg_money": "", "avg_income": "", "avg_cost": "",
			"avg_gross": _yuan_avg(int(st["gross"]), n),
			"avg_sold": _num(int(st["sold"]), n, 1), "avg_sold_total": "",
			"egg_sold": _num(int(items.get("egg", 0)), n, 1),
			"meat_sold": _num(int(items.get("meat", 0)), n, 1),
			"mixed_sold": _num(int(items.get("mixed", 0)), n, 1),
			"double_egg_sold": _num(int(items.get("double_egg", 0)), n, 1),
			"double_meat_sold": _num(int(items.get("double_meat", 0)), n, 1),
			"stockout_avg": _num(int(st["stockouts"]), n, 2), "protect_pct": "",
		})
	return rows

func _pct(n: int, d: int) -> String:
	return "%.1f" % (100.0 * float(n) / float(d)) if d > 0 else ""

func _num(n: int, d: int, decimals: int) -> String:
	if d <= 0:
		return ""
	return ("%." + str(decimals) + "f") % (float(n) / float(d))

## 金额内部以分存储，输出沿用“元”。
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
