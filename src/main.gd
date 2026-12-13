extends Node2D
## 早点 — Godot 竖切片：备货 → 出餐 → 收摊 → 交租。数值取自 data/balance.json。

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

var phase: int = Phase.TITLE
var shop_name := "早点"

var day := 1
var money := 3500
var egg_price := 450
var meat_price := 650
var stock_egg := 6
var stock_meat := 4
var stock_soy := 8
var rep := 2.5
var income := 0
var cost := 0
var sold := 0
var leftover := 0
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
var protection := 0
var rent_paid := false
var ending := ""
var flash := ""
var flash_t := 0.0
var windows_lit := 0
var t := 0.0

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

func reset_run() -> void:
	day = 1
	money = int(round(float(balance.get("start_money", 35.0)) * 100.0))
	egg_price = int(round(float(balance.get("egg_price", 4.5)) * 100.0))
	meat_price = int(round(float(balance.get("meat_price", 6.5)) * 100.0))
	stock_egg = int(balance.get("start_stock_egg", 6))
	stock_meat = int(balance.get("start_stock_meat", 4))
	stock_soy = int(balance.get("start_stock_soy", 8))
	rep = float(balance.get("rep_start", 2.5))
	queue = []
	arrivals = []
	day_lines = []
	story_log = []
	memory_gift = false
	credit_given = false
	credit_returned = false
	protection = 0
	rent_paid = false
	ending = ""
	flash = ""
	flash_t = 0.0
	windows_lit = 0
	t = 0.0
	_prepare_day()
	phase = Phase.TITLE

func _prepare_day() -> void:
	income = 0
	cost = 0
	sold = 0
	leftover = 0
	goal_done = false
	queue = []
	arrivals = []
	spawn_t = 0.0
	var rain_day := int(balance.get("rain_day", 2))
	weather = "rain" if day == rain_day else "clear"
	var shock := float(balance.get("price_shock", 0.2))
	var day3 := float(balance.get("day3_cost", 1.1))
	if weather == "rain":
		cost_mul = 1.0 + shock
	elif day == int(balance.get("days", 3)):
		cost_mul = day3
	else:
		cost_mul = 1.0
	var goal := int(balance.get("goal", 10))
	var demand := float(balance.get("rain_demand", 0.7)) if weather == "rain" else 1.0
	target = maxi(3, int(round(goal * demand)))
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

