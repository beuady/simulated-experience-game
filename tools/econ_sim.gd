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
##   --steamer=on|off      蒸笼开关：off = 99 格 0 秒即时出餐（对照旧版）；默认 on
##   --slots=N             覆盖蒸笼格数（默认读 content.json 的 steamer.slots）
##   --patience=X          覆盖耐心秒数（默认读 balance.json 的 patience）
##   --ai=presteam|reactive|both
##                         AI 策略：空档预蒸 / 只现蒸 / 两档都跑（tag 加·预蒸/·现蒸）
##   --out=<路径>          结果 TSV；不传则只打印到 stdout
##   --scenarios           改用「5 结局触达」场景矩阵（守诺/被留下/精明/撑着/收摊）
##   --level=<id>          按 v3 关卡配置跑单关（1-1/1-2/1-3），输出通关率与印章率
##   --campaign            串联 1-1→1-3，验证 30% 结转；按关输出漏斗通关率
##   --start-rep=<x>       关卡模式指定继承口碑（模拟从上一关带入，默认 rep_start）
##   --start-cash=<分>     关卡模式指定上一关余钱（用于 30% 结转，默认 0）
##   --ai-starts=N         每个动作最多上笼 N 格（默认：旧单局 1，关卡 3）
##
## 输出：一张 TSV。section=summary 为每策略汇总，section=day 为按天明细。
## 关卡模式的 summary 行额外填 level / clear_pct / stamp2_pct / stamp3_pct / avg_stamps。

const RUNS_DEFAULT := 200
const DEFAULT_BALANCE := "res://data/balance.json"
const DEFAULT_CONTENT := "res://data/content.json"
const DEFAULT_GAPS := "0,2"
const DEFAULT_DAILY_COSTS := "0,3,5"

## §5.2 策略矩阵：承诺、5 品项价格、备货、街坊选择。
const BUILTIN_STRATEGIES := [
	{
		"name": "好打法",
		"prices": {"egg": 7.5, "meat": 7.5, "mixed": 8.5, "double_egg": 9.5, "double_meat": 10.5},
		# M-E（蒸笼）重标定：出餐速度成为瓶颈，好打法用更高定价压低需求，
		# 并把备货提到 18/16（王+周预留后仍可卖 12/11）。
		# 承诺改成零断货×3：M-E 的 stockouts 是“客人没等到”，三天都测才有样本
		# （只测第 2 天会到 94.5%，落在目标区间之外）。
		"stock": {"egg": 18, "meat": 16},
		"commit": ["nostock", "nostock", "nostock"],
		"accept": ["wang", "zhou"],
	},
	{
		"name": "中间",
		"prices": {"egg": 5.0, "meat": 5.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 8.0},
		"stock": {"egg": 16, "meat": 14},
		"commit": ["volume", "volume", "volume"],
		"accept": ["zhou"],
	},
	{
		"name": "差打法",
		"prices": {"egg": 2.8, "meat": 2.8, "mixed": 3.3, "double_egg": 3.8, "double_meat": 4.3},
		# M-E：差打法的输点改为“定价太低”——备货 12/10 已经够卖、离开率落在
		# 30–45%，但单价撑不起房租（交租约 15%）。旧的 3/2 备货会让离开率冲到
		# 80%，超出规格区间，且整体破产 33.3% 也超出 10–30%。
		"stock": {"egg": 16, "meat": 14},
		"commit": ["nostock", "nostock", "nostock"],
		"accept": [],
	},
]

