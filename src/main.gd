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
##   --advance=<秒>    以固定步长 1/60 秒推进营业（可多次累加），用于断言蒸笼/耐心等时序
##   --dump-state=<path>  把当前运行时状态写成 JSON 后退出（headless，不渲染、不产图）
##   --ui-rects        构建 UI 后把关键控件矩形并入 --dump-state 输出（布局断言用）
##   --ui-size=WxH     布局断言用的窗口逻辑尺寸（headless 下模拟小窗字体补偿）
##   --shot-cache=<dir>  截图缓存目录（默认 user://shot_cache；off 关闭）：
##                     同一「状态 + 存档/content/balance 哈希 + commit」只渲染一次，命中直接复用
##   --winsize=WxH     窗口尺寸
##   --level=<id>      直接开始某一关（1-1/1-2/1-3），走 v3 关卡模式
##   --render=hd2d|2d  渲染模式：hd2d（默认）Blender 3D 街景 + HD-2D 界面皮肤；2d 回退旧平面像素绘制
##   --legacy          忽略 content.json 的 chapters，回退旧版 3 天单局
##   --save=<path>     覆盖存档路径（默认 user://zaodian_save.json）
##   --demo-progress   截图/调试：伪造 1-1、1-2 已通关的进度（不写盘）
##   --state=level_select|level_end|level_fail  关卡选择页 / 关末结算证据
##   --state=level_carry|level_carry_select     继承生料：下一关第 1 天 PREP / 选关预览

enum Phase { TITLE, PREP, SERVICE, SETTLE, ENDING, LEVEL_SELECT, LEVEL_END }

## Phase 名称表：--dump-state 的 phase 字段（与 enum 顺序一一对应）。
const PHASE_NAMES := ["TITLE", "PREP", "SERVICE", "SETTLE", "ENDING", "LEVEL_SELECT", "LEVEL_END"]

## --advance 的固定步长（秒），与真实帧率解耦。
const ADVANCE_STEP := 1.0 / 60.0

const W := 1280.0
const H := 720.0

const C_SKY := Color("#7fa8c9")
const C_SKY_TOP := Color("#6e9bc0")
const C_SKY_MID := Color("#a8bfd0")
const C_SKY_WARM := Color("#f2c795")
const C_BLDG := Color("#33425a")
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

const NAMES := ["Frank", "Maya", "Danny", "Rosa", "Big Ed", "Sam", "Andre", "Mr. Lin", "Grace"]

var balance: Dictionary = {}
var font: SystemFont
var rng := RandomNumberGenerator.new()
var ui: GameUI
var stage: Stage3D = null      # HD-2D 3D 街景舞台；--render=2d 时为 null（回退旧 2D 绘制）
var render_mode := "hd2d"      # hd2d（默认，Blender 3D 街景）/ 2d（旧平面像素绘制）
var music: AudioStreamPlayer
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_streams: Dictionary = {}
var sfx_i := 0
var muted := false

var phase: int = Phase.TITLE
var shop_name := "Early Bird"

var day := 1
var money := 4500
var stock_egg := 8
var stock_meat := 6
var inherited_egg := 0       # 本关第 1 天继承的生料：上一关已付过钱，备货时不再扣款
var inherited_meat := 0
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
var protection := 0
var rent_paid := false
var ending := ""
var ending_title := ""
var ending_para := ""
var ending_identity := ""
var ending_readback: Array = []
var commit_log: Array = []
var run_income := 0
var run_cost := 0
var run_sold := 0
var flash := ""
var flash_t := 0.0
var windows_lit := 0
var floaters: Array = []
var t := 0.0

var morning_event: Dictionary = {}
var gap_mul := 1.0                 # 事件客流间隔乘数（rush_hour 0.75 = 来得更急）
var stockouts := 0
var rent_cut := 0
var zhou_paid := false
var student_met := false
var student_served_today := false
var chen_met := false              # 1-6 口头街坊小陈：被好好接待过
var chen_lost := false             # 1-6 口头街坊小陈：断货流失，之后不再来

# ---- 蒸笼（v2.2 M-E） --------------------------------------------------------------------
var steamer_cfg: Dictionary = {}
var steamer_slots: Array = []      # {state:"empty"|"steaming", item_id, t_left, t_total}
var packed: Dictionary = {}        # 打包区：item_id -> 份数（不限格数，跨日清零）
var stockout_reasons := {"no_stock": 0, "steamer_full": 0, "wrong_ready": 0, "late": 0}
var waste_units := 0
var waste_cost := 0
var arrived_count := 0
var served_count := 0
var total_wait := 0.0
var steamer_busy_time := 0.0
var steamer_time_total := 0.0
var steamer_tex: Dictionary = {}
var cust_tex: Dictionary = {}
var sprite_seq := 0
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

# ---- 街坊承诺与预报（v2 M-B1） ------------------------------------------------------------
var guest_defs: Array = []              # content.guests
var guest_commitment_defs: Array = []   # content.guest_commitments
var forecast_cfg: Dictionary = {}       # content.forecast
var accepted: Array = []                # [{id, guest_id, accepted_day, days_done, days_broken}]
var declined: Array = []
var reserved_egg := 0
var reserved_meat := 0
var reserve_confirmed := false          # 当天的"照常开门（违约）"是否已确认
var forecast_event_id := ""
var forecast_text := ""
var pending_event_id := ""              # 昨天收摊时抽定的今天事件
var commitments_done := 0               # 街坊承诺兑现的"承诺日"数
var commitments_broken := 0

# ---- 关卡框架（v3.0 M1） -------------------------------------------------------------------
var levels: Array = []                  # 按 index 排序的实际关卡配置
var level_by_id: Dictionary = {}
var level_order: Array[String] = []     # 章节内关卡 id 顺序
var chapter_id := ""
var chapter_title := ""
var chapter_planned_levels := 6
var carryover_cfg: Dictionary = {}
var level_id := ""                      # 非空即关卡模式
var level_cfg: Dictionary = {}
var level_errors: Array = []
var level_days_done := 0
var level_day_stockouts: Array = []
var level_day_events: Array = []
var level_day_rep: Array = []
var level_guest_served: Dictionary = {}
var level_daily_commit_done := 0
var level_result: Dictionary = {}
var level_bankrupt := false
var level_start_cash := 0
var level_start_rep := 0.0
var level_relations: Dictionary = {}
var campaign: Dictionary = {}
var level_records: Dictionary = {}
var unlocked_levels: Array = []
var current_level_id := ""
var save_path := "user://zaodian_save.json"
var save_enabled := true
var save_manager: SaveManager
var level_select_index := 0
var legacy_mode := false
var demo_progress := false
var level_arg := ""
var familiar_guests: Dictionary = {}     # gid -> true，本关首次光顾给熟客回馈
var familiar_bonus_used: Dictionary = {}
var familiar_tip_today := 0.0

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
const CONTENT_SCHEMA_VERSION := 2
const SHOT_SIZE := Vector2i(1280, 720)

var balance_path := DEFAULT_BALANCE_PATH
var content_path := DEFAULT_CONTENT_PATH
var run_seed := 1
var sim_speed := 1.0
var shot_path := ""
var shot_size := SHOT_SIZE
var shot_serve_fx := false
var shot_steamer_setup := false
var shot_stockout_demo := false
var winsize_given := false
var advance_secs := 0.0        # --advance 累加秒数：headless 验收用固定步长推进
var dump_state_path := ""      # --dump-state 输出路径：写 JSON 后退出
var ui_rects_flag := false     # --ui-rects：构建 UI 后把关键控件矩形并入 dump-state 输出
var ui_size_override := Vector2i.ZERO   # --ui-size=WxH：headless 断言用的窗口逻辑尺寸
var shot_cache_dir := "user://shot_cache"   # --shot 缓存目录；off = 关闭缓存
var shot_cache: Dictionary = {}             # --shot 的 key/指纹（构建一次）
var shot_state_key := ""                   # 归一化后的状态参数串（写进缓存元数据）

func _ready() -> void:
	_apply_min_window_size()
	var args := OS.get_cmdline_user_args()
	_apply_launch_args(args)
	if not _load_balance():
		get_tree().quit(1)
		return
	_load_content()
	if not level_errors.is_empty():
		push_error("[level] level config errors found, aborting startup (see above).")
		get_tree().quit(1)
		return
	_init_save_and_campaign()
	_load_item_icons()
	font = SystemFont.new()
	font.font_names = PackedStringArray(["PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC"])
	_start_music()
	_load_sfx()
	reset_run()
	_apply_state_args(args)
	if advance_secs > 0.0:
		_run_advance(advance_secs)
	if dump_state_path != "" and not ui_rects_flag:
		var dumped := _dump_state(dump_state_path)
		if shot_path == "":
			get_tree().quit(0 if dumped else 1)
			return
	if shot_path != "":
		_build_shot_cache(args)
		if _shot_cache_load(shot_path, String(shot_cache.get("key", ""))):
			print("[shot] reuse %s (state=%s)" % [shot_path, shot_state_key])
			get_tree().quit(0)
			return
	if shot_path != "":
		_force_shot_window()
	ui = GameUI.new()
	if ui_size_override.x > 0 and ui_size_override.y > 0:
		ui.size_override = Vector2(ui_size_override)
	add_child(ui)
	ui.build(self)
	ui.refresh()
	if ui_rects_flag:
		_dump_ui_state(dump_state_path if dump_state_path != "" else "user://ui_rects.json")
		return
	_init_stage()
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
		elif a.begins_with("--advance="):
			advance_secs += maxf(0.0, float(a.substr(10).strip_edges()))
		elif a.begins_with("--dump-state="):
			dump_state_path = a.substr(13).strip_edges()
		elif a == "--ui-rects":
			ui_rects_flag = true
		elif a.begins_with("--ui-size="):
			var wh3 := a.substr(10).split("x")
			if wh3.size() == 2:
				ui_size_override = Vector2i(int(wh3[0]), int(wh3[1]))
		elif a.begins_with("--shot-cache="):
			shot_cache_dir = a.substr(13).strip_edges()
		elif a.begins_with("--shot-size="):
			var wh2 := a.substr(12).split("x")
			if wh2.size() == 2:
				shot_size = Vector2i(int(wh2[0]), int(wh2[1]))
		elif a.begins_with("--content="):
			content_path = a.substr(10).strip_edges()
		elif a.begins_with("--save="):
			save_path = a.substr(7).strip_edges()
		elif a.begins_with("--level="):
			level_arg = a.substr(8).strip_edges()
		elif a == "--legacy":
			legacy_mode = true
		elif a == "--demo-progress":
			demo_progress = true
		elif a.begins_with("--render="):
			render_mode = a.substr(9).strip_edges()
	if save_path == "":
		save_path = "user://zaodian_save.json"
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
		push_error("[balance] cannot read file: %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("[balance] not a JSON object: %s" % path)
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
			push_error("[balance] --balance file not found: %s" % path)
			return false
		var ov := _read_json_dict(path)
		if ov.is_empty():
			return false
		var missing: Array = []
		for k in ov:
			if not base.has(k):
				push_warning("[balance] unknown key %s (not in defaults, typo?)" % k)
			merged[k] = ov[k]
		for k in base:
			if not ov.has(k):
				missing.append(k)
		if not missing.is_empty():
			push_warning("[balance] override file missing %d keys, using defaults: %s" % [missing.size(), ",".join(missing)])
		balance = merged
		var keys := merged.keys()
		keys.sort()
		print("[balance] %s · %d overrides · %d active: %s" % [path, ov.size(), merged.size(), ",".join(keys)])
	else:
		balance = merged
		print("[balance] %s · %d keys active" % [DEFAULT_BALANCE_PATH, merged.size()])
	print("[launch] seed=%d speed=%.2f%s" % [run_seed, sim_speed, (" shot=%s" % shot_path) if shot_path != "" else ""])
	return true

# ---- 内容表（content.json） --------------------------------------------------------------

func _load_content() -> void:
	var defaults := _default_content()
	var chosen := defaults
	var path := _resolve_asset_path(content_path)
	if not FileAccess.file_exists(path):
		push_warning("[content] %s not found, using built-in default content" % path)
	else:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		var sv := int(parsed.get("schema_version", 0)) if parsed is Dictionary else 0
		if parsed is Dictionary and (sv == 1 or sv == CONTENT_SCHEMA_VERSION):
			chosen = _merge_content(defaults, parsed)
			print("[content] %s · schema %d · items %d · events %d · daily vows %d · levels %d" % [
				path, sv, chosen["items"].size(), chosen["events"].size(),
				chosen["daily_commitments"].size(), _chapter_level_count(chosen)])
		else:
			push_warning("[content] parse failed or unsupported schema_version, using built-in default content")
	_apply_content(chosen)

func _merge_content(defaults: Dictionary, parsed: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate(true)
	for key in ["items", "events", "daily_commitments", "guests", "guest_commitments", "chapters"]:
		if parsed.has(key) and parsed[key] is Array and not (parsed[key] as Array).is_empty():
			out[key] = parsed[key]
	for key in ["event_pools", "forecast", "steamer", "carryover"]:
		if parsed.has(key) and parsed[key] is Dictionary:
			out[key] = parsed[key]
	return out


func _chapter_level_count(c: Dictionary) -> int:
	var chapters = c.get("chapters", [])
	if not (chapters is Array) or (chapters as Array).is_empty():
		return 0
	var lv = chapters[0].get("levels", []) if chapters[0] is Dictionary else []
	return lv.size() if lv is Array else 0

func _valid_item(it) -> bool:
	if not (it is Dictionary):
		return false
	for key in ["id", "name", "cost", "price_key", "price_min", "price_max", "price_step", "serve_key", "ui_order"]:
		if not it.has(key):
			push_warning("[content] item missing field %s: %s" % [key, it.get("id", "?")])
			return false
	return it["cost"] is Dictionary

func _apply_content(c: Dictionary) -> void:
	content = c
	var list: Array = []
	for it in c.get("items", []):
		if _valid_item(it):
			list.append(it)
	if list.is_empty():
		push_warning("[content] no usable items, falling back to 3 built-in items")
		list = _default_content()["items"]
	list.sort_custom(func(a, b): return int(a.get("ui_order", 0)) < int(b.get("ui_order", 0)))
	items = list
	item_by_id = {}
	item_ids = []
	for it in items:
		var id := String(it["id"])
		if item_by_id.has(id):
			push_warning("[content] duplicate item id: %s" % id)
			continue
		item_by_id[id] = it
		item_ids.append(id)
	# level_only 街坊（M2 的小陈等）只在关卡 enabled_guests 里出现，旧单局不受影响。
	guest_defs = []
	for g in (c.get("guests", []) if c.get("guests", []) is Array else []):
		if g is Dictionary and not bool(g.get("level_only", false)):
			guest_defs.append(g)
	# JSON 边界：Godot 把数字读成 float，`[2.0].has(2)` 为 false；
	# 出现日在这里统一转成 int，街坊才会按 appear.days 出现在队伍里。
	for g in (c.get("guests", []) if c.get("guests", []) is Array else []):
		if not (g is Dictionary):
			continue
		var appear = g.get("appear", {})
		if not (appear is Dictionary) or not (appear.get("days", []) is Array):
			continue
		var days_i: Array = []
		for v in appear["days"]:
			days_i.append(int(v))
		appear["days"] = days_i
	guest_commitment_defs = c.get("guest_commitments", []) if c.get("guest_commitments", []) is Array else []
	forecast_cfg = c.get("forecast", {}) if c.get("forecast", {}) is Dictionary else {}
	steamer_cfg = c.get("steamer", {}) if c.get("steamer", {}) is Dictionary else {}
	carryover_cfg = c.get("carryover", {}) if c.get("carryover", {}) is Dictionary else {}
	_apply_chapters(c.get("chapters", []) if c.get("chapters", []) is Array else [])


## 解析 chapters（M1 只支持第一章）；逐关校验目标类型，未知类型在启动时即报错。
func _apply_chapters(chapters: Array) -> void:
	levels = []
	level_by_id = {}
	level_order = []
	level_errors = []
	chapter_id = ""
	chapter_title = ""
	chapter_planned_levels = 6
	if legacy_mode or chapters.is_empty():
		return
	var ch = chapters[0]
	if not (ch is Dictionary):
		level_errors.append("[level] chapters[0] is not an object")
		return
	chapter_id = String(ch.get("id", ""))
	chapter_title = String(ch.get("title", ""))
	chapter_planned_levels = maxi(1, int(ch.get("planned_levels", 6)))
	for lv in ch.get("levels", []):
		if not (lv is Dictionary):
			level_errors.append("[level] %s.levels contains a non-object entry" % chapter_id)
			continue
		var lid := String(lv.get("id", ""))
		if lid == "" or level_by_id.has(lid):
			level_errors.append("[level] level id empty or duplicated: %s" % lid)
			continue
		for err in LevelGoals.validate_level(lv):
			level_errors.append(err)
		levels.append(lv)
		level_by_id[lid] = lv
		level_order.append(lid)
	levels.sort_custom(func(a, b): return int(a.get("index", 0)) < int(b.get("index", 0)))
	level_order.sort_custom(func(a, b): return int(level_by_id[a].get("index", 0)) < int(level_by_id[b].get("index", 0)))
	if not level_errors.is_empty():
		for e in level_errors:
			push_error("[level] %s" % e)

func _load_tex(path: String):
	if ResourceLoader.exists(path):
		return load(path)
	push_warning("[tex] missing %s" % path)
	return null

func _load_item_icons() -> void:
	item_icons = {}
	cust_tex = {}
	for sid in ["a", "b", "c", "d", "e", "f"]:
		cust_tex[sid] = _load_tex("res://assets/ui/cust.%s.png" % sid)
	steamer_tex = {
		"frame": _load_tex("res://assets/art/steamer/steamer.frame.png"),
		"empty": _load_tex("res://assets/art/steamer/steamer.slot.empty.png"),
		"steaming": _load_tex("res://assets/art/steamer/steamer.slot.steaming.png"),
		"ui": _load_tex("res://assets/art/steamer/ui.steamer.png"),
	}
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for it in items:
		var icon := String(it.get("icon", ""))
		if icon == "":
			continue
		var path := "res://assets/art/items/item.%s.png" % icon
		if ResourceLoader.exists(path):
			item_icons[String(it["id"])] = load(path)
		else:
			push_warning("[content] missing icon: %s" % path)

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
	var orderable := _orderable_items()
	for it in items:
		var id := String(it["id"])
		if not orderable.has(id):
			continue
		# 关卡模式严格按 unlocked_items 过滤，忽略全局 available_from_day；
		# 旧单局 --legacy 仍按 available_from_day 生效。
		if level_cfg.is_empty() and day < int(it.get("available_from_day", 1)):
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
		["rain", "Rain", "Fewer people · costs up", 0.7, 1.2, 0, 0],
		["rival", "New Cart Next Door", "Some customers get poached", 0.75, 1.0, 0, 0],
		["friends", "Regulars Bring Friends", "Busier today", 1.3, 1.0, 0, 0],
		["exam", "Finals Week", "BEC bagels sell best", 1.0, 1.0, 0, 0],
		["cold", "Cold Snap", "Egg bagels fly, bacon slows", 1.1, 1.0, 0, 0],
		["supply", "Supply Shortage", "Costs up", 1.0, 1.4, 0, 0],
		["inspection", "Health Inspection", "Fined a fee", 1.0, 1.0, 500, 0],
		["clear", "Clear", "An ordinary day", 1.0, 1.0, 0, 0],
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
			{"id": "egg", "name": "Egg Bagel", "short": "Egg Bagel", "icon": "egg_roll", "cost": {"egg": 1, "meat": 0}, "price_key": "egg_price", "price_default": 500, "price_min": 100, "price_max": 1000, "price_step": 50, "serve_key": "1", "available_from_day": 1, "menu_weight": 0.4, "ui_order": 0},
			{"id": "meat", "name": "Bacon Bagel", "short": "Bacon Bagel", "icon": "meat_roll", "cost": {"egg": 0, "meat": 1}, "price_key": "meat_price", "price_default": 500, "price_min": 100, "price_max": 1400, "price_step": 50, "serve_key": "2", "available_from_day": 1, "menu_weight": 0.35, "ui_order": 1},
			{"id": "mixed", "name": "BEC Bagel", "short": "BEC", "icon": "mixed_roll", "cost": {"egg": 1, "meat": 1}, "price_key": "mixed_price", "price_default": 600, "price_min": 300, "price_max": 1600, "price_step": 50, "serve_key": "3", "available_from_day": 1, "menu_weight": 0.25, "ui_order": 2},
		],
		"events": events,
		"event_pools": {"1": ["friends", "exam", "cold", "rival", "clear"], "2": ["rain"], "3": ["rival", "supply", "inspection", "friends", "cold", "exam"]},
		"daily_commitments": [
			{"id": "volume", "name": "Volume", "desc": "Sell {target} items", "metric": "sold", "target_source": "day_target", "target_key": "", "target_value": 0, "reward": {"cash": 800}, "hint": "Low prices, stock up — more customers come"},
			{"id": "margin", "name": "Margin", "desc": "Today's gross ≥ ${margin}", "metric": "gross", "target_source": "balance_key", "target_key": "commit_margin_target", "target_value": 2500, "reward": {"rep": 0.3}, "hint": "High prices, stock light — profit on every sale"},
			{"id": "nostock", "name": "No Stockouts", "desc": "No stockouts all day", "metric": "stockouts", "target_source": "literal", "target_key": "", "target_value": 0, "reward": {"rent_cut": 1200}, "hint": "Stock heavy — leftovers beat a sellout"},
		],
		"guests": [
			{"id": "wang", "name": "Mrs. Alvarez", "appear": {"days": [1, 2, 3], "arrival_index": 2}, "order": {"egg": 1}, "commitment_id": "wang_keep_egg"},
			{"id": "student", "name": "Zoe", "appear": {"days": [1, 2], "arrival_index": 4}, "order": {"egg": 1}, "commitment_id": "student_exam_discount"},
			{"id": "li", "name": "Leo", "appear": {"days": [2], "arrival_index": 5}, "order": {"meat": 2}, "commitment_id": "li_credit"},
			{"id": "zhou", "name": "Big Mike", "appear": {"days": [2], "arrival_index": 6}, "order": {"mixed": 1}, "commitment_id": "zhou_wholesale"},
		],
		"guest_commitments": [
			{
				"id": "wang_keep_egg", "guest_id": "wang", "offer_day": 2,
				"body": "Hold a bagel for her grandson",
				"options": [
					{"id": "accept", "label": "Yes — hold 1 egg bagel daily", "reserve": {"egg": 1}, "duration": "daily"},
					{"id": "decline", "label": "Decline, sell as usual"},
				],
				"reward": {"rep": 0.1, "flag": "wang_promise_done", "extra_customers_day": 3, "extra_customers": 2},
				"breach": {"rep": -0.3, "flag": "wang_broken"},
				"settle_text_fulfill": "Mrs. Alvarez's grandson got the egg bagel you saved.",
				"settle_text_breach": "Mrs. Alvarez waited for an egg bagel that never came.",
			},
			{
				"id": "zhou_wholesale", "guest_id": "zhou", "offer_day": 2,
				"body": "Crew: 5 BEC bagels a day, $1 off",
				"options": [
					{"id": "accept", "label": "Yes — hold 5 daily", "reserve": {"egg": 5, "meat": 5}, "duration": "daily"},
					{"id": "decline", "label": "Pass"},
				],
				"reward": {"rep": 0.1, "flag": "zhou_promise_done", "extra_customers_day": 3, "extra_customers": 2},
				"breach": {"rep": -0.2, "flag": "zhou_broken"},
				"settle_text_fulfill": "Big Mike took all 5 BEC bagels.",
				"settle_text_breach": "Big Mike only got {n}/5 — he was not happy.",
			},
			{
				"id": "student_exam_discount", "guest_id": "student", "offer_day": 2,
				"body": "Finals week: $1 off egg bagels",
				"options": [
					{"id": "accept", "label": "Yes — egg bagel −$1 on Day 2", "reserve": {}, "duration": "daily", "discount": {"item": "egg", "amount": 100, "day": 2}},
					{"id": "decline", "label": "No discount"},
				],
				"reward": {"flag": "student_promise_done", "extra_customers_day": 3, "extra_customers": 2},
				"breach": {"flag": "student_broken"},
				"settle_text_fulfill": "Zoe brought two classmates along.",
				"settle_text_breach": "",
			},
			{
				"id": "li_credit", "guest_id": "li", "offer_day": 2,
				"body": "Borrow $6, pay back $8",
				"options": [
					{"id": "accept", "label": "Spot him the $6", "reserve": {}, "duration": "daily", "loan": {"amount": 600, "repay": 800, "repay_day": 3}},
					{"id": "decline", "label": "Send him to the repair shop next door"},
				],
				"reward": {"flag": "li_promise_done"},
				"breach": {"flag": "li_broken"},
				"settle_text_fulfill": "Leo paid back what he owed.",
				"settle_text_breach": "",
			},
		],
		"forecast": {
			"accuracy": 0.7,
			"pool": ["rain", "cold", "clear"],
			"texts": {
				"rain": ["Rain is likely tomorrow — or at least gray skies.", "The forecast at closing said rain tomorrow."],
				"cold": ["A cold snap tomorrow — stock more egg bagels.", "It may turn cold tomorrow."],
				"clear": ["Tomorrow looks sunny.", "Tomorrow should be a nice day."],
			},
		},
		"steamer": {"slots": 3, "base_time": 4.0, "time_by_item": {"egg": 3.0, "meat": 3.0, "mixed": 4.0, "double_egg": 5.0, "double_meat": 5.0}, "ready_occupies_slot": false, "packaging_unlimited": true, "serve_mode": "first_fulfillable", "auto_serve": true, "waste_counts_leftover": true, "allow_cancel": false},
		"endings": [
			{"id": "kept_by_street", "priority": 50, "title": "Saved by the Street", "conditions": {"rent_paid": false, "commitments_done_min": 2}, "para": "'{shop}' came up short on rent — but Mrs. Alvarez, Big Mike and the others chipped in. The street didn't let you go.", "identity": "Soft Heart"},
			{"id": "keep_promise", "priority": 40, "title": "The Corner's Word", "conditions": {"rent_paid": true, "commitments_done_min": 2}, "para": "'{shop}' made the rent and kept every small promise to the neighborhood. This street knows your name now.", "identity": "Craftsperson"},
			{"id": "shrewd", "priority": 30, "title": "Sharp Operator", "conditions": {"rent_paid": true, "commitments_broken_min": 2}, "para": "'{shop}' made money and paid the rent. But most of the promises you made slipped by.", "identity": "Business Mind"},
			{"id": "survive", "priority": 20, "title": "Holding On", "conditions": {"rent_paid": true}, "para": "'{shop}' made it through. The rent is paid, but the street doesn't really know you yet.", "identity": "Ordinary Joe"},
			{"id": "fold", "priority": 0, "title": "Closed Up", "conditions": {}, "para": "You packed up {shop}. Without the rent, the street never had time to remember you.", "identity": "Ordinary Joe"},
		],
	}

