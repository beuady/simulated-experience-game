extends Node2D
## 早点 — Godot 竖切片：备货 → 出餐 → 收摊 → 交租。数值取自 data/balance.json。
## 玩法与 prototypes/zaodian 同步：蛋/肉两种原料，蛋肉肠同时消耗各一份；
## 每天一个事件、一个附加目标；四个街坊各有记忆。

enum Phase { TITLE, NAME, PREP, SERVICE, SETTLE, ENDING }

const W := 1280.0
const H := 720.0

const C_SKY := Color("#7fa8c9")
const C_SKY_WARM := Color("#f2c795")
const C_BLDG := Color("#3a4a60")
const C_WIN_OFF := Color("#596c83")
const C_WIN_ON := Color("#ffe0a2")
const C_ROAD := Color("#55616f")
const C_PAPER := Color("#f2e8d5")
const C_PAPER2 := Color("#e3d4b8")
const C_INK := Color("#2a241c")
const C_INK_SOFT := Color("#6f6249")
const C_SEAL := Color("#c8402a")
const C_GOOD := Color("#2f7a52")
const C_HUD := Color("#1c2634")
const C_HUD_SOFT := Color("#3f4d60")
const C_CREAM := Color("#fff8e8")
const C_CART := Color("#6a4a30")
const C_CART2 := Color("#8a6540")
const C_AWNING := Color("#c8402a")

const NAMES := ["老陈", "阿芳", "小周", "老赵", "大叔", "小吴", "阿强", "老孙", "娟姐"]

var balance: Dictionary = {}
var font: SystemFont
var rng := RandomNumberGenerator.new()
var name_edit: LineEdit
var music: AudioStreamPlayer

var phase: int = Phase.TITLE
var shop_name := "早点"

var day := 1
var money := 4500
var egg_price := 450
var meat_price := 650
var mixed_price := 750
var stock_egg := 8
var stock_meat := 6
var rep := 2.5
var income := 0
var cost := 0
var sold := 0
var sold_egg := 0
var sold_meat := 0
var sold_mixed := 0
var leftover := 0
var leftover_cost := 0
var target := 10
var goal_done := false
var weather := "clear"
var cost_mul := 1.0
var prep_field := 0
var spawn_t := 0.0
var queue: Array = []
var arrivals: Array = []
var day_lines: Array = []
var story_log: Array = []
var memory_gift := false
var credit_given := false
var credit_returned := false
var wang_asked := false
var protection := 0
var rent_paid := false
var ending := ""
var flash := ""
var flash_t := 0.0
var windows_lit := 0
var t := 0.0

var morning_event: Dictionary = {}
var bonus: Dictionary = {}
var bonus_done := false
var stockouts := 0
var rent_cut := 0
var zhou_asked := false
var zhou_paid := false
var student_met := false
var choice: Dictionary = {}

func _ready() -> void:
	rng.seed = 1
	var txt := FileAccess.get_file_as_string("res://data/balance.json")
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		balance = parsed
	font = SystemFont.new()
	font.font_names = PackedStringArray(["PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC"])
	name_edit = LineEdit.new()
	name_edit.size = Vector2(520, 64)
	name_edit.position = Vector2(380, 330)
	name_edit.add_theme_font_override("font", font)
	name_edit.add_theme_font_size_override("font_size", 30)
	name_edit.visible = false
	name_edit.text_submitted.connect(_on_name_submitted)
	add_child(name_edit)
	_start_music()
	reset_run()
	for a in OS.get_cmdline_user_args():
		if a == "--state=prep":
			phase = Phase.PREP
		elif a == "--state=service":
			phase = Phase.PREP
			_open_shop()
		elif a == "--state=ending":
			phase = Phase.ENDING
			rent_paid = true
			memory_gift = true
			ending = "belong"
		elif a == "--state=choice" or a == "--state=zhou":
			day = 2
			_prepare_day()
			_open_shop()
			_open_choice("zhou", "工地老周：今天赶工，要 5 份蛋肉肠，批发价每份便宜 ¥1，行吗？",
				["接单（最多 5 份蛋肉肠）", "不接，按原价零卖"], {})
			if a == "--state=zhou":
				_choose(0)

func _start_music() -> void:
	var stream := ResourceLoader.load("res://assets/audio/morning_loop.wav", "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
	if stream == null:
		push_warning("BGM 未加载：assets/audio/morning_loop.wav")
		return
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length() * float(stream.mix_rate))
	music = AudioStreamPlayer.new()
	music.stream = stream
	music.volume_db = linear_to_db(clampf(float(balance.get("music_volume", 0.35)), 0.001, 1.0))
	add_child(music)
	music.play()

func _exit_tree() -> void:
	if music != null:
		music.stop()
		music.stream = null

func _toggle_music() -> void:
	if music == null:
		return
	if music.playing:
		music.stop()
	else:
		music.play()

func _b(key: String, def: float) -> float:
	return float(balance.get(key, def))

func _b_fen(key: String, def: float) -> int:
	return int(round(_b(key, def) * 100.0))

func reset_run() -> void:
	rng.seed = 1
	day = 1
	money = _b_fen("start_money", 45.0)
	egg_price = _b_fen("egg_price", 4.5)
	meat_price = _b_fen("meat_price", 6.5)
	mixed_price = _b_fen("mixed_price", 7.5)
	stock_egg = int(balance.get("start_stock_egg", 8))
	stock_meat = int(balance.get("start_stock_meat", 6))
	rep = _b("rep_start", 2.5)
	queue = []
	arrivals = []
	day_lines = []
	story_log = []
	memory_gift = false
	credit_given = false
	credit_returned = false
	wang_asked = false
	protection = 0
	rent_paid = false
	ending = ""
	flash = ""
	flash_t = 0.0
	windows_lit = 0
	t = 0.0
	zhou_asked = false
	zhou_paid = false
	student_met = false
	choice = {}
	_prepare_day()
	phase = Phase.TITLE

# ---- Events and daily goals --------------------------------------------------------------