func _fields() -> Array:
	var max_stock := int(balance.get("max_stock", 24))
	return [
		{"key": "egg_price", "label": "价格", "step": 50, "min": 100, "max": 1000},
		{"key": "stock_egg", "label": "备货", "step": 1, "min": 0, "max": max_stock},
		{"key": "meat_price", "label": "价格", "step": 50, "min": 100, "max": 1400},
		{"key": "stock_meat", "label": "备货", "step": 1, "min": 0, "max": max_stock},
		{"key": "stock_soy", "label": "备货", "step": 1, "min": 0, "max": max_stock},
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
	var base := 0.0
	match kind:
		"egg":
			base = float(balance.get("egg_cost", 1.2))
		"meat":
			base = float(balance.get("meat_cost", 2.2))
		_:
			base = float(balance.get("soy_cost", 0.5))
	return int(round(base * 100.0 * cost_mul))

func _prep_cost() -> int:
	return stock_egg * _unit_cost("egg") + stock_meat * _unit_cost("meat") + stock_soy * _unit_cost("soy")

func _price_mul() -> float:
	var egg_ref := maxf(1.0, float(balance.get("egg_price", 4.5)) * 100.0)
	var meat_ref := maxf(1.0, float(balance.get("meat_price", 6.5)) * 100.0)
	var avg := (float(egg_price) / egg_ref + float(meat_price) / meat_ref) / 2.0
	return clampf(1.0 + (1.0 - avg) * float(balance.get("price_elasticity", 0.8)), 0.5, 1.6)

func _rep_mul() -> float:
	return clampf(0.8 + rep * 0.08, 0.7, 1.3)

func _forecast() -> int:
	var base := float(balance.get("customers", 12))
	var weather_f := float(balance.get("rain_demand", 0.7)) if weather == "rain" else 1.0
	return maxi(3, int(round(base * weather_f * _price_mul() * _rep_mul())))

func _open_shop() -> void:
	var c := _prep_cost()
	if c > money:
		_flash("钱不够备货。")
		return
	money -= c
	cost += c
	_line("备料 蛋肠%d 份 / 肉肠%d 份 / 豆浆%d 份" % [stock_egg, stock_meat, stock_soy], -c)
	_build_customers()
	phase = Phase.SERVICE
	spawn_t = 0.35

func _build_customers() -> void:
	arrivals = []
	var total := _forecast()
	for i in range(total):
		arrivals.append({"kind": "generic"})
	if day == 1:
		if arrivals.size() > 2:
			arrivals[2]["kind"] = "wang"
	if day == 2:
		if arrivals.size() > 2:
			arrivals[2]["kind"] = "wang"
		if arrivals.size() > 5:
			arrivals[5]["kind"] = "li"
	if day == 3:
		if arrivals.size() > 2:
			arrivals[2]["kind"] = "wang"
		if credit_given and arrivals.size() > 4:
			arrivals[4]["kind"] = "li"
		if memory_gift:
			arrivals.append({"kind": "extra"})
			arrivals.append({"kind": "extra"})
	for c in arrivals:
		var nm := ""
		var order := {"egg": 0, "meat": 0, "soy": 0}
		match c["kind"]:
			"wang":
				nm = "王阿姨"
				order = {"egg": 1, "meat": 0, "soy": 1}
			"li":
				nm = "小李"
				order = {"egg": 0, "meat": 2, "soy": 1}
			_:
				nm = NAMES[rng.randi_range(0, NAMES.size() - 1)]
				var rolls := 1 + (1 if rng.randf() < 0.4 else 0)
				var egg := 0
				var meat := 0
				for j in range(rolls):
					if rng.randf() < 0.55:
						egg += 1
					else:
						meat += 1
				var soy := 0
				if rng.randf() < 0.7:
					soy = 2 if rng.randf() < 0.35 else 1
				order = {"egg": egg, "meat": meat, "soy": soy}
		c["name"] = nm
		c["order"] = order
		c["served"] = {"egg": 0, "meat": 0, "soy": 0}
		c["patience"] = float(balance.get("patience", 10.0))
		c["max_patience"] = c["patience"]

func _process(delta: float) -> void:
	t += delta
	if flash_t > 0.0:
		flash_t -= delta
	if phase == Phase.SERVICE:
		_service_update(delta)
	queue_redraw()

func _service_update(delta: float) -> void:
	spawn_t -= delta
	if spawn_t <= 0.0 and not arrivals.is_empty() and queue.size() < 3:
		_spawn_next()
		spawn_t = float(balance.get("gap", 2.0))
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
	if c["kind"] == "li" and credit_given and not credit_returned and day == 3:
		credit_returned = true
		var amt := int(round(float(balance.get("credit_return", 8.0)) * 100.0))
		money += amt
		income += amt
		_line("小李还钱", amt)
		story_log.append("第3天：小李把赊的账还了。")
		_flash("小李还了 %s。" % _yuan(amt))
	queue.append(c)

func _serve(kind: String) -> void:
	if phase != Phase.SERVICE or queue.is_empty():
		return
	var c: Dictionary = queue[0]
	var serv: Dictionary = c["served"]
	var order: Dictionary = c["order"]
	if int(serv[kind]) >= int(order[kind]):
		_flash("这一单里没有%s了。" % _item_name(kind))
		return
	var stock := stock_egg if kind == "egg" else stock_meat
	if stock <= 0:
		_flash("%s卖完了。" % _item_name(kind))
		return
	if kind == "egg":
		stock_egg -= 1
	else:
		stock_meat -= 1
	serv[kind] = int(serv[kind]) + 1
	var price := egg_price if kind == "egg" else meat_price
	money += price
	income += price
	sold += 1
	_line("%s：%s ×1" % [c["name"], _item_name(kind)], price)
	windows_lit = mini(int(balance.get("customers", 12)), windows_lit + 1)
	if not goal_done and sold >= target:
		goal_done = true
		_flash("今日目标达成。")
	var rolls_done := int(serv["egg"]) >= int(order["egg"]) and int(serv["meat"]) >= int(order["meat"])
	if not rolls_done:
		return
	if int(order["soy"]) > 0:
		var given := mini(int(order["soy"]), stock_soy)
		stock_soy -= given
		if given > 0:
			_line("%s：豆浆（送）" % c["name"], 0)
		if given < int(order["soy"]):
			rep = maxf(0.0, rep - 0.15)
			_flash("豆浆不够，客人有点失望。")
	rep = minf(5.0, rep + 0.15)
	if rng.randf() < float(balance.get("tip_chance", 0.08)):
		var tip := int(round(float(balance.get("tip_amount", 2.0)) * 100.0))
		money += tip
		income += tip
		_line("小费", tip)
	if c["kind"] == "wang" and day == 2:
		if stock_egg > 0:
			stock_egg -= 1
			memory_gift = true
			rep = minf(5.0, rep + 0.3)
			story_log.append("第2天：你送了王阿姨的孙子一份蛋肠。")
			_flash("王阿姨连声道谢。")
	if c["kind"] == "li" and day == 2 and not credit_given:
		credit_given = true
		var amt := int(round(float(balance.get("credit_amount", 6.0)) * 100.0))
		money -= amt
		rep = minf(5.0, rep + 0.2)
		_line("借给小李", -amt)
		story_log.append("第2天：你让小李赊了 %s 的早饭。" % _yuan(amt))
	queue.pop_front()

func _end_service() -> void:
	leftover = stock_egg + stock_meat + stock_soy
	if leftover > 0:
		_line("剩货 %d 份" % leftover, 0)
	phase = Phase.SETTLE

func _after_settle() -> void:
	if day < int(balance.get("days", 3)):
		day += 1
		_prepare_day()
		phase = Phase.PREP
		return
	var rent := int(round(float(balance.get("rent", 70.0)) * 100.0))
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
	var cap := int(round(float(balance.get("protect_cap", 20.0)) * 100.0))
	var shortfall := maxi(0, rent - money)
	var amt := mini(shortfall, cap)
	money += amt
	_line("街坊凑的钱", amt)
	story_log.append("第%d天：钱不够，街坊们凑了 %s（新手保护 %d/2）。" % [day, _yuan(amt), protection])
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
	return "蛋肠" if kind == "egg" else ("肉肠" if kind == "meat" else "豆浆")

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = event.keycode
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
		KEY_SPACE:
			if not queue.is_empty():
				var c: Dictionary = queue[0]
				var serv: Dictionary = c["served"]
				var order: Dictionary = c["order"]
				if int(serv["egg"]) < int(order["egg"]):
					_serve("egg")
				elif int(serv["meat"]) < int(order["meat"]):
					_serve("meat")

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
	var front_i := 0
	for ci in range(queue.size()):
		var c: Dictionary = queue[ci]
		var x := 520.0 + ci * 128.0
		var gy := 600.0
		_draw_person(x, gy, c["kind"])
		_text(Vector2(x, gy + 34), c["name"], 18, C_HUD, HORIZONTAL_ALIGNMENT_CENTER)
		var order: Dictionary = c["order"]
		var serv: Dictionary = c["served"]
		var lines := []
		if int(order["egg"]) - int(serv["egg"]) > 0:
			lines.append("蛋×%d" % (int(order["egg"]) - int(serv["egg"])))
		if int(order["meat"]) - int(serv["meat"]) > 0:
			lines.append("肉×%d" % (int(order["meat"]) - int(serv["meat"])))
		if int(order["soy"]) > 0:
			lines.append("豆×%d" % int(order["soy"]))
		var bh := 12 + lines.size() * 26
		draw_rect(Rect2(x - 60, 380, 120, bh), C_CREAM)
		draw_rect(Rect2(x - 60, 380, 120, bh), C_INK, false, 1.0)
		for li in range(lines.size()):
			_text(Vector2(x, 402 + li * 26), lines[li], 18, C_INK, HORIZONTAL_ALIGNMENT_CENTER)
		if ci == front_i:
			var p := clampf(float(c["patience"]) / float(c["max_patience"]), 0.0, 1.0)
			draw_rect(Rect2(x - 40, 610, 80, 6), Color("#1a2432"))
			var pc := Color("#5fbf88") if p > 0.5 else (Color("#e0b23a") if p > 0.25 else Color("#c8483a"))
			draw_rect(Rect2(x - 40, 610, 80 * p, 6), pc)

func _draw_person(x: float, gy: float, kind: String) -> void:
	draw_rect(Rect2(x - 16, gy - 20, 6, 20), Color("#2a241c"))
	draw_rect(Rect2(x + 10, gy - 20, 6, 20), Color("#2a241c"))
	var coat := Color("#3c5a78")
	if kind == "wang":
		coat = Color("#57525e")
	elif kind == "li":
		coat = Color("#2f7f8a")
	draw_rect(Rect2(x - 20, gy - 52, 40, 32), coat)
	draw_rect(Rect2(x - 12, gy - 72, 24, 20), Color("#d8b48e"))
	if kind == "wang":
		draw_rect(Rect2(x - 16, gy - 80, 32, 12), Color("#8a3a3a"))
		draw_rect(Rect2(x - 36, gy - 44, 16, 16), Color("#a8865a"))
	elif kind == "li":
		draw_rect(Rect2(x - 16, gy - 84, 32, 12), Color("#e0b23a"))
		draw_rect(Rect2(x + 14, gy - 72, 16, 32), Color("#3a5a8a"))
	else:
		draw_rect(Rect2(x - 16, gy - 82, 32, 10), Color("#2a241c"))

func _draw_ledger_prep() -> void:
	draw_rect(Rect2(840, 0, 440, 720), C_PAPER)
	draw_rect(Rect2(840, 0, 6, 720), C_PAPER2)
	_text(Vector2(864, 46), shop_name, 28, C_INK)
	_text(Vector2(1250, 42), "第 %d 天" % day, 18, C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	var wtext := "雨：人少 · 进价 ×%.1f" % cost_mul if weather == "rain" else "晴 · 进价 ×%.1f" % cost_mul
	_text(Vector2(864, 80), wtext, 18, C_SEAL if weather == "rain" else C_INK_SOFT)
	_item_header(Vector2(864, 126), "蛋肠", _unit_cost("egg"), egg_price - _unit_cost("egg"))
	_item_header(Vector2(864, 268), "肉肠", _unit_cost("meat"), meat_price - _unit_cost("meat"))
	_text(Vector2(864, 400), "豆浆", 22, C_INK)
	_text(Vector2(1250, 400), "成本 %s · 随肠粉送" % _yuan(_unit_cost("soy")), 18, C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	var ys := [166, 206, 308, 348, 440]
	var fs := _fields()
	for i in range(fs.size()):
		var f: Dictionary = fs[i]
		var y: int = ys[i]
		if prep_field == i:
			draw_rect(Rect2(848, y - 24, 424, 40), Color(0.78, 0.25, 0.16, 0.10))
		_text(Vector2(864, y), f["label"], 20, C_INK)
		var k: String = f["key"]
		var vtext := _yuan(int(get(k))) if k.ends_with("price") else "%d 份" % int(get(k))
		_text(Vector2(1180, y), vtext, 20, C_INK, HORIZONTAL_ALIGNMENT_RIGHT)
		_stepper(Vector2(1196, y - 22))
	draw_rect(Rect2(864, 476, 368, 2), Color(0.16, 0.14, 0.11, 0.18))
	_text(Vector2(864, 512), "备料成本 %s" % _yuan(_prep_cost()), 20, C_INK)
	_text(Vector2(864, 546), "手上 %s" % _yuan(money), 20, C_INK)
	_text(Vector2(864, 580), "今日目标 卖出 %d 份肠粉" % target, 20, C_INK)
	_text(Vector2(864, 614), "预计客流 %d 位 · 口碑 %.1f" % [_forecast(), rep], 20, C_INK)
	var left_days := int(balance.get("days", 3)) - day
	var rent := int(round(float(balance.get("rent", 70.0)) * 100.0))
	var rtext := "房租 第 %d 天 %s（还有 %d 天）" % [int(balance.get("days", 3)), _yuan(rent), left_days] if left_days > 0 else "今天交房租 %s" % _yuan(rent)
	_text(Vector2(864, 648), rtext, 20, C_INK_SOFT)
	draw_rect(Rect2(864, 668, 368, 44), C_AWNING)
	_text(Vector2(1048, 698), "开门（空格）", 22, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)

func _item_header(pos: Vector2, name: String, unit: int, margin: int) -> void:
	_text(pos, name, 22, C_INK)
	_text(Vector2(1250, pos.y), "成本 %s · 每份赚 %s" % [_yuan(unit), _yuan(margin)], 18, C_SEAL if margin < 0 else C_INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)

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
	var gross := income - cost
	var y := 96
	_ledger_row(y, "收入", "+" + _yuan(income), C_GOOD)
	_ledger_row(y + 36, "成本", "−" + _yuan(cost), C_SEAL)
	_ledger_row(y + 72, "毛利", _signed(gross), C_INK)
	_ledger_row(y + 108, "剩货", "%d 份" % leftover, C_INK_SOFT)
	draw_rect(Rect2(864, 236, 368, 2), Color(0.16, 0.14, 0.11, 0.18))
	var start := maxi(0, day_lines.size() - 6)
	var ly := 268
	for i in range(start, day_lines.size()):
		var L: Dictionary = day_lines[i]
		_text(Vector2(864, ly), L["text"], 18, C_INK)
		var amt := int(L["amt"])
		var atext := "—" if amt == 0 else _signed(amt)
		_text(Vector2(1250, ly), atext, 18, C_GOOD if amt > 0 else (C_SEAL if amt < 0 else C_INK_SOFT), HORIZONTAL_ALIGNMENT_RIGHT)
		ly += 30
	_text(Vector2(864, 500), "口碑", 20, C_INK_SOFT)
	draw_rect(Rect2(920, 490, 120, 12), Color(0.16, 0.14, 0.11, 0.15))
	draw_rect(Rect2(920, 490, 120.0 * rep / 5.0, 12), C_SEAL)
	_text(Vector2(1056, 502), "%.1f" % rep, 18, C_INK)
	_text(Vector2(864, 554), "今日肠粉 %d/%d" % [sold, target], 22, C_INK)
	var left_days := int(balance.get("days", 3)) - day
	var rent := int(round(float(balance.get("rent", 70.0)) * 100.0))
	var rtext := "房租 第%d天 %s（还有%d天）" % [int(balance.get("days", 3)), _yuan(rent), left_days] if left_days > 0 else "今天交房租 %s" % _yuan(rent)
	_text(Vector2(864, 592), rtext, 18, C_INK_SOFT)

func _ledger_row(y: float, label: String, value: String, color: Color) -> void:
	_text(Vector2(864, y), label, 20, C_INK_SOFT)
	_text(Vector2(1250, y), value, 20, color, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_hud() -> void:
	_text(Vector2(32, 44), "手头 %s" % _yuan(money), 26, C_HUD)
	_text(Vector2(32, 80), "第 %d 天 · %s" % [day, "雨" if weather == "rain" else "晴"], 20, C_HUD_SOFT)

func _draw_service_keys() -> void:
	draw_rect(Rect2(60, 648, 128, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(124, 678), "1 蛋肠", 20, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(200, 648, 128, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(264, 678), "2 肉肠", 20, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(340, 648, 220, 44), Color(0.07, 0.10, 0.15, 0.82))
	_text(Vector2(450, 678), "豆浆自动随单送", 18, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_settle() -> void:
	draw_rect(Rect2(40, 80, 760, 560), C_PAPER)
	draw_rect(Rect2(40, 80, 760, 560), Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	_text(Vector2(80, 140), "第 %d 天 · 「%s」收摊" % [day, shop_name], 30, C_INK)
	var y := 200
	_text(Vector2(80, y), "收入", 20, C_INK_SOFT)
	_text(Vector2(760, y), "+" + _yuan(income), 20, C_GOOD, HORIZONTAL_ALIGNMENT_RIGHT)
	y += 36
	_text(Vector2(80, y), "成本", 20, C_INK_SOFT)
	_text(Vector2(760, y), "−" + _yuan(cost), 20, C_SEAL, HORIZONTAL_ALIGNMENT_RIGHT)
	y += 36
	_text(Vector2(80, y), "今日毛利", 20, C_INK_SOFT)
	_text(Vector2(760, y), _signed(income - cost), 20, C_INK, HORIZONTAL_ALIGNMENT_RIGHT)
	y += 36
	_text(Vector2(80, y), "剩货", 20, C_INK_SOFT)
	_text(Vector2(760, y), "%d 份（成本已花出去）" % leftover, 20, C_INK, HORIZONTAL_ALIGNMENT_RIGHT)
	y += 36
	_text(Vector2(80, y), "手上", 20, C_INK_SOFT)
	_text(Vector2(760, y), _yuan(money), 20, C_INK, HORIZONTAL_ALIGNMENT_RIGHT)
	y += 30
	draw_rect(Rect2(80, y, 680, 2), Color(0.16, 0.14, 0.11, 0.18))
	y += 34
	var logs := []
	for l in story_log:
		if l.begins_with("第%d天" % day):
			logs.append(l)
	if logs.is_empty():
		_text(Vector2(80, y), "今天没有特别的账外事。", 18, C_INK_SOFT)
	for l in logs.slice(maxi(0, logs.size() - 4)):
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
	_text(Vector2(160, 190), para, 20, C_INK)
	var y := 250
	_text(Vector2(160, y), "回读", 20, C_SEAL)
	y += 36
	for l in story_log.slice(maxi(0, story_log.size() - 8)):
		_text(Vector2(160, y), l, 18, C_INK)
		y += 28
	_text(Vector2(160, 580), "账：毛利 %s · 房租%s" % [_signed(income - cost), "已交" if rent_paid else "没交"], 20, C_INK)
	_text(Vector2(160, 616), "街：王阿姨%s · 口碑 %.1f" % ["记得你送的蛋肠" if memory_gift else "还没记住你", rep], 20, C_INK)
	_text(Vector2(640, 640), "R 或回车：重开", 22, C_SEAL, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_title() -> void:
	_draw_street(false)
	draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.55))
	_text(Vector2(640, 240), "早点", 104, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 320), "早餐店 · 三天", 28, Color("#d6dfe9"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 420), "Enter 开始", 26, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 480), "↑↓ 选行 · ←→ 调整 · 空格 开门", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 520), "1 蛋肠 · 2 肉肠 · 豆浆自动随单送", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)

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
	var w := 520.0
	draw_rect(Rect2(640 - w / 2, 96, w, 44), Color(0.04, 0.07, 0.11, 0.75))
	_text(Vector2(640, 126), flash, 20, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