## 关卡模式策略矩阵：1-1~1-3 只开 3 个基础品项（蛋/肉/蛋肉），
## 目标从「交租活下来」变成「销量/口碑/街坊承诺」，所以价格与备货用基础价位，
## 而不是旧单局那套用高价压需求、防断货的数值。
const LEVEL_STRATEGIES := [
	{
		"name": "好打法",
		"prices": {"egg": 5.0, "meat": 5.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 8.0},
		"stock": {"egg": 20, "meat": 18},
		# 1-4 起多开双蛋/双肉：单一原料消耗翻倍，蛋肉配比要跟着品项集调整。
		"stock_by_level": {
			"1-4": {"egg": 16, "meat": 14},
			"1-5": {"egg": 20, "meat": 20},
			"1-6": {"egg": 20, "meat": 20},
		},
		# 后三关按天备货：第 1 天客流低少备，早高峰日与终局日多备。
		"stock_by_day": {
			"1-4": [{"egg": 14, "meat": 12}, {"egg": 18, "meat": 16}, {"egg": 18, "meat": 16}],
			"1-5": [{"egg": 20, "meat": 16}, {"egg": 30, "meat": 24}, {"egg": 26, "meat": 20}],
			"1-6": [{"egg": 28, "meat": 20}, {"egg": 28, "meat": 20}, {"egg": 28, "meat": 20}],
		},
		# 后三关目标不再是「多卖」，把单价抬一点压低客流，给 5s 双料留出蒸制余量。
		"prices_by_level": {
			"1-4": {"egg": 6.0, "meat": 6.0, "mixed": 7.0, "double_egg": 8.0, "double_meat": 9.0},
			"1-5": {"egg": 5.5, "meat": 5.5, "mixed": 6.5, "double_egg": 7.5, "double_meat": 8.5},
			"1-6": {"egg": 5.0, "meat": 5.0, "mixed": 6.0, "double_egg": 7.0, "double_meat": 8.0},
		},
		# 1-6 主目标要求「街坊兑现 ≥ 2 项」，好打法必须接满两条；1-5 第 3 印也要 2 项。
		"accept_by_level": {
			"1-4": ["wang"],
			"1-5": ["wang", "zhou"],
			"1-6": ["wang", "zhou"],
		},
		"event_choice": 1,
		"commit": ["margin", "margin", "margin"],
		"accept": ["wang"],
	},
	{
		"name": "中间",
		"prices": {"egg": 6.0, "meat": 6.0, "mixed": 7.0, "double_egg": 8.0, "double_meat": 9.0},
		"stock": {"egg": 16, "meat": 14},
		"stock_by_level": {
			"1-4": {"egg": 20, "meat": 16},
			"1-5": {"egg": 20, "meat": 18},
			"1-6": {"egg": 20, "meat": 18},
		},
		"commit": ["volume", "volume", "volume"],
		"accept": ["wang"],
	},
	{
		"name": "差打法",
		"prices": {"egg": 3.5, "meat": 3.5, "mixed": 4.0, "double_egg": 5.0, "double_meat": 5.5},
		"stock": {"egg": 7, "meat": 6},
		"commit": ["nostock", "nostock", "nostock"],
		"accept": [],
	},
]