func _event_info(id: String) -> Dictionary:
	match id:
		"rain":
			return {"name": "雨", "note": "人少 · 进价涨", "cust": _b("event_rain_cust", 0.7), "cost": _b("event_rain_cost", 1.2)}
		"rival":
			return {"name": "隔壁新摊", "note": "客人被抢走一些", "cust": _b("event_rival_cust", 0.75), "cost": 1.0}
		"friends":
			return {"name": "熟客带朋友", "note": "今天人多", "cust": _b("event_friends_cust", 1.3), "cost": 1.0}
		"exam":
			return {"name": "考试周", "note": "蛋肉肠更受欢迎", "cust": 1.0, "cost": 1.0, "mixed_bias": _b("event_exam_mixed_bias", 2.2)}
		"cold":
			return {"name": "突然降温", "note": "蛋肠好卖，肉肠少人点", "cust": _b("event_cold_cust", 1.1), "cost": 1.0, "egg_bias": _b("event_cold_egg_bias", 1.5), "meat_bias": _b("event_cold_meat_bias", 0.6)}
		"supply":
			return {"name": "原料断供", "note": "进价涨", "cust": 1.0, "cost": _b("event_supply_cost", 1.4)}
		"inspection":
			return {"name": "城管检查", "note": "罚了一笔", "cust": 1.0, "cost": 1.0, "fee": _b_fen("event_fee", 5.0)}
		"lottery":
			return {"name": "彩票中奖", "note": "白得一笔", "cust": 1.0, "cost": 1.0, "bonus": _b_fen("event_bonus", 10.0)}
		_:
			return {"name": "晴", "note": "寻常的一天", "cust": 1.0, "cost": 1.0}

func _event_pool(d: int) -> Array:
	match d:
		1:
			return ["friends", "exam", "cold", "lottery", "rival"]
		2:
			return ["rain"]
		3:
			return ["rival", "supply", "inspection", "friends", "cold", "exam"]
		_:
			return ["clear"]

func _bonus_info(d: int) -> Dictionary:
	match d:
		1:
			return {"id": "nostock", "text": "今天零断货", "reward": "奖 %s" % _yuan(_b_fen("bonus_cash", 5.0))}
		2:
			return {"id": "volume", "text": "卖出 12 份", "reward": "口碑 +%.1f" % _b("bonus_rep", 0.3)}
		3:
			return {"id": "trim", "text": "剩货不超过 2 份", "reward": "房租 −%s" % _yuan(_b_fen("bonus_rent_cut", 5.0))}
		_:
			return {"id": "none", "text": "无", "reward": ""}

func _prepare_day() -> void:
	income = 0
	cost = 0
	sold = 0
	sold_egg = 0
	sold_meat = 0
	sold_mixed = 0
	leftover = 0
	leftover_cost = 0
	goal_done = false
	queue = []
	arrivals = []
	spawn_t = 0.0
	stockouts = 0
	rent_cut = 0
	choice = {}
	var pool := _event_pool(day)
	var eid: String = pool[rng.randi_range(0, pool.size() - 1)]
	morning_event = _event_info(eid)
	morning_event["id"] = eid
	weather = "rain" if eid == "rain" else "clear"
	var day3 := _b("day3_cost", 1.1)
	cost_mul = float(morning_event.get("cost", 1.0)) * (day3 if day == int(balance.get("days", 3)) else 1.0)
	var goal := int(balance.get("goal", 10))
	var demand := _b("rain_demand", 0.7) if eid == "rain" else 1.0
	target = maxi(3, int(round(goal * demand)))
	bonus = _bonus_info(day)
	bonus_done = false
	stock_egg = int(balance.get("start_stock_egg", 8)) if day == 1 else 0
	stock_meat = int(balance.get("start_stock_meat", 6)) if day == 1 else 0
	prep_field = 0

func _to_name() -> void:
	phase = Phase.NAME
	name_edit.visible = true
	name_edit.text = ""
	name_edit.placeholder_text = "早点"
	name_edit.grab_focus()

func _on_name_submitted(text: String) -> void:
	shop_name = text.strip_edges()
	if shop_name == "":
		shop_name = "早点"
	name_edit.visible = false
	phase = Phase.PREP
	_flash("「%s」开张了。" % shop_name)

# ---- Prep: five fields, two raw ingredients ----------------------------------------------

func _fields() -> Array:
	var max_stock := int(balance.get("max_stock", 24))
	return [
		{"key": "egg_price", "label": "价格", "step": 50, "min": 100, "max": 1000},
		{"key": "stock_egg", "label": "备货", "step": 1, "min": 0, "max": max_stock},
		{"key": "meat_price", "label": "价格", "step": 50, "min": 100, "max": 1400},
		{"key": "stock_meat", "label": "备货", "step": 1, "min": 0, "max": max_stock},
		{"key": "mixed_price", "label": "价格", "step": 50, "min": 300, "max": 1600},
	]

func _adjust_field(i: int, dir: int) -> void:
	var fs := _fields()
	if i < 0 or i >= fs.size():
		return
	var f: Dictionary = fs[i]
	var k: String = f["key"]
	var v: int = int(get(k)) + dir * int(f["step"])
	if v < int(f["min"]) or v > int(f["max"]):
		return
	if k.begins_with("stock"):
		var old: int = int(get(k))
		set(k, v)
		if _prep_cost() > money:
			set(k, old)
			_flash("手上的钱不够备这么多。")
	else:
		set(k, v)

func _unit_cost(kind: String) -> int:
	var base := _b("egg_cost", 1.2) if kind == "egg" else _b("meat_cost", 2.2)
	return int(round(base * 100.0 * cost_mul))

func _mixed_unit_cost() -> int:
	return _unit_cost("egg") + _unit_cost("meat")

func _prep_cost() -> int:
	return stock_egg * _unit_cost("egg") + stock_meat * _unit_cost("meat")

func _price_dev() -> float:
	var egg_ref := maxf(1.0, _b("egg_price", 4.5) * 100.0)
	var meat_ref := maxf(1.0, _b("meat_price", 6.5) * 100.0)
	var mixed_ref := maxf(1.0, _b("mixed_price", 7.5) * 100.0)
	var avg := (float(egg_price) / egg_ref + float(meat_price) / meat_ref + float(mixed_price) / mixed_ref) / 3.0
	return avg - 1.0

func _price_rep_delta() -> float:
	var d := _price_dev()
	return -_b("price_rep_penalty", 0.5) * d if d > 0.0 else _b("price_rep_bonus", 0.5) * (-d)

func _price_mul() -> float:
	var avg := 1.0 + _price_dev()
	return clampf(1.0 + (1.0 - avg) * _b("price_elasticity", 0.8), 0.5, 1.6)

func _rep_mul() -> float:
	return clampf(0.8 + rep * 0.08, 0.7, 1.3)

func _forecast() -> int:
	var base := _b("customers", 12)
	var cust := float(morning_event.get("cust", 1.0))
	return maxi(3, int(round(base * cust * _price_mul() * _rep_mul())))