func _apply_state_args(args: PackedStringArray) -> void:
	if level_arg != "":
		start_level(level_arg)
	for a in args:
		if a.begins_with("--winsize="):
			var wh := a.substr(10).split("x")
			if wh.size() == 2:
				winsize_given = true
				get_window().mode = Window.MODE_WINDOWED
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a == "--state=prep" or a == "--state=name":
			phase = Phase.PREP
		elif a == "--state=commit":
			phase = Phase.PREP
			daily_commitment_id = "margin"
		elif a == "--state=service":
			phase = Phase.PREP
			_open_shop()
		elif a == "--state=serve_fx":
			phase = Phase.PREP
			_open_shop()
			shot_serve_fx = true
		elif a == "--state=steamer":
			phase = Phase.PREP
			_open_shop()
			shot_steamer_setup = true
		elif a == "--state=steamer_stockout":
			# 蒸笼 + 断货原因行的版面证据。
			phase = Phase.PREP
			_open_shop()
			shot_steamer_setup = true
			shot_stockout_demo = true
		elif a == "--state=steamer_full_demo":
			# headless 断言：三格蒸笼全满，_free_slot() < 0。
			phase = Phase.PREP
			_open_shop()
			_start_steam("egg")
			_start_steam("meat")
			_start_steam("mixed")
		elif a == "--state=packing_demo":
			# headless 断言：蛋 3 秒蒸好进打包区，蛋肉仍在蒸（配 --advance=3.2）。
			phase = Phase.PREP
			_open_shop()
			arrivals = [{"kind": "generic"}]
			queue = []
			spawn_t = 999.0
			_start_steam("egg")
			_start_steam("mixed")
		elif a == "--state=breach_demo":
			# headless 断言：留下承诺预留后原料见底，收摊应判违约。
			day = 2
			_prepare_day()
			phase = Phase.PREP
			money = 6000
			accept_commitment("wang_keep_egg")
			accept_commitment("zhou_wholesale")
			stock_egg = 12
			stock_meat = 10
			_refresh_reserves()
			_do_open_shop()
			stock_egg = 0
			stock_meat = 0
		elif a == "--state=settle_steamer":
			# AC-S13 证据：收摊时打包区未售计入 waste_units/waste_cost。
			phase = Phase.PREP
			_open_shop()
			packed["egg"] = 1
			packed["mixed"] = 1
			packed["double_egg"] = 1
			stock_egg -= 4
			stock_meat -= 1
			_end_service()
		elif a == "--state=settle":
			phase = Phase.PREP
			_open_shop()
			phase = Phase.SETTLE
		elif a == "--state=level_select":
			open_level_select()
		elif a == "--state=level_end":
			if level_cfg.is_empty():
				start_level(current_level_id if current_level_id != "" else level_order[0])
			_debug_level_end("cleared")
		elif a == "--state=level_fail":
			if level_cfg.is_empty():
				start_level(current_level_id if current_level_id != "" else level_order[0])
			_debug_level_end("failed")
		elif a == "--state=level_carry":
			# 证据：从上一关继承 7 蛋 / 3 肉，停在下一关第 1 天 PREP。
			campaign["last_end_cash"] = 6000
			campaign["rep"] = 3.0
			campaign["carry_stock_egg"] = 7
			campaign["carry_stock_meat"] = 3
			level_records = {}
			var carry_lid: String = level_order[1] if level_order.size() > 1 else level_order[0]
			start_level(carry_lid)
		elif a == "--state=prep_day2":
			# 证据：直接摆到某关第 2 天备货（不模拟第 1 天），用于早高峰/小陈面板。
			if level_cfg.is_empty():
				start_level(level_order[0])
			day = 2
			var pool2 := _event_pool(2)
			pending_event_id = String(pool2[0]) if not pool2.is_empty() else "clear"
			_prepare_day()
			money = maxi(int(money), 8000)
			stock_egg = 10
			stock_meat = 10
			_refresh_reserves()
			_generate_forecast()
			phase = Phase.PREP
		elif a == "--state=chen_demo":
			# 证据：1-6 第 2 天，小陈以口头街坊身份进队（不占正式承诺名额）。
			if level_cfg.is_empty():
				start_level("1-6")
			day = 2
			_prepare_day()
			phase = Phase.PREP
			money = 12000
			stock_egg = 10
			stock_meat = 10
			_refresh_reserves()
			_do_open_shop()
		elif a == "--state=level_carry_select":
			# 证据：选关预览显示上一关带来的继承备货。
			campaign["last_end_cash"] = 6000
			campaign["rep"] = 3.0
			campaign["carry_stock_egg"] = 7
			campaign["carry_stock_meat"] = 3
			open_level_select()
		elif a == "--state=ending" or a == "--state=ending_good":
			_debug_ending("keep_promise")
		elif a.begins_with("--state=ending_"):
			var eid := a.substr(15)
			if eid == "kept":
				eid = "kept_by_street"
			elif eid == "keep":
				eid = "keep_promise"
			_debug_ending(eid)
		elif a == "--state=choice":
			day = 2
			_prepare_day()
			phase = Phase.PREP
		elif a == "--state=zhou":
			day = 2
			_prepare_day()
			phase = Phase.PREP
			money = 6000
			accept_commitment("wang_keep_egg")
			accept_commitment("zhou_wholesale")
			stock_egg = 12
			stock_meat = 10
			_refresh_reserves()
		elif a == "--state=service_reserved":
			day = 2
			_prepare_day()
			phase = Phase.PREP
			money = 6000
			accept_commitment("wang_keep_egg")
			accept_commitment("zhou_wholesale")
			stock_egg = 12
			stock_meat = 10
			_refresh_reserves()
			_do_open_shop()
		elif a == "--state=settle_guest":
			day = 2
			_prepare_day()
			phase = Phase.PREP
			money = 6000
			accept_commitment("wang_keep_egg")
			accept_commitment("zhou_wholesale")
			stock_egg = 12
			stock_meat = 10
			_refresh_reserves()
			_do_open_shop()
			_end_service()
		elif a == "--state=forecast":
			# 跑完第 1 天收摊生成第 2 天预报，再摆到第 2 天备货
			phase = Phase.PREP
			_open_shop()
			_end_service()
			_after_settle()
			phase = Phase.PREP

## 调试用：构造一个能落到指定结局的现场，走真实 _finish 判定。
func _debug_ending(id: String) -> void:
	var scenarios := {
		"kept_by_street": [2, 1],
		"keep_promise": [3, 0],
		"shrewd": [0, 2],
		"survive": [1, 0],
		"fold": [0, 0],
	}
	var sc: Array = scenarios.get(id, [0, 0])
	day = 3
	rent_paid = id == "keep_promise" or id == "shrewd" or id == "survive"
	commitments_done = int(sc[0])
	commitments_broken = int(sc[1])
	accepted = []
	commit_log = []
	rep = 3.2
	run_income = 39000
	run_cost = 21000
	run_sold = 31
	money = 12000 if rent_paid else 4000
	if int(sc[0]) + int(sc[1]) > 0:
		accepted.append({"id": "wang_keep_egg", "guest_id": "wang", "accepted_day": 2, "days_done": int(sc[0]), "days_broken": int(sc[1])})
		commit_log.append({"day": 2, "kind": "accept", "guest": "Mrs. Alvarez", "label": "Yes — hold 1 egg bagel daily"})
		if int(sc[0]) > 0:
			commit_log.append({"day": 3, "kind": "fulfill", "guest": "Mrs. Alvarez", "text": "Mrs. Alvarez's grandson got the egg bagel you saved."})
		else:
			commit_log.append({"day": 3, "kind": "breach", "guest": "Mrs. Alvarez", "text": "Mrs. Alvarez waited for an egg bagel that never came."})
	if id == "shrewd":
		accepted.append({"id": "zhou_wholesale", "guest_id": "zhou", "accepted_day": 2, "days_done": 0, "days_broken": 2})
		commit_log.append({"day": 2, "kind": "accept", "guest": "Big Mike", "label": "Yes — hold 5 daily"})
		commit_log.append({"day": 3, "kind": "breach", "guest": "Big Mike", "text": "Big Mike only got 2/5 — he was not happy."})
	_finish()

## 调试/截图：把一关摆成通关或失败的现场，走真实 _finish_level 判定。
func _debug_level_end(outcome: String) -> void:
	if level_cfg.is_empty():
		return
	day = days_total()
	protection = 0
	rent_cut = 0
	daily_commitment_done = false
	level_days_done = days_total()
	level_day_stockouts = []
	level_day_events = []
	level_day_rep = []
	accepted = []
	commit_log = []
	level_bankrupt = false
	chen_met = false
	chen_lost = false
	for d in range(days_total()):
		var pool := _event_pool(d + 1)
		level_day_events.append(String(pool[0]))
	if outcome == "failed":
		money = 800
		rep = 2.4
		run_sold = 6
		run_income = 4200
		run_cost = 3800
		level_day_stockouts = [4, 6, 3]
		level_day_rep = [2.6, 2.5, 2.4]
		level_daily_commit_done = 0
		if level_id == "1-6":
			chen_lost = true
	else:
		# 余钱要够交本关房租，并留出第 2 印的余额门槛。
		money = maxi(9000, rent_total() + 4000)
		rep = 3.5
		run_sold = 40
		run_income = 62000
		run_cost = 25000
		level_day_stockouts = [0, 0, 1]
		level_day_rep = [3.0, 3.2, 3.5]
		level_daily_commit_done = 2
		commitments_done = 2
		commitments_broken = 0
		if level_id == "1-2":
			accepted = [{"id": "wang_keep_egg", "guest_id": "wang", "accepted_day": 2,
				"days_done": 2, "days_broken": 0}]
		elif level_id == "1-3":
			accepted = [
				{"id": "wang_keep_egg", "guest_id": "wang", "accepted_day": 2,
					"days_done": 2, "days_broken": 0},
				{"id": "student_exam_discount", "guest_id": "student", "accepted_day": 2,
					"days_done": 1, "days_broken": 0},
			]
		elif level_id in ["1-4", "1-5", "1-6"]:
			accepted = [
				{"id": "wang_keep_egg", "guest_id": "wang", "accepted_day": 2,
					"days_done": 2, "days_broken": 0},
				{"id": "zhou_wholesale", "guest_id": "zhou", "accepted_day": 2,
					"days_done": 2, "days_broken": 0},
			]
			commit_log = [
				{"day": 2, "kind": "accept", "guest": "Mrs. Alvarez", "label": "Yes — hold 1 egg bagel daily"},
				{"day": 2, "kind": "accept", "guest": "Big Mike", "label": "Yes — hold 5 daily"},
				{"day": 3, "kind": "fulfill", "guest": "Mrs. Alvarez", "text": "Mrs. Alvarez's grandson got the egg bagel you saved."},
				{"day": 3, "kind": "fulfill", "guest": "Big Mike", "text": "Big Mike took all 5 BEC bagels."},
			]
			if level_id == "1-5":
				# 早高峰失客 1 人，仍 <= 3；毛利 370 够 165 门槛。
				level_day_stockouts = [0, 1, 0]
			if level_id == "1-6":
				chen_met = true
	_finish_level()


