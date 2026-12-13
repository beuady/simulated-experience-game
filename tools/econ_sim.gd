extends SceneTree
## Headless 经济模拟：直接驱动 src/main.gd 的规则，不画图、不建 UI。
## 用法：godot --headless --path . -s res://tools/econ_sim.gd -- [runs]
## 输出每个策略的：交租率、破产率、平均手头/毛利/卖出、保护触发率。

const RUNS_DEFAULT := 200

const STRATEGIES := [
	{"name": "默认(备8/6 价5/5/6)", "egg": 8, "meat": 6, "prices": [5, 5, 6]},
	{"name": "充足(备12/10 价5/5/6)", "egg": 12, "meat": 10, "prices": [5, 5, 6]},
	{"name": "低价走量(备10/8 价4/4/5)", "egg": 10, "meat": 8, "prices": [4, 4, 5]},
	{"name": "高价少备(备8/6 价6/6/7)", "egg": 8, "meat": 6, "prices": [6, 6, 7]},
	{"name": "均衡(备10/8 价5/5/6)", "egg": 10, "meat": 8, "prices": [5, 5, 6]},
]

var main_script: GDScript
var balance: Dictionary

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var runs := RUNS_DEFAULT
	if args.size() > 0:
		runs = int(args[0])
	main_script = load("res://src/main.gd")
	balance = JSON.parse_string(FileAccess.get_file_as_string("res://data/balance.json"))
	print("strategy\truns\trent_pct\tfold_pct\tavg_money\tavg_income\tavg_cost\tavg_gross\tavg_sold\tprotect_pct")
	for s in STRATEGIES:
		_run_strategy(s, runs, 0.0, "完美")
		_run_strategy(s, runs, 2.0, "2秒1份")
	# 出摊费对比：默认策略、人类节奏
	for c in [0.0, 3.0, 5.0]:
		balance["daily_cost"] = c
		_run_strategy(STRATEGIES[0], runs, 2.0, "出摊费%.0f" % c)
	balance["daily_cost"] = 3.0
	quit()

func _new_game(seed_value: int) -> Node:
	var g = main_script.new()
	g.balance = balance
	g.rng.seed = seed_value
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

func _run_strategy(s: Dictionary, runs: int, gap: float, tag: String) -> void:
	var rent_paid := 0
	var fold := 0
	var belong := 0
	var protect := 0
	var money_sum := 0
	var income_sum := 0
	var cost_sum := 0
	var gross_sum := 0
	var sold_sum := 0
	var days_sum := 0
	for r in range(1, runs + 1):
		var g = _new_game(r)
		var blocked := false
		var total_gross := 0
		var total_income := 0
		var total_cost := 0
		var serve_t := 0.0
		for d in range(int(balance.get("days", 3))):
			_apply(g, s)
			g._open_shop()
			if int(g.phase) != g.Phase.SERVICE:
				blocked = true
				break
			var guard := 0
			serve_t = 0.0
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
			total_income += int(g.income)
			total_cost += int(g.cost)
			total_gross += int(g.income) - int(g.cost)
			g._after_settle()
			if int(g.phase) == g.Phase.ENDING:
				break
		if bool(g.rent_paid):
			rent_paid += 1
		if String(g.ending) == "fold" or blocked:
			fold += 1
		if String(g.ending) == "belong":
			belong += 1
		if int(g.protection) > 0:
			protect += 1
		money_sum += int(g.money)
		income_sum += total_income
		cost_sum += total_cost
		gross_sum += total_gross
		sold_sum += int(g.sold)
		days_sum += int(g.day)
		g.free()
	print("%s-%s\t%d\t%.1f\t%.1f\t%.2f\t%.2f\t%.2f\t%.2f\t%.1f\t%.1f" % [
		s["name"], tag, runs,
		100.0 * rent_paid / runs, 100.0 * fold / runs,
		float(money_sum) / runs / 100.0,
		float(income_sum) / runs / 100.0,
		float(cost_sum) / runs / 100.0,
		float(gross_sum) / runs / 100.0,
		float(sold_sum) / runs,
		100.0 * protect / runs,
	])