func _open_shop() -> void:
	var c := _prep_cost()
	if c > money:
		_flash("钱不够备货。")
		return
	money -= c
	cost += c
	var rows := [["蛋", "stock_egg", "egg"], ["肉", "stock_meat", "meat"]]
	for row in rows:
		var n: int = int(get(row[1]))
		if n > 0:
			_line("备料 %s %d ×%s" % [row[0], n, _yuan(_unit_cost(row[2]))], -n * _unit_cost(row[2]))
	if c == 0:
		_line("没有备货，直接开门", 0)
	var fee := int(morning_event.get("fee", 0))
	if fee > 0:
		money -= fee
		_line("城管罚款", -fee)
		story_log.append("第%d天：城管来检查，罚了 %s。" % [day, _yuan(fee)])
		_flash("城管罚了 %s。" % _yuan(fee))
	var bon := int(morning_event.get("bonus", 0))
	if bon > 0:
		money += bon
		_line("彩票中奖", bon)
		story_log.append("第%d天：运气不错，白得 %s。" % [day, _yuan(bon)])
		_flash("彩票中了 %s。" % _yuan(bon))
	_build_customers()
	phase = Phase.SERVICE
	spawn_t = 0.35

func _put_kind(arr: Array, i: int, kind: String) -> void:
	if i >= 0 and i < arr.size():
		arr[i]["kind"] = kind

func _build_customers() -> void:
	arrivals = []
	var total := _forecast()
	for i in range(total):
		arrivals.append({"kind": "generic"})
	if day == 1:
		_put_kind(arrivals, 2, "wang")
		_put_kind(arrivals, 4, "student")
	if day == 2:
		_put_kind(arrivals, 2, "wang")
		_put_kind(arrivals, 5, "li")
		_put_kind(arrivals, 6, "zhou")
	if day == 3:
		_put_kind(arrivals, 2, "wang")
		if credit_given:
			_put_kind(arrivals, 4, "li")
		if memory_gift:
			arrivals.append({"kind": "extra"})
			arrivals.append({"kind": "extra"})
		if student_met:
			arrivals.append({"kind": "extra"})
			arrivals.append({"kind": "extra"})
		if zhou_paid:
			arrivals.append({"kind": "extra"})
			arrivals.append({"kind": "extra"})
	var w_egg := 0.4 * float(morning_event.get("egg_bias", 1.0))
	var w_meat := 0.35 * float(morning_event.get("meat_bias", 1.0))
	var w_mixed := 0.25 * float(morning_event.get("mixed_bias", 1.0))
	var w_total := w_egg + w_meat + w_mixed
	for c in arrivals:
		var nm := ""
		var order := {"egg": 0, "meat": 0, "mixed": 0}
		match String(c["kind"]):
			"wang":
				nm = "王阿姨"
				order = {"egg": 1, "meat": 0, "mixed": 0}
			"li":
				nm = "小李"
				order = {"egg": 0, "meat": 2, "mixed": 0}
			"student":
				nm = "学生小妹"
				order = {"egg": 2 if egg_price <= 400 else 1, "meat": 0, "mixed": 0}
			"zhou":
				nm = "工地老周"
				order = {"egg": 0, "meat": 0, "mixed": 1}
			_:
				nm = NAMES[rng.randi_range(0, NAMES.size() - 1)]
				var rolls := 1 + (1 if rng.randf() < 0.4 else 0)
				var egg := 0
				var meat := 0
				var mixed := 0
				for j in range(rolls):
					var r := rng.randf() * w_total
					if r < w_egg:
						egg += 1
					elif r < w_egg + w_meat:
						meat += 1
					else:
						mixed += 1
				order = {"egg": egg, "meat": meat, "mixed": mixed}
		c["name"] = nm
		c["order"] = order
		c["served"] = {"egg": 0, "meat": 0, "mixed": 0}
		c["patience"] = _b("patience", 10.0)
		c["max_patience"] = c["patience"]

# ---- Service -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	t += delta
	if flash_t > 0.0:
		flash_t -= delta
	if phase == Phase.SERVICE and choice.is_empty():
		_service_update(delta)
	queue_redraw()

func _service_update(delta: float) -> void:
	spawn_t -= delta
	if spawn_t <= 0.0 and not arrivals.is_empty() and queue.size() < 3:
		_spawn_next()
		spawn_t = _b("gap", 2.0)
	if not choice.is_empty():
		return
	if not queue.is_empty():
		var front: Dictionary = queue[0]
		front["patience"] = float(front["patience"]) - delta
		if float(front["patience"]) <= 0.0:
			_line("%s等不及走了" % front["name"], 0)
			story_log.append("第%d天：%s没等到，走了。" % [day, front["name"]])
			rep = maxf(0.0, rep - 0.4)
			queue.pop_front()
	if arrivals.is_empty() and queue.is_empty():
		_end_service()

func _spawn_next() -> void:
	if arrivals.is_empty():
		return
	var c: Dictionary = arrivals.pop_front()
	if String(c["kind"]) == "zhou" and day == 2 and not zhou_asked:
		zhou_asked = true
		_open_choice("zhou", "工地老周：今天赶工，要 5 份蛋肉肠，批发价每份便宜 ¥1，行吗？",
			["接单（最多 5 份蛋肉肠）", "不接，按原价零卖"], c)
		return
	if String(c["kind"]) == "li" and credit_given and not credit_returned and day == 3:
		credit_returned = true
		var amt := _b_fen("credit_return", 8.0)
		money += amt
		income += amt
		_line("小李还钱", amt)
		story_log.append("第3天：小李把赊的账还了。")
		_flash("小李还了 %s。" % _yuan(amt))
	queue.append(c)

func _open_choice(kind: String, text: String, options: Array, customer: Dictionary = {}) -> void:
	choice = {"kind": kind, "text": text, "options": options, "sel": 0, "customer": customer}

