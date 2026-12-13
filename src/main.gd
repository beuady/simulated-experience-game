extends Node2D
## 早点 — Godot 竖切片：备货 → 出餐 → 收摊 → 交租。数值取自 data/balance.json。
## 玩法与 prototypes/zaodian 同步：蛋/肉两种原料，蛋肉肠同时消耗各一份；
## 每天一个事件、一个附加目标；四个街坊各有记忆。
##
## 启动参数（都不传时与旧版行为一致）：
##   --balance=<path>  数值覆盖表（相对 res:// 或绝对路径），默认 res://data/balance.json
##   --content=<path>  内容表（品项/事件/每日承诺），默认 res://data/content.json
##   --seed=<n>        随机种子，默认 1
##   --speed=<倍率>    缩放出餐间隔/耐心/toast，不缩放按键判定，默认 1
##   --state=<名>      prep|service|settle|choice|zhou|ending，直接摆到某个界面
##   --shot=<path>     渲染两帧后保存 PNG 并退出；常与 --state= 配合
##   --winsize=WxH     窗口尺寸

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
var ui: GameUI
var music: AudioStreamPlayer
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_streams: Dictionary = {}
var sfx_i := 0
var muted := false

var phase: int = Phase.TITLE
var shop_name := "早点"

var day := 1
var money := 4500
var stock_egg := 8
var stock_meat := 6
var rep := 2.5
var income := 0
var cost := 0
var sold := 0
var leftover := 0
var leftover_cost := 0
var target := 10
var goal_done := false
var weather := "clear"
var cost_mul := 1.0
var prep_focus := 0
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
var stockouts := 0
var rent_cut := 0
var zhou_asked := false
var zhou_paid := false
var student_met := false
var choice: Dictionary = {}

# ---- 内容表与品项（v2 M-A） ---------------------------------------------------------------
var content: Dictionary = {}
var items: Array = []               # 按 ui_order 排序
var item_by_id: Dictionary = {}
var item_ids: Array[String] = []
var item_icons: Dictionary = {}     # id -> Texture2D
var prices: Dictionary = {}         # id -> 分
var sold_by_item: Dictionary = {}   # id -> 份数
var daily_commitment_id := "volume"
var daily_commitment_done := false
var stock_cap: Dictionary = {}      # 原料 -> 当日可备上限（事件选择用）

# 旧字段名保留为属性：UI 与 econ_sim 继续读写 egg_price 等，实际存 prices。
var egg_price: int:
	get:
		return int(prices.get("egg", 500))
	set(value):
		prices["egg"] = value
var meat_price: int:
	get:
		return int(prices.get("meat", 500))
	set(value):
		prices["meat"] = value
var mixed_price: int:
	get:
		return int(prices.get("mixed", 600))
	set(value):
		prices["mixed"] = value
var double_egg_price: int:
	get:
		return int(prices.get("double_egg", 700))
	set(value):
		prices["double_egg"] = value
var double_meat_price: int:
	get:
		return int(prices.get("double_meat", 800))
	set(value):
		prices["double_meat"] = value

# ---- Launch parameters (P0: variant testing) ------------------------------------------
# --balance=<path>  覆盖数值表（相对 res:// 或绝对路径；默认 res://data/balance.json）
# --seed=<n>        随机种子（默认 1，保持旧行为）
# --speed=<倍率>    只缩放出餐间隔、耐心、toast 时长；按键判定不缩放（默认 1）
# --shot=<path>     渲染若干帧后保存 PNG 并退出（配合 --state= 截图）
const DEFAULT_BALANCE_PATH := "res://data/balance.json"
const DEFAULT_CONTENT_PATH := "res://data/content.json"
const CONTENT_SCHEMA_VERSION := 1
const SHOT_SIZE := Vector2i(1280, 720)

var balance_path := DEFAULT_BALANCE_PATH
var content_path := DEFAULT_CONTENT_PATH
var run_seed := 1
var sim_speed := 1.0
var shot_path := ""
var shot_size := SHOT_SIZE
var winsize_given := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_apply_launch_args(args)
	if not _load_balance():
		get_tree().quit(1)
		return
	_load_content()
	_load_item_icons()
	font = SystemFont.new()
	font.font_names = PackedStringArray(["PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC"])
	_start_music()
	_load_sfx()
	reset_run()
	_apply_state_args(args)
	if shot_path != "":
		_force_shot_window()
	ui = GameUI.new()
	add_child(ui)
	ui.build(self)
	ui.refresh()
	if shot_path != "":
		_prepare_shot_state()
		_capture_shot()