## 5 结局触达场景：每个场景对应一个目标结局（用于验证结局与回读）。
const SCENARIOS := [
	{
		"name": "守诺",
		"prices": {"egg": 6.0, "meat": 6.0, "mixed": 7.0, "double_egg": 8.0, "double_meat": 9.0},
		"stock": {"egg": 20, "meat": 18},
		"commit": ["margin", "nostock", "margin"],
		"accept": ["wang", "zhou"],
	},
	{
		"name": "被留下",
		"prices": {"egg": 3.0, "meat": 3.0, "mixed": 3.5, "double_egg": 4.0, "double_meat": 4.5},
		"stock": {"egg": 7, "meat": 6},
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
	"leave_pct", "waste_avg", "util_pct", "wait_avg",
	"r_no_stock", "r_steamer_full", "r_wrong_ready", "r_late",
	"level", "clear_pct", "stamp2_pct", "stamp3_pct", "avg_stamps",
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
	content_template = _steamer_template(proto.content)
	proto.free()
	if level_id != "" and not _all_level_ids().has(level_id):
		push_error("[econ_sim] 未知关卡 --level=%s（可用：%s）" % [level_id, ",".join(_all_level_ids())])
		quit(1)
		return
	if campaign_mode and _all_level_ids().is_empty():
		push_error("[econ_sim] content.json 没有 chapters，无法 --campaign")
		quit(1)
		return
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
var steamer_on := true
var slots_override := 0
var patience_override := -1.0
var ai_mode := "presteam"
var level_id := ""
var campaign_mode := false
var verbose := false
var ai_starts_override := 0
var start_rep_override := -1.0
var start_cash_override := -1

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
		elif a == "--steamer" or a == "--steamer=on":
			steamer_on = true
		elif a == "--steamer=off":
			steamer_on = false
		elif a.begins_with("--slots="):
			slots_override = int(a.substr(8))
		elif a.begins_with("--patience="):
			patience_override = float(a.substr(11))
		elif a.begins_with("--ai="):
			ai_mode = a.substr(5).strip_edges()
		elif a.begins_with("--level="):
			level_id = a.substr(8).strip_edges()
		elif a == "--campaign":
			campaign_mode = true
		elif a == "--verbose":
			verbose = true
		elif a.begins_with("--start-rep="):
			start_rep_override = float(a.substr(12))
		elif a.begins_with("--start-cash="):
			start_cash_override = int(a.substr(13))
		elif a.begins_with("--ai-starts="):
			ai_starts_override = maxi(1, int(a.substr(12)))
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
	if not ["presteam", "reactive", "both"].has(ai_mode):
		push_warning("[econ_sim] 未知 --ai=%s，回退 presteam" % ai_mode)
		ai_mode = "presteam"

	balance_paths = []
	for p in bal_spec.split(",", false):
		var path := p.strip_edges()
		if path != "":
			balance_paths.append(path)
	if balance_paths.is_empty():
		balance_paths.append(DEFAULT_BALANCE)

	var default_set: Array = SCENARIOS if use_scenarios else BUILTIN_STRATEGIES
	if (level_id != "" or campaign_mode) and not use_scenarios:
		default_set = LEVEL_STRATEGIES
	strategies = default_set.duplicate(true)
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

## 覆盖 content 的 steamer 段：--steamer=off 退化成 99 格 0 秒的即时出餐。
func _steamer_template(c: Dictionary) -> Dictionary:
	var out: Dictionary = c.duplicate(true)
	var st: Dictionary = {}
	if out.get("steamer", {}) is Dictionary:
		st = (out["steamer"] as Dictionary).duplicate(true)
	if st.is_empty():
		st = {"slots": 3, "base_time": 4.0, "time_by_item": {}}
	if not steamer_on:
		var zero := {}
		for it in out.get("items", []):
			zero[String(it.get("id", ""))] = 0.0
		st = {"slots": 99, "base_time": 0.0, "time_by_item": zero,
			"ready_occupies_slot": false, "packaging_unlimited": true,
			"serve_mode": "first_fulfillable", "auto_serve": true,
			"waste_counts_leftover": true, "allow_cancel": false}
	elif slots_override > 0:
		st["slots"] = slots_override
	out["steamer"] = st
	return out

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
	var b := bal.duplicate()
	if patience_override > 0.0:
		b["patience"] = patience_override
	for s in strategies:
		for gap in gaps:
			for ai in _ai_modes():
				var tag := _gap_tag(gap)
				if ai_mode == "both":
					tag += "·" + ("预蒸" if ai == "presteam" else "现蒸")
				if level_id != "" or campaign_mode:
					rows.append_array(_run_level_strategy(s, b, scheme, gap, tag, ai))
				else:
					rows.append_array(_run_strategy(s, b, scheme, gap, tag, ai))
	if level_id != "" or campaign_mode:
		return rows
	if not daily_costs.is_empty() and not strategies.is_empty() and not gaps.is_empty():
		var gap: float = gaps[gaps.size() - 1]
		var ai0: String = _ai_modes()[0]
		for c in daily_costs:
			var swept := b.duplicate()
			swept["daily_cost"] = c
			rows.append_array(_run_strategy(strategies[0], swept, scheme, gap, "出摊费%.0f" % c, ai0))
	return rows

func _ai_modes() -> Array:
	if ai_mode == "both":
		return ["presteam", "reactive"]
	return [ai_mode]

func _new_game(seed_value: int, bal: Dictionary) -> Node:
	var g = main_script.new()
	g.balance = bal
	g._apply_content(content_template)
	g.save_enabled = false
	g.run_seed = seed_value
	g.reset_run()
	g.rng.seed = seed_value
	if (level_id != "" or campaign_mode) and (start_rep_override >= 0.0 or start_cash_override >= 0):
		g.campaign = {
			"last_end_cash": maxi(0, start_cash_override),
			"rep": start_rep_override if start_rep_override >= 0.0 else float(bal.get("rep_start", 2.5)),
			"guest_relations": {},
		}
	g._prepare_day()
	return g

func _apply(g, s: Dictionary, day_idx: int) -> void:
	if not g.choice.is_empty():
		# 事件二选一：好打法选「加急」（多花 ¥3 保住备货），其余选第一项。
		var opts: Array = g.choice.get("options", [])
		var pick := clampi(int(s.get("event_choice", 0)), 0, maxi(0, opts.size() - 1))
		g._choose(pick)
	if day_idx == 1:
		var accept_list: Array = s.get("accept", [])
		var accept_by_level = s.get("accept_by_level", {})
		if accept_by_level is Dictionary and accept_by_level.has(g.level_id):
			accept_list = accept_by_level[g.level_id]
		for cid in accept_list:
			g.accept_commitment(String(cid))
	var prices: Dictionary = s.get("prices", {})
	var prices_by_level = s.get("prices_by_level", {})
	if prices_by_level is Dictionary and prices_by_level.has(g.level_id):
		prices = prices_by_level[g.level_id]
	for id in g.item_ids:
		if prices.has(id):
			g.prices[id] = int(round(float(prices[id]) * 100.0))
	var stock: Dictionary = s.get("stock", {})
	var by_level = s.get("stock_by_level", {})
	if by_level is Dictionary and by_level.has(g.level_id):
		stock = by_level[g.level_id]
	var by_day = s.get("stock_by_day", {})
	if by_day is Dictionary and by_day.has(g.level_id):
		var day_list: Array = by_day[g.level_id]
		if day_idx < day_list.size():
			stock = day_list[day_idx]
	# 第 1 天继承来的生料是免费的额外库存，策略给的 stock 是「在此基础上再备多少」。
	var add_e := int(g.inherited_egg) if day_idx == 0 else 0
	var add_m := int(g.inherited_meat) if day_idx == 0 else 0
	g.stock_egg = mini(int(stock.get("egg", 0)) + add_e, int(g.stock_cap.get("egg", 9999)))
	g.stock_meat = mini(int(stock.get("meat", 0)) + add_m, int(g.stock_cap.get("meat", 9999)))
	var commits: Array = s.get("commit", [])
	g.daily_commitment_id = String(commits[day_idx]) if day_idx < commits.size() else "volume"
	var cap: int = int(g.money) - int(g._daily_cost())
	var trim_guard := 0
	while int(g._prep_cost()) > cap and (g.stock_meat > 0 or g.stock_egg > 0) and trim_guard < 200:
		trim_guard += 1
		if not g.level_cfg.is_empty():
			# 关卡模式按余额等比削减，避免只砍肉导致单边缺料。
			if g.stock_egg >= g.stock_meat and g.stock_egg > 0:
				g.stock_egg -= 1
			elif g.stock_meat > 0:
				g.stock_meat -= 1
			elif g.stock_egg > 0:
				g.stock_egg -= 1
		elif g.stock_meat > 0:
			g.stock_meat -= 1
		elif g.stock_egg > 0:
			g.stock_egg -= 1

## 模拟玩家操作：每个动作间隔做上笼决定。
## 旧单局 1 次/动作保持历史基线；关卡模式一个动作最多填 3 格（3 个基础品项、蒸笼 3 格，
## 相当于玩家在 2 秒里连按几下），否则 2 秒/动作的人工模型会被 10–12 客/天的教学关需求压垮。
## presteam：先补队首缺口；队首已覆盖/无人时预蒸需求权重最高的品项。
## reactive：只蒸队首当前缺的品项，不预蒸。
func _ai_step(g, mode: String) -> void:
	var max_starts := 3 if not g.level_cfg.is_empty() else 1
	if ai_starts_override > 0:
		max_starts = ai_starts_override
	for i in range(max_starts):
		if not _ai_step_once(g, mode):
			break


func _ai_step_once(g, mode: String) -> bool:
	# 队首优先；队首缺料/已在蒸时顺延到后面可整单出的客人（与空格键同一口径）。
	for c in g.queue:
		for need in g._unmet_needs(c):
			if g._steaming_for(need):
				continue
			if g._can_steam(need):
				g._start_steam(need)
				return true
	if mode != "presteam":
		return false
	if g.arrivals.is_empty() or g._free_slot() < 0:
		return false
	var weights: Dictionary = g._menu_weights()
	var orderable: Array = g._orderable_items()
	var best := ""
	var best_w := -1.0
	for id in weights:
		var sid := String(id)
		if not orderable.has(sid):
			continue
		if _ready_or_steaming(g, sid) or not g._can_steam(sid):
			continue
		var w := float(weights[id])
		if w > best_w:
			best_w = w
			best = sid
	if best != "":
		g._start_steam(best)
		return true
	return false

func _ready_or_steaming(g, id: String) -> bool:
	return g._packed_count(id) > 0 or g._steaming_for(id)

func _all_level_ids() -> Array:
	var out: Array = []
	var chapters = content_template.get("chapters", [])
	if not (chapters is Array):
		return out
	for ch in chapters:
		if not (ch is Dictionary):
			continue
		var lvs = ch.get("levels", [])
		if not (lvs is Array):
			continue
		var sorted: Array = (lvs as Array).duplicate()
		sorted.sort_custom(func(a, b): return int(a.get("index", 0)) < int(b.get("index", 0)))
		for lv in sorted:
			if lv is Dictionary:
				out.append(String(lv.get("id", "")))
	return out


func _level_row(s: Dictionary, scheme: String, tag: String, runs: int, lid: String,
		cleared: int, stamp2: int, stamp3: int, stamps: int) -> Dictionary:
	var row := {}
	for col in COLUMNS:
		row[col] = ""
	row["section"] = "summary"
	row["strategy"] = s["name"]
	row["scheme"] = scheme
	row["tag"] = tag
	row["runs"] = str(runs)
	row["level"] = lid
	row["clear_pct"] = _pct(cleared, runs)
	row["stamp2_pct"] = _pct(stamp2, runs)
	row["stamp3_pct"] = _pct(stamp3, runs)
	row["avg_stamps"] = _num(stamps, runs, 2)
	return row


## v3 关卡模式：单关跑通/失败，或 --campaign 串联 1-1→1-3 验证 30% 结转。
func _run_level_strategy(s: Dictionary, bal: Dictionary, scheme: String, gap: float, tag: String, ai: String) -> Array:
	var runs := seed_hi - seed_lo + 1
	var chain: Array = _all_level_ids() if campaign_mode else [level_id]
	var per: Dictionary = {}
	for lid in chain:
		per[lid] = {"cleared": 0, "stamp2": 0, "stamp3": 0, "stamps": 0}
	var campaign_clear := 0
	var campaign_stamps := 0
	for r in range(seed_lo, seed_hi + 1):
		var g = _new_game(r, bal)
		var all_ok := true
		var run_stamps := 0
		for lid in chain:
			if not g.start_level(String(lid), {"sim": true}):
				all_ok = false
				break
			if verbose:
				print("[seed %d] %s start cash=%d rep=%.2f" % [r, lid, g.money, g.rep])
			var blocked := false
			for d in range(int(g.days_total())):
				_apply(g, s, d)
				g._open_shop()
				if int(g.phase) != g.Phase.SERVICE and not g.choice.is_empty() and String(g.choice.get("kind", "")) == "reserve":
					g._choose(1)  # 备货不足也照常开门（违约），与旧策略一致
				if int(g.phase) != g.Phase.SERVICE:
					blocked = true
					break
				var guard := 0
				var act_t := 0.0
				while int(g.phase) == g.Phase.SERVICE and guard < 20000:
					act_t -= 0.1
					if not g.choice.is_empty():
						g._choose(int(s.get("guest", 0)))
					elif act_t <= 0.0:
						_ai_step(g, ai)
						act_t = gap
					var prev_out := int(g.stockouts)
					var q_before: Array = []
					if verbose:
						for cq in g.queue:
							q_before.append("%s:%s" % [String(cq.get("kind", "")), str(cq.get("order", {}))])
					g._service_update(0.1)
					if verbose and int(g.stockouts) > prev_out:
						var sl_before: Array = []
						for sl in g.steamer_slots:
							sl_before.append("%s/%s" % [String(sl.get("state", "")), String(sl.get("item_id", ""))])
						print("[seed %d] %s day %d LEAVE q=%s packed=%s slots=%s stock=%d/%d reasons=%s" % [
							r, lid, int(g.day), str(q_before), str(g.packed), str(sl_before),
							int(g.stock_egg), int(g.stock_meat), str(g.stockout_reasons)])
					guard += 1
				if int(g.phase) == g.Phase.SERVICE:
					blocked = true
					break
				if verbose:
					print("[seed %d] %s day %d stockouts=%d reasons=%s stock=%d/%d sold=%d packed=%d money=%d" % [
						r, lid, int(g.day), int(g.stockouts), str(g.stockout_reasons),
						int(g.stock_egg), int(g.stock_meat), int(g.sold), g._packed_total(), int(g.money)])
				g._after_settle()
				if int(g.phase) == g.Phase.LEVEL_END:
					break
			var res: Dictionary = g.level_result
			if verbose:
				print("[seed %d] %s cleared=%s stamps=%d cash=%d rep=%.2f gross=%d sold=%d stockouts=%s fail=%s" % [
					r, lid, str(res.get("cleared", false)), int(res.get("stamps", 0)),
					int(g.money), g.rep, int(res.get("summary", {}).get("total_gross", 0)),
					int(res.get("summary", {}).get("total_sold", 0)),
					str(g.level_day_stockouts), str(res.get("fail_reasons", []))])
			if bool(res.get("cleared", false)) and not blocked:
				var st := int(res.get("stamps", 0))
				per[lid]["cleared"] += 1
				per[lid]["stamps"] += st
				run_stamps += st
				var fl: Dictionary = res.get("stamp_flags", {})
				if bool(fl.get("stamp2", false)):
					per[lid]["stamp2"] += 1
				if bool(fl.get("stamp3", false)):
					per[lid]["stamp3"] += 1
			else:
				all_ok = false
				break
		if all_ok:
			campaign_clear += 1
			campaign_stamps += run_stamps
		g.free()
	var rows: Array = []
	for lid in chain:
		var d: Dictionary = per[lid]
		rows.append(_level_row(s, scheme, tag, runs, String(lid), int(d["cleared"]),
			int(d["stamp2"]), int(d["stamp3"]), int(d["stamps"])))
	if campaign_mode:
		rows.append(_level_row(s, scheme, tag, runs, "campaign", campaign_clear,
			0, 0, campaign_stamps))
	return rows


func _run_strategy(s: Dictionary, bal: Dictionary, scheme: String, gap: float, tag: String, ai: String) -> Array:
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
	var arrived_sum := 0
	var leave_sum := 0
	var waste_sum := 0
	var busy_sum := 0.0
	var util_sum := 0.0
	var wait_sum := 0.0
	var served_sum := 0
	var reason_sums := {"no_stock": 0, "steamer_full": 0, "wrong_ready": 0, "late": 0}
	var commit_done := 0
	var commit_broken := 0
	var commit_days: Dictionary = {}
	var commit_ok: Dictionary = {}
	var guest_done := 0
	var guest_broken := 0
	var day_runs := 0
	var per_day: Array = []
	for d in range(days):
		per_day.append({"reached": 0, "gross": 0, "sold": 0, "stockouts": 0, "commit_ok": 0, "commit": "", "items": {},
			"arrived": 0, "leaves": 0, "waste": 0, "busy": 0.0, "util_total": 0.0, "wait": 0.0, "served": 0,
			"r_no_stock": 0, "r_steamer_full": 0, "r_wrong_ready": 0, "r_late": 0})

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
			var act_t := 0.0
			while int(g.phase) == g.Phase.SERVICE and guard < 20000:
				act_t -= 0.1
				if not g.choice.is_empty():
					g._choose(int(s.get("guest", 0)))
				elif act_t <= 0.0:
					_ai_step(g, ai)
					act_t = gap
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
			st["arrived"] += int(g.arrived_count)
			st["leaves"] += int(g.stockouts)
			st["waste"] += int(g.waste_units)
			st["busy"] += float(g.steamer_busy_time)
			st["util_total"] += float(g.steamer_time_total)
			st["wait"] += float(g.total_wait)
			st["served"] += int(g.served_count)
			for rk in ["no_stock", "steamer_full", "wrong_ready", "late"]:
				st["r_" + String(rk)] = int(st.get("r_" + String(rk), 0)) + int(g.stockout_reasons.get(rk, 0))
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
			arrived_sum += int(g.arrived_count)
			leave_sum += int(g.stockouts)
			waste_sum += int(g.waste_units)
			busy_sum += float(g.steamer_busy_time)
			util_sum += float(g.steamer_time_total)
			wait_sum += float(g.total_wait)
			served_sum += int(g.served_count)
			for rk in ["no_stock", "steamer_full", "wrong_ready", "late"]:
				reason_sums[rk] = int(reason_sums[rk]) + int(g.stockout_reasons.get(rk, 0))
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
		"leave_pct": _pct(leave_sum, arrived_sum),
		"waste_avg": _num(waste_sum, day_runs, 2),
		"util_pct": _pctf(busy_sum, util_sum),
		"wait_avg": _numf(wait_sum, served_sum, 2),
		"r_no_stock": _pct(int(reason_sums["no_stock"]), leave_sum),
		"r_steamer_full": _pct(int(reason_sums["steamer_full"]), leave_sum),
		"r_wrong_ready": _pct(int(reason_sums["wrong_ready"]), leave_sum),
		"r_late": _pct(int(reason_sums["late"]), leave_sum),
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
			"leave_pct": _pct(int(st["leaves"]), int(st["arrived"])),
			"waste_avg": _num(int(st["waste"]), n, 2),
			"util_pct": _pctf(float(st["busy"]), float(st["util_total"])),
			"wait_avg": _numf(float(st["wait"]), int(st["served"]), 2),
			"r_no_stock": _pct(int(st["r_no_stock"]), int(st["leaves"])),
			"r_steamer_full": _pct(int(st["r_steamer_full"]), int(st["leaves"])),
			"r_wrong_ready": _pct(int(st["r_wrong_ready"]), int(st["leaves"])),
			"r_late": _pct(int(st["r_late"]), int(st["leaves"])),
		})
	return rows

func _pct(n: int, d: int) -> String:
	return "%.1f" % (100.0 * float(n) / float(d)) if d > 0 else ""

func _num(n: int, d: int, decimals: int) -> String:
	if d <= 0:
		return ""
	return ("%." + str(decimals) + "f") % (float(n) / float(d))

func _numf(n: float, d: int, decimals: int) -> String:
	if d <= 0:
		return ""
	return ("%." + str(decimals) + "f") % (n / float(d))

func _pctf(n: float, d: float) -> String:
	return "%.1f" % (100.0 * n / d) if d > 0.0 else ""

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