func _choose(i: int) -> void:
	if choice.is_empty():
		return
	var kind: String = String(choice.get("kind", ""))
	match kind:
		"wang":
			if i == 0:
				if stock_egg > 0:
					stock_egg -= 1
					memory_gift = true
					rep = minf(5.0, rep + 0.3)
					story_log.append("第2天：你送了王阿姨的孙子一份蛋肠。")
					_flash("王阿姨连声道谢。")
				else:
					_flash("蛋肠卖完了，没能送成。")
			else:
				story_log.append("第2天：王阿姨想带一份蛋肠，你照常收了钱。")
		"li":
			if i == 0:
				credit_given = true
				var amt := _b_fen("credit_amount", 6.0)
				money -= amt
				rep = minf(5.0, rep + 0.2)
				_line("借给小李", -amt)
				story_log.append("第2天：你让小李赊了 %s 的早饭。" % _yuan(amt))
				_flash("小李：明天一定还。")
			else:
				story_log.append("第2天：你没让小李赊账。")
		"zhou":
			if i == 0:
				var n := mini(5, mini(stock_egg, stock_meat))
				if n > 0:
					var unit := maxi(0, mixed_price - 100)
					stock_egg -= n
					stock_meat -= n
					var amt := n * unit
					money += amt
					income += amt
					sold += n
					sold_mixed += n
					_line("老周：蛋肉肠 ×%d（批发）" % n, amt)
					zhou_paid = n >= 5
					story_log.append("第2天：你接下了工地的 %d 份蛋肉肠。" % n)
					if n < 5:
						rep = maxf(0.0, rep - 0.2)
						_flash("只凑出 %d 份，老周有点为难。" % n)
					else:
						_flash("老周要了 %d 份，满意地走了。" % n)
				else:
					rep = maxf(0.0, rep - 0.2)
					_flash("原料不够，没能接单。")
					story_log.append("第2天：原料不够，没接成工地的单。")
			else:
				var c: Dictionary = choice.get("customer", {})
				if not c.is_empty():
					queue.append(c)
				story_log.append("第2天：你没接工地的批发单。")
	choice = {}

func _serve(kind: String) -> void:
	if phase != Phase.SERVICE or not choice.is_empty() or queue.is_empty():
		return
	var c: Dictionary = queue[0]
	var serv: Dictionary = c["served"]
	var order: Dictionary = c["order"]
	if int(serv[kind]) >= int(order[kind]):
		_flash("这一单里没有%s了。" % _item_name(kind))
		return
	var need_egg := kind == "egg" or kind == "mixed"
	var need_meat := kind == "meat" or kind == "mixed"
	var short_egg := need_egg and stock_egg <= 0
	var short_meat := need_meat and stock_meat <= 0
	if short_egg or short_meat:
		stockouts += 1
		rep = maxf(0.0, rep - _b("out_of_stock_rep", 0.3))
		var what := "蛋和肉" if (short_egg and short_meat) else ("蛋" if short_egg else "肉")
		story_log.append("第%d天：%s要的%s做不出来（%s不够），走了。" % [day, c["name"], _item_name(kind), what])
		_line("%s：断货，走了" % c["name"], 0)
		queue.pop_front()
		_flash("%s不够，%s走了。" % [what, c["name"]])
		return
	if need_egg:
		stock_egg -= 1
	if need_meat:
		stock_meat -= 1
	serv[kind] = int(serv[kind]) + 1
	var price := egg_price if kind == "egg" else (meat_price if kind == "meat" else mixed_price)
	money += price
	income += price
	sold += 1
	if kind == "egg":
		sold_egg += 1
	elif kind == "meat":
		sold_meat += 1
	else:
		sold_mixed += 1
	_line("%s：%s ×1" % [c["name"], _item_name(kind)], price)
	windows_lit = mini(int(balance.get("customers", 12)), windows_lit + 1)
	if not goal_done and sold >= target:
		goal_done = true
		_flash("今日目标达成。")
	var rolls_done := int(serv["egg"]) >= int(order["egg"]) and int(serv["meat"]) >= int(order["meat"]) and int(serv["mixed"]) >= int(order["mixed"])
	if not rolls_done:
		return
	if String(c["kind"]) == "student":
		student_met = true
	rep = clampf(rep + _b("serve_rep_base", 0.05) + _price_rep_delta(), 0.0, 5.0)
	if rng.randf() < _b("tip_chance", 0.08):
		var tip := _b_fen("tip_amount", 2.0)
		money += tip
		income += tip
		_line("小费", tip)
	if String(c["kind"]) == "wang" and day == 2 and not wang_asked:
		wang_asked = true
		queue.pop_front()
		_open_choice("wang", "王阿姨想给生病的孙子带一份蛋肠。", ["送一份蛋肠（−1 蛋肠）", "照常收钱"])
		return
	if String(c["kind"]) == "li" and day == 2 and not credit_given:
		queue.pop_front()
		_open_choice("li", "小李：今天忘带钱了，明天给你行吗？（赊 %s）" % _yuan(_b_fen("credit_amount", 6.0)), ["让他赊账", "不赊账"])
		return
	queue.pop_front()

func _end_service() -> void:
	leftover = stock_egg + stock_meat
	leftover_cost = stock_egg * _unit_cost("egg") + stock_meat * _unit_cost("meat")
	if leftover > 0:
		_line("剩货 蛋%d/肉%d · 白花 %s" % [stock_egg, stock_meat, _yuan(leftover_cost)], 0)
	if not bonus.is_empty():
		var bid := String(bonus.get("id", ""))
		bonus_done = (stockouts == 0) if bid == "nostock" else ((sold >= 12) if bid == "volume" else (leftover <= 2))
		if bonus_done:
			match bid:
				"nostock":
					var cash := _b_fen("bonus_cash", 5.0)
					money += cash
					_line("附加目标：零断货", cash)
					story_log.append("第%d天：今天零断货，奖了 %s。" % [day, _yuan(cash)])
				"volume":
					rep = minf(5.0, rep + _b("bonus_rep", 0.3))
					_line("附加目标：卖够 12 份", 0)
					story_log.append("第%d天：卖出 %d 份，街坊口碑涨了。" % [day, sold])
				"trim":
					rent_cut = _b_fen("bonus_rent_cut", 5.0)
					_line("附加目标：收得干净", 0)
					story_log.append("第%d天：剩货只有 %d 份，房东减了 %s。" % [day, leftover, _yuan(rent_cut)])
		else:
			story_log.append("第%d天：附加目标「%s」没达成。" % [day, bonus.get("text", "")])
	phase = Phase.SETTLE

func _after_settle() -> void:
	if day < int(balance.get("days", 3)):
		day += 1
		_prepare_day()
		phase = Phase.PREP
		return
	var rent := maxi(0, _b_fen("rent", 70.0) - rent_cut)
	if money >= rent:
		money -= rent
		rent_paid = true
		story_log.append("第%d天：你凑够了房租 %s。" % [day, _yuan(rent)])
		_finish()
	else:
		story_log.append("第%d天：房租还差 %s。" % [day, _yuan(rent - money)])
		_protection(rent)