# ---- 截图缓存：同一状态只渲染一次 --------------------------------------------------------

## 缓存 key = 状态参数 + commit（含未提交改动指纹）+ 存档/content/balance 文件哈希 + 尺寸。
## 只影响 --shot；命中时直接拷贝缓存 PNG，不建窗口、不渲染。
func _build_shot_cache(args: PackedStringArray) -> void:
	var parts: Array = []
	for a in args:
		var sa := String(a)
		if sa.begins_with("--shot=") or sa.begins_with("--shot-cache=") \
				or sa.begins_with("--save=") or sa.begins_with("--dump-state="):
			continue
		parts.append(sa)
	parts.sort()
	shot_state_key = " ".join(parts)
	var commit := _git_commit_tag()
	var bsha := _file_sha(balance_path)
	var csha := _file_sha(content_path)
	var ssha := _file_sha(save_path)
	var asha := _file_sha256("res://assets/3d/street.glb") + _file_sha256("res://assets/3d/chars.glb")
	var fingerprint := "%s|%s|%s|%s|%s|%s|%dx%d" % [
		shot_state_key, commit, bsha, csha, ssha, asha, shot_size.x, shot_size.y]
	shot_cache = {
		"key": fingerprint.sha256_text(),
		"fingerprint": fingerprint,
		"state": shot_state_key,
		"commit": commit,
		"balance_sha256": bsha,
		"content_sha256": csha,
		"save_sha256": ssha,
		"size": "%dx%d" % [shot_size.x, shot_size.y],
	}


func _shot_cache_enabled() -> bool:
	var d := shot_cache_dir.strip_edges()
	return d != "" and d != "off"


func _shot_cache_dir_path() -> String:
	return _resolve_asset_path(shot_cache_dir)


## commit + 已跟踪改动的指纹；改动没提交时也换 key，避免复用改代码前的旧图。
func _git_commit_tag() -> String:
	var root := ProjectSettings.globalize_path("res://")
	var out: Array = []
	if OS.execute("git", ["-C", root, "rev-parse", "HEAD"], out, true) != 0 or out.is_empty():
		return "unknown"
	var commit := String(out[0]).strip_edges()
	var diff: Array = []
	if OS.execute("git", ["-C", root, "diff", "HEAD", "--binary"], diff, true) == 0:
		var text := "\n".join(diff)
		if text.strip_edges() != "":
			commit += "-dirty." + text.sha256_text().substr(0, 12)
	return commit


func _file_sha(path: String) -> String:
	var p := _resolve_asset_path(path)
	if not FileAccess.file_exists(p):
		return "missing"
	return FileAccess.get_file_as_string(p).sha256_text()


## 二进制文件（.glb）的 SHA-256：截图缓存指纹用，3D 资产变了旧图就作废。
func _file_sha256(path: String) -> String:
	var p := _resolve_asset_path(path)
	if not FileAccess.file_exists(p):
		return "missing"
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(p))
	return ctx.finish().hex_encode()


## 命中：把缓存 PNG 拷到目标路径并返回 true；未命中或不可用返回 false。
func _shot_cache_load(shot: String, key: String) -> bool:
	if not _shot_cache_enabled() or key == "":
		return false
	var src := _shot_cache_dir_path().path_join(key + ".png")
	if not FileAccess.file_exists(src):
		return false
	var bytes := FileAccess.get_file_as_bytes(src)
	if bytes.size() == 0:
		push_warning("[shot] cache empty, re-rendering: %s" % src)
		return false
	var out_dir := shot.get_base_dir()
	if out_dir != "" and out_dir != ".":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var f := FileAccess.open(shot, FileAccess.WRITE)
	if f == null:
		push_warning("[shot] cannot write cached copy %s (error %d)" % [shot, FileAccess.get_open_error()])
		return false
	f.store_buffer(bytes)
	f.close()
	return true


func _shot_cache_store(shot: String, key: String) -> void:
	if not _shot_cache_enabled() or key == "":
		return
	if not FileAccess.file_exists(shot):
		return
	var bytes := FileAccess.get_file_as_bytes(shot)
	if bytes.size() == 0:
		push_warning("[shot] cache failed: %s is empty" % shot)
		return
	var dir := _shot_cache_dir_path()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var dst := dir.path_join(key + ".png")
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		push_warning("[shot] cannot write cache %s (error %d)" % [dst, FileAccess.get_open_error()])
		return
	f.store_buffer(bytes)
	f.close()
	var meta: Dictionary = shot_cache.duplicate(true)
	meta["shot_source"] = shot
	meta["godot"] = String(Engine.get_version_info().get("string", ""))
	meta["time"] = Time.get_datetime_string_from_system(false, true)
	var mf := FileAccess.open(dir.path_join(key + ".json"), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(meta, "\t", true) + "\n")
		mf.close()
	print("[shot] cached %s (key=%s)" % [dst, key.substr(0, 12)])


# ---- 自动化验收：--advance / --dump-state ------------------------------------------------

## 固定步长推进（1/60 秒），不依赖真实帧率；多个 --advance 累加。
func _run_advance(total: float) -> void:
	var left := maxf(0.0, total)
	while left > 0.000001:
		var dt := minf(ADVANCE_STEP, left)
		_advance_timers(dt)
		if phase == Phase.SERVICE and choice.is_empty():
			_service_update(dt * sim_speed)
		left -= dt


## 与 _process 的外观计时一致（toast / 飘字 / 跳跃）；纯表现，不改玩法数值。
func _advance_timers(dt: float) -> void:
	if flash_t > 0.0:
		flash_t = maxf(0.0, flash_t - dt * sim_speed)
	for i in range(floaters.size() - 1, -1, -1):
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		if float(floaters[i]["t"]) > 0.7:
			floaters.remove_at(i)
	for c in queue:
		if float(c.get("hop", 0.0)) > 0.0:
			c["hop"] = maxf(0.0, float(c["hop"]) - dt)


func _phase_name() -> String:
	var idx := int(phase)
	return PHASE_NAMES[idx] if idx >= 0 and idx < PHASE_NAMES.size() else "UNKNOWN"


## 订单/库存/计数器统一转成 int（JSON 里分数没有意义）。
func _int_dict(src) -> Dictionary:
	var out: Dictionary = {}
	if src is Dictionary:
		for k in src:
			out[String(k)] = int(src[k])
	return out


## 只读导出运行时状态为 JSON；不建 UI、不渲染、不产图。返回是否写成功。
func _dump_state(path: String) -> bool:
	return _write_json(path, _state_dict())

## 运行时状态字典：--dump-state 与 --ui-rects 共用，后者会额外并入 "ui" 段。
func _state_dict() -> Dictionary:
	var q: Array = []
	for c in queue:
		q.append({
			"name": String(c.get("name", "")),
			"kind": String(c.get("kind", "")),
			"patience": float(c.get("patience", 0.0)),
			"max_patience": float(c.get("max_patience", 0.0)),
			"order": _int_dict(c.get("order", {})),
			"served": _int_dict(c.get("served", {})),
		})
	var slots: Array = []
	var free_slots := 0
	for sl in steamer_slots:
		var st := String(sl.get("state", "empty"))
		if st == "empty":
			free_slots += 1
		slots.append({
			"state": st,
			"item": String(sl.get("item_id", "")),
			"t_left": float(sl.get("t_left", 0.0)),
			"t_total": float(sl.get("t_total", 0.0)),
		})
	var acc: Array = []
	for a in accepted:
		acc.append({
			"id": String(a.get("id", "")),
			"guest_id": String(a.get("guest_id", "")),
			"accepted_day": int(a.get("accepted_day", 0)),
			"days_done": int(a.get("days_done", 0)),
			"days_broken": int(a.get("days_broken", 0)),
		})
	var choice_out: Dictionary = {}
	if not choice.is_empty():
		var opts: Array = []
		var raw: Array = choice.get("options", []) if choice.get("options", []) is Array else []
		for i in range(raw.size()):
			var o = raw[i]
			if o is Dictionary:
				opts.append({"id": String(o.get("id", "opt%d" % i)), "label": String(o.get("label", ""))})
			else:
				opts.append({"id": "opt%d" % i, "label": String(o)})
		choice_out = {
			"kind": String(choice.get("kind", "")),
			"text": String(choice.get("text", "")),
			"options": opts,
			"selected": int(choice.get("sel", 0)),
		}
	var data := {
		"phase": _phase_name(),
		"render": render_mode,
		"day": int(day),
		"days_total": int(days_total()),
		"event": {
			"id": String(morning_event.get("id", "")),
			"name": String(morning_event.get("name", "")),
			"gap_mul": float(gap_mul),
		},
		"seed": int(run_seed),
		"speed": float(sim_speed),
		"money": int(money),
		"rep": float(rep),
		"prices": {
			"egg": int(egg_price), "meat": int(meat_price), "mixed": int(mixed_price),
			"double_egg": int(double_egg_price), "double_meat": int(double_meat_price),
		},
		"stock": {"egg": int(stock_egg), "meat": int(stock_meat)},
		"sellable": {"egg": int(sellable_egg()), "meat": int(sellable_meat())},
		"reserved": {"egg": int(reserved_egg), "meat": int(reserved_meat)},
		"sold": int(sold),
		"income": int(income),
		"cost": int(cost),
		"queue": q,
		"arrivals_left": arrivals.size(),
		"steamer": {
			"slots": slots,
			"free_slots": free_slots,
			"packed": _int_dict(packed),
			"waste_units": int(waste_units),
			"waste_cost": int(waste_cost),
			"busy_time": float(steamer_busy_time),
			"time_total": float(steamer_time_total),
			"stockout_reasons": _int_dict(stockout_reasons),
		},
		"commitments": {
			"daily_id": String(daily_commitment_id),
			"daily_done": bool(daily_commitment_done),
			"accepted": acc,
			"done": int(commitments_done),
			"broken": int(commitments_broken),
			"level_daily_done": int(level_daily_commit_done),
		},
		"choice": choice_out,
		"level": {
			"id": String(level_id),
			"title": level_title() if not level_cfg.is_empty() else "",
			"errors": level_errors.duplicate(),
			"days_done": int(level_days_done),
			"bankrupt": bool(level_bankrupt),
			"result": level_result.duplicate(true) if level_result is Dictionary else {},
			"menu": level_menu_items() if not levels.is_empty() else [],
			"unlocked_items": _orderable_items() if not level_cfg.is_empty() else [],
			"select_index": int(level_select_index),
			"preview": level_preview(int(level_select_index)) if phase == Phase.LEVEL_SELECT else "",
			"arrivals_kinds": arrivals.map(func(a): return String(a.get("kind", ""))),
			"guests": {
				"met": _met_guests(),
				"lost": _lost_guests(),
				"served": _int_dict(level_guest_served),
			},
			"summary": level_live_summary() if not level_cfg.is_empty() else {},
		},
		"stamps": {
			"stamped": int(_total_stamps()),
			"floaters": floaters.size(),
		},
		"save": {
			"path": save_path,
			"current_level_id": current_level_id,
			"unlocked_levels": unlocked_levels.duplicate(),
			"records": level_records.duplicate(true),
			"campaign": {
				"last_end_cash": int(campaign.get("last_end_cash", 0)),
				"rep": float(campaign.get("rep", 0.0)),
				"carry_stock_egg": int(campaign.get("carry_stock_egg", 0)),
				"carry_stock_meat": int(campaign.get("carry_stock_meat", 0)),
			},
		},
		"stderr": [],
	}
	return data