func _apply_launch_args(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--balance="):
			balance_path = a.substr(10).strip_edges()
		elif a.begins_with("--seed="):
			run_seed = int(a.substr(7).strip_edges())
		elif a.begins_with("--speed="):
			sim_speed = float(a.substr(8).strip_edges())
		elif a.begins_with("--shot="):
			shot_path = a.substr(7).strip_edges()
		elif a.begins_with("--shot-size="):
			var wh2 := a.substr(12).split("x")
			if wh2.size() == 2:
				shot_size = Vector2i(int(wh2[0]), int(wh2[1]))
		elif a.begins_with("--content="):
			content_path = a.substr(10).strip_edges()
	if balance_path == "":
		balance_path = DEFAULT_BALANCE_PATH
	if content_path == "":
		content_path = DEFAULT_CONTENT_PATH
	if sim_speed <= 0.0:
		sim_speed = 1.0

func _resolve_asset_path(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://") or path.is_absolute_path():
		return path
	return "res://" + path

func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("[balance] 读不到文件：%s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("[balance] 不是 JSON 对象：%s" % path)
		return {}
	return parsed

func _load_balance() -> bool:
	var base := _read_json_dict(DEFAULT_BALANCE_PATH)
	if base.is_empty():
		return false
	var merged: Dictionary = base.duplicate()
	if _resolve_asset_path(balance_path) != DEFAULT_BALANCE_PATH:
		var path := _resolve_asset_path(balance_path)
		if not FileAccess.file_exists(path):
			push_error("[balance] --balance 文件不存在：%s" % path)
			return false
		var ov := _read_json_dict(path)
		if ov.is_empty():
			return false
		var missing: Array = []
		for k in ov:
			if not base.has(k):
				push_warning("[balance] 未知键 %s（默认表里没有，可能拼错）" % k)
			merged[k] = ov[k]
		for k in base:
			if not ov.has(k):
				missing.append(k)
		if not missing.is_empty():
			push_warning("[balance] 覆盖表缺少 %d 键，沿用默认值：%s" % [missing.size(), ",".join(missing)])
		balance = merged
		var keys := merged.keys()
		keys.sort()
		print("[balance] %s · 覆盖 %d 键 · 生效 %d 键：%s" % [path, ov.size(), merged.size(), ",".join(keys)])
	else:
		balance = merged
		print("[balance] %s · 生效 %d 键" % [DEFAULT_BALANCE_PATH, merged.size()])
	print("[launch] seed=%d speed=%.2f%s" % [run_seed, sim_speed, (" shot=%s" % shot_path) if shot_path != "" else ""])
	return true

# ---- 内容表（content.json） --------------------------------------------------------------

func _load_content() -> void:
	var defaults := _default_content()
	var chosen := defaults
	var path := _resolve_asset_path(content_path)
	if not FileAccess.file_exists(path):
		push_warning("[content] 找不到 %s，使用代码内默认内容" % path)
	else:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and int(parsed.get("schema_version", 0)) == CONTENT_SCHEMA_VERSION:
			chosen = _merge_content(defaults, parsed)
			print("[content] %s · 品项 %d · 事件 %d · 每日承诺 %d" % [
				path, chosen["items"].size(), chosen["events"].size(),
				chosen["daily_commitments"].size()])
		else:
			push_warning("[content] 解析失败或 schema_version 不支持，使用代码内默认内容")
	_apply_content(chosen)

func _merge_content(defaults: Dictionary, parsed: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate(true)
	for key in ["items", "events", "daily_commitments"]:
		if parsed.has(key) and parsed[key] is Array and not (parsed[key] as Array).is_empty():
			out[key] = parsed[key]
	if parsed.has("event_pools") and parsed["event_pools"] is Dictionary:
		out["event_pools"] = parsed["event_pools"]
	return out

func _valid_item(it) -> bool:
	if not (it is Dictionary):
		return false
	for key in ["id", "name", "cost", "price_key", "price_min", "price_max", "price_step", "serve_key", "ui_order"]:
		if not it.has(key):
			push_warning("[content] 品项缺少字段 %s：%s" % [key, it.get("id", "?")])
			return false
	return it["cost"] is Dictionary

func _apply_content(c: Dictionary) -> void:
	content = c
	var list: Array = []
	for it in c.get("items", []):
		if _valid_item(it):
			list.append(it)
	if list.is_empty():
		push_warning("[content] 没有可用品项，回退内置 3 品项")
		list = _default_content()["items"]
	list.sort_custom(func(a, b): return int(a.get("ui_order", 0)) < int(b.get("ui_order", 0)))
	items = list
	item_by_id = {}
	item_ids = []
	for it in items:
		var id := String(it["id"])
		if item_by_id.has(id):
			push_warning("[content] 品项 id 重复：%s" % id)
			continue
		item_by_id[id] = it
		item_ids.append(id)

func _load_item_icons() -> void:
	item_icons = {}
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for it in items:
		var icon := String(it.get("icon", ""))
		if icon == "":
			continue
		var path := "res://assets/art/items/item.%s.png" % icon
		if ResourceLoader.exists(path):
			item_icons[String(it["id"])] = load(path)
		else:
			push_warning("[content] 缺少图标：%s" % path)

func _item(id: String) -> Dictionary:
	return item_by_id.get(id, {})

func _icon(id: String):
	return item_icons.get(id, null)

func _reset_prices() -> void:
	prices = {}
	for it in items:
		var id := String(it["id"])
		var key := String(it.get("price_key", ""))
		var fallback := float(it.get("price_default", 500)) / 100.0
		if key != "":
			prices[id] = int(round(float(balance.get(key, fallback)) * 100.0))
		else:
			prices[id] = int(it.get("price_default", 500))

func _empty_order() -> Dictionary:
	var o := {}
	for id in item_ids:
		o[id] = 0
	return o

func _menu_weights() -> Dictionary:
	var w := {}
	var total := 0.0
	for it in items:
		var id := String(it["id"])
		if day < int(it.get("available_from_day", 1)):
			continue
		var base := maxf(0.0, float(it.get("menu_weight", 0.0)))
		var bias := float(morning_event.get("%s_bias" % id, 1.0))
		var v := base * bias
		if v > 0.0:
			w[id] = v
			total += v
	if total <= 0.0:
		for id in item_ids:
			w[id] = 1.0
			total += 1.0
	for id in w:
		w[id] = float(w[id]) / total
	return w

func _roll_item(weights: Dictionary) -> String:
	var r := rng.randf()
	var acc := 0.0
	for id in weights:
		acc += float(weights[id])
		if r < acc:
			return String(id)
	return String(item_ids[item_ids.size() - 1])

func _default_content() -> Dictionary:
	var bias := {"egg_bias": 1.0, "meat_bias": 1.0, "mixed_bias": 1.0, "double_egg_bias": 1.0, "double_meat_bias": 1.0}
	var events: Array = []
	for e in [
		["rain", "雨", "人少 · 进价涨", 0.7, 1.2, 0, 0],
		["rival", "隔壁新摊", "客人被抢走一些", 0.75, 1.0, 0, 0],
		["friends", "熟客带朋友", "今天人多", 1.3, 1.0, 0, 0],
		["exam", "考试周", "蛋肉肠更受欢迎", 1.0, 1.0, 0, 0],
		["cold", "突然降温", "蛋肠好卖，肉肠少人点", 1.1, 1.0, 0, 0],
		["supply", "原料断供", "进价涨", 1.0, 1.4, 0, 0],
		["inspection", "城管检查", "罚了一笔", 1.0, 1.0, 500, 0],
		["clear", "晴", "寻常的一天", 1.0, 1.0, 0, 0],
	]:
		var d: Dictionary = {"id": e[0], "name": e[1], "note": e[2], "cust": e[3], "cost": e[4], "fee": e[5], "bonus": e[6], "forecastable": true, "forecast_text": "", "choice": null}
		d.merge(bias)
		if e[0] == "exam":
			d["mixed_bias"] = 2.2
		elif e[0] == "cold":
			d["egg_bias"] = 1.5
			d["meat_bias"] = 0.6
		events.append(d)
	return {
		"schema_version": CONTENT_SCHEMA_VERSION,
		"items": [
			{"id": "egg", "name": "蛋肠", "short": "蛋肠", "icon": "egg_roll", "cost": {"egg": 1, "meat": 0}, "price_key": "egg_price", "price_default": 500, "price_min": 100, "price_max": 1000, "price_step": 50, "serve_key": "1", "available_from_day": 1, "menu_weight": 0.4, "ui_order": 0},
			{"id": "meat", "name": "肉肠", "short": "肉肠", "icon": "meat_roll", "cost": {"egg": 0, "meat": 1}, "price_key": "meat_price", "price_default": 500, "price_min": 100, "price_max": 1400, "price_step": 50, "serve_key": "2", "available_from_day": 1, "menu_weight": 0.35, "ui_order": 1},
			{"id": "mixed", "name": "蛋肉肠", "short": "蛋肉", "icon": "mixed_roll", "cost": {"egg": 1, "meat": 1}, "price_key": "mixed_price", "price_default": 600, "price_min": 300, "price_max": 1600, "price_step": 50, "serve_key": "3", "available_from_day": 1, "menu_weight": 0.25, "ui_order": 2},
		],
		"events": events,
		"event_pools": {"1": ["friends", "exam", "cold", "rival", "clear"], "2": ["rain"], "3": ["rival", "supply", "inspection", "friends", "cold", "exam"]},
		"daily_commitments": [
			{"id": "volume", "name": "走量", "desc": "卖出 {target} 份", "metric": "sold", "target_source": "day_target", "target_key": "", "target_value": 0, "reward": {"cash": 800}, "hint": "低价、多备，客人越多越好"},
			{"id": "margin", "name": "毛利", "desc": "今日毛利 ≥ ¥{margin}", "metric": "gross", "target_source": "balance_key", "target_key": "commit_margin_target", "target_value": 2500, "reward": {"rep": 0.3}, "hint": "高价、少备，卖一份赚一份"},
			{"id": "nostock", "name": "零断货", "desc": "全天零断货", "metric": "stockouts", "target_source": "literal", "target_key": "", "target_value": 0, "reward": {"rent_cut": 800}, "hint": "多备，宁可剩也不能断"},
		],
	}

func _apply_state_args(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--winsize="):
			var wh := a.substr(10).split("x")
			if wh.size() == 2:
				winsize_given = true
				get_window().mode = Window.MODE_WINDOWED
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a == "--state=prep":
			phase = Phase.PREP
		elif a == "--state=commit":
			phase = Phase.PREP
			daily_commitment_id = "margin"
		elif a == "--state=service":
			phase = Phase.PREP
			_open_shop()
		elif a == "--state=settle":
			phase = Phase.PREP
			_open_shop()
			phase = Phase.SETTLE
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

func _force_shot_window() -> void:
	if winsize_given:
		return
	# UI 的缩放补偿按“窗口像素 / 屏幕缩放”判断大小（见 game_ui._sync_scale）。
	# 要拿到 1280x720 逻辑布局，窗口像素必须是 SHOT_SIZE × 屏幕缩放。
	var win := get_window()
	win.mode = Window.MODE_WINDOWED
	var factor := maxi(1, int(DisplayServer.screen_get_scale()))
	win.size = shot_size * factor

func _prepare_shot_state() -> void:
	# 截图给营业界面一点确定性铺垫：固定推进 4.3 秒（gap=2.0 时会有 2 位客人）。
	if phase != Phase.SERVICE:
		return
	for i in range(43):
		if phase != Phase.SERVICE:
			break
		_service_update(0.1)

func _capture_shot() -> void:
	# 等窗口尺寸落定、UI 布局生效，再等渲染完成，最后读回帧缓冲。
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	# Retina 下帧缓冲是逻辑尺寸 × 屏幕缩放；统一缩回 SHOT_SIZE 保证 golden 可比。
	if img.get_size() != shot_size:
		img.resize(shot_size.x, shot_size.y, Image.INTERPOLATE_LANCZOS)
	var dir := shot_path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var err := img.save_png(shot_path)
	if err == OK:
		print("[shot] %s %dx%d（窗口 %s）" % [shot_path, img.get_width(), img.get_height(), get_window().size])
		get_tree().quit(0)
	else:
		push_error("[shot] 保存失败 %s（错误 %d）" % [shot_path, err])
		get_tree().quit(1)

func _sync_ui() -> void:
	if ui:
		ui.refresh()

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
	muted = not muted
	AudioServer.set_bus_mute(0, muted)

func _load_sfx() -> void:
	for name in ["open", "coin", "goal", "leave", "tick", "settle", "protect"]:
		var path := "res://assets/audio/sfx/%s.wav" % name
		var st := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
		if st == null:
			push_warning("音效未加载：%s" % path)
		else:
			sfx_streams[name] = st
	var vol := linear_to_db(clampf(_b("sfx_volume", 0.7), 0.001, 1.0))
	for i in range(6):
		var p := AudioStreamPlayer.new()
		p.volume_db = vol
		add_child(p)
		sfx_players.append(p)

func _sfx(name: String) -> void:
	if muted or sfx_players.is_empty():
		return
	var st = sfx_streams.get(name)
	if st == null:
		return
	var p: AudioStreamPlayer = sfx_players[sfx_i]
	sfx_i = (sfx_i + 1) % sfx_players.size()
	p.stream = st
	p.play()

func _b(key: String, def: float) -> float:
	return float(balance.get(key, def))

func _b_fen(key: String, def: float) -> int:
	return int(round(_b(key, def) * 100.0))

func reset_run() -> void:
	rng.seed = run_seed
	day = 1
	money = _b_fen("start_money", 45.0)
	_reset_prices()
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
	rent_cut = 0
	daily_commitment_id = "volume"
	daily_commitment_done = false
	stock_cap = {}
	prep_focus = 0
	sold_by_item = {}
	for id in item_ids:
		sold_by_item[id] = 0
	_prepare_day()
	phase = Phase.TITLE
	_sync_ui()

# ---- Events and daily goals --------------------------------------------------------------

func _event_info(id: String) -> Dictionary:
	for e in content.get("events", []):
		if String(e.get("id", "")) == id:
			return (e as Dictionary).duplicate(true)
	push_warning("[content] 未知事件 %s，回退晴天" % id)
	return {"id": "clear", "name": "晴", "note": "寻常的一天", "cust": 1.0, "cost": 1.0, "fee": 0, "bonus": 0}

func _event_pool(d: int) -> Array:
	var pools: Dictionary = content.get("event_pools", {})
	var arr = pools.get(str(d), null)
	if arr is Array and not (arr as Array).is_empty():
		return arr
	return ["clear"]

func _prepare_day() -> void:
	income = 0
	cost = 0
	sold = 0
	for id in item_ids:
		sold_by_item[id] = 0
	leftover = 0
	leftover_cost = 0
	goal_done = false
	queue = []
	arrivals = []
	spawn_t = 0.0
	stockouts = 0
	choice = {}
	stock_cap = {}
	daily_commitment_done = false
	daily_commitment_id = "volume"
	prep_focus = 0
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
	stock_egg = int(balance.get("start_stock_egg", 8)) if day == 1 else 0
	stock_meat = int(balance.get("start_stock_meat", 6)) if day == 1 else 0
	_maybe_open_event_choice()
	_sync_ui()

func _maybe_open_event_choice() -> void:
	var opts: Array = morning_event.get("choice", []) if morning_event.get("choice", []) is Array else []
	if opts.is_empty():
		return
	var labels: Array = []
	for o in opts:
		labels.append(String(o.get("label", "")))
	choice = {"kind": "event", "text": String(morning_event.get("note", "")), "options": labels, "sel": 0, "customer": {}}

func _to_name() -> void:
	phase = Phase.NAME
	_sync_ui()

func _on_name_submitted(text: String) -> void:
	shop_name = text.strip_edges()
	if shop_name == "":
		shop_name = "早点"
	phase = Phase.PREP
	_flash("「%s」开张了。" % shop_name)
	_sync_ui()

# ---- Prep: 5 item prices + 2 raw stock fields ---------------------------------------------

func _fields() -> Array:
	var out: Array = []
	for it in items:
		out.append({
			"kind": "price",
			"item": String(it["id"]),
			"label": "价格",
			"step": int(it.get("price_step", 50)),
			"min": int(it.get("price_min", 100)),
			"max": int(it.get("price_max", 1600)),
		})
	var base_cap := int(balance.get("max_stock", 24))
	out.append({"kind": "stock", "ingredient": "egg", "label": "备货", "step": 1, "min": 0, "max": int(stock_cap.get("egg", base_cap))})
	out.append({"kind": "stock", "ingredient": "meat", "label": "备货", "step": 1, "min": 0, "max": int(stock_cap.get("meat", base_cap))})
	return out

func _adjust_field(i: int, dir: int) -> void:
	var fs := _fields()
	if i < 0 or i >= fs.size():
		return
	var f: Dictionary = fs[i]
	if String(f["kind"]) == "price":
		var id := String(f["item"])
		var v: int = int(prices.get(id, 0)) + dir * int(f["step"])
		if v < int(f["min"]) or v > int(f["max"]):
			return
		prices[id] = v
	else:
		var ing := String(f["ingredient"])
		var cur: int = stock_egg if ing == "egg" else stock_meat
		var v: int = cur + dir * int(f["step"])
		if v < int(f["min"]) or v > int(f["max"]):
			return
		if ing == "egg":
			stock_egg = v
		else:
			stock_meat = v
		if _prep_cost() > money:
			if ing == "egg":
				stock_egg = cur
			else:
				stock_meat = cur
			_flash("手上的钱不够备这么多。")
	_sync_ui()

func _unit_cost(kind: String) -> int:
	var base := _b("egg_cost", 1.2) if kind == "egg" else _b("meat_cost", 2.2)
	return int(round(base * 100.0 * cost_mul))

func _prep_cost() -> int:
	return stock_egg * _unit_cost("egg") + stock_meat * _unit_cost("meat")

func _item_cost(id: String) -> int:
	var cost: Dictionary = _item(id).get("cost", {})
	return int(cost.get("egg", 0)) * _unit_cost("egg") + int(cost.get("meat", 0)) * _unit_cost("meat")

func _can_make(id: String) -> int:
	var cost: Dictionary = _item(id).get("cost", {})
	var n := 999999
	var e := int(cost.get("egg", 0))
	var m := int(cost.get("meat", 0))
	if e > 0:
		n = mini(n, int(floor(float(stock_egg) / float(e))))
	if m > 0:
		n = mini(n, int(floor(float(stock_meat) / float(m))))
	return 0 if n == 999999 else n

func _daily_cost() -> int:
	return _b_fen("daily_cost", 3.0)

func _price_dev() -> float:
	var total := 0.0
	var n := 0
	for it in items:
		var id := String(it["id"])
		var key := String(it.get("price_key", ""))
		var ref := float(balance.get(key, float(it.get("price_default", 500)) / 100.0)) * 100.0
		total += float(prices.get(id, 0)) / maxf(1.0, ref)
		n += 1
	if n == 0:
		return 0.0
	return total / float(n) - 1.0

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
	if not choice.is_empty():
		return
	var c := _prep_cost()
	var daily := _daily_cost()
	var total := c + daily
	if total > money:
		_flash("钱不够备货和出摊。")
		return
	money -= total
	cost += total
	var rows := [["蛋", "stock_egg", "egg"], ["肉", "stock_meat", "meat"]]
	for row in rows:
		var n: int = int(get(row[1]))
		if n > 0:
			_line("备料 %s %d ×%s" % [row[0], n, _yuan(_unit_cost(row[2]))], -n * _unit_cost(row[2]))
	if c == 0:
		_line("没有备货，直接开门", 0)
	if daily > 0:
		_line("出摊成本（餐盒 · 煤气）", -daily)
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
	_sfx("open")
	phase = Phase.SERVICE
	spawn_t = 0.35
	_sync_ui()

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
	var weights := _menu_weights()
	for c in arrivals:
		var nm := ""
		var order := _empty_order()
		match String(c["kind"]):
			"wang":
				nm = "王阿姨"
				order["egg"] = 1
			"li":
				nm = "小李"
				order["meat"] = 2
			"student":
				nm = "学生小妹"
				order["egg"] = 2 if egg_price <= 400 else 1
			"zhou":
				nm = "工地老周"
				order["mixed"] = 1
			_:
				nm = NAMES[rng.randi_range(0, NAMES.size() - 1)]
				var rolls := 1 + (1 if rng.randf() < 0.4 else 0)
				for j in range(rolls):
					var id := _roll_item(weights)
					order[id] = int(order[id]) + 1
		c["name"] = nm
		c["order"] = order
		c["served"] = _empty_order()
		c["patience"] = _b("patience", 10.0)
		c["max_patience"] = c["patience"]

# ---- Service -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	t += delta
	var scaled := delta * sim_speed
	if flash_t > 0.0:
		flash_t -= scaled
	var portrait := get_window().size.x < get_window().size.y
	# --shot 时冻结营业推进：截图的姿态由 _prepare_shot_state() 确定性摆好，
	# 避免多等一两帧导致耐心条/队列随帧率漂移（只影响截图，不影响正常游玩）。
	if phase == Phase.SERVICE and choice.is_empty() and not portrait and shot_path == "":
		_service_update(scaled)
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
			_sfx("leave")
			queue.pop_front()
			_sync_ui()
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
		_sync_ui()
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
	_sfx("tick")

func _choose(i: int) -> void:
	_choose_impl(i)
	_sync_ui()

func _choose_impl(i: int) -> void:
	if choice.is_empty():
		return
	_sfx("tick")
	var kind: String = String(choice.get("kind", ""))
	match kind:
		"event":
			var opts: Array = morning_event.get("choice", []) if morning_event.get("choice", []) is Array else []
			if i >= 0 and i < opts.size():
				var eff: Dictionary = opts[i].get("effect", {})
				if eff.has("stock_cap"):
					for ing in eff["stock_cap"]:
						stock_cap[String(ing)] = int(eff["stock_cap"][ing])
				if eff.has("cash"):
					var cash := int(eff["cash"])
					money += cash
					cost += -cash
					_line("加急费", cash)
				story_log.append("第%d天：%s——选了「%s」。" % [day, morning_event.get("name", ""), opts[i].get("label", "")])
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
					sold_by_item["mixed"] = int(sold_by_item.get("mixed", 0)) + n
					_line("老周：蛋肉肠 ×%d（批发）" % n, amt, "mixed")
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
	_serve_impl(kind)
	_sync_ui()

func _serve_impl(kind: String) -> void:
	if phase != Phase.SERVICE or not choice.is_empty() or queue.is_empty():
		return
	var it := _item(kind)
	if it.is_empty():
		return
	var c: Dictionary = queue[0]
	var serv: Dictionary = c["served"]
	var order: Dictionary = c["order"]
	if not order.has(kind):
		_flash("这一单里没有%s。" % _item_name(kind))
		return
	if int(serv[kind]) >= int(order[kind]):
		_flash("这一单里没有%s了。" % _item_name(kind))
		return
	var cost: Dictionary = it.get("cost", {})
	var need_egg := int(cost.get("egg", 0))
	var need_meat := int(cost.get("meat", 0))
	var short_egg := need_egg > 0 and stock_egg < need_egg
	var short_meat := need_meat > 0 and stock_meat < need_meat
	if short_egg or short_meat:
		stockouts += 1
		rep = maxf(0.0, rep - _b("out_of_stock_rep", 0.3))
		_sfx("leave")
		var what := "蛋和肉" if (short_egg and short_meat) else ("蛋" if short_egg else "肉")
		story_log.append("第%d天：%s要的%s做不出来（%s不够），走了。" % [day, c["name"], _item_name(kind), what])
		_line("%s：断货，走了" % c["name"], 0)
		queue.pop_front()
		_flash("%s不够，%s走了。" % [what, c["name"]])
		return
	stock_egg -= need_egg
	stock_meat -= need_meat
	serv[kind] = int(serv[kind]) + 1
	var price := int(prices.get(kind, 0))
	money += price
	income += price
	sold += 1
	sold_by_item[kind] = int(sold_by_item.get(kind, 0)) + 1
	_sfx("coin")
	_line("%s：%s ×1" % [c["name"], _item_name(kind)], price, kind)
	windows_lit = mini(int(balance.get("customers", 12)), windows_lit + 1)
	if not goal_done and sold >= target:
		goal_done = true
		_flash("今日目标达成。")
		_sfx("goal")
	var rolls_done := true
	for id in item_ids:
		if int(serv.get(id, 0)) < int(order.get(id, 0)):
			rolls_done = false
			break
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
	_settle_commitment()
	_sfx("settle")
	phase = Phase.SETTLE
	_sync_ui()

# ---- 每日承诺（三选一） ------------------------------------------------------------------

func _commitment() -> Dictionary:
	for c in content.get("daily_commitments", []):
		if String(c.get("id", "")) == daily_commitment_id:
			return c
	return {}

func _commit_reward_amount(key: String, fallback_fen: int) -> int:
	return _b_fen(key, float(fallback_fen) / 100.0)

func _commit_target(c: Dictionary) -> int:
	match String(c.get("target_source", "literal")):
		"day_target":
			return int(target)
		"balance_key":
			return _b_fen(String(c.get("target_key", "")), float(c.get("target_value", 0)) / 100.0)
		_:
			return int(c.get("target_value", 0))

func _commit_progress(c: Dictionary) -> Dictionary:
	var metric := String(c.get("metric", "sold"))
	var goal := _commit_target(c)
	var value := 0
	match metric:
		"gross":
			value = int(income) - int(cost)
		"stockouts":
			value = int(stockouts)
		_:
			value = int(sold)
	var done := value <= goal if metric == "stockouts" else value >= goal
	return {"metric": metric, "value": value, "goal": goal, "done": done}

func _commit_reward_text(c: Dictionary) -> String:
	var reward: Dictionary = c.get("reward", {})
	if reward.has("cash"):
		return "奖 %s" % _yuan(_commit_reward_amount("commit_volume_cash", int(reward["cash"])))
	if reward.has("rent_cut"):
		return "房租 −%s" % _yuan(_commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"])))
	if reward.has("rep"):
		return "口碑 +%.1f" % float(reward["rep"])
	return ""

func _commit_desc(c: Dictionary) -> String:
	var d := String(c.get("desc", ""))
	var reward: Dictionary = c.get("reward", {})
	d = d.replace("{target}", str(int(target)))
	d = d.replace("{margin}", "%.0f" % (float(_commit_target(c)) / 100.0))
	d = d.replace("{cash}", "%.0f" % (float(_commit_reward_amount("commit_volume_cash", int(reward.get("cash", 800)))) / 100.0))
	d = d.replace("{rent_cut}", "%.0f" % (float(_commit_reward_amount("commit_nostock_rent_cut", int(reward.get("rent_cut", 800)))) / 100.0))
	return d

func _commitment_ids() -> Array:
	var ids: Array = []
	for c in content.get("daily_commitments", []):
		ids.append(String(c.get("id", "")))
	return ids

func set_commitment(id: String) -> void:
	if not _commitment_ids().has(id):
		return
	daily_commitment_id = id
	prep_focus = 0
	_sync_ui()

func _cycle_commitment(dir: int) -> void:
	var ids := _commitment_ids()
	if ids.is_empty():
		return
	var i := ids.find(daily_commitment_id)
	if i < 0:
		i = 0
	daily_commitment_id = String(ids[(i + dir + ids.size()) % ids.size()])
	_sync_ui()

func _settle_commitment() -> void:
	var c := _commitment()
	if c.is_empty():
		return
	var prog := _commit_progress(c)
	daily_commitment_done = bool(prog["done"])
	var cname := String(c.get("name", ""))
	var reward: Dictionary = c.get("reward", {})
	if daily_commitment_done:
		if reward.has("cash"):
			var amt := _commit_reward_amount("commit_volume_cash", int(reward["cash"]))
			money += amt
			_line("今日承诺：%s 达成" % cname, amt)
			story_log.append("第%d天：今日承诺「%s」达成，奖了 %s。" % [day, cname, _yuan(amt)])
		elif reward.has("rent_cut"):
			var cut := _commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"]))
			rent_cut += cut
			_line("今日承诺：%s 达成" % cname, 0)
			story_log.append("第%d天：今天零断货，房租减了 %s。" % [day, _yuan(cut)])
		elif reward.has("rep"):
			rep = minf(5.0, rep + float(reward["rep"]))
			_line("今日承诺：%s 达成" % cname, 0)
			story_log.append("第%d天：今日承诺「%s」达成，街坊口碑涨了。" % [day, cname])
	else:
		_line("今日承诺：%s 未达成" % cname, 0)
		story_log.append("第%d天：今日承诺「%s」没达成。" % [day, cname])

func _after_settle() -> void:
	if day < int(balance.get("days", 3)):
		day += 1
		_prepare_day()
		phase = Phase.PREP
		_sync_ui()
		return
	var rent := maxi(0, _b_fen("rent", 105.0) - rent_cut)
	if money >= rent:
		money -= rent
		rent_paid = true
		story_log.append("第%d天：你凑够了房租 %s。" % [day, _yuan(rent)])
		_finish()
	else:
		story_log.append("第%d天：房租还差 %s。" % [day, _yuan(rent - money)])
		_protection(rent)
	_sync_ui()

func _protection(rent: int) -> void:
	if protection >= 2:
		_finish()
		return
	protection += 1
	_sfx("protect")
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
	_sync_ui()

func _finish() -> void:
	if rent_paid and memory_gift:
		ending = "belong"
	elif rent_paid:
		ending = "survive"
	else:
		ending = "fold"
	phase = Phase.ENDING
	_sync_ui()

func _line(text: String, amt: int, item := "") -> void:
	day_lines.append({"text": text, "amt": amt, "item": item})

func _flash(text: String) -> void:
	flash = text
	flash_t = 2.4
	if ui:
		ui.show_toast(text)

func _yuan(fen: int) -> String:
	return "¥%.2f" % (float(fen) / 100.0)

func _signed(fen: int) -> String:
	return ("+" if fen >= 0 else "−") + _yuan(absi(fen))

func _item_name(kind: String) -> String:
	var it := _item(kind)
	return String(it.get("name", kind))

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if get_window().size.x < get_window().size.y:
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
	var rows := _fields().size() + 1
	match k:
		KEY_UP, KEY_W:
			prep_focus = (prep_focus + rows - 1) % rows
		KEY_DOWN, KEY_S:
			prep_focus = (prep_focus + 1) % rows
		KEY_LEFT, KEY_A:
			if prep_focus == 0:
				_cycle_commitment(-1)
			else:
				_adjust_field(prep_focus - 1, -1)
		KEY_RIGHT, KEY_D:
			if prep_focus == 0:
				_cycle_commitment(1)
			else:
				_adjust_field(prep_focus - 1, 1)
		KEY_ENTER, KEY_SPACE:
			_open_shop()

func _service_key(k: int) -> void:
	var code := ""
	match k:
		KEY_1, KEY_KP_1:
			code = "1"
		KEY_2, KEY_KP_2:
			code = "2"
		KEY_3, KEY_KP_3:
			code = "3"
		KEY_4, KEY_KP_4:
			code = "4"
		KEY_5, KEY_KP_5:
			code = "5"
	if code != "":
		for it in items:
			if String(it.get("serve_key", "")) == code:
				_serve(String(it["id"]))
				return
		return
	if k == KEY_SPACE and not queue.is_empty():
		var c: Dictionary = queue[0]
		var serv: Dictionary = c["served"]
		var order: Dictionary = c["order"]
		for id in item_ids:
			if int(serv.get(id, 0)) < int(order.get(id, 0)):
				_serve(String(id))
				return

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
		Phase.SERVICE:
			_draw_street(false)
			_draw_customers()
		Phase.SETTLE:
			_draw_street(true)
		Phase.ENDING:
			_draw_street(true)
			_draw_ending()

func _draw_street(dim: bool) -> void:
	var vw := get_viewport_rect().size.x
	draw_rect(Rect2(0, 0, vw, 440), C_SKY)
	draw_rect(Rect2(0, 330, vw, 110), C_SKY_WARM)
	var blds := [[0, 184, 144], [144, 244, 112], [256, 144, 172], [428, 284, 124], [552, 208, 148], [700, 264, 116]]
	for b in blds:
		draw_rect(Rect2(b[0], 440 - b[1], b[2], b[1]), C_BLDG)
		draw_rect(Rect2(b[0], 440 - b[1], b[2], 6), Color("#2f3d50"))
	var wins := [[28, 304], [68, 304], [28, 356], [68, 356], [172, 264], [172, 316], [292, 244], [328, 244], [292, 300], [444, 224], [480, 224], [444, 284], [576, 264], [612, 264], [732, 236], [768, 236]]
	for i in range(wins.size()):
		var on := i < windows_lit
		draw_rect(Rect2(wins[i][0], wins[i][1], 16, 20), C_WIN_ON if on else C_WIN_OFF)
	draw_rect(Rect2(0, 440, vw, 280), C_ROAD)
	draw_rect(Rect2(0, 440, vw, 6), Color("#6a7684"))
	_draw_cart()
	_draw_windows_glow()
	if dim:
		draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.22))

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
		for id in item_ids:
			var need := int(order.get(id, 0)) - int(serv.get(id, 0))
			if need > 0:
				lines.append({"id": String(id), "n": need})
		var bh := 12 + lines.size() * 26
		draw_rect(Rect2(x - 66, 380, 132, bh), C_CREAM)
		draw_rect(Rect2(x - 66, 380, 132, bh), C_INK, false, 1.0)
		for li in range(lines.size()):
			var lid := String(lines[li]["id"])
			var tex = _icon(lid)
			if tex != null:
				draw_texture_rect(tex, Rect2(x - 52, 392 + li * 26, 16, 16), false)
				_text(Vector2(x - 30, 406 + li * 26), "%s×%d" % [_item_name(lid), int(lines[li]["n"])], 16, C_INK)
			else:
				_text(Vector2(x, 406 + li * 26), "%s×%d" % [_item_name(lid), int(lines[li]["n"])], 16, C_INK, HORIZONTAL_ALIGNMENT_CENTER)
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









func _settle_row(y: float, label: String, value: String, col: Color) -> float:
	_text(Vector2(80, y), label, 20, C_INK_SOFT)
	_text(Vector2(760, y), value, 20, col, HORIZONTAL_ALIGNMENT_RIGHT)
	return y + 32.0


func _draw_ending() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.70))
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
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.55))
	_text(Vector2(640, 240), "早点", 104, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 320), "早餐店 · 三天", 28, Color("#d6dfe9"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 420), "Enter 开始", 26, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 480), "↑↓ 选行 · ←→ 调整 · 空格 开门 · M 静音", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 520), "1 蛋肠 · 2 肉肠 · 3 蛋肉肠", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)

func _draw_name() -> void:
	_draw_street(false)
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.35))