func _protection(rent: int) -> void:
	if protection >= 2:
		_finish()
		return
	protection += 1
	var grant := rng.randf() < _b("protect_chance", 0.5)
	var cap := _b_fen("protect_grant", 18.0) if grant else _b_fen("protect_lucky", 20.0)
	var shortfall := maxi(0, rent - money)
	var amt := mini(shortfall, cap)
	money += amt
	_line("街坊凑的钱" if grant else "老客多给的钱", amt)
	story_log.append("第%d天：钱不够，%s %s（新手保护 %d/2）。" % [day, "街坊们凑了" if grant else "一位老客多给了", _yuan(amt), protection])
	if money >= rent:
		money -= rent
		rent_paid = true
		_finish()
	elif protection < 2:
		_protection(rent)
	else:
		_finish()

func _finish() -> void:
	if rent_paid and memory_gift:
		ending = "belong"
	elif rent_paid:
		ending = "survive"
	else:
		ending = "fold"
	phase = Phase.ENDING

func _line(text: String, amt: int) -> void:
	day_lines.append({"text": text, "amt": amt})

func _flash(text: String) -> void:
	flash = text
	flash_t = 2.4

func _yuan(fen: int) -> String:
	return "¥%.2f" % (float(fen) / 100.0)

func _signed(fen: int) -> String:
	return ("+" if fen >= 0 else "−") + _yuan(absi(fen))

func _item_name(kind: String) -> String:
	return "蛋肠" if kind == "egg" else ("肉肠" if kind == "meat" else "蛋肉肠")

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = event.keycode
	if k == KEY_M:
		_toggle_music()
		return
	if not choice.is_empty():
		match k:
			KEY_1, KEY_KP_1:
				_choose(0)
			KEY_2, KEY_KP_2:
				_choose(1)
			KEY_UP, KEY_W:
				choice["sel"] = (int(choice.get("sel", 0)) + 1) % 2
			KEY_DOWN, KEY_S:
				choice["sel"] = (int(choice.get("sel", 0)) + 1) % 2
			KEY_ENTER, KEY_SPACE:
				_choose(int(choice.get("sel", 0)))
		return
	match phase:
		Phase.TITLE:
			if k == KEY_ENTER or k == KEY_SPACE:
				_to_name()
		Phase.NAME:
			pass
		Phase.PREP:
			_prep_key(k)
		Phase.SERVICE:
			_service_key(k)
		Phase.SETTLE:
			if k == KEY_ENTER or k == KEY_SPACE:
				_after_settle()
		Phase.ENDING:
			if k == KEY_ENTER or k == KEY_R:
				reset_run()

func _prep_key(k: int) -> void:
	var fs := _fields()
	match k:
		KEY_UP, KEY_W:
			prep_field = (prep_field + fs.size() - 1) % fs.size()
		KEY_DOWN, KEY_S:
			prep_field = (prep_field + 1) % fs.size()
		KEY_LEFT, KEY_A:
			_adjust_field(prep_field, -1)
		KEY_RIGHT, KEY_D:
			_adjust_field(prep_field, 1)
		KEY_ENTER, KEY_SPACE:
			_open_shop()

func _service_key(k: int) -> void:
	match k:
		KEY_1, KEY_KP_1:
			_serve("egg")
		KEY_2, KEY_KP_2:
			_serve("meat")
		KEY_3, KEY_KP_3:
			_serve("mixed")
		KEY_SPACE:
			if not queue.is_empty():
				var c: Dictionary = queue[0]
				var serv: Dictionary = c["served"]
				var order: Dictionary = c["order"]
				if int(serv["egg"]) < int(order["egg"]):
					_serve("egg")
				elif int(serv["meat"]) < int(order["meat"]):
					_serve("meat")
				elif int(serv["mixed"]) < int(order["mixed"]):
					_serve("mixed")

# ---- Drawing -----------------------------------------------------------------------------

func _text(pos: Vector2, s: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	# draw_string ignores alignment when width is -1: measure and offset ourselves.
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= w
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= w / 2.0
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func _wrap(s: String, max_w: float, size: int) -> Array:
	var out := []
	var cur := ""
	for ch in s:
		var test := cur + ch
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w and cur != "":
			out.append(cur)
			cur = ch
		else:
			cur = test
	if cur != "":
		out.append(cur)
	return out

func _draw() -> void:
	match phase:
		Phase.TITLE:
			_draw_title()
		Phase.NAME:
			_draw_name()
		Phase.PREP:
			_draw_street(false)
			_draw_ledger_prep()
			_draw_hud()
		Phase.SERVICE:
			_draw_street(false)
			_draw_customers()
			_draw_ledger_day()
			_draw_hud()
			_draw_service_keys()
		Phase.SETTLE:
			_draw_street(true)
			_draw_ledger_day()
			_draw_settle()
		Phase.ENDING:
			_draw_street(true)
			_draw_ending()
	if not choice.is_empty():
		_draw_choice()
	_draw_flash()

func _draw_street(dim: bool) -> void:
	draw_rect(Rect2(0, 0, W, 440), C_SKY)
	draw_rect(Rect2(0, 330, W, 110), C_SKY_WARM)
	var blds := [[0, 184, 144], [144, 244, 112], [256, 144, 172], [428, 284, 124], [552, 208, 148], [700, 264, 116]]
	for b in blds:
		draw_rect(Rect2(b[0], 440 - b[1], b[2], b[1]), C_BLDG)
		draw_rect(Rect2(b[0], 440 - b[1], b[2], 6), Color("#2f3d50"))
	var wins := [[28, 304], [68, 304], [28, 356], [68, 356], [172, 264], [172, 316], [292, 244], [328, 244], [292, 300], [444, 224], [480, 224], [444, 284], [576, 264], [612, 264], [732, 236], [768, 236]]
	for i in range(wins.size()):
		var on := i < windows_lit
		draw_rect(Rect2(wins[i][0], wins[i][1], 16, 20), C_WIN_ON if on else C_WIN_OFF)
	draw_rect(Rect2(0, 440, W, 280), C_ROAD)
	draw_rect(Rect2(0, 440, W, 6), Color("#6a7684"))
	_draw_cart()
	_draw_windows_glow()
	if dim:
		draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.22))

func _draw_windows_glow() -> void:
	for i in range(windows_lit):
		var wins := [[28, 304], [68, 304], [28, 356], [68, 356], [172, 264], [172, 316], [292, 244], [328, 244], [292, 300], [444, 224], [480, 224], [444, 284], [576, 264], [612, 264], [732, 236], [768, 236]]
		if i < wins.size():
			draw_rect(Rect2(wins[i][0] - 4, wins[i][1] - 4, 24, 28), Color(1.0, 0.7, 0.37, 0.14))