func _write_json(path: String, data: Dictionary) -> bool:
	var dir := path.get_base_dir()
	if dir != "" and dir != ".":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("[dump-state] cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	f.store_string(JSON.stringify(data, "\t", true) + "\n")
	f.close()
	print("[dump-state] %s phase=%s day=%d money=%d" % [path, _phase_name(), day, money])
	return true


## --ui-rects：构建 UI、等布局落定后，把状态 + 关键控件矩形一起写成 JSON 并退出。
## headless 下也能跑，用来断言卡片/按钮没有超出视口。
func _dump_ui_state(path: String) -> void:
	for _i in range(3):
		await get_tree().process_frame
	var data := _state_dict()
	data["ui"] = ui.ui_rects() if ui != null else {}
	var ok := _write_json(path, data)
	# 先释放 UI/字体再退出：headless 下字体 RID 的退出泄漏会打印 ERROR，
	# 而 verify.sh 把 stderr 里的 ERROR 当失败。
	if ui != null:
		ui.queue_free()
		ui = null
	for _i in range(3):
		await get_tree().process_frame
	get_tree().quit(0 if ok else 1)


## PC 窗口下限 640×360 逻辑点：小于它时字体会被放大补偿，卡片再放大也塞不下。
## Window.size / min_size 用的是物理像素，与 game_ui._sync_scale 的
## 「窗口像素 ÷ 屏幕缩放」同一口径，所以乘上屏幕缩放才是 640×360 逻辑点。
func _apply_min_window_size() -> void:
	var factor := maxi(1, int(round(DisplayServer.screen_get_scale())))
	get_window().min_size = Vector2i(640, 360) * factor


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
	# 截图给营业界面一点确定性铺垫：固定推进 4.6 秒（gap=2.0 时会有 3 位客人，含第 3 位街坊）。
	if phase != Phase.SERVICE:
		return
	for i in range(46):
		if phase != Phase.SERVICE:
			break
		_service_update(0.1)
	if shot_steamer_setup:
		# 一格在蒸 + 打包区两样存货：展示打包角标与账本打包行。
		_start_steam("egg")
		# 合成存货，同时扣掉对应原料，账面、库存与打包区保持一致。
		packed["meat"] = 2
		packed["mixed"] = 1
		stock_egg -= 1
		stock_meat -= 3
		if shot_stockout_demo:
			stockouts = 2
			stockout_reasons = {"no_stock": 1, "steamer_full": 1, "wrong_ready": 0, "late": 0}
		_sync_ui()
	if shot_serve_fx and not queue.is_empty():
		var c: Dictionary = queue[0]
		var order: Dictionary = c["order"]
		for id in item_ids:
			if int(order.get(id, 0)) > 0:
				_serve(String(id))
				break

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
	if stage != null and is_instance_valid(stage) and stage.ok:
		stage.shutdown()
	if err == OK:
		print("[shot] %s %dx%d (window %s)" % [shot_path, img.get_width(), img.get_height(), get_window().size])
		_shot_cache_store(shot_path, String(shot_cache.get("key", "")))
		get_tree().quit(0)
	else:
		push_error("[shot] save failed %s (error %d)" % [shot_path, err])
		get_tree().quit(1)

func _sync_ui() -> void:
	if ui:
		ui.refresh()


# ---- HD-2D 3D 街景舞台（src/stage_3d.gd） ------------------------------------------------

## 建立 3D 街景舞台。缺资源或 --render=2d 时保持 stage == null，_draw_street 回退旧 2D 绘制。
func _init_stage() -> void:
	if render_mode != "hd2d":
		return
	if not ResourceLoader.exists("res://assets/3d/street.glb") or not ResourceLoader.exists("res://assets/3d/chars.glb"):
		push_warning("[stage3d] missing assets/3d/street.glb or chars.glb; falling back to 2D art.")
		return
	var st := Stage3D.new()
	st.name = "Stage3D"
	add_child(st)
	if not st.setup():
		st.queue_free()
		return
	stage = st


func _sync_stage() -> void:
	if stage == null:
		return
	var slots: Array = []
	for sl in steamer_slots:
		slots.append({
			"state": String(sl.get("state", "empty")),
			"t_left": float(sl.get("t_left", 0.0)),
			"t_total": float(sl.get("t_total", 1.0)),
		})
	stage.sync({
		"weather": weather,
		"windows_lit": windows_lit,
		"slots": slots,
		"queue": queue,
		"serving": phase == Phase.SERVICE,
		"packed_total": _packed_total(),
		"t": t,
		"shop_name": shop_name,
	})

func _start_music() -> void:
	var stream := ResourceLoader.load("res://assets/audio/morning_loop.wav", "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
	if stream == null:
		push_warning("BGM not loaded: assets/audio/morning_loop.wav")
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
	if stage != null and is_instance_valid(stage) and stage.ok:
		stage.shutdown()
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
			push_warning("SFX not loaded: %s" % path)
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
	# 关卡 balance_overrides 优先（1-1/1-2/1-3 的客流等）；旧单局不受影响。
	if not level_cfg.is_empty():
		var ov = level_cfg.get("balance_overrides", {})
		if ov is Dictionary and ov.has(key):
			return float(ov[key])
	return float(balance.get(key, def))

func _b_fen(key: String, def: float) -> int:
	return int(round(_b(key, def) * 100.0))

## 清空一局的全部运行时状态（不动 money/rep/价格/关卡进度/存档）。
## reset_run()（旧单局）与 start_level()（关卡）共用。
func _reset_runtime_state() -> void:
	day = 1
	queue = []
	arrivals = []
	day_lines = []
	story_log = []
	memory_gift = false
	ending = ""
	ending_title = ""
	ending_para = ""
	ending_identity = ""
	ending_readback = []
	commit_log = []
	run_income = 0
	run_cost = 0
	run_sold = 0
	accepted = []
	declined = []
	reserved_egg = 0
	reserved_meat = 0
	reserve_confirmed = false
	forecast_event_id = ""
	forecast_text = ""
	pending_event_id = ""
	commitments_done = 0
	commitments_broken = 0
	student_served_today = false
	steamer_slots = []
	packed = {}
	stockout_reasons = {"no_stock": 0, "steamer_full": 0, "wrong_ready": 0, "late": 0}
	waste_units = 0
	waste_cost = 0
	arrived_count = 0
	served_count = 0
	total_wait = 0.0
	steamer_busy_time = 0.0
	steamer_time_total = 0.0
	sprite_seq = 0
	protection = 0
	rent_paid = false
	flash = ""
	flash_t = 0.0
	windows_lit = 0
	t = 0.0
	zhou_paid = false
	student_met = false
	chen_met = false
	chen_lost = false
	choice = {}
	rent_cut = 0
	daily_commitment_id = "volume"
	daily_commitment_done = false
	stock_cap = {}
	prep_focus = 0
	sold_by_item = {}
	for id in item_ids:
		sold_by_item[id] = 0
	level_days_done = 0
	level_day_stockouts = []
	level_day_events = []
	level_day_rep = []
	level_guest_served = {}
	level_daily_commit_done = 0
	level_bankrupt = false
	level_result = {}
	inherited_egg = 0
	inherited_meat = 0
	familiar_guests = {}
	familiar_bonus_used = {}
	familiar_tip_today = 0.0

## 旧版 3 天单局（无 chapters 时的回退，也是 --state 调试用）。
func reset_run() -> void:
	level_id = ""
	level_cfg = {}
	_reset_runtime_state()
	rng.seed = run_seed
	money = _b_fen("start_money", 45.0)
	shop_name = String(balance.get("shop_name", "Early Bird"))
	_reset_prices()
	stock_egg = int(balance.get("start_stock_egg", 8))
	stock_meat = int(balance.get("start_stock_meat", 6))
	rep = _b("rep_start", 2.5)
	_prepare_day()
	phase = Phase.TITLE
	_sync_ui()

# ---- 关卡框架（v3.0 M1） -------------------------------------------------------------------

func has_levels() -> bool:
	return not levels.is_empty()


func is_level_mode() -> bool:
	return not level_cfg.is_empty()


func level_title() -> String:
	return String(level_cfg.get("title", level_id))


func days_total() -> int:
	if not level_cfg.is_empty():
		return maxi(1, int(level_cfg.get("days", 3)))
	return maxi(1, int(balance.get("days", 3)))


func rent_total() -> int:
	if not level_cfg.is_empty():
		return maxi(0, int(level_cfg.get("rent", 0)))
	return maxi(0, _b_fen("rent", 105.0))


func is_commitments_enabled() -> bool:
	if not level_cfg.is_empty():
		return bool(level_cfg.get("enable_daily_commitments", false))
	return true


## 读档 → 关卡进度（M1 即落本地文件，M2 地图直接复用同一结构）。
func _init_save_and_campaign() -> void:
	save_manager = SaveManager.new()
	if levels.is_empty():
		return
	var rep_start := _b("rep_start", 2.5)
	var st: Dictionary = save_manager.load_state(save_path, rep_start)
	campaign = st.get("campaign_state", {})
	level_records = st.get("level_records", {})
	unlocked_levels = st.get("unlocked_levels", [])
	current_level_id = String(st.get("current_level_id", ""))
	if demo_progress:
		_apply_demo_progress()
	if unlocked_levels.is_empty():
		unlocked_levels = [level_order[0]]
	if current_level_id == "" or not level_by_id.has(current_level_id):
		current_level_id = _first_uncleared_or_last()
	elif bool(level_records.get(current_level_id, {}).get("cleared", false)):
		# 旧档可能停在「已通关的最后一关」（M1 时 1-3 后面还没有新关卡）。
		# 新版本补了 1-4 ~ 1-6 后，直接把当前进度推进到下一关。
		var nxt := _next_level_id(current_level_id)
		if nxt != "":
			current_level_id = nxt
	if not unlocked_levels.has(current_level_id):
		unlocked_levels.append(current_level_id)
	if not campaign.has("last_end_cash"):
		campaign["last_end_cash"] = 0
	if not campaign.has("rep"):
		campaign["rep"] = rep_start
	if not (campaign.get("guest_relations", {}) is Dictionary):
		campaign["guest_relations"] = {}
	print("[level] save %s · %d unlocked · current %s · cleared %d" % [
		save_path, unlocked_levels.size(), current_level_id, _cleared_count()])


func _apply_demo_progress() -> void:
	# 截图/调试进度：1-1 ~ 1-3 已通，1-4 当前可打，1-5/1-6 仍上锁。
	unlocked_levels = ["1-1", "1-2", "1-3"]
	if level_by_id.has("1-4"):
		unlocked_levels.append("1-4")
	current_level_id = "1-4" if level_by_id.has("1-4") else level_order[level_order.size() - 1]
	campaign = {
		"last_end_cash": 6000,
		"rep": 3.2,
		"carry_stock_egg": 7,
		"carry_stock_meat": 3,
		"guest_relations": {
			"wang": {"status": "fulfilled", "fulfilled_count": 2, "broken_count": 0},
			"student": {"status": "fulfilled", "fulfilled_count": 1, "broken_count": 0},
		},
	}
	var recs := {
		"1-1": {"cleared": true, "best_stamps": 3, "best_cash": 7800,
			"pre_snapshot": {"cash": 4500, "rep": 2.5, "guest_relations": {}}},
		"1-2": {"cleared": true, "best_stamps": 2, "best_cash": 5000,
			"pre_snapshot": {"cash": 5500, "rep": 2.8, "guest_relations": {}}},
		"1-3": {"cleared": true, "best_stamps": 3, "best_cash": 6100,
			"pre_snapshot": {"cash": 4300, "rep": 3.0, "guest_relations": {}}},
	}
	level_records = {}
	for lid in recs:
		if level_by_id.has(lid):
			level_records[lid] = recs[lid]


func _first_uncleared_or_last() -> String:
	for lid in level_order:
		var rec: Dictionary = level_records.get(lid, {})
		if not bool(rec.get("cleared", false)):
			return lid
	return level_order[level_order.size() - 1]


func _cleared_count() -> int:
	var n := 0
	for lid in level_order:
		if bool(level_records.get(lid, {}).get("cleared", false)):
			n += 1
	return n


func _total_stamps() -> int:
	var n := 0
	for lid in level_order:
		n += int(level_records.get(lid, {}).get("best_stamps", 0))
	return n


func _save_campaign() -> void:
	if not save_enabled or levels.is_empty():
		return
	if save_manager == null:
		save_manager = SaveManager.new()
	var state := {
		"save_version": 1,
		"updated_at": "",
		"current_chapter": chapter_id,
		"current_level_id": current_level_id,
		"unlocked_levels": unlocked_levels,
		"campaign_state": campaign,
		"level_records": level_records,
	}
	var err: int = save_manager.save_state(save_path, state)
	if err != OK:
		push_warning("[save] write failed: %s (error %d)" % [save_path, err])


# ---- 关卡选择（M1 精简列表） ---------------------------------------------------------------

func level_menu_items() -> Array:
	var out: Array = []
	var n := maxi(chapter_planned_levels, levels.size())
	for i in range(n):
		var id := "%d-%d" % [1, i + 1]
		var cfg: Dictionary = level_by_id.get(id, {})
		var rec: Dictionary = level_records.get(id, {})
		var real := not cfg.is_empty()
		out.append({
			"index": i,
			"id": id,
			"real": real,
			"placeholder": not real,
			"title": String(cfg.get("title", "Coming Soon")),
			"subtitle": String(cfg.get("subtitle", "This level is still being written (opens in M2)")),
			"tag": String(cfg.get("new_element_tag", "")),
			"goal": _goal_label_summary(cfg),
			"locked": (not real) or not unlocked_levels.has(id),
			"cleared": bool(rec.get("cleared", false)),
			"stamps": int(rec.get("best_stamps", 0)),
			"is_current": id == current_level_id,
		})
	return out


func _goal_label_summary(cfg: Dictionary) -> String:
	var parts: Array = []
	for g in cfg.get("primary_goals", []):
		parts.append(String(g.get("label", g.get("type", ""))))
	return " · ".join(parts)


func level_preview(i: int) -> String:
	var items := level_menu_items()
	if i < 0 or i >= items.size():
		return ""
	var it: Dictionary = items[i]
	if not bool(it["real"]):
		return "This level is still being written (opens in M2)."
	var cfg: Dictionary = level_by_id[String(it["id"])]
	var rec: Dictionary = level_records.get(String(it["id"]), {})
	var cash := 0
	var r := _b("rep_start", 2.5)
	var stock_e := 0
	var stock_m := 0
	if rec.has("pre_snapshot") and rec["pre_snapshot"] is Dictionary:
		cash = int(rec["pre_snapshot"].get("cash", 0))
		r = float(rec["pre_snapshot"].get("rep", r))
		if bool(rec["pre_snapshot"].get("stock_from_carry", false)):
			stock_e = int(rec["pre_snapshot"].get("stock_egg", 0))
			stock_m = int(rec["pre_snapshot"].get("stock_meat", 0))
	else:
		cash = LevelGoals.carryover_cash(cfg, int(campaign.get("last_end_cash", 0)), carryover_cfg)
		r = clampf(float(campaign.get("rep", r)),
			float(carryover_cfg.get("rep_min", 1.8)), float(carryover_cfg.get("rep_max", 4.8)))
		stock_e = _carry_stock_from(campaign, "egg")
		stock_m = _carry_stock_from(campaign, "meat")
	var ratio := int(round(float(carryover_cfg.get("cash_ratio", 0.30)) * 100.0))
	var tag := String(cfg.get("new_element_tag", ""))
	var line2 := "Starting cash %s (incl. %d%% carry-over)" % [_yuan(cash), ratio]
	if tag != "":
		line2 = "New: %s · %s" % [tag, line2]
	return "Goal: %s\n%s\nCarried stock: egg %d bacon %d · rep %.1f · %d regulars" % [
		_goal_label_summary(cfg), line2, stock_e, stock_m, r, _familiar_count()]


func _familiar_count() -> int:
	var n := 0
	var rel: Dictionary = campaign.get("guest_relations", {}) if campaign.get("guest_relations", {}) is Dictionary else {}
	for gid in rel:
		if rel[gid] is Dictionary and int(rel[gid].get("fulfilled_count", 0)) > 0:
			n += 1
	return n


func _index_of_level(id: String) -> int:
	var items := level_menu_items()
	for i in range(items.size()):
		if String(items[i]["id"]) == id:
			return i
	return -1


func _first_unlocked_index() -> int:
	var items := level_menu_items()
	for i in range(items.size()):
		if bool(items[i]["real"]) and not bool(items[i]["locked"]):
			return i
	return -1


func open_level_select() -> void:
	if levels.is_empty():
		_to_prep()
		return
	phase = Phase.LEVEL_SELECT
	level_select_index = _index_of_level(current_level_id)
	if level_select_index < 0:
		level_select_index = _first_unlocked_index()
	_sync_ui()


func select_level(i: int) -> void:
	var items := level_menu_items()
	if i < 0 or i >= items.size():
		return
	if bool(items[i]["locked"]):
		return
	level_select_index = i
	_sync_ui()


## 上下移动选择（跳过锁住/占位关卡）。
func move_level_select(dir: int) -> void:
	var items := level_menu_items()
	if items.is_empty():
		return
	var i := level_select_index
	for _step in range(items.size()):
		i = (i + dir + items.size()) % items.size()
		if bool(items[i]["real"]) and not bool(items[i]["locked"]):
			level_select_index = i
			_sync_ui()
			return


func start_selected_level() -> void:
	var items := level_menu_items()
	if level_select_index < 0 or level_select_index >= items.size():
		return
	var it: Dictionary = items[level_select_index]
	if bool(it["placeholder"]) or bool(it["locked"]):
		return
	start_level(String(it["id"]))


func back_to_title() -> void:
	phase = Phase.TITLE
	_sync_ui()


func retry_level() -> void:
	if level_id != "":
		start_level(level_id)
	else:
		open_level_select()


func enter_next_level() -> void:
	var nid := String(level_result.get("next_level", ""))
	if nid != "" and level_by_id.has(nid):
		start_level(nid)
	else:
		open_level_select()


func _next_level_id(id: String) -> String:
	var idx := level_order.find(id)
	if idx >= 0 and idx + 1 < level_order.size():
		return level_order[idx + 1]
	for nid in level_cfg.get("unlocks_next", []):
		if level_by_id.has(String(nid)):
			return String(nid)
	return ""


# ---- 关卡开始 / 快照 / 结束 -----------------------------------------------------------------

## 开始一关。opts:
##   snapshot: 指定关前快照（重试）
##   campaign: 指定结转来源（econ_sim 串联用）
##   sim:      true 时不写存档、不改存档进度
func start_level(id: String, opts: Dictionary = {}) -> bool:
	var cfg: Dictionary = level_by_id.get(id, {})
	if cfg.is_empty():
		push_error("[level] unknown level: %s" % id)
		return false
	if not level_errors.is_empty():
		push_error("[level] bad level config, refusing to start: %s" % id)
		return false
	var sim := bool(opts.get("sim", false))
	if campaign.is_empty():
		campaign = {"last_end_cash": 0, "rep": _b("rep_start", 2.5), "guest_relations": {}}
	if current_level_id == "":
		current_level_id = id
	_reset_runtime_state()
	level_id = id
	level_cfg = cfg
	rng.seed = run_seed
	shop_name = String(balance.get("shop_name", "Early Bird"))
	_reset_prices()
	var rec: Dictionary = level_records.get(id, {})
	var snap: Dictionary = {}
	if opts.has("snapshot") and opts["snapshot"] is Dictionary:
		snap = (opts["snapshot"] as Dictionary).duplicate(true)
	elif rec.has("pre_snapshot") and rec["pre_snapshot"] is Dictionary:
		snap = (rec["pre_snapshot"] as Dictionary).duplicate(true)
	else:
		snap = _compute_start_snapshot(cfg, opts)
	level_start_cash = int(snap.get("cash", 0))
	level_start_rep = float(snap.get("rep", _b("rep_start", 2.5)))
	level_relations = (snap["guest_relations"] as Dictionary).duplicate(true) if snap.get("guest_relations", {}) is Dictionary else {}
	# 生料继承：上一关剩下的蛋/肉直接进本关第 1 天库存；首关仍用默认起始备货。
	var carried := bool(snap.get("stock_from_carry", false))
	inherited_egg = clampi(int(snap.get("stock_egg", 0)), 0, _carry_stock_cap("egg")) if carried else 0
	inherited_meat = clampi(int(snap.get("stock_meat", 0)), 0, _carry_stock_cap("meat")) if carried else 0
	stock_egg = inherited_egg if carried else int(balance.get("start_stock_egg", 8))
	stock_meat = inherited_meat if carried else int(balance.get("start_stock_meat", 6))
	money = level_start_cash
	rep = clampf(level_start_rep,
		float(carryover_cfg.get("rep_min", 1.8)), float(carryover_cfg.get("rep_max", 4.8)))
	# 关前快照：首次进入/推关进入时冻结；重试与重玩都从这里恢复，绝不因上一把赔光而变成死局。
	if not sim and not rec.has("pre_snapshot"):
		rec["pre_snapshot"] = snap
		rec["cleared"] = bool(rec.get("cleared", false))
		rec["best_stamps"] = int(rec.get("best_stamps", 0))
		rec["best_cash"] = int(rec.get("best_cash", 0))
		level_records[id] = rec
	_setup_familiar_guests()
	_prepare_day()
	phase = Phase.PREP
	if not sim:
		if not unlocked_levels.has(id):
			unlocked_levels.append(id)
		_save_campaign()
	if not sim:
		var from_snap := rec.has("pre_snapshot") and not opts.has("snapshot")
		print("[level] %s %s · start %s · rep %.1f · carried egg %d bacon %d · %s" % [
			id, String(cfg.get("title", "")), _yuan(money), rep,
			inherited_egg, inherited_meat, "pre-level snapshot" if from_snap else "carry-over formula"])
	_sync_ui()
	return true


## 生料继承单独封顶（content.carryover.carry_stock_max），且不超过全局 max_stock。
func _carry_stock_cap(kind: String) -> int:
	var caps = carryover_cfg.get("carry_stock_max", {})
	var cap := 10
	if caps is Dictionary:
		cap = int(caps.get(kind, 10))
	elif typeof(caps) == TYPE_INT or typeof(caps) == TYPE_FLOAT:
		cap = int(caps)
	return maxi(0, mini(cap, int(balance.get("max_stock", 30))))


## 从结转来源（campaign 或 opts.campaign）读继承生料；未开启生料继承时返回 0。
func _carry_stock_from(src: Dictionary, kind: String) -> int:
	if not bool(carryover_cfg.get("carry_raw_stock", true)):
		return 0
	var key := "carry_stock_egg" if kind == "egg" else "carry_stock_meat"
	if not src.has(key):
		return 0
	return clampi(int(src.get(key, 0)), 0, _carry_stock_cap(kind))


## 本关收摊时能带去下一关的生料（已按 carry_stock_max 封顶）。
func _level_end_carry_stock(kind: String) -> int:
	if not bool(carryover_cfg.get("carry_raw_stock", true)):
		return 0
	var n := int(stock_egg) if kind == "egg" else int(stock_meat)
	return clampi(n, 0, _carry_stock_cap(kind))


func _compute_start_snapshot(cfg: Dictionary, opts: Dictionary) -> Dictionary:
	var src: Dictionary = {}
	var cp = opts.get("campaign", {})
	if cp is Dictionary and not cp.is_empty():
		src = cp
	elif not campaign.is_empty():
		src = campaign
	var prev_cash := int(src.get("last_end_cash", 0))
	var prev_rep := float(src.get("rep", _b("rep_start", 2.5)))
	var relations: Dictionary = src["guest_relations"] if src.get("guest_relations", {}) is Dictionary else {}
	var has_carry := bool(carryover_cfg.get("carry_raw_stock", true)) \
		and (src.has("carry_stock_egg") or src.has("carry_stock_meat"))
	return {
		"cash": LevelGoals.carryover_cash(cfg, prev_cash, carryover_cfg),
		"rep": clampf(prev_rep,
			float(carryover_cfg.get("rep_min", 1.8)), float(carryover_cfg.get("rep_max", 4.8))),
		"stock_egg": _carry_stock_from(src, "egg") if has_carry else 0,
		"stock_meat": _carry_stock_from(src, "meat") if has_carry else 0,
		"stock_from_carry": has_carry,
		"guest_relations": relations.duplicate(true),
	}


## 已兑现过的街坊再见面：开场问候 + 本关首次光顾的熟客回馈（可配）。
func _setup_familiar_guests() -> void:
	familiar_guests = {}
	familiar_bonus_used = {}
	familiar_tip_today = 0.0
	if not bool(carryover_cfg.get("keep_guest_relations", true)):
		return
	for g in _active_guest_defs():
		var gid := String(g.get("id", ""))
		var rel = level_relations.get(gid, {})
		if rel is Dictionary and int(rel.get("fulfilled_count", 0)) > 0:
			familiar_guests[gid] = true
	if familiar_guests.is_empty():
		return
	var names: Array = []
	for gid in familiar_guests:
		names.append(String(_guest_def(String(gid)).get("name", gid)))
	story_log.append("Day 1: the ledger still remembers %s." % ", ".join(names))


## 街坊是否在第 d 天出现。
## JSON 里的数字统一解析成 float，`[2.0].has(2)` 在 Godot 里是 false，
## 所以这里逐项按 int 比较（_apply_content 也会在数据边界归一化一次）。
func _guest_appears(gid: String, d: int) -> bool:
	var g := _guest_def(gid)
	if g.is_empty():
		return false
	var appear: Dictionary = g.get("appear", {})
	var days = appear.get("days", [])
	if days is Array:
		for v in days:
			if int(v) == d:
				return true
	return int(appear.get("day", 0)) == d


# ---- 目标判定与关末结算 -----------------------------------------------------------------------

func _nostock_days() -> int:
	var n := 0
	for x in level_day_stockouts:
		if int(x) == 0:
			n += 1
	return n


func _nostock_streak() -> int:
	var best := 0
	var cur := 0
	for x in level_day_stockouts:
		if int(x) == 0:
			cur += 1
			best = maxi(best, cur)
		else:
			cur = 0
	return best


func _fulfilled_guests() -> Array:
	var out: Array = []
	for a in accepted:
		if int(a.get("days_done", 0)) > 0:
			var gid := String(a.get("guest_id", ""))
			if gid != "" and not out.has(gid):
				out.append(gid)
	return out


func _broken_guests() -> Array:
	var out: Array = []
	for a in accepted:
		if int(a.get("days_broken", 0)) > 0:
			var gid := String(a.get("guest_id", ""))
			if gid != "" and not out.has(gid):
				out.append(gid)
	return out


## 口头街坊（小陈）是否被好好接待：1-6 第 3 印用。
func _met_guests() -> Array:
	var out: Array = []
	if chen_met:
		out.append("chen")
	return out


## 断货流失的口头街坊：本关之后不再出现，结算卡直接标出。
func _lost_guests() -> Array:
	var out: Array = []
	if chen_lost:
		out.append("chen")
	return out


func _event_days() -> Dictionary:
	var out: Dictionary = {}
	for i in range(level_day_events.size()):
		var eid := String(level_day_events[i])
		var n := int(level_day_stockouts[i]) if i < level_day_stockouts.size() else 0
		out[eid] = {"survived": n == 0, "stockouts": n}
	return out


## 关内实时进度（账本顶部目标栏用）。
func level_live_summary() -> Dictionary:
	return {
		"rent_paid": rent_paid,
		"end_cash": int(money),
		"rep": float(rep),
		"total_sold": int(run_sold) + int(sold),
		"total_gross": int(run_income) + int(income) - int(run_cost) - int(cost),
		"nostock_days": _nostock_days(),
		"nostock_streak_max": _nostock_streak(),
		"daily_commit_done": level_daily_commit_done,
		"guest_fulfilled": _fulfilled_guests(),
		"guest_broken": _broken_guests(),
		"guests_met": _met_guests(),
		"guests_lost": _lost_guests(),
		"event_days": _event_days(),
		"bankrupt": level_bankrupt,
	}


func level_goal_text() -> String:
	if level_cfg.is_empty():
		return ""
	return LevelGoals.progress_text(level_cfg, level_live_summary())


func _level_summary() -> Dictionary:
	var s := level_live_summary()
	s["total_sold"] = int(run_sold)
	s["total_gross"] = int(run_income) - int(run_cost)
	s["end_cash"] = int(money)
	s["rent_paid"] = rent_paid or int(level_cfg.get("rent", 0)) <= 0
	s["guests_met"] = _met_guests()
	s["guests_lost"] = _lost_guests()
	s["bankrupt"] = level_bankrupt
	return s


## 关末打包区结算：未售成品（及在笼未蒸完份数）先按现有规则计浪费，再清零。
## 打包成品不跨关继承。
func _settle_packed_level_end() -> void:
	if not bool(carryover_cfg.get("reset_packed", true)):
		return
	var cleared := 0
	for id in packed:
		var n := int(packed[id])
		if n <= 0:
			continue
		cleared += n
		waste_units += n
		waste_cost += n * _item_cost(String(id))
	packed = {}
	for sl in steamer_slots:
		if String(sl.get("state", "")) == "steaming":
			waste_units += 1
			waste_cost += _item_cost(String(sl.get("item_id", "")))
		sl["state"] = "empty"
		sl["item_id"] = ""
		sl["t_left"] = 0.0
		sl["t_total"] = 0.0
	if cleared > 0:
		story_log.append("%d to-go items went unsold at close — counted as waste and cleared." % cleared)


func _finish_level() -> void:
	if level_cfg.is_empty():
		return
	_settle_packed_level_end()
	var rent := maxi(0, rent_total() - rent_cut)
	if rent <= 0:
		rent_paid = true
	elif money >= rent:
		money -= rent
		rent_paid = true
		story_log.append("Day %d: you made the rent %s." % [day, _yuan(rent)])
	else:
		story_log.append("Day %d: rent still short %s." % [day, _yuan(rent - money)])
		_protection_level(rent)
		if rent_paid:
			story_log.append("Day %d: you made the rent %s." % [day, _yuan(rent)])
	var summary := _level_summary()
	var flags := LevelGoals.stamp_flags(level_cfg, summary)
	var goals: Array = []
	var fail_reasons: Array = []
	for g in level_cfg.get("primary_goals", []):
		var r := LevelGoals.evaluate(g, summary)
		r["progress"] = LevelGoals.format_progress(g, summary)
		goals.append(r)
		if not bool(r["done"]):
			fail_reasons.append(String(g.get("label", g.get("type", ""))))
	var cleared := bool(flags["primary"]) and not level_bankrupt
	if level_bankrupt:
		fail_reasons.append("Not enough cash to open — the cart can't go on")
	var next_id := _next_level_id(level_id)
	var next_cash := 0
	if next_id != "" and level_by_id.has(next_id):
		next_cash = LevelGoals.carryover_cash(level_by_id[next_id], int(money), carryover_cfg)
	level_result = {
		"level_id": level_id,
		"title": level_title(),
		"cleared": cleared,
		"bankrupt": level_bankrupt,
		"goals": goals,
		"stamp_flags": flags,
		"stamps": int(flags["count"]),
		"summary": summary,
		"end_cash": int(money),
		"fail_reasons": fail_reasons,
		"next_level": next_id,
		"next_start_cash": next_cash,
		"next_stock_egg": _level_end_carry_stock("egg"),
		"next_stock_meat": _level_end_carry_stock("meat"),
		"carry_stock_cap": {"egg": _carry_stock_cap("egg"), "meat": _carry_stock_cap("meat")},
		"carry_ratio": float(carryover_cfg.get("cash_ratio", 0.30)),
		"rep": float(rep),
		"familiar_count": _familiar_count(),
		"start_cash": int(level_start_cash),
		"start_rep": float(level_start_rep),
	}
	# 章节终局（1-6）：把本关的房租/承诺/小陈结果折算成 5 结局，并附 3 条因果回读。
	if next_id == "" and level_id == level_order[level_order.size() - 1]:
		var end := _pick_ending()
		var eid := String(end.get("id", "fold"))
		var eidentity := String(end.get("identity", ""))
		if eidentity == "":
			eidentity = _identity_by_style()
		level_result["chapter_final"] = true
		level_result["chapter_ending"] = {
			"id": eid,
			"title": String(end.get("title", "Ending")),
			"para": String(end.get("para", "")).replace("{shop}", shop_name),
			"identity": eidentity,
			"readback": _build_readback(eid),
		}
	if cleared:
		_on_level_cleared(level_result)
	else:
		_save_campaign()
	_sfx("settle")
	phase = Phase.LEVEL_END
	_sync_ui()


## 关卡交租的轻量新手保护：最多补两次；补不上就是失败。
func _protection_level(rent: int) -> void:
	var tries := 0
	while money < rent and tries < 2:
		tries += 1
		protection += 1
		var grant := rng.randf() < _b("protect_chance", 0.5)
		var cap := _b_fen("protect_grant", 18.0) if grant else _b_fen("protect_lucky", 20.0)
		var amt := mini(maxi(0, rent - money), cap)
		money += amt
		_line("Neighbors chipped in" if grant else "Extra tip from a regular", amt)
		story_log.append("Day %d: short on cash — %s %s (starter protection %d/2)." % [
			day, "neighbors chipped in" if grant else "a regular tipped extra", _yuan(amt), protection])
		_sfx("protect")
	if money >= rent:
		money -= rent
		rent_paid = true
	else:
		rent_paid = false


func _on_level_cleared(res: Dictionary) -> void:
	var id := level_id
	var rec: Dictionary = level_records.get(id, {})
	rec["cleared"] = true
	rec["best_stamps"] = maxi(int(rec.get("best_stamps", 0)), int(res["stamps"]))
	rec["best_cash"] = maxi(int(rec.get("best_cash", 0)), int(money))
	level_records[id] = rec
	for nid in level_cfg.get("unlocks_next", []):
		var s := String(nid)
		if level_by_id.has(s) and not unlocked_levels.has(s):
			unlocked_levels.append(s)
	# 只有当前推关进度才更新 campaign；重玩旧关只刷新最高印章/最佳余钱。
	if id == current_level_id:
		campaign["last_end_cash"] = int(money)
		campaign["carry_stock_egg"] = int(res.get("next_stock_egg", 0))
		campaign["carry_stock_meat"] = int(res.get("next_stock_meat", 0))
		campaign["rep"] = clampf(float(rep),
			float(carryover_cfg.get("rep_min", 1.8)), float(carryover_cfg.get("rep_max", 4.8)))
		campaign["guest_relations"] = _merge_relations(campaign.get("guest_relations", {}))
		var nid := _next_level_id(id)
		if nid != "":
			current_level_id = nid
			if not unlocked_levels.has(nid):
				unlocked_levels.append(nid)
	_save_campaign()


func _merge_relations(existing: Dictionary) -> Dictionary:
	var out: Dictionary = existing.duplicate(true)
	for a in accepted:
		var gid := String(a.get("guest_id", ""))
		if gid == "":
			continue
		var rel: Dictionary = out.get(gid, {"status": "unmet", "fulfilled_count": 0, "broken_count": 0})
		var done := int(a.get("days_done", 0))
		var broken := int(a.get("days_broken", 0))
		rel["fulfilled_count"] = int(rel.get("fulfilled_count", 0)) + done
		rel["broken_count"] = int(rel.get("broken_count", 0)) + broken
		if broken > 0:
			rel["status"] = "broken"
		elif done > 0:
			rel["status"] = "fulfilled"
		out[gid] = rel
	return out

# ---- Events and daily goals --------------------------------------------------------------

func _event_info(id: String) -> Dictionary:
	for e in content.get("events", []):
		if String(e.get("id", "")) == id:
			return (e as Dictionary).duplicate(true)
	push_warning("[content] unknown event %s, falling back to clear" % id)
	return {"id": "clear", "name": "Clear", "note": "An ordinary day", "cust": 1.0, "cost": 1.0, "fee": 0, "bonus": 0}

func _event_pool(d: int) -> Array:
	if not level_cfg.is_empty() and level_cfg.get("event_pools", {}) is Dictionary:
		var lp: Dictionary = level_cfg["event_pools"]
		var la = lp.get(str(d), null)
		if la is Array and not (la as Array).is_empty():
			return la
		return ["clear"]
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
	reserve_confirmed = false
	student_served_today = false
	familiar_tip_today = 0.0
	var eid := ""
	if pending_event_id != "":
		eid = pending_event_id
		pending_event_id = ""
	else:
		var pool := _event_pool(day)
		eid = String(pool[rng.randi_range(0, pool.size() - 1)])
	morning_event = _event_info(eid)
	morning_event["id"] = eid
	gap_mul = maxf(0.05, float(morning_event.get("gap_mul", 1.0)))
	weather = "rain" if eid == "rain" else "clear"
	var day3 := _b("day3_cost", 1.1)
	cost_mul = float(morning_event.get("cost", 1.0)) * (day3 if day == days_total() else 1.0)
	var goal := int(balance.get("goal", 10))
	var demand := _b("rain_demand", 0.7) if eid == "rain" else 1.0
	target = maxi(3, int(round(goal * demand)))
	# 第 1 天库存由 start_level/reset_run 决定（含继承生料，继承部分不再扣款）；
	# 第 2 天起生料不隔夜，清零重新备货。
	if day > 1:
		stock_egg = 0
		stock_meat = 0
		inherited_egg = 0
		inherited_meat = 0
	_refresh_reserves()
	_note_verbal_guests()
	_maybe_open_event_choice()
	_sync_ui()

## 口头街坊（小陈）不占正式承诺名额：只在账本上留一句提醒。
func _note_verbal_guests() -> void:
	for g in _active_guest_defs():
		if not bool(g.get("verbal", false)):
			continue
		var gid := String(g.get("id", ""))
		if gid == "chen" and chen_lost:
			continue
		if not _guest_appears(gid, day):
			continue
		var txt := String(g.get("verbal_text", ""))
		if txt != "":
			story_log.append("Day %d: %s%s" % [day, String(g.get("name", gid)), txt])

## 备货页口头承诺提示（不占「最多答应 2 件」的名额）。
func verbal_guest_line() -> String:
	for g in _active_guest_defs():
		if not bool(g.get("verbal", false)):
			continue
		var gid := String(g.get("id", ""))
		if gid == "chen" and chen_lost:
			continue
		if not _guest_appears(gid, day):
			continue
		return "Verbal promise: %s%s (no slot used · lost if sold out)" % [
			String(g.get("name", gid)), String(g.get("verbal_text", ""))]
	return ""

func _maybe_open_event_choice() -> void:
	var opts: Array = morning_event.get("choice", []) if morning_event.get("choice", []) is Array else []
	if opts.is_empty():
		return
	var labels: Array = []
	for o in opts:
		labels.append(String(o.get("label", "")))
	choice = {"kind": "event", "text": String(morning_event.get("note", "")), "options": labels, "sel": 0, "customer": {}}

func _to_prep() -> void:
	phase = Phase.PREP
	_sync_ui()

# ---- Prep: 5 item prices + 2 raw stock fields ---------------------------------------------

func _fields() -> Array:
	var out: Array = []
	for it in items:
		out.append({
			"kind": "price",
			"item": String(it["id"]),
			"label": "Price",
			"step": int(it.get("price_step", 50)),
			"min": int(it.get("price_min", 100)),
			"max": int(it.get("price_max", 1600)),
		})
	var base_cap := int(balance.get("max_stock", 24))
	out.append({"kind": "stock", "ingredient": "egg", "label": "Stock", "step": 1, "min": 0, "max": int(stock_cap.get("egg", base_cap))})
	out.append({"kind": "stock", "ingredient": "meat", "label": "Stock", "step": 1, "min": 0, "max": int(stock_cap.get("meat", base_cap))})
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
			_flash("You don't have enough cash to stock that much.")
	_sync_ui()

func _unit_cost(kind: String) -> int:
	var base := _b("egg_cost", 1.2) if kind == "egg" else _b("meat_cost", 2.2)
	return int(round(base * 100.0 * cost_mul))

func _prep_cost() -> int:
	# 继承生料已在上一关付过钱：只对超出的份数收钱。
	return maxi(0, int(stock_egg) - int(inherited_egg)) * _unit_cost("egg") \
		+ maxi(0, int(stock_meat) - int(inherited_meat)) * _unit_cost("meat")

func _item_cost(id: String) -> int:
	var cost: Dictionary = _item(id).get("cost", {})
	return int(cost.get("egg", 0)) * _unit_cost("egg") + int(cost.get("meat", 0)) * _unit_cost("meat")

func _can_make(id: String) -> int:
	var cost: Dictionary = _item(id).get("cost", {})
	var n := 999999
	var e := int(cost.get("egg", 0))
	var m := int(cost.get("meat", 0))
	if e > 0:
		n = mini(n, int(floor(float(sellable_egg()) / float(e))))
	if m > 0:
		n = mini(n, int(floor(float(sellable_meat()) / float(m))))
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
	var short := reserve_shortfall()
	if not short.is_empty() and not reserve_confirmed:
		var s0: Dictionary = short[0]
		_open_choice("reserve", "Short %d %s — not enough to keep the promise to %s. Opening now breaks it." % [
			int(s0["need"]), String(s0["label"]), String(s0["name"])],
			["Go restock", "Open anyway (breach)"])
		return
	_do_open_shop()

func _do_open_shop() -> void:
	if not choice.is_empty():
		return
	if not choice.is_empty():
		return
	var c := _prep_cost()
	var daily := _daily_cost()
	var total := c + daily
	if total > money:
		if not level_cfg.is_empty() and money < daily:
			level_bankrupt = true
			_finish_level()
			return
		_flash("Not enough cash for stock and stall fee.")
		return
	money -= total
	cost += total
	# 营业账本只留一行成本，把位置让给逐笔流水。
	if total > 0:
		_line("Stock + stall fee", -total)
	else:
		_line("No stock — opened empty", 0)
	var fee := int(morning_event.get("fee", 0))
	if fee > 0:
		money -= fee
		_line("Health fine", -fee)
		story_log.append("Day %d: the health inspector came by — fined %s." % [day, _yuan(fee)])
		_flash("The health inspector fined you %s." % _yuan(fee))
	var bon := int(morning_event.get("bonus", 0))
	if bon > 0:
		money += bon
		_line("Lottery win", bon)
		story_log.append("Day %d: lucky day — a scratch ticket won %s." % [day, _yuan(bon)])
		_flash("Lucky day — a scratch ticket won %s." % _yuan(bon))
	steamer_slots = []
	for i in range(_slots()):
		steamer_slots.append({"state": "empty", "item_id": "", "t_left": 0.0, "t_total": 0.0})
	packed = {}
	stockout_reasons = {"no_stock": 0, "steamer_full": 0, "wrong_ready": 0, "late": 0}
	waste_units = 0
	waste_cost = 0
	arrived_count = 0
	served_count = 0
	total_wait = 0.0
	steamer_busy_time = 0.0
	steamer_time_total = 0.0
	sprite_seq = 0
	_build_customers()
	arrived_count = arrivals.size()
	_sfx("open")
	phase = Phase.SERVICE
	spawn_t = 0.35
	_sync_ui()

func _put_kind(arr: Array, i: int, kind: String) -> void:
	if i >= 0 and i < arr.size():
		arr[i]["kind"] = kind

# ---- 蒸笼：可蒸集合 / 上笼 / 自动出餐 ----------------------------------------------------

## M-D 只改这里：M-E 返回全部可用品项；v3 关卡返回 unlocked_items。
func _orderable_items() -> Array[String]:
	var out: Array[String] = []
	var allowed: Array = []
	if not level_cfg.is_empty():
		allowed = level_cfg.get("unlocked_items", [])
	for id in item_ids:
		if allowed.is_empty() or allowed.has(id):
			out.append(id)
	return out

## M-D 改为查主推；M-E 恒 true（承诺-主推冲突检查用）。
func _commitment_item_available(_item_id: String) -> bool:
	return true

func _slots() -> int:
	return maxi(1, int(steamer_cfg.get("slots", 3)))

func _steam_time(item_id: String) -> float:
	var by: Dictionary = steamer_cfg.get("time_by_item", {})
	if by.has(item_id):
		return float(by[item_id])
	return float(steamer_cfg.get("base_time", 4.0))

func _free_slot() -> int:
	for i in range(steamer_slots.size()):
		if String(steamer_slots[i].get("state", "empty")) == "empty":
			return i
	return -1

func _packed_count(item_id: String) -> int:
	return int(packed.get(item_id, 0))

func _packed_total() -> int:
	var n := 0
	for id in packed:
		n += int(packed[id])
	return n

## 还缺的品项（扣掉打包区现货后仍不够的），按 item_ids 顺序。
func _unmet_needs(c: Dictionary) -> Array:
	var out: Array = []
	var serv: Dictionary = c.get("served", {})
	var order: Dictionary = c.get("order", {})
	for id in item_ids:
		if int(order.get(id, 0)) - int(serv.get(id, 0)) - _packed_count(String(id)) > 0:
			out.append(String(id))
	return out

func _order_fulfillable(c: Dictionary) -> bool:
	return _unmet_needs(c).is_empty()

## 蒸好即移出蒸笼格，进打包区（不限格数，可给任意客人）。
func _pack_item(item_id: String) -> void:
	packed[item_id] = _packed_count(item_id) + 1

func _steaming_for(item_id: String) -> bool:
	for sl in steamer_slots:
		if String(sl.get("state", "")) == "steaming" and String(sl.get("item_id", "")) == item_id:
			return true
	return false

func _can_steam(item_id: String) -> bool:
	if not _orderable_items().has(item_id):
		return false
	if _free_slot() < 0:
		return false
	var it := _item(item_id)
	if it.is_empty():
		return false
	var cost: Dictionary = it.get("cost", {})
	return sellable_egg() >= int(cost.get("egg", 0)) and sellable_meat() >= int(cost.get("meat", 0))

func _start_steam(item_id: String) -> bool:
	if phase != Phase.SERVICE or not choice.is_empty():
		return false
	if not _orderable_items().has(item_id):
		_flash("No %s left today." % _item_name(item_id))
		return false
	var slot := _free_slot()
	if slot < 0:
		_flash("All warmers busy — wait for a free slot")
		return false
	var it := _item(item_id)
	if it.is_empty():
		return false
	var cost: Dictionary = it.get("cost", {})
	var need_egg := int(cost.get("egg", 0))
	var need_meat := int(cost.get("meat", 0))
	if sellable_egg() < need_egg or sellable_meat() < need_meat:
		var what := "Egg" if sellable_egg() < need_egg else "Bacon"
		_flash("Out of %s — cannot cook %s." % [what, _item_name(item_id)])
		return false
	stock_egg -= need_egg
	stock_meat -= need_meat
	var total := _steam_time(item_id)
	steamer_slots[slot] = {"state": "steaming", "item_id": item_id, "t_left": total, "t_total": total}
	_sfx("tick")
	_sync_ui()
	return true

func _next_needed(c: Dictionary) -> String:
	var needs := _unmet_needs(c)
	return String(needs[0]) if not needs.is_empty() else ""

## 空格键：队首优先；队首缺料或已在蒸时，依次向后找第一个可蒸的客人所需品项。
func _urgent_need() -> String:
	for c in queue:
		for id in _unmet_needs(c):
			if _steaming_for(id):
				continue
			if _can_steam(id):
				return id
	return ""

## 出餐扫描：从队首向后找第一个“整单都能从打包区出”的客人；不拆单、不阻塞。
func _auto_serve_ready() -> void:
	while not queue.is_empty():
		var idx := -1
		for i in range(queue.size()):
			if _order_fulfillable(queue[i]):
				idx = i
				break
		if idx < 0:
			return
		var c: Dictionary = queue[idx]
		queue.remove_at(idx)
		_serve_customer(c)

## 整单出餐：一次扣打包区、加收入、记账，再送客。
func _serve_customer(c: Dictionary) -> void:
	var total := 0
	for id in item_ids:
		var need := int(c["order"].get(id, 0)) - int(c["served"].get(id, 0))
		if need <= 0:
			continue
		var take := mini(need, _packed_count(String(id)))
		if take <= 0:
			continue
		packed[String(id)] = _packed_count(String(id)) - take
		c["served"][id] = int(c["served"].get(id, 0)) + take
		var price := _sale_price(String(id))
		var amount := price * take
		money += amount
		income += amount
		sold += take
		total += amount
		sold_by_item[id] = int(sold_by_item.get(id, 0)) + take
		windows_lit = mini(int(balance.get("customers", 12)), windows_lit + take)
		_line("%s: %s ×%d" % [c["name"], _item_name(String(id)), take], amount, String(id))
	c["hop"] = 0.18
	if total > 0:
		_sfx("coin")
		floaters.append({"text": "+" + _yuan(total), "pos": Vector2(520.0, 430.0), "t": 0.0, "color": C_GOOD})
	if not goal_done and sold >= target:
		goal_done = true
		_flash("Today's goal reached.")
		_sfx("goal")
	_finish_customer(c)

func _finish_customer(c: Dictionary) -> void:
	served_count += 1
	total_wait += float(c.get("max_patience", 12.0)) - maxf(0.0, float(c.get("patience", 0.0)))
	if String(c["kind"]) == "student":
		student_met = true
		student_served_today = true
	rep = clampf(rep + _b("serve_rep_base", 0.05) + _price_rep_delta(), 0.0, 5.0)
	var ck := String(c["kind"])
	if ck != "generic" and ck != "extra":
		level_guest_served[ck] = int(level_guest_served.get(ck, 0)) + 1
	if ck == "chen" and not chen_met:
		chen_met = true
		chen_lost = false
		var cdef := _guest_def("chen")
		story_log.append("Day %d: %s" % [day, String(cdef.get("met_text", "Nurse Chen remembers your cart."))])
	if rng.randf() < _b("tip_chance", 0.08) + familiar_tip_today:
		var tip := _b_fen("tip_amount", 2.0)
		money += tip
		income += tip
		_line("Tip", tip)

func _leave_reason(c: Dictionary) -> String:
	var need := _next_needed(c)
	if need == "":
		return "late"
	var cost: Dictionary = _item(need).get("cost", {})
	if sellable_egg() < int(cost.get("egg", 0)) or sellable_meat() < int(cost.get("meat", 0)):
		return "no_stock"
	if _steaming_for(need):
		return "late"
	if _free_slot() < 0:
		return "steamer_full"
	if _packed_total() > 0:
		return "wrong_ready"
	return "late"

func _leave_customer(c: Dictionary) -> void:
	var reason := _leave_reason(c)
	if String(c.get("kind", "")) == "chen" and not chen_lost:
		chen_lost = true
		chen_met = false
		var cdef := _guest_def("chen")
		story_log.append("Day %d: %s" % [day, String(cdef.get("lost_text", "Nurse Chen didn't get hers and never came back."))])
	stockout_reasons[reason] = int(stockout_reasons.get(reason, 0)) + 1
	stockouts += 1
	rep = maxf(0.0, rep - _b("leave_rep", 0.4))
	var label: String = String({"no_stock": "No stock", "steamer_full": "Warmers full", "wrong_ready": "Wrong order", "late": "Too late"}.get(reason, reason))
	_line("%s gave up and left" % c["name"], 0)
	story_log.append("Day %d: %s gave up and left (%s)." % [day, c["name"], label])
	floaters.append({"text": label, "pos": Vector2(520.0, 430.0), "t": 0.0, "color": C_SEAL})
	_sfx("leave")
	for i in range(queue.size()):
		if is_same(queue[i], c):
			queue.remove_at(i)
			break
	_sync_ui()

func _steamer_status_text(compact: bool = false) -> String:
	var parts: Array = []
	for sl in steamer_slots:
		var st := String(sl.get("state", "empty"))
		var nm := _item_short(String(sl.get("item_id", "")))
		if st == "steaming":
			parts.append("%s cooking" % nm)
		else:
			parts.append("empty")
	if compact:
		return "Warmer " + "·".join(parts) + " | to-go %d" % _packed_total()
	return "Warmer: " + "·".join(parts) + " | to-go " + _packed_detail()

## 打包区明细：蛋肠2 肉肠1；空时返回 "0"。太长时外层退回只显示总数。
func _packed_detail() -> String:
	var parts: Array = []
	for id in item_ids:
		var n := _packed_count(String(id))
		if n > 0:
			parts.append("%s×%d" % [_item_short(String(id)), n])
	if parts.is_empty():
		return "0"
	var detail := " ".join(parts)
	return detail if detail.length() <= 16 else str(_packed_total())

func _item_short(id: String) -> String:
	var it := _item(id)
	if it.is_empty():
		return ""
	return String(it.get("short", it.get("name", id)))

func _build_customers() -> void:
	arrivals = []
	var total := _forecast()
	for i in range(total):
		arrivals.append({"kind": "generic"})
	for g in _active_guest_defs():
		var gid := String(g.get("id", ""))
		# 小陈断货即流失：一旦没等到，本关后面几天不再出现。
		if gid == "chen" and chen_lost:
			continue
		if _guest_appears(gid, day):
			_put_kind(arrivals, int(g.get("appear", {}).get("arrival_index", -1)), gid)
	# 熟客回馈（跨关记忆）：本关首次光顾时多带 1 位街坊，当天小费概率略高。
	var familiar_extra := 0
	for gid in familiar_guests:
		if bool(familiar_bonus_used.get(gid, false)) or not _guest_appears(String(gid), day):
			continue
		familiar_bonus_used[gid] = true
		familiar_extra += maxi(0, int(carryover_cfg.get("familiar_extra_customers", 1)))
		familiar_tip_today = maxf(familiar_tip_today, float(carryover_cfg.get("familiar_tip_bonus", 0.05)))
	for i in range(familiar_extra):
		arrivals.append({"kind": "extra"})
	if day == 3:
		# 每个兑现过的街坊承诺，第 3 天多带 2 位街坊。
		for a in accepted:
			if int(a.get("days_done", 0)) > 0:
				arrivals.append({"kind": "extra"})
				arrivals.append({"kind": "extra"})
	var weights := _menu_weights()
	for c in arrivals:
		var kind := String(c["kind"])
		var nm := ""
		var order := _empty_order()
		var g := _guest_def(kind)
		if not g.is_empty():
			nm = String(g.get("name", kind))
			var fixed: Dictionary = g.get("order", {})
			for fid in fixed:
				order[String(fid)] = int(fixed[fid])
			if kind == "student":
				order["egg"] = 2 if egg_price <= 400 else 1
		else:
			nm = NAMES[rng.randi_range(0, NAMES.size() - 1)]
			c["sprite"] = "abcdef".substr(sprite_seq % 6, 1)
			sprite_seq += 1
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
	if shot_path == "":
		t += delta  # 截图时冻结蒸汽相位，保证同一状态逐字节可复现
	var scaled := delta * sim_speed
	if flash_t > 0.0:
		flash_t -= scaled
	for i in range(floaters.size() - 1, -1, -1):
		floaters[i]["t"] = float(floaters[i]["t"]) + delta
		if float(floaters[i]["t"]) > 0.7:
			floaters.remove_at(i)
	for c in queue:
		if float(c.get("hop", 0.0)) > 0.0:
			c["hop"] = maxf(0.0, float(c["hop"]) - delta)
	var portrait := get_window().size.x < get_window().size.y
	# --shot 时冻结营业推进：截图的姿态由 _prepare_shot_state() 确定性摆好，
	# 避免多等一两帧导致耐心条/队列随帧率漂移（只影响截图，不影响正常游玩）。
	if phase == Phase.SERVICE and choice.is_empty() and not portrait and shot_path == "":
		_service_update(scaled)
	_sync_stage()
	queue_redraw()

func _service_update(delta: float) -> void:
	# 1) 蒸制推进：蒸好立即移出蒸笼格，进入打包区
	for sl in steamer_slots:
		if String(sl.get("state", "")) == "steaming":
			sl["t_left"] = float(sl.get("t_left", 0.0)) - delta
			if float(sl["t_left"]) <= 0.0:
				_pack_item(String(sl.get("item_id", "")))
				sl["state"] = "empty"
				sl["item_id"] = ""
				sl["t_left"] = 0.0
				sl["t_total"] = 0.0
	# 2) 利用率
	var busy := 0
	for sl in steamer_slots:
		if String(sl.get("state", "")) != "empty":
			busy += 1
	steamer_busy_time += delta * float(busy)
	steamer_time_total += delta * float(_slots())
	# 3) 打包区出餐：队首向后扫描，第一个能整单出的先出
	_auto_serve_ready()
	# 4) 到客
	spawn_t -= delta
	if spawn_t <= 0.0 and not arrivals.is_empty() and queue.size() < 3:
		_spawn_next()
		spawn_t = _b("gap", 2.0) * gap_mul
	if not choice.is_empty():
		return
	# 5) 耐心：每位客人各自倒计时，谁先耗尽谁先走
	if not queue.is_empty():
		var leaving: Array = []
		for c in queue:
			c["patience"] = float(c["patience"]) - delta
			if float(c["patience"]) <= 0.0:
				leaving.append(c)
		for c in leaving:
			_leave_customer(c)
	# 6) 结束
	if arrivals.is_empty() and queue.is_empty():
		_end_service()

func _spawn_next() -> void:
	if arrivals.is_empty():
		return
	queue.append(arrivals.pop_front())
	# 新客人入队时若打包区已能整单满足，当场出餐。
	_auto_serve_ready()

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
		"reserve":
			choice = {}
			if i == 1:
				reserve_confirmed = true
				_do_open_shop()
			return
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
					_line("Rush fee", cash)
				story_log.append("Day %d: %s — chose '%s'." % [day, morning_event.get("name", ""), opts[i].get("label", "")])
	choice = {}

func _serve(item_id: String) -> void:
	_start_steam(item_id)

func _end_service() -> void:
	waste_units = 0
	waste_cost = 0
	# 打包区未售 + 收摊时还在笼里蒸的，都算已消耗原料的浪费。
	for id in packed:
		var n := int(packed[id])
		if n <= 0:
			continue
		waste_units += n
		waste_cost += n * _item_cost(String(id))
	for sl in steamer_slots:
		if String(sl.get("state", "")) == "steaming":
			waste_units += 1
			waste_cost += _item_cost(String(sl.get("item_id", "")))
		sl["state"] = "empty"
		sl["item_id"] = ""
		sl["t_left"] = 0.0
		sl["t_total"] = 0.0
	packed = {}
	_settle_guest_commitments()
	run_income += income
	run_cost += cost
	run_sold += sold
	leftover = stock_egg + stock_meat + waste_units
	leftover_cost = stock_egg * _unit_cost("egg") + stock_meat * _unit_cost("meat") + waste_cost
	if leftover > 0:
		_line("Leftover: egg %d / bacon %d · %d to-go unsold · wasted %s" % [stock_egg, stock_meat, waste_units, _yuan(leftover_cost)], 0)
	_settle_commitment()
	if not level_cfg.is_empty():
		level_day_stockouts.append(int(stockouts))
		level_day_events.append(String(morning_event.get("id", "clear")))
		level_day_rep.append(rep)
		level_days_done += 1
	_generate_forecast()
	_sfx("settle")
	phase = Phase.SETTLE
	_sync_ui()

# ---- 每日承诺（三选一） ------------------------------------------------------------------

func _commitment() -> Dictionary:
	for c in content.get("daily_commitments", []):
		if String(c.get("id", "")) == daily_commitment_id:
			return c
	return {}

func _commitment_by_id(id: String) -> Dictionary:
	for c in content.get("daily_commitments", []):
		if String(c.get("id", "")) == id:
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
		return "Bonus %s" % _yuan(_commit_reward_amount("commit_volume_cash", int(reward["cash"])))
	if reward.has("rent_cut"):
		return "Rent −%s" % _yuan(_commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"])))
	if reward.has("rep"):
		return "Rep +%.1f" % float(reward["rep"])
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

# ---- 街坊承诺与预留（v2 M-B1） ------------------------------------------------------------

func _guest_commitment(id: String) -> Dictionary:
	for c in guest_commitment_defs:
		if String(c.get("id", "")) == id:
			return c
	return {}

func _guest_def(id: String) -> Dictionary:
	for g in (content.get("guests", []) if content.get("guests", []) is Array else []):
		if g is Dictionary and String(g.get("id", "")) == id:
			return g
	return {}


## 本关启用的街坊定义；旧单局返回非 level_only 的常驻街坊。
func _active_guest_defs() -> Array:
	var out: Array = []
	for g in (content.get("guests", []) if content.get("guests", []) is Array else []):
		if not (g is Dictionary):
			continue
		if is_guest_enabled(String(g.get("id", ""))):
			out.append(g)
	return out


func is_guest_enabled(gid: String) -> bool:
	if level_cfg.is_empty():
		return not bool(_guest_def(gid).get("level_only", false))
	var enabled: Array = level_cfg.get("enabled_guests", [])
	return enabled.has(gid)

func _accept_option(c: Dictionary) -> Dictionary:
	var opts: Array = c.get("options", [])
	for o in opts:
		if String(o.get("id", "")) == "accept":
			return o
	return opts[0] if not opts.is_empty() else {}

func _decline_option(c: Dictionary) -> Dictionary:
	var opts: Array = c.get("options", [])
	for o in opts:
		if String(o.get("id", "")) == "decline":
			return o
	return opts[1] if opts.size() > 1 else {}

func _guest_name(c: Dictionary) -> String:
	var gid := String(c.get("guest_id", ""))
	return String(_guest_def(gid).get("name", gid))

## 允许用承诺 id 或街坊 id 指代一条承诺（econ_sim 的策略表用街坊 id）。
func _resolve_commitment_id(id: String) -> String:
	if not _guest_commitment(id).is_empty():
		return id
	for c in guest_commitment_defs:
		if String(c.get("guest_id", "")) == id:
			return String(c.get("id", ""))
	return id

func _accepted_entry(id: String) -> Dictionary:
	for a in accepted:
		if String(a.get("id", "")) == id:
			return a
	return {}

func is_accepted(id: String) -> bool:
	return not _accepted_entry(id).is_empty()

func is_declined(id: String) -> bool:
	return declined.has(id)

## 三态：accepted / done / broken；婉拒返回 declined，未决定返回空串。
func commitment_status(id: String) -> String:
	if is_declined(id):
		return "declined"
	var a := _accepted_entry(id)
	if a.is_empty():
		return ""
	if int(a.get("days_broken", 0)) > 0:
		return "broken"
	if int(a.get("days_done", 0)) > 0:
		return "done"
	return "accepted"

func can_accept_more() -> bool:
	return accepted.size() < 2

func accept_commitment(id: String) -> bool:
	id = _resolve_commitment_id(id)
	var c := _guest_commitment(id)
	if c.is_empty() or is_accepted(id):
		return false
	if not is_guest_enabled(String(c.get("guest_id", ""))):
		return false
	if not can_accept_more():
		_flash("You can take at most 2 promises.")
		return false
	if int(c.get("offer_day", 2)) != day:
		return false
	var opt := _accept_option(c)
	accepted.append({
		"id": id,
		"guest_id": String(c.get("guest_id", "")),
		"accepted_day": day,
		"days_done": 0,
		"days_broken": 0,
	})
	declined.erase(id)
	commit_log.append({"day": day, "kind": "accept", "guest": _guest_name(c), "label": String(opt.get("label", "")), "id": id})
	var loan: Dictionary = opt.get("loan", {})
	if loan.has("amount"):
		var amt := int(loan["amount"])
		money -= amt
		_line("Loan to %s" % _guest_name(c), -amt)
		story_log.append("Day %d: you spotted %s %s on credit." % [day, _guest_name(c), _yuan(amt)])
	_refresh_reserves()
	_sync_ui()
	return true

func decline_commitment(id: String) -> bool:
	id = _resolve_commitment_id(id)
	if is_accepted(id):
		return false
	if not declined.has(id):
		declined.append(id)
	_sync_ui()
	return true

func _refresh_reserves() -> void:
	var egg := 0
	var meat := 0
	for a in accepted:
		var opt := _accept_option(_guest_commitment(String(a.get("id", ""))))
		var res: Dictionary = opt.get("reserve", {})
		egg += int(res.get("egg", 0))
		meat += int(res.get("meat", 0))
	reserved_egg = egg
	reserved_meat = meat

func sellable_egg() -> int:
	return maxi(0, stock_egg - reserved_egg)

func sellable_meat() -> int:
	return maxi(0, stock_meat - reserved_meat)

func _guest_needing(kind: String) -> String:
	for a in accepted:
		var c := _guest_commitment(String(a.get("id", "")))
		var opt := _accept_option(c)
		var res: Dictionary = opt.get("reserve", {})
		if int(res.get(kind, 0)) > 0:
			return _guest_name(c)
	return ""

func reserve_shortfall() -> Array:
	var out: Array = []
	if stock_egg < reserved_egg:
		out.append({"kind": "egg", "label": "Egg", "need": reserved_egg - stock_egg, "name": _guest_needing("egg")})
	if stock_meat < reserved_meat:
		out.append({"kind": "meat", "label": "Bacon", "need": reserved_meat - stock_meat, "name": _guest_needing("meat")})
	return out

func reserve_line() -> String:
	if accepted.is_empty():
		return ""
	return "Held egg %d · bacon %d | sell egg %d · bacon %d" % [reserved_egg, reserved_meat, sellable_egg(), sellable_meat()]

func _sale_price(id: String) -> int:
	var p := int(prices.get(id, 0))
	if id == "egg" and day == 2 and is_accepted("student_exam_discount"):
		var opt := _accept_option(_guest_commitment("student_exam_discount"))
		var d: Dictionary = opt.get("discount", {})
		if String(d.get("item", "")) == id and int(d.get("day", 0)) == day:
			p = maxi(0, p - int(d.get("amount", 0)))
	return p

func _mark_commitment(a: Dictionary, ok: bool) -> void:
	a["last_ok"] = ok
	a["last_day"] = day
	if ok:
		a["days_done"] = int(a.get("days_done", 0)) + 1
		commitments_done += 1
	else:
		a["days_broken"] = int(a.get("days_broken", 0)) + 1
		commitments_broken += 1

func _settle_guest_commitments() -> void:
	for a in accepted:
		var c := _guest_commitment(String(a.get("id", "")))
		if c.is_empty():
			continue
		match String(c.get("guest_id", "")):
			"wang":
				_settle_wang(a, c)
			"zhou":
				_settle_zhou(a, c)
			"student":
				if day == 2:
					_settle_student(a, c)
			"li":
				if day == 3:
					_settle_li(a, c)
	_refresh_reserves()

func _settle_wang(a: Dictionary, c: Dictionary) -> void:
	var nm := _guest_name(c)
	if stock_egg >= 1:
		stock_egg -= 1
		_mark_commitment(a, true)
		memory_gift = true
		var reward: Dictionary = c.get("reward", {})
		rep = minf(5.0, rep + float(reward.get("rep", 0.0)))
		_line("%s: held egg bagel" % nm, 0)
		story_log.append("Day %d: %s" % [day, c.get("settle_text_fulfill", "")])
		commit_log.append({"day": day, "kind": "fulfill", "guest": nm, "text": String(c.get("settle_text_fulfill", ""))})
	else:
		_mark_commitment(a, false)
		var breach: Dictionary = c.get("breach", {})
		rep = maxf(0.0, rep + float(breach.get("rep", 0.0)))
		_line("%s: no egg held" % nm, 0)
		story_log.append("Day %d: %s" % [day, c.get("settle_text_breach", "")])
		commit_log.append({"day": day, "kind": "breach", "guest": nm, "text": String(c.get("settle_text_breach", ""))})

func _settle_zhou(a: Dictionary, c: Dictionary) -> void:
	var nm := _guest_name(c)
	var opt := _accept_option(c)
	var res: Dictionary = opt.get("reserve", {})
	var want := maxi(1, mini(int(res.get("egg", 5)), int(res.get("meat", 5))))
	var n := mini(want, mini(stock_egg, stock_meat))
	var unit := maxi(0, mixed_price - 100)
	if n > 0:
		stock_egg -= n
		stock_meat -= n
		var amt := n * unit
		money += amt
		income += amt
		sold += n
		sold_by_item["mixed"] = int(sold_by_item.get("mixed", 0)) + n
		_line("%s: BEC ×%d (wholesale)" % [nm, n], amt, "mixed")
	if n >= want:
		_mark_commitment(a, true)
		zhou_paid = true
		var reward: Dictionary = c.get("reward", {})
		rep = minf(5.0, rep + float(reward.get("rep", 0.0)))
		story_log.append("Day %d: %s" % [day, c.get("settle_text_fulfill", "")])
		commit_log.append({"day": day, "kind": "fulfill", "guest": nm, "text": String(c.get("settle_text_fulfill", ""))})
	else:
		_mark_commitment(a, false)
		var breach: Dictionary = c.get("breach", {})
		rep = maxf(0.0, rep + float(breach.get("rep", 0.0)))
		var btxt := String(c.get("settle_text_breach", "")).replace("{n}", str(n))
		story_log.append("Day %d: %s" % [day, btxt])
		commit_log.append({"day": day, "kind": "breach", "guest": nm, "text": btxt})

func _settle_student(a: Dictionary, c: Dictionary) -> void:
	_mark_commitment(a, student_served_today)
	if student_served_today:
		story_log.append("Day %d: %s" % [day, c.get("settle_text_fulfill", "")])
		commit_log.append({"day": day, "kind": "fulfill", "guest": _guest_name(c), "text": String(c.get("settle_text_fulfill", ""))})

func _settle_li(a: Dictionary, c: Dictionary) -> void:
	var opt := _accept_option(c)
	var loan: Dictionary = opt.get("loan", {})
	var amt := int(loan.get("repay", 0))
	money += amt
	income += amt
	_line("Leo: repayment", amt)
	_mark_commitment(a, true)
	story_log.append("Day %d: %s" % [day, c.get("settle_text_fulfill", "")])
	commit_log.append({"day": day, "kind": "fulfill", "guest": _guest_name(c), "text": String(c.get("settle_text_fulfill", ""))})

func _generate_forecast() -> void:
	forecast_event_id = ""
	forecast_text = ""
	if not level_cfg.is_empty() and not bool(level_cfg.get("enable_forecast", false)):
		pending_event_id = ""
		return
	if day >= days_total():
		pending_event_id = ""
		return
	var pool := _event_pool(day + 1)
	var true_id := String(pool[rng.randi_range(0, pool.size() - 1)])
	pending_event_id = true_id
	var report_id := true_id
	if rng.randf() >= float(forecast_cfg.get("accuracy", 0.7)):
		var fpool: Array = forecast_cfg.get("pool", ["rain", "cold", "clear"])
		var others: Array = []
		for x in fpool:
			if String(x) != true_id:
				others.append(String(x))
		if not others.is_empty():
			report_id = String(others[rng.randi_range(0, others.size() - 1)])
	forecast_event_id = report_id
	forecast_text = _forecast_line(report_id)

func _forecast_line(id: String) -> String:
	var texts: Dictionary = forecast_cfg.get("texts", {})
	if texts.has(id) and texts[id] is Array and not (texts[id] as Array).is_empty():
		var arr: Array = texts[id]
		return String(arr[rng.randi_range(0, arr.size() - 1)])
	var t := String(_event_info(id).get("forecast_text", ""))
	return t if t != "" else "Hard to say about tomorrow."

func _settle_commitment() -> void:
	if not is_commitments_enabled():
		return
	var c := _commitment()
	if c.is_empty():
		return
	var prog := _commit_progress(c)
	daily_commitment_done = bool(prog["done"])
	var cname := String(c.get("name", ""))
	var reward: Dictionary = c.get("reward", {})
	if daily_commitment_done:
		level_daily_commit_done += 1
		if reward.has("cash"):
			var amt := _commit_reward_amount("commit_volume_cash", int(reward["cash"]))
			money += amt
			_line("Daily vow: %s done" % cname, amt)
			story_log.append("Day %d: daily vow '%s' kept — earned %s." % [day, cname, _yuan(amt)])
		elif reward.has("rent_cut"):
			var cut := _commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"]))
			rent_cut += cut
			_line("Daily vow: %s done" % cname, 0)
			story_log.append("Day %d: zero stockouts today — rent cut by %s." % [day, _yuan(cut)])
		elif reward.has("rep"):
			rep = minf(5.0, rep + float(reward["rep"]))
			_line("Daily vow: %s done" % cname, 0)
			story_log.append("Day %d: daily vow '%s' kept — reputation up." % [day, cname])
	else:
		_line("Daily vow: %s missed" % cname, 0)
		story_log.append("Day %d: daily vow '%s' missed." % [day, cname])

func _after_settle() -> void:
	if day < days_total():
		day += 1
		_prepare_day()
		phase = Phase.PREP
		_sync_ui()
		return
	if not level_cfg.is_empty():
		_finish_level()
		return
	var rent := maxi(0, _b_fen("rent", 105.0) - rent_cut)
	if money >= rent:
		money -= rent
		rent_paid = true
		story_log.append("Day %d: you made the rent %s." % [day, _yuan(rent)])
		_finish()
	else:
		story_log.append("Day %d: rent still short %s." % [day, _yuan(rent - money)])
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
	_line("Neighbors chipped in" if grant else "Extra tip from a regular", amt)
	story_log.append("Day %d: short on cash — %s %s (starter protection %d/2)." % [day, "neighbors chipped in" if grant else "a regular tipped extra", _yuan(amt), protection])
	if money >= rent:
		money -= rent
		rent_paid = true
		_finish()
	elif protection < 2:
		_protection(rent)
	else:
		_finish()
	_sync_ui()

## 按当前 rent_paid / 承诺记录挑一个结局（旧单局与 1-6 章节终局共用）。
func _pick_ending() -> Dictionary:
	var best: Dictionary = {}
	var best_p := -2147483647
	for e in content.get("endings", []):
		if not _ending_matches(e.get("conditions", {})):
			continue
		var p := int(e.get("priority", 0))
		if p > best_p:
			best_p = p
			best = e
	if best.is_empty():
		best = {"id": "fold", "title": "Closed Up", "para": "You packed up {shop}.", "identity": "Ordinary Joe"}
	return best


func _finish() -> void:
	var best := _pick_ending()
	ending = String(best.get("id", "fold"))
	ending_title = String(best.get("title", "Ending"))
	ending_para = String(best.get("para", "")).replace("{shop}", shop_name)
	ending_identity = String(best.get("identity", ""))
	if ending_identity == "":
		ending_identity = _identity_by_style()
	ending_readback = _build_readback()
	phase = Phase.ENDING
	_sync_ui()

func _ending_matches(cond: Dictionary) -> bool:
	if cond.has("rent_paid") and bool(cond["rent_paid"]) != rent_paid:
		return false
	if cond.has("commitments_done_min") and commitments_done < int(cond["commitments_done_min"]):
		return false
	if cond.has("commitments_broken_min") and commitments_broken < int(cond["commitments_broken_min"]):
		return false
	return true

func _identity_by_style() -> String:
	if commitments_done >= 2 and commitments_done > commitments_broken:
		return "Craftsperson"
	if commitments_broken >= 2 and commitments_broken >= commitments_done:
		return "Business Mind"
	return "Ordinary Joe"

func _ending_conclusion(conclusion_id: String = "") -> String:
	var eid := ending if conclusion_id == "" else conclusion_id
	match eid:
		"kept_by_street":
			return "Rent unpaid — but the neighborhood spoke up for you."
		"keep_promise":
			return "You made the rent — and the street remembers you."
		"shrewd":
			return "Rent paid, but the promises slipped — you were just passing through."
		"survive":
			return "Rent paid, but the neighborhood doesn't really know you yet."
		_:
			return "Rent unpaid — the cart is closed."

## 3 条因果链：第 X 天你做 A → 第 Y 天 B 发生 → 所以结局是 C。
func _build_readback(conclusion_id: String = "") -> Array:
	var out: Array = []
	var first_accept: Dictionary = {}
	var last_outcome: Dictionary = {}
	for e in commit_log:
		var kind := String(e.get("kind", ""))
		if kind == "accept" and first_accept.is_empty():
			first_accept = e
		elif kind == "fulfill" or kind == "breach":
			last_outcome = e
	if not first_accept.is_empty():
		out.append("Day %d: you promised %s — %s." % [int(first_accept.get("day", 0)), first_accept.get("guest", ""), first_accept.get("label", "")])
	else:
		out.append("Day 1: '%s' opened — you kept the books straight and promised nothing." % shop_name)
	if not last_outcome.is_empty():
		out.append("Day %d: %s" % [int(last_outcome.get("day", 0)), last_outcome.get("text", "")])
	else:
		out.append("Day %d: sold %d items over three days, gross %s." % [day, run_sold, _signed(run_income - run_cost)])
	out.append("So: %s" % _ending_conclusion(conclusion_id))
	return out

func _street_axis() -> String:
	var parts: Array = []
	for a in accepted:
		var cid := String(a.get("id", ""))
		var st := commitment_status(cid)
		if st == "" or st == "declined":
			continue
		parts.append("%s %s" % [_guest_name(_guest_commitment(cid)), {"done": "remembers you", "broken": "Missed", "accepted": "waiting"}.get(st, "")])
	if parts.is_empty():
		parts.append("The street has not remembered you yet")
	return "Street: %s · rep %.1f" % [" · ".join(parts), rep]

func sold_total_today() -> int:
	return int(sold)

func _line(text: String, amt: int, item := "") -> void:
	day_lines.append({"text": text, "amt": amt, "item": item})

func _flash(text: String) -> void:
	flash = text
	flash_t = 2.4
	if ui:
		ui.show_toast(text)

func _yuan(fen: int) -> String:
	return "$%.2f" % (float(fen) / 100.0)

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
				if has_levels():
					open_level_select()
				else:
					_to_prep()
		Phase.LEVEL_SELECT:
			if k == KEY_UP or k == KEY_W:
				move_level_select(-1)
			elif k == KEY_DOWN or k == KEY_S:
				move_level_select(1)
			elif k == KEY_ENTER or k == KEY_SPACE:
				start_selected_level()
			elif k == KEY_ESCAPE:
				phase = Phase.TITLE
				_sync_ui()
			elif k >= KEY_1 and k <= KEY_6:
				select_level(k - KEY_1)
		Phase.LEVEL_END:
			var nid := String(level_result.get("next_level", ""))
			if k == KEY_ENTER or k == KEY_SPACE or k == KEY_1:
				if bool(level_result.get("cleared", false)) and nid != "":
					enter_next_level()
				elif not bool(level_result.get("cleared", false)):
					retry_level()
				else:
					open_level_select()
			elif k == KEY_R:
				retry_level()
			elif k == KEY_L or k == KEY_ESCAPE:
				open_level_select()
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
		for it in _orderable_items():
			if String(_item(it).get("serve_key", "")) == code:
				_start_steam(String(it))
				return
		return
	if k == KEY_SPACE and not queue.is_empty():
		var urgent := _urgent_need()
		if urgent != "":
			_start_steam(urgent)
		elif _free_slot() < 0:
			_flash("All warmers busy — wait for a free slot")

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
	# 英文按词换行；单个词超宽或文本不含空格（中文）时退回逐字折行
	var out := []
	var cur := ""
	var units: Array = s.split(" ", false) if s.find(" ") >= 0 else s.split("")
	for k in range(units.size()):
		var unit := String(units[k])
		var piece := unit if cur == "" else (" " + unit if s.find(" ") >= 0 else unit)
		var test := cur + piece
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w and cur != "":
			out.append(cur)
			cur = unit
			# 超长单词再逐字拆
			while font.get_string_size(cur, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w and cur.length() > 1:
				var cut := cur.length() - 1
				while cut > 1 and font.get_string_size(cur.substr(0, cut), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w:
					cut -= 1
				out.append(cur.substr(0, cut))
				cur = cur.substr(cut)
		else:
			cur = test
	if cur != "":
		out.append(cur)
	return out

func _draw() -> void:
	match phase:
		Phase.TITLE:
			_draw_title()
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
		Phase.LEVEL_SELECT:
			_draw_street(false)
		Phase.LEVEL_END:
			_draw_street(true)

func _draw_street(dim: bool) -> void:
	if stage != null:
		# HD-2D：3D 街景铺在 840×720 的世界区（右侧 440 被账本压住）
		var tex := stage.get_texture()
		draw_texture_rect(tex, Rect2(0, 0, Stage3D.WORLD_W, H), false)
		# 标题 / 对账卡这类没有账本遮挡的画面：把右侧 440 用镜像街景补齐，避免一条空白灰带
		var extra := W - Stage3D.WORLD_W
		draw_set_transform(Vector2(2.0 * Stage3D.WORLD_W, 0.0), 0.0, Vector2(-1.0, 1.0))
		draw_texture_rect_region(tex, Rect2(Stage3D.WORLD_W - extra, 0, extra, H), Rect2(Stage3D.WORLD_W - extra, 0, extra, H))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if weather == "rain":
			_draw_rain(W)
		if dim:
			draw_rect(Rect2(0, 0, W, H), Color(0.04, 0.07, 0.11, 0.22))
		return
	var vw := get_viewport_rect().size.x
	_draw_sky(vw, 440.0)
	var blds := [[0, 184, 144], [144, 244, 112], [256, 144, 172], [428, 284, 124], [552, 208, 148], [700, 264, 116]]
	for b in blds:
		var top: float = 440.0 - float(b[1])
		draw_rect(Rect2(b[0], top, b[2], b[1]), C_BLDG)
		draw_rect(Rect2(b[0], top, b[2], 6), Color("#26334a"))
		# 重复元素 1：窗台线
		draw_rect(Rect2(b[0], top + 18, b[2], 2), Color(0.12, 0.16, 0.24, 0.55))
		# 重复元素 2：空调外机
		draw_rect(Rect2(b[0] + b[2] - 34, top + 40, 20, 13), Color("#56657a"))
		draw_rect(Rect2(b[0] + b[2] - 34, top + 40, 20, 13), Color("#2a3748"), false, 1.0)
		draw_rect(Rect2(b[0] + b[2] - 34, top + 45, 12, 1), Color("#3e4c61"))
		# 重复元素 3：晾衣杆
		if int(b[2]) >= 144:
			var ly := top + 78.0
			draw_line(Vector2(b[0] + 10, ly), Vector2(b[0] + b[2] - 10, ly), Color("#2a3748"), 1.0)
			var cloths := [Color("#c8402a"), Color("#f2e8d5"), Color("#2f7f8a")]
			for j in range(3):
				draw_rect(Rect2(b[0] + 22 + j * 26, ly + 1, 11, 13), cloths[j])
	var wins := [[28, 304], [68, 304], [28, 356], [68, 356], [172, 264], [172, 316], [292, 244], [328, 244], [292, 300], [444, 224], [480, 224], [444, 284], [576, 264], [612, 264], [732, 236], [768, 236]]
	for i in range(wins.size()):
		var on := i < windows_lit
		draw_rect(Rect2(wins[i][0], wins[i][1], 16, 20), C_WIN_ON if on else C_WIN_OFF)
	draw_rect(Rect2(0, 440, vw, 280), C_ROAD)
	draw_rect(Rect2(0, 440, vw, 6), Color("#6a7684"))
	_draw_light_pool()
	_draw_cart()
	_draw_windows_glow()
	if weather == "rain":
		_draw_rain(vw)
	if dim:
		draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.22))

## 雨天：两层斜雨线 + 地面反光条（t 在截图时冻结，保证可复现）。
func _draw_rain(vw: float) -> void:
	var layers := [
		{"n": 44, "len": 12.0, "alpha": 0.10, "speed": 620.0, "dx": 0.32},
		{"n": 30, "len": 22.0, "alpha": 0.16, "speed": 980.0, "dx": 0.36},
	]
	for layer in layers:
		var n := int(layer["n"])
		var ln := float(layer["len"])
		var speed := float(layer["speed"])
		var dx := float(layer["dx"])
		for i in range(n):
			var x := fmod(float(i) * 37.0 + t * 70.0, vw + 40.0) - 20.0
			var y := fmod(float(i) * 53.0 + t * speed, 760.0) - 20.0
			draw_line(Vector2(x, y), Vector2(x - ln * dx, y + ln), Color(0.82, 0.88, 0.95, float(layer["alpha"])), 1.0)
	# 地面反光：横向湿光条
	for i in range(8):
		var ry := 500.0 + float(i) * 20.0
		var rx := 120.0 + float((i * 137) % 640)
		var rw := 90.0 + float((i * 41) % 110)
		draw_rect(Rect2(rx, ry, rw, 2), Color(0.85, 0.9, 1.0, 0.05))
	for i in range(3):
		draw_rect(Rect2(200.0 + i * 150.0, 560, 40, 60), Color(0.85, 0.9, 1.0, 0.03))

func _draw_sky(vw: float, h: float) -> void:
	# 3 段渐变：冷顶 → 中间灰蓝 → 地平暖带
	var steps := 18
	var mid_y := 250.0
	for i in range(steps):
		var y0 := mid_y * float(i) / float(steps)
		var y1 := mid_y * float(i + 1) / float(steps)
		draw_rect(Rect2(0, y0, vw, y1 - y0 + 1), C_SKY_TOP.lerp(C_SKY_MID, float(i) / float(steps)))
	for i in range(steps):
		var t0 := float(i) / float(steps)
		var y0 := mid_y + (h - mid_y) * t0
		var y1 := mid_y + (h - mid_y) * float(i + 1) / float(steps)
		draw_rect(Rect2(0, y0, vw, y1 - y0 + 1), C_SKY_MID.lerp(C_SKY_WARM, t0))

func _ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(28):
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, color)

func _draw_light_pool() -> void:
	_ellipse(Vector2(250, 612), Vector2(210, 46), Color(1.0, 0.78, 0.43, 0.10))
	_ellipse(Vector2(250, 612), Vector2(140, 30), Color(1.0, 0.78, 0.43, 0.10))

func _draw_windows_glow() -> void:
	for i in range(windows_lit):
		var wins := [[28, 304], [68, 304], [28, 356], [68, 356], [172, 264], [172, 316], [292, 244], [328, 244], [292, 300], [444, 224], [480, 224], [444, 284], [576, 264], [612, 264], [732, 236], [768, 236]]
		if i < wins.size():
			draw_rect(Rect2(wins[i][0] - 4, wins[i][1] - 4, 24, 28), Color(1.0, 0.7, 0.37, 0.14))

func _draw_cart() -> void:
	_ellipse(Vector2(240, 610), Vector2(150, 16), Color(0, 0, 0, 0.30))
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
	var sign_size := 22
	while sign_size > 11 and font.get_string_size(shop_name, HORIZONTAL_ALIGNMENT_LEFT, -1, sign_size).x > 80.0:
		sign_size -= 2
	_text(Vector2(164, 480), shop_name, sign_size, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_steamer()
	_draw_packed()
	for i in range(3):
		draw_rect(Rect2(112 + i * 20, 480, 12, 20), C_CREAM)
		draw_rect(Rect2(114 + i * 20, 474, 8, 6), Color("#d8c8a8"))
	draw_rect(Rect2(360, 412, 4, 16), C_INK)
	draw_rect(Rect2(352, 428, 20, 12), Color("#ffd890"))
	draw_rect(Rect2(316, 428, 92, 96), Color(1.0, 0.78, 0.43, 0.10))
	# 3 段蒸汽
	for i in range(3):
		var phase := fmod(t * 0.75 + float(i) * 0.33, 1.0)
		var sx := 262.0 + float(i) * 14.0 + sin(t * 1.5 + float(i)) * 3.0
		var sy := 406.0 - phase * 48.0
		draw_circle(Vector2(sx, sy), 5.0 + phase * 5.0, Color(1, 1, 1, 0.22 * (1.0 - phase)))

func _draw_steamer() -> void:
	var sx := 236.0
	var sy := 460.0
	var offs := [Vector2(7, 8), Vector2(44, 8), Vector2(81, 8)]
	for i in range(_slots()):
		var sl: Dictionary = steamer_slots[i] if i < steamer_slots.size() else {"state": "empty"}
		var st := String(sl.get("state", "empty"))
		var tex = steamer_tex.get(st, null)
		if tex != null:
			draw_texture_rect(tex, Rect2(sx + offs[i].x, sy + offs[i].y, 32, 40), false)
		if st == "steaming":
			var prog := 1.0 - clampf(float(sl.get("t_left", 0.0)) / maxf(0.01, float(sl.get("t_total", 1.0))), 0.0, 1.0)
			var hh := 10.0 * prog
			draw_rect(Rect2(sx + offs[i].x + 11, sy + offs[i].y + 30 - hh, 10, hh), Color("#D8792A"))
	if steamer_tex.has("frame") and steamer_tex["frame"] != null:
		draw_texture_rect(steamer_tex["frame"], Rect2(sx, sy, 120, 56), false)
	# 蒸汽：确定性（截图时 t 冻结）
	for i in range(mini(_slots(), steamer_slots.size())):
		if String(steamer_slots[i].get("state", "")) != "steaming":
			continue
		for k in range(5):
			var ph := fmod(t * 1.1 + float(k) * 0.19 + float(i) * 0.31, 1.0)
			var wx: float = sx + float(offs[i].x) + 16.0 + sin(ph * TAU + float(i)) * 3.0
			var wy: float = sy + float(offs[i].y) - ph * 32.0
			var a := 0.45 * (1.0 - ph)
			var sz := 2 + int(ph * 2)
			draw_rect(Rect2(wx, wy, sz, sz), Color(1, 0.97, 0.91, a))

## 蒸笼下方的打包区角标：无货弱化显示「打包 0」，有货暖色显示「打包 N（明细）」。
func _draw_packed() -> void:
	var total := _packed_total()
	var box := Rect2(196, 520, 176, 30)
	if total > 0:
		draw_rect(box, C_CREAM)
		draw_rect(box, Color("#D8792A"), false, 2.0)
	else:
		draw_rect(box, Color(0.95, 0.91, 0.82, 0.35))
	var label := "To-go %d" % total
	var text := label
	if total > 0:
		var full := label + " (" + _packed_detail() + ")"
		if font.get_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= box.size.x - 12.0:
			text = full
	var col := C_INK if total > 0 else Color(0.93, 0.9, 0.83, 0.55)
	_text(Vector2(box.position.x + box.size.x * 0.5, box.position.y + 20.0), text, 13, col, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_customers() -> void:
	for ci in range(queue.size()):
		var c: Dictionary = queue[ci]
		var x := 520.0 + ci * 128.0
		var gy := 600.0
		var sprite_h := 64.0
		if stage != null:
			# 人物本体由 3D 舞台画；2D 只画气泡、名字、耐心条，锚点取 3D 人物脚底的投影
			var anchor: Vector2 = stage.customer_anchor(ci)
			x = anchor.x
			gy = anchor.y
			sprite_h = float(stage.customer_height[ci])
		else:
			var hop := clampf(float(c.get("hop", 0.0)) / 0.18, 0.0, 1.0)
			_draw_person(x, gy - hop * 6.0, c)
		_text(Vector2(x, gy + 34), c["name"], 18, C_HUD, HORIZONTAL_ALIGNMENT_CENTER)
		var order: Dictionary = c["order"]
		var serv: Dictionary = c["served"]
		var lines := []
		for id in item_ids:
			var need := int(order.get(id, 0)) - int(serv.get(id, 0))
			if need > 0:
				lines.append({"id": String(id), "n": need})
		var bh := 12 + lines.size() * 26
		var top := gy - sprite_h - 16.0 - bh
		draw_rect(Rect2(x - 70, top, 140, bh), C_CREAM)
		draw_rect(Rect2(x - 70, top, 140, bh), C_INK, false, 1.0)
		# 尾巴指向人物
		draw_colored_polygon(PackedVector2Array([
			Vector2(x - 5, top + bh), Vector2(x + 5, top + bh), Vector2(x, top + bh + 10),
		]), C_CREAM)
		draw_line(Vector2(x - 5, top + bh), Vector2(x, top + bh + 10), C_INK, 1.0)
		draw_line(Vector2(x + 5, top + bh), Vector2(x, top + bh + 10), C_INK, 1.0)
		for li in range(lines.size()):
			var lid := String(lines[li]["id"])
			var ly := top + 6.0 + li * 26.0
			var key := String(_item(lid).get("serve_key", ""))
			draw_rect(Rect2(x - 64, ly, 16, 16), Color(0.071, 0.102, 0.149, 0.82))
			_text(Vector2(x - 56, ly + 13, ), key, 12, C_CREAM, HORIZONTAL_ALIGNMENT_CENTER)
			var tex = _icon(lid)
			if tex != null:
				draw_texture_rect(tex, Rect2(x - 44, ly, 16, 16), false)
			_text(Vector2(x - 24, ly + 14), "%s×%d" % [_item_short(lid), int(lines[li]["n"])], 16, C_INK)
		var p := clampf(float(c["patience"]) / float(c["max_patience"]), 0.0, 1.0)
		var by := gy + 4.0
		draw_rect(Rect2(x - 40, by, 80, 7), Color("#1a2432"))
		var pc := Color("#5fbf88") if p > 0.5 else (Color("#e0b23a") if p > 0.25 else Color("#c8483a"))
		draw_rect(Rect2(x - 40, by, 80 * p, 7), pc)
		draw_rect(Rect2(x - 40, by, 80, 7), Color(0, 0, 0, 0.45), false, 1.0)
	for f in floaters:
		var k := clampf(float(f["t"]) / 0.7, 0.0, 1.0)
		var col: Color = f["color"]
		col.a = 1.0 - k
		var fp: Vector2 = f["pos"]
		if stage != null:
			fp = stage.float_point
		_text(Vector2(fp.x, fp.y - 26.0 * k), String(f["text"]), 20, col, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_person(x: float, gy: float, c: Dictionary) -> void:
	var kind := String(c.get("kind", ""))
	if kind == "generic" or kind == "extra":
		var tex = cust_tex.get(String(c.get("sprite", "a")), null)
		if tex != null:
			draw_texture_rect(tex, Rect2(x - 24, gy - 64, 48, 64), false)
			return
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
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.04, 0.07, 0.11, 0.70))
	var card := Rect2(120, 76, vp.x - 240, 540)
	draw_rect(card, C_PAPER)
	draw_rect(card, Color(0.16, 0.14, 0.11, 0.3), false, 2.0)
	_text(Vector2(160, 128), ending_title, 44, C_INK)
	var width := card.size.x - 80.0
	var y := 182.0
	for line in _wrap(ending_para, width, 20):
		_text(Vector2(160, y), line, 20, C_INK)
		y += 28.0
	y += 14.0
	_text(Vector2(160, y), "Readback", 20, C_SEAL)
	y += 34.0
	for chain in ending_readback:
		for line in _wrap(String(chain), width, 18):
			_text(Vector2(160, y), line, 18, C_INK)
			y += 26.0
		y += 2.0
	var axis_y := card.position.y + card.size.y - 118.0
	_text(Vector2(160, axis_y), "Books: gross %s · rent %s" % [_signed(run_income - run_cost), "paid" if rent_paid else "unpaid"], 20, C_INK)
	_text(Vector2(160, axis_y + 34), _street_axis(), 20, C_INK)
	_text(Vector2(160, axis_y + 68), "You: %s" % ending_identity, 20, C_INK)
	_text(Vector2(vp.x / 2.0, card.position.y + card.size.y - 24), "R or Enter: Restart", 22, C_SEAL, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_title() -> void:
	_draw_street(false)
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0.04, 0.07, 0.11, 0.55))
	_text(Vector2(640, 240), "Early Bird", 104, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	if has_levels():
		_text(Vector2(640, 320), "Chapter 1 · %s" % chapter_title, 28, Color("#d6dfe9"), HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(640, 420), _title_continue_text(), 26, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(640, 480), "Enter Main Street Ledger · %d/%d cleared · %d/%d stamps" % [
			_cleared_count(), level_order.size(), _total_stamps(), level_order.size() * 3],
			18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(640, 520), "↑↓ Select · Enter Open · M Mute", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
		return
	_text(Vector2(640, 320), "Breakfast Cart · Three Days", 28, Color("#d6dfe9"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 420), "Enter to Start", 26, C_PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(640, 480), "↑↓ Row · ←→ Adjust · Space Open · M Mute", 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)
	var key_hint: Array = []
	for id in _orderable_items():
		var it := _item(id)
		key_hint.append("%s %s" % [String(it.get("serve_key", "")), String(it.get("name", ""))])
	_text(Vector2(640, 520), " · ".join(key_hint), 18, Color("#b8c4d0"), HORIZONTAL_ALIGNMENT_CENTER)


func _title_continue_text() -> String:
	if current_level_id == "" or not level_by_id.has(current_level_id):
		return "Enter to Start"
	var cfg: Dictionary = level_by_id[current_level_id]
	if _cleared_count() == 0:
		return "Enter to start Level 1 (%s %s)" % [current_level_id, String(cfg.get("title", ""))]
	return "Enter to continue (%s %s)" % [current_level_id, String(cfg.get("title", ""))]