func _draw_cart() -> void:
	draw_rect(Rect2(92, 604, 300, 12), Color(0, 0, 0, 0.3))
	draw_circle(Vector2(140, 600), 16, Color("#1a1410"))
	draw_circle(Vector2(344, 600), 16, Color("#1a1410"))
	draw_rect(Rect2(96, 516, 280, 84), C_CART)
	draw_rect(Rect2(96, 516, 280, 8), C_CART2)
	draw_rect(Rect2(88, 500, 296, 16), Color("#4a3320"))
	draw_rect(Rect2(100, 420, 6, 92), C_CART2)
	draw_rect(Rect2(366, 420, 6, 92), C_CART2)
	for i in range(7):
		draw_rect(Rect2(96 + i * 40, 412, 40, 28), C_PAPER if i % 2 == 0 else C_AWNING)
		draw_rect(Rect2(96 + i * 40, 440, 40, 8), C_PAPER2 if i % 2 == 0 else Color("#a83a2e"))
	draw_rect(Rect2(120, 456, 88, 32), C_AWNING)
	_text(Vector2(164, 480), "早点", 22, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(224, 472, 68, 28), Color("#8a929c"))
	draw_rect(Rect2(220, 468, 76, 6), Color("#a8b0b8"))
	for i in range(3):
		draw_rect(Rect2(112 + i * 20, 480, 12, 20), C_CREAM)
		draw_rect(Rect2(114 + i * 20, 474, 8, 6), Color("#d8c8a8"))
	draw_rect(Rect2(360, 412, 4, 16), C_INK)
	draw_rect(Rect2(352, 428, 20, 12), Color("#ffd890"))
	draw_rect(Rect2(316, 428, 92, 96), Color(1.0, 0.78, 0.43, 0.10))

func _draw_customers() -> void:
	for ci in range(queue.size()):
		var c: Dictionary = queue[ci]
		var x := 520.0 + ci * 128.0
		var gy := 600.0
		_draw_person(x, gy, String(c["kind"]))
		_text(Vector2(x, gy + 34), c["name"], 18, C_HUD, HORIZONTAL_ALIGNMENT_CENTER)
		var order: Dictionary = c["order"]
		var serv: Dictionary = c["served"]
		var lines := []
		if int(order["egg"]) - int(serv["egg"]) > 0:
			lines.append("蛋×%d" % (int(order["egg"]) - int(serv["egg"])))
		if int(order["meat"]) - int(serv["meat"]) > 0:
			lines.append("肉×%d" % (int(order["meat"]) - int(serv["meat"])))
		if int(order["mixed"]) - int(serv["mixed"]) > 0:
			lines.append("蛋肉×%d" % (int(order["mixed"]) - int(serv["mixed"])))
		var bh := 12 + lines.size() * 26
		draw_rect(Rect2(x - 70, 380, 140, bh), C_CREAM)
		draw_rect(Rect2(x - 70, 380, 140, bh), C_INK, false, 1.0)
		for li in range(lines.size()):
			_text(Vector2(x, 402 + li * 26), lines[li], 18, C_INK, HORIZONTAL_ALIGNMENT_CENTER)
		if ci == 0:
			var p := clampf(float(c["patience"]) / float(c["max_patience"]), 0.0, 1.0)
			draw_rect(Rect2(x - 40, 610, 80, 6), Color("#1a2432"))
			var pc := Color("#5fbf88") if p > 0.5 else (Color("#e0b23a") if p > 0.25 else Color("#c8483a"))
			draw_rect(Rect2(x - 40, 610, 80 * p, 6), pc)

func _draw_person(x: float, gy: float, kind: String) -> void:
	draw_rect(Rect2(x - 16, gy - 20, 6, 20), Color("#2a241c"))
	draw_rect(Rect2(x + 10, gy - 20, 6, 20), Color("#2a241c"))
	var coat := Color("#3c5a78")
	match kind:
		"wang":
			coat = Color("#57525e")
		"li":
			coat = Color("#2f7f8a")
		"zhou":
			coat = Color("#7a5a2e")
		"student":
			coat = Color("#5a4a6a")
	draw_rect(Rect2(x - 20, gy - 52, 40, 32), coat)
	draw_rect(Rect2(x - 12, gy - 72, 24, 20), Color("#d8b48e"))
	match kind:
		"wang":
			draw_rect(Rect2(x - 16, gy - 80, 32, 12), Color("#8a3a3a"))
			draw_rect(Rect2(x - 36, gy - 44, 16, 16), Color("#a8865a"))
		"li":
			draw_rect(Rect2(x - 16, gy - 84, 32, 12), Color("#e0b23a"))
			draw_rect(Rect2(x + 14, gy - 72, 16, 32), Color("#3a5a8a"))
		"zhou":
			draw_rect(Rect2(x - 16, gy - 84, 32, 12), Color("#e0b23a"))
			draw_rect(Rect2(x + 14, gy - 60, 14, 20), Color("#8a6a42"))
		"student":
			draw_rect(Rect2(x - 16, gy - 82, 32, 10), Color("#2a241c"))
			draw_rect(Rect2(x + 14, gy - 60, 12, 20), Color("#3a5a8a"))
		_:
			draw_rect(Rect2(x - 16, gy - 82, 32, 10), Color("#2a241c"))

func _draw_ledger_prep() -> void:
	draw_rect(Rect2(840, 0, 440, 720), C_PAPER)
	draw_rect(Rect2(840, 0, 6, 720), C_PAPER2)
	_text(Vector2(864, 46), shop_name, 28, C_INK)
	_text(Vector2(1250, 42), "第 %d 天" % day, 18, C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	var ev_name := String(morning_event.get("name", "晴"))
	var ev_note := String(morning_event.get("note", "寻常的一天"))
	var risky := cost_mul > 1.0 or float(morning_event.get("cust", 1.0)) < 1.0
	_text(Vector2(864, 80), "%s · %s · 进价 ×%.1f" % [ev_name, ev_note, cost_mul], 18, C_SEAL if risky else C_INK_SOFT)
	var mix_cost := _mixed_unit_cost()
	_item_header(Vector2(864, 126), "蛋肠", _unit_cost("egg"), egg_price - _unit_cost("egg"), "1蛋")
	_item_header(Vector2(864, 268), "肉肠", _unit_cost("meat"), meat_price - _unit_cost("meat"), "1肉")
	_item_header(Vector2(864, 400), "蛋肉肠", mix_cost, mixed_price - mix_cost, "1蛋+1肉")
	var ys := [166, 206, 308, 348, 440]
	var fs := _fields()
	for i in range(fs.size()):
		var f: Dictionary = fs[i]
		var y: int = ys[i]
		if prep_field == i:
			draw_rect(Rect2(848, y - 24, 424, 40), Color(0.78, 0.25, 0.16, 0.10))
		_text(Vector2(864, y), f["label"], 20, C_INK)
		var k: String = f["key"]
		var vtext := ""
		if k.ends_with("price"):
			vtext = _yuan(int(get(k)))
		else:
			var unit := _unit_cost("egg") if k == "stock_egg" else _unit_cost("meat")
			vtext = "%d 份 · %s" % [int(get(k)), _yuan(int(get(k)) * unit)]
		_text(Vector2(1150, y), vtext, 20, C_INK, HORIZONTAL_ALIGNMENT_RIGHT)
		_stepper(Vector2(1196, y - 22))
	draw_rect(Rect2(864, 476, 368, 2), Color(0.16, 0.14, 0.11, 0.18))
	_text(Vector2(864, 506), "备料成本 %s" % _yuan(_prep_cost()), 20, C_INK)
	_text(Vector2(864, 538), "手上 %s" % _yuan(money), 20, C_INK)
	_text(Vector2(864, 570), "今日目标 卖出 %d 份肠粉" % target, 20, C_INK)
	_text(Vector2(864, 594), "附加目标：%s → %s" % [bonus.get("text", ""), bonus.get("reward", "")], 16, C_SEAL)
	var drep := _price_rep_delta()
	var dsign := "+" if drep >= 0.0 else "−"
	_text(Vector2(864, 618), "客流 %d · 口碑 %.1f · 每单 %s%.2f" % [_forecast(), rep, dsign, absf(drep)], 18, C_SEAL if drep < 0.0 else C_INK)
	var left_days := int(balance.get("days", 3)) - day
	var rent := _b_fen("rent", 70.0)
	var gap := maxi(0, rent - money)
	var rtext := ""
	if left_days > 0:
		rtext = "房租 第 %d 天 %s（还差 %s）" % [int(balance.get("days", 3)), _yuan(rent), _yuan(gap)]
	else:
		rtext = "今天交房租 %s（%s）" % [_yuan(rent), "够交" if gap == 0 else "还差 %s" % _yuan(gap)]
	_text(Vector2(864, 642), rtext, 18, C_SEAL if gap > 0 else C_INK_SOFT)
	draw_rect(Rect2(864, 660, 368, 44), C_AWNING)
	_text(Vector2(1048, 690), "开门（空格）", 22, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)

func _item_header(pos: Vector2, name: String, unit: int, margin: int, note: String) -> void:
	_text(pos, name, 22, C_INK)
	_text(Vector2(1250, pos.y), "成本 %s · %s · 赚 %s" % [_yuan(unit), note, _yuan(margin)], 16, C_SEAL if margin < 0 else C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)

func _stepper(pos: Vector2) -> void:
	draw_rect(Rect2(pos.x, pos.y, 52, 32), Color(0.95, 0.91, 0.84, 0.55))
	draw_rect(Rect2(pos.x, pos.y, 52, 32), Color(0.16, 0.14, 0.11, 0.45), false, 1.0)
	_text(Vector2(pos.x + 12, pos.y + 24), "−", 22, C_INK)
	_text(Vector2(pos.x + 40, pos.y + 24), "+", 22, C_INK)

func _draw_ledger_day() -> void:
	draw_rect(Rect2(840, 0, 440, 720), C_PAPER)
	draw_rect(Rect2(840, 0, 6, 720), C_PAPER2)
	_text(Vector2(864, 46), "账 本", 28, C_INK)
	_text(Vector2(1250, 42), "第 %d 天" % day, 18, C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(864, 80), "%s · %s" % [morning_event.get("name", "晴"), morning_event.get("note", "")], 16, C_INK_SOFT)
	var gross := income - cost
	_ledger_row(114, "收入", "+" + _yuan(income), C_GOOD)
	_ledger_row(150, "成本", "−" + _yuan(cost), C_SEAL)
	_ledger_row(186, "毛利", _signed(gross), C_INK)
	_ledger_row(222, "剩货", ("%d 份 · 白花 %s" % [leftover, _yuan(leftover_cost)]) if leftover > 0 else "0 份", C_SEAL if leftover > 0 else C_INK_SOFT)
	draw_rect(Rect2(864, 252, 368, 2), Color(0.16, 0.14, 0.11, 0.18))
	var start := maxi(0, day_lines.size() - 6)
	var ly := 284
	for i in range(start, day_lines.size()):
		var L: Dictionary = day_lines[i]
		_text(Vector2(864, ly), L["text"], 18, C_INK)
		var amt := int(L["amt"])
		var atext := "—" if amt == 0 else _signed(amt)
		_text(Vector2(1250, ly), atext, 18, C_GOOD if amt > 0 else (C_SEAL if amt < 0 else C_INK_SOFT), HORIZONTAL_ALIGNMENT_RIGHT)
		ly += 30
	_text(Vector2(864, 512), "口碑", 20, C_INK_SOFT)
	draw_rect(Rect2(920, 502, 120, 12), Color(0.16, 0.14, 0.11, 0.15))
	draw_rect(Rect2(920, 502, 120.0 * rep / 5.0, 12), C_SEAL)
	_text(Vector2(1056, 514), "%.1f" % rep, 18, C_INK)
	_text(Vector2(864, 560), "今日肠粉 %d/%d · 蛋%d 肉%d 蛋肉%d" % [sold, target, sold_egg, sold_meat, sold_mixed], 18, C_INK)
	var left_days := int(balance.get("days", 3)) - day
	var rent := maxi(0, _b_fen("rent", 70.0) - rent_cut)
	var rtext := "房租 第%d天 %s（还有%d天）" % [int(balance.get("days", 3)), _yuan(rent), left_days] if left_days > 0 else "今天交房租 %s" % _yuan(rent)
	_text(Vector2(864, 598), rtext, 18, C_INK_SOFT)
	if not bonus.is_empty():
		_text(Vector2(864, 632), "附加目标：%s" % bonus.get("text", ""), 16, C_INK_SOFT)

func _ledger_row(y: float, label: String, value: String, color: Color) -> void:
	_text(Vector2(864, y), label, 20, C_INK_SOFT)
	_text(Vector2(1250, y), value, 20, color, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_hud() -> void:
	_text(Vector2(32, 44), "手头 %s" % _yuan(money), 26, C_HUD)
	_text(Vector2(32, 80), "第 %d 天 · %s" % [day, morning_event.get("name", "晴")], 20, C_HUD_SOFT)
	_text(Vector2(32, 116), "在库 蛋%d · 肉%d" % [stock_egg, stock_meat], 20, C_HUD_SOFT)
	if phase == Phase.PREP and day == 1:
		_text(Vector2(32, 164), "备太多会剩，备太少会断货赶走客人。", 16, C_HUD_SOFT)

func _draw_service_keys() -> void:
	draw_rect(Rect2(60, 648, 128, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(124, 678), "1 蛋肠", 20, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(200, 648, 128, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(264, 678), "2 肉肠", 20, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(340, 648, 160, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(420, 678), "3 蛋肉肠", 20, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_choice() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.62))
	draw_rect(Rect2(200, 210, 880, 300), C_PAPER)
	draw_rect(Rect2(200, 210, 880, 300), Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	var lines := _wrap(String(choice.get("text", "")), 800.0, 26)
	for i in range(mini(lines.size(), 3)):
		_text(Vector2(640, 276 + i * 34), lines[i], 26, C_INK, HORIZONTAL_ALIGNMENT_CENTER)
	var opts: Array = choice.get("options", [])
	for i in range(opts.size()):
		var y := 396 + i * 56
		var hover := i == int(choice.get("sel", 0))
		draw_rect(Rect2(260, y, 760, 44), Color(0.78, 0.25, 0.16, 0.12) if hover else Color(0.95, 0.91, 0.84, 0.55))
		_text(Vector2(640, y + 30), "%d. %s" % [i + 1, opts[i]], 24, C_INK, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_settle() -> void:
	draw_rect(Rect2(40, 56, 760, 592), C_PAPER)
	draw_rect(Rect2(40, 56, 760, 592), Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	_text(Vector2(80, 116), "第 %d 天 · 「%s」收摊" % [day, shop_name], 30, C_INK)
	var y := 176
	var row := func(label: String, value: String, col: Color) -> void:
		_text(Vector2(80, y), label, 20, C_INK_SOFT)
		_text(Vector2(760, y), value, 20, col, HORIZONTAL_ALIGNMENT_RIGHT)
		y += 32
	row.call("收入", "+" + _yuan(income), C_GOOD)
	row.call("成本", "−" + _yuan(cost), C_SEAL)
	row.call("今日毛利", _signed(income - cost), C_INK)
	row.call("剩货", ("%d 份 · 白花 %s" % [leftover, _yuan(leftover_cost)]) if leftover > 0 else "0 份", C_SEAL if leftover > 0 else C_INK_SOFT)
	row.call("卖出", "蛋%d · 肉%d · 蛋肉%d" % [sold_egg, sold_meat, sold_mixed], C_INK_SOFT)
	row.call("附加目标", ("达成 · %s" % bonus.get("reward", "")) if bonus_done else ("未达成 · %s" % bonus.get("text", "")), C_GOOD if bonus_done else C_INK_SOFT)
	var ev_amt := int(morning_event.get("bonus", 0)) - int(morning_event.get("fee", 0))
	row.call("手上", ("%s（账外 %s）" % [_yuan(money), _signed(ev_amt)]) if ev_amt != 0 else _yuan(money), C_INK)
	draw_rect(Rect2(80, y, 680, 2), Color(0.16, 0.14, 0.11, 0.18))
	y += 34
	var logs := []
	for l in story_log:
		if String(l).begins_with("第%d天" % day):
			logs.append(l)
	if logs.is_empty():
		_text(Vector2(80, y), "今天没有特别的账外事。", 18, C_INK_SOFT)
	for l in logs.slice(maxi(0, logs.size() - 3)):
		_text(Vector2(80, y), l, 18, C_INK)
		y += 28
	_text(Vector2(420, 600), "回车 → " + ("下一天" if day < int(balance.get("days", 3)) else "交房租"), 22, C_SEAL, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_ending() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.70))
	draw_rect(Rect2(120, 60, 1040, 600), C_PAPER)
	draw_rect(Rect2(120, 60, 1040, 600), Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	var titles := {"belong": "留下", "survive": "撑着", "fold": "收摊"}
	_text(Vector2(160, 128), titles.get(ending, "结局"), 44, C_INK)
	var para := ""
	match ending:
		"belong":
			para = "「%s」这条街记住了你。房租交上了，王阿姨的孙子也记住了你家的蛋肠。你在老城区有了自己的一小片天地。" % shop_name
		"survive":
			para = "「%s」撑过来了。房租交上了，但这条街还没真正认识你。也许下次，记得给街坊多留一份蛋肠。" % shop_name
		_:
			para = "你把「%s」的摊子收了。钱不够交房租，这条街还没来得及记住你。" % shop_name
	for i in range(_wrap(para, 960.0, 20).size()):
		_text(Vector2(160, 190 + i * 28), _wrap(para, 960.0, 20)[i], 20, C_INK)
	var y := 300
	_text(Vector2(160, y), "回读", 20, C_SEAL)
	y += 36
	for l in story_log.slice(maxi(0, story_log.size() - 8)):
		_text(Vector2(160, y), l, 18, C_INK)
		y += 28
	_text(Vector2(160, 570), "账：毛利 %s · 房租%s" % [_signed(income - cost), "已交" if rent_paid else "没交"], 20, C_INK)
	var street := "街：王阿姨%s" % ("记得你送的蛋肠" if memory_gift else "还没记住你")
	if zhou_paid:
		street += " · 工地记得你"
	if student_met:
		street += " · 学生记得你"
	_text(Vector2(160, 606), street + " · 口碑 %.1f" % rep, 20, C_INK)
	_text(Vector2(640, 640), "R 或回车：重开", 22, C_SEAL, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_title() -> void:
	_draw_street(false)
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.55))
	_text(Vector2(640, 240), "早点", 104, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 320), "早餐店 · 三天", 28, Color("#d6dfe9"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 420), "Enter 开始", 26, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 480), "↑↓ 选行 · ←→ 调整 · 空格 开门 · M 静音", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 520), "1 蛋肠 · 2 肉肠 · 3 蛋肉肠", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)

func _draw_name() -> void:
	_draw_street(false)
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.35))
	draw_rect(Rect2(360, 240, 560, 200), C_PAPER)
	draw_rect(Rect2(360, 240, 560, 200), Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	_text(Vector2(390, 300), "给你的摊子起个名字", 30, C_INK)
	_text(Vector2(390, 420), "回车确认 · 留空就叫「早点」", 18, C_INK_SOFT)

func _draw_flash() -> void:
	if flash == "" or flash_t <= 0.0:
		return
	var w := 600.0
	draw_rect(Rect2(640 - w / 2, 132, w, 44), Color(0.04, 0.07, 0.11, 0.75))
	_text(Vector2(640, 162), flash, 20, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
