class_name GameUI
extends CanvasLayer

## 账本 / 结算卡 / 选择框 / HUD / Toast — Control + Theme（规范 §2.2、§5）。
## 世界仍在 main.gd 的 _draw()；这里只读 main 的状态，不反写玩法。

const W := 1280.0
const H := 720.0

## 老街地图：在节点之间画一条虚线石板路。纯装饰，不接收输入。
class LevelMapPath extends Control:
	var points: Array = []
	var done_segments: Array = []

	func set_map(pts: Array, done: Array) -> void:
		points = pts
		done_segments = done
		queue_redraw()

	func _draw() -> void:
		if points.size() < 2:
			return
		for i in range(points.size() - 1):
			var a: Vector2 = points[i]
			var b: Vector2 = points[i + 1]
			var col: Color = Palette.SEAL if (i < done_segments.size() and bool(done_segments[i])) else Palette.INK_30
			draw_line(a, b, Color(0.165, 0.141, 0.11, 0.07), 12.0)
			var dist := a.distance_to(b)
			var n := maxi(2, int(dist / 16.0))
			for k in range(n):
				if k % 2 == 0:
					draw_line(a.lerp(b, float(k) / float(n)), a.lerp(b, float(k + 1) / float(n)), col, 2.0)
			draw_circle(a, 3.0, col)
			draw_circle(b, 3.0, col)

var main: Node
var theme: Theme
var ui_scale := 1.0
## --ui-size=WxH：headless 断言用的窗口逻辑尺寸；0 表示读真实窗口。
var size_override := Vector2.ZERO
var compact := false
var last_s := 0.0
var last_vp := Vector2.ZERO
var _prep_day := -1

var root: Control
var hud: VBoxContainer
var hud_slip: PanelContainer
var hud_money: Label
var hud_day: Label
var ui_tex: Dictionary = {}

var ledger: PanelContainer
var ledger_vbox: VBoxContainer
var header_name: Label
var header_day: Label
var header_goal: Label
var event_box: HBoxContainer
var event_accent: ColorRect
var event_art: TextureRect
var event_weather: TextureRect
var event_name: Label
var event_note: Label

var prep_scroll: ScrollContainer
var prep_box: VBoxContainer
var prep_footer: VBoxContainer
var item_rows: Array = []
var field_rows: Array = []
var group_rules: Array = []
var commit_box: VBoxContainer
var commit_buttons: Array = []
var commit_desc: Label
var commit_hint: Label
var forecast_label: Label
var carry_stock_label: Label
var guest_box: VBoxContainer
var guest_rows: Array = []
var guest_limit: Label
var reserve_label: Label
var rent_label: Label
var rent_gap: Label
var rent_bar: ProgressBar
var open_button: Button
var footer_hint: Label

var svc_scroll: ScrollContainer
var service_box: VBoxContainer
var svc_income: Label
var svc_cost: Label
var svc_gross: Label
var stock_tiles: Array = []
var stock_can: Label
var log_rows: Array = []
var svc_today: Label
var svc_rep: Label
var svc_bar: ProgressBar
var svc_rent: Label
var svc_bonus: Label
var svc_reserve: Label
var svc_steamer: Label
var pack_entries: Array = []
var pack_empty: Label
var svc_stockout: Label
var svc_stockout_row: HBoxContainer
var svc_key_hint: Label
var key_row: HBoxContainer
var key_buttons: Array = []

var toast_panel: PanelContainer
var toast_label: Label
var toast_tween: Tween

var settle: Control
var settle_card: PanelContainer
var settle_title: Label
var settle_gross: Label
var settle_rows: Array = []
var settle_logs: Array = []
var settle_rent: Label
var settle_forecast: Label
var settle_hint: Label
var settle_scroll: ScrollContainer
var settle_body: VBoxContainer
var settle_footer: HBoxContainer
var settle_button: Button
var stamp: PanelContainer

var choice_layer: Control
var choice_card: PanelContainer
var choice_chip: Label
var choice_body: Label
var choice_buttons: Array = []

var portrait: Control

var tile_style: StyleBox
var tile_style_low: StyleBox
var stamp_style: StyleBox
var card_style: StyleBox
var level_sel_style: StyleBox
var level_locked_style: StyleBox

# ---- 关卡选择（v3 M1 精简列表） ------------------------------------------------------------
var level_select: Control
var level_select_card: PanelContainer
var level_select_scroll: ScrollContainer
var level_select_title: Label
var level_select_sub: Label
var level_map: Control
var level_map_path: LevelMapPath
var level_rows: Array = []
var level_preview_label: Label
var level_verbal_label: Label
var level_start_btn: Button
var level_back_btn: Button

# ---- 关末结算（3 枚印章） ------------------------------------------------------------------
var level_end: Control
var level_end_card: PanelContainer
var level_end_title: Label
var level_end_sub: Label
var level_end_scroll: ScrollContainer
var level_end_body: VBoxContainer
var level_end_foot: HBoxContainer
var level_end_goal_labels: Array = []
var level_end_stamp_panels: Array = []
var level_end_carry: Label
var level_end_fail: Label
var level_end_ending: Label
var le_btn_next: Button
var le_btn_retry: Button
var le_btn_select: Button
var level_stamp_on: StyleBox
var level_stamp_off: StyleBox

func build(owner_node: Node) -> void:
	main = owner_node
	layer = 10
	var body := _load_font("res://assets/fonts/NotoSansSC-Subset.ttf", true)
	var pixel := _load_font("res://assets/fonts/FusionPixel12.woff2", false)
	# 英文字形补全：正文子集缺 $ @ Q ^ 四个 ASCII 字形；桌面用系统无衬线补，Web/缺系统字体时退到内嵌像素字体
	if body != null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Helvetica Neue", "Arial", "Segoe UI", "DejaVu Sans", "Liberation Sans"])
		var fb: Array = [sys]
		if pixel != null:
			fb.append(pixel)
		body.fallbacks = fb
	ZaodianTheme.skin_enabled = main == null or String(main.render_mode) != "2d"
	theme = ZaodianTheme.build(body, pixel)
	tile_style = _flat(Palette.PAPER_ALT, 8)
	tile_style_low = _flat(Palette.PAPER_ALT.darkened(0.06), 8)
	stamp_style = StyleBoxFlat.new()
	stamp_style.bg_color = Color.TRANSPARENT
	stamp_style.set_border_width_all(3)
	stamp_style.border_color = Palette.SEAL_DEEP
	card_style = StyleBoxFlat.new()
	card_style.bg_color = Palette.PAPER
	card_style.set_border_width_all(2)
	card_style.border_color = Palette.INK_30
	card_style.set_corner_radius_all(2)
	level_sel_style = StyleBoxFlat.new()
	level_sel_style.bg_color = Palette.PAPER_ALT
	level_sel_style.set_border_width_all(3)
	level_sel_style.border_color = Palette.SEAL
	level_sel_style.set_corner_radius_all(2)
	level_locked_style = StyleBoxFlat.new()
	level_locked_style.bg_color = Palette.PAPER_ALT.darkened(0.05)
	level_locked_style.set_border_width_all(1)
	level_locked_style.border_color = Palette.INK_30
	level_locked_style.set_corner_radius_all(2)
	level_stamp_on = StyleBoxFlat.new()
	level_stamp_on.bg_color = Palette.PAPER_ALT
	level_stamp_on.set_border_width_all(3)
	level_stamp_on.border_color = Palette.SEAL_DEEP
	level_stamp_on.set_corner_radius_all(2)
	level_stamp_off = StyleBoxFlat.new()
	level_stamp_off.bg_color = Color.TRANSPARENT
	level_stamp_off.set_border_width_all(2)
	level_stamp_off.border_color = Palette.INK_30
	level_stamp_off.set_corner_radius_all(2)
	_apply_hd2d_skin()

	for n in ["event.rain", "event.newstall", "event.cold", "weather.sun", "weather.rain", "weather.cold", "weather.hot"]:
		if not ui_tex.has(n):
			var pth := "res://assets/ui/%s.png" % n
			ui_tex[n] = load(pth) if ResourceLoader.exists(pth) else null
	_build_root()
	_build_hud()
	_build_ledger()
	_build_toast()
	_build_settle()
	_build_choice()
	_build_level_select()
	_build_level_end()
	_build_portrait()
	_sync_scale(true)

func _process(_delta: float) -> void:
	_sync_scale(false)

## HD-2D 界面皮肤：用 Blender 生成的九宫格像素图（assets/ui/hd2d）替换平面样式；
## 内容边距拷贝自原 StyleBoxFlat，保证布局与旧版一致。缺图时保持原样式不变。
func _apply_hd2d_skin() -> void:
	var tile_tex := ZaodianTheme.skin_like(tile_style, "tile", [6, 6, 6, 6])
	if tile_tex != null:
		var low_tex := ZaodianTheme.skin_like(tile_style_low, "tile", [6, 6, 6, 6], Color(0.92, 0.90, 0.86))
		tile_style = tile_tex
		tile_style_low = low_tex if low_tex != null else tile_tex
	var pairs := [
		["stamp_style", "stamp_on", [9, 9, 9, 9]],
		["card_style", "level_card", [8, 8, 8, 8]],
		["level_sel_style", "level_sel", [8, 8, 8, 8]],
		["level_locked_style", "level_locked", [8, 8, 8, 8]],
		["level_stamp_on", "level_stamp_on", [8, 8, 8, 8]],
		["level_stamp_off", "stamp_off", [6, 6, 6, 6]],
	]
	for pr in pairs:
		var cur: StyleBox = get(pr[0])
		var sk := ZaodianTheme.skin_like(cur, pr[1], pr[2])
		if sk != null:
			set(pr[0], sk)


func _flat(bg: Color, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(2)
	s.set_content_margin_all(pad)
	return s

func _load_font(path: String, smooth: bool) -> Font:
	if ResourceLoader.exists(path):
		# CACHE_MODE_IGNORE：字体不留在 ResourceLoader 缓存里，headless 退出时不报 RID 泄漏。
		var res = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if res is FontFile:
			var f: FontFile = res.duplicate()
			if smooth:
				f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
				f.hinting = TextServer.HINTING_LIGHT
			else:
				f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
				f.hinting = TextServer.HINTING_NONE
				f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
				f.multichannel_signed_distance_field = false
			return f
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC"])
	return sf

# ---- Tree --------------------------------------------------------------------------------

func _build_root() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)

func _label(s: String, variation: StringName) -> Label:
	var l := Label.new()
	l.text = s
	l.theme_type_variation = variation
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _button(s: String, variation: StringName, cb: Callable) -> Button:
	var b := Button.new()
	b.text = s
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	return b

## 品项分组：1px 分隔线 + 上下留白（约 17px，落在 16–24px 区间）。
func _group_rule() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var top := Control.new()
	top.custom_minimum_size = Vector2(0, 2)
	var line := ColorRect.new()
	line.color = Palette.RULE
	line.custom_minimum_size = Vector2(0, 1)
	var bottom := Control.new()
	bottom.custom_minimum_size = Vector2(0, 2)
	box.add_child(top)
	box.add_child(line)
	box.add_child(bottom)
	group_rules.append({"box": box, "top": top, "bottom": bottom})
	return box

func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## v2.1 图标：assets/ui/<name>.png（16/48/64 原始尺寸，NEAREST）。
func _ui_icon(name: String, px: float) -> TextureRect:
	if not ui_tex.has(name):
		var path := "res://assets/ui/%s.png" % name
		ui_tex[name] = load(path) if ResourceLoader.exists(path) else null
	var t := TextureRect.new()
	t.texture = ui_tex[name]
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

func _art_rect(name: String, w: float, h: float) -> TextureRect:
	if not ui_tex.has(name):
		var path := "res://assets/ui/%s.png" % name
		ui_tex[name] = load(path) if ResourceLoader.exists(path) else null
	var t := TextureRect.new()
	t.texture = ui_tex[name]
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(w, h)
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

func _icon_rect(id: String, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = main._icon(id) if main != null else null
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

func _build_hud() -> void:
	# HD-2D 皮肤：HUD 垫一张左上带朱红印条的米白纸条（缺图时退回直接描在画面上的文字）
	var slip_tex: StyleBoxTexture = null
	if main != null and String(main.render_mode) == "hd2d":
		slip_tex = ZaodianTheme.skin_tex("hud_slip", [8, 8, 8, 8], [14, 8, 14, 8])
	hud_slip = null
	if slip_tex != null:
		hud_slip = PanelContainer.new()
		hud_slip.position = Vector2(22, 18)
		hud_slip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud_slip.add_theme_stylebox_override("panel", slip_tex)
		root.add_child(hud_slip)
	hud = VBoxContainer.new()
	hud.position = Vector2.ZERO if hud_slip != null else Vector2(32, 28)
	hud.add_theme_constant_override("separation", 2 if hud_slip != null else 4)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if hud_slip != null:
		hud_slip.add_child(hud)
	else:
		root.add_child(hud)
	hud_money = _label("", &"HudBig")
	hud_day = _label("", &"HudSub")
	if main != null and String(main.render_mode) == "hd2d" and hud_slip == null:
		for lb in [hud_money, hud_day]:
			lb.add_theme_constant_override("outline_size", 6)
			lb.add_theme_color_override("font_outline_color", Color("#fff4df"))
	hud.add_child(hud_money)
	hud.add_child(hud_day)

func _build_ledger() -> void:
	ledger = PanelContainer.new()
	ledger.theme_type_variation = &"Paper"
	ledger.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	ledger.offset_left = -440
	ledger.offset_right = 0
	ledger.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(ledger)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 12)
	ledger.add_child(margin)

	ledger_vbox = VBoxContainer.new()
	ledger_vbox.add_theme_constant_override("separation", 6)
	ledger_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(ledger_vbox)

	var header := HBoxContainer.new()
	header_name = _label("", &"Title")
	header_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_day = _label("", &"Sub")
	header.add_child(header_name)
	header.add_child(header_day)
	ledger_vbox.add_child(header)

	ledger_vbox.add_child(HSeparator.new())

	header_goal = _label("", &"Micro")
	header_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_goal.visible = false
	ledger_vbox.add_child(header_goal)

	event_box = HBoxContainer.new()
	event_box.add_theme_constant_override("separation", 8)
	event_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	event_accent = ColorRect.new()
	event_accent.custom_minimum_size = Vector2(4, 40)
	event_accent.color = Color.TRANSPARENT
	event_box.add_child(event_accent)
	event_art = _art_rect("event.rain", 64, 40)
	event_box.add_child(event_art)
	var ev_v := VBoxContainer.new()
	ev_v.add_theme_constant_override("separation", 2)
	ev_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ev_name_row := HBoxContainer.new()
	ev_name_row.add_theme_constant_override("separation", 6)
	event_weather = _ui_icon("weather.sun", 16)
	event_name = _label("", &"BodyStrong")
	ev_name_row.add_child(event_weather)
	ev_name_row.add_child(event_name)
	event_note = _label("", &"Sub")
	event_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev_v.add_child(ev_name_row)
	ev_v.add_child(event_note)
	event_box.add_child(ev_v)
	ledger_vbox.add_child(event_box)

	# 备货信息多（预报 + 4 条请求 + 承诺 + 7 字段 + 预留），信息区可滚动，
	# 房租与开门按钮固定在底部，任何窗口高度下都不会被裁掉。
	prep_scroll = ScrollContainer.new()
	prep_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	prep_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	prep_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prep_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ledger_vbox.add_child(prep_scroll)
	prep_box = VBoxContainer.new()
	prep_box.add_theme_constant_override("separation", 3)
	prep_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prep_scroll.add_child(prep_box)

	prep_footer = VBoxContainer.new()
	prep_footer.add_theme_constant_override("separation", 3)
	ledger_vbox.add_child(prep_footer)

	# 继承备货（上一关结转到本关第 1 天的生料；打包成品不继承）
	carry_stock_label = _label("", &"Sub")
	carry_stock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prep_box.add_child(carry_stock_label)

	# 明日预报（第 2、3 天）
	var forecast_row := HBoxContainer.new()
	forecast_row.add_theme_constant_override("separation", 6)
	forecast_row.add_child(_ui_icon("ui.forecast", 16))
	forecast_label = _label("", &"Sub")
	forecast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	forecast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forecast_row.add_child(forecast_label)
	prep_box.add_child(forecast_row)

	# 街坊的请求（仅第 2 天）
	guest_box = VBoxContainer.new()
	guest_box.add_theme_constant_override("separation", 2)
	prep_box.add_child(guest_box)
	var guest_head_row := HBoxContainer.new()
	guest_head_row.add_theme_constant_override("separation", 6)
	guest_head_row.add_child(_ui_icon("ui.neighbor", 16))
	guest_head_row.add_child(_label("Neighbors ask (up to 2 promises)", &"Sub"))
	guest_box.add_child(guest_head_row)
	guest_rows = []
	for c in main.guest_commitment_defs:
		var cid := String(c.get("id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var offer := _label("", &"Micro")
		offer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		offer.clip_text = true
		row.add_child(offer)
		var acc := _button("Accept", &"Compact", func(): main.accept_commitment(cid))
		acc.custom_minimum_size = Vector2(48, 24)
		var dec := _button("Decline", &"Compact", func(): main.decline_commitment(cid))
		dec.custom_minimum_size = Vector2(48, 24)
		var state := _label("", &"Micro")
		row.add_child(acc)
		row.add_child(dec)
		row.add_child(state)
		guest_box.add_child(row)
		guest_rows.append({"id": cid, "offer": offer, "accept": acc, "decline": dec, "state": state, "row": row})
	guest_limit = _label("Up to 2 promises", &"Micro")
	guest_box.add_child(guest_limit)

	# 口头街坊（小陈）：不占「最多答应 2 件」的名额，只留一句提醒。
	level_verbal_label = _label("", &"Micro")
	level_verbal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_verbal_label.visible = false
	prep_box.add_child(level_verbal_label)

	# 今日承诺（三选一；M1 的 1-1~1-3 关闭时整块隐藏）
	commit_box = VBoxContainer.new()
	commit_box.add_theme_constant_override("separation", 3)
	prep_box.add_child(commit_box)
	var commit_head_row := HBoxContainer.new()
	commit_head_row.add_theme_constant_override("separation", 6)
	commit_head_row.add_child(_ui_icon("ui.goal", 16))
	commit_head_row.add_child(_label("Daily vow (pick one)", &"Sub"))
	commit_box.add_child(commit_head_row)
	commit_buttons = []
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	for c in main.content.get("daily_commitments", []):
		var cid := String(c.get("id", ""))
		var b := _button(String(c.get("name", "")), &"Compact", func(): main.set_commitment(cid))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 28
		crow.add_child(b)
		commit_buttons.append({"id": cid, "button": b})
	commit_box.add_child(crow)
	commit_desc = _label("", &"Micro")
	commit_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	commit_box.add_child(commit_desc)
	commit_hint = _label("", &"Micro")
	commit_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	commit_box.add_child(commit_hint)

	# 品项价格行（5）+ 备货行（2），共 7 个字段，与 main._fields() 同序
	field_rows = []
	var fi := 0
	for it in main.items:
		var id := String(it.get("id", ""))
		if fi > 0:
			prep_box.add_child(_group_rule())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var accent := ColorRect.new()
		accent.custom_minimum_size = Vector2(2, 28)
		accent.color = Color.TRANSPARENT
		row.add_child(accent)
		var icon := _icon_rect(id, 24)
		row.add_child(icon)
		var nm := _label(String(it.get("name", "")), &"Micro")
		nm.custom_minimum_size.x = 56
		row.add_child(nm)
		var cost := _label("", &"Micro")
		cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cost.clip_text = true
		row.add_child(cost)
		var val := _label("", &"Sub")
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.custom_minimum_size.x = 88
		row.add_child(val)
		var idx := fi
		var minus := _button("−", &"Compact", func(): main._adjust_field(idx, -1))
		minus.custom_minimum_size = Vector2(32, 24)
		var plus := _button("+", &"Compact", func(): main._adjust_field(idx, 1))
		plus.custom_minimum_size = Vector2(32, 24)
		row.add_child(minus)
		row.add_child(plus)
		prep_box.add_child(row)
		field_rows.append({"accent": accent, "label": nm, "value": val, "minus": minus, "plus": plus, "icon": icon, "cost": cost, "row": row})
		fi += 1
	prep_box.add_child(_group_rule())
	for ing in [["egg", "Egg"], ["meat", "Bacon"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var accent := ColorRect.new()
		accent.custom_minimum_size = Vector2(2, 28)
		accent.color = Color.TRANSPARENT
		row.add_child(accent)
		var nm := _label(String(ing[1]) + " Stock", &"Micro")
		nm.custom_minimum_size.x = 86
		row.add_child(nm)
		var cost := _label("", &"Micro")
		cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(cost)
		var val := _label("", &"Sub")
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.custom_minimum_size.x = 88
		row.add_child(val)
		var idx := fi
		var minus := _button("−", &"Compact", func(): main._adjust_field(idx, -1))
		minus.custom_minimum_size = Vector2(32, 24)
		var plus := _button("+", &"Compact", func(): main._adjust_field(idx, 1))
		plus.custom_minimum_size = Vector2(32, 24)
		row.add_child(minus)
		row.add_child(plus)
		prep_box.add_child(row)
		field_rows.append({"accent": accent, "label": nm, "value": val, "minus": minus, "plus": plus, "icon": null, "cost": cost})
		fi += 1

	var reserve_row := HBoxContainer.new()
	reserve_row.add_theme_constant_override("separation", 6)
	reserve_row.add_child(_ui_icon("ui.reserved", 16))
	reserve_label = _label("", &"Micro")
	reserve_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reserve_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reserve_row.add_child(reserve_label)
	prep_footer.add_child(reserve_row)

	var rent_row := HBoxContainer.new()
	rent_row.add_theme_constant_override("separation", 6)
	rent_row.add_child(_ui_icon("ui.rent", 16))
	rent_label = _label("", &"Sub")
	rent_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rent_gap = _label("", &"BodyStrong")
	rent_row.add_child(rent_label)
	rent_row.add_child(rent_gap)
	prep_footer.add_child(rent_row)
	rent_bar = ProgressBar.new()
	rent_bar.custom_minimum_size.y = 6
	rent_bar.max_value = 100.0
	rent_bar.show_percentage = false
	prep_footer.add_child(rent_bar)

	open_button = _button("Open (Space)", &"Primary", func(): main._open_shop())
	open_button.custom_minimum_size.y = 48
	prep_footer.add_child(open_button)

	footer_hint = _label("↑↓ Row · ←→ Adjust · Space Open", &"Micro")
	footer_hint.visible = false

	_build_service()

func _build_service() -> void:
	svc_scroll = ScrollContainer.new()
	svc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	svc_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	svc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ledger_vbox.add_child(svc_scroll)
	service_box = VBoxContainer.new()
	service_box.add_theme_constant_override("separation", 8)
	service_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc_scroll.add_child(service_box)

	var sum := HBoxContainer.new()
	svc_income = _label("", &"Body")
	svc_income.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc_cost = _label("", &"Body")
	svc_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sum.add_child(svc_income)
	sum.add_child(svc_cost)
	service_box.add_child(sum)

	svc_gross = _label("", &"MoneyBig")
	service_box.add_child(svc_gross)

	var stock_row := HBoxContainer.new()
	stock_row.add_theme_constant_override("separation", 6)
	stock_tiles = []
	for it in main.items:
		var id := String(it.get("id", ""))
		var tile := PanelContainer.new()
		tile.custom_minimum_size = Vector2(72, 84)
		tile.add_theme_stylebox_override("panel", tile_style)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 0)
		var icon := _icon_rect(id, 24)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tc := _label("0", &"Item")
		tc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var tn := _label(main._item_short(id), &"Micro")
		tn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tv.add_child(icon)
		tv.add_child(tc)
		tv.add_child(tn)
		tile.add_child(tv)
		stock_row.add_child(tile)
		stock_tiles.append({"id": id, "tile": tile, "count": tc})
	service_box.add_child(stock_row)
	stock_can = _label("", &"Sub")
	service_box.add_child(stock_can)
	svc_reserve = _label("", &"Micro")
	service_box.add_child(svc_reserve)
	var steamer_row := HBoxContainer.new()
	steamer_row.add_theme_constant_override("separation", 6)
	steamer_row.add_child(_ui_icon("ui.steamer", 16))
	svc_steamer = _label("", &"Micro")
	svc_steamer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steamer_row.add_child(svc_steamer)
	service_box.add_child(steamer_row)
	var pack_row := HBoxContainer.new()
	pack_row.add_theme_constant_override("separation", 4)
	pack_row.add_child(_label("To-go", &"Micro"))
	pack_entries = []
	for it in main.items:
		var id := String(it.get("id", ""))
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 1)
		var picon := _icon_rect(id, 14)
		var pcount := _label("×0", &"Micro")
		entry.add_child(picon)
		entry.add_child(pcount)
		pack_row.add_child(entry)
		pack_entries.append({"id": id, "box": entry, "count": pcount})
	pack_empty = _label("0", &"Micro")
	pack_row.add_child(pack_empty)
	service_box.add_child(pack_row)
	svc_stockout_row = HBoxContainer.new()
	svc_stockout_row.add_theme_constant_override("separation", 6)
	svc_stockout_row.add_child(_ui_icon("ui.stockout", 16))
	svc_stockout = _label("", &"Micro")
	svc_stockout_row.add_child(svc_stockout)
	service_box.add_child(svc_stockout_row)

	log_rows = []
	for i in range(6):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var icon := _icon_rect("", 16)
		var who := _label("", &"BodyStrong")
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var what := _label("", &"Sub")
		what.custom_minimum_size.x = 76
		var amt := _label("", &"Body")
		amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		amt.custom_minimum_size.x = 96
		row.add_child(icon)
		row.add_child(who)
		row.add_child(what)
		row.add_child(amt)
		service_box.add_child(row)
		log_rows.append({"row": row, "icon": icon, "who": who, "what": what, "amt": amt})

	var prog_row := HBoxContainer.new()
	svc_today = _label("", &"BodyStrong")
	svc_today.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc_rep = _label("", &"Sub")
	prog_row.add_child(svc_today)
	prog_row.add_child(svc_rep)
	service_box.add_child(prog_row)
	svc_bar = ProgressBar.new()
	svc_bar.custom_minimum_size.y = 8
	svc_bar.max_value = 100.0
	svc_bar.show_percentage = false
	service_box.add_child(svc_bar)

	svc_rent = _label("", &"Sub")
	service_box.add_child(svc_rent)
	svc_bonus = _label("", &"Micro")
	svc_bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	service_box.add_child(svc_bonus)

	key_row = HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 6)
	key_buttons = []
	for it in main.items:
		var id := String(it.get("id", ""))
		var b := _button(String(it.get("serve_key", "")), &"KeyCap", func(): main._serve(id))
		b.icon = main._icon(id)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(72, 44)
		key_row.add_child(b)
		key_buttons.append({"id": id, "button": b})
	service_box.add_child(key_row)
	svc_key_hint = _label("", &"Micro")
	svc_key_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	svc_key_hint.text = _steam_hint_text()
	service_box.add_child(svc_key_hint)

## 键位提示文本：由可点集合生成，M-D 收窄主推后自动跟着变。
func _steam_hint_text() -> String:
	var parts: Array = []
	for id in main._orderable_items():
		var itd: Dictionary = main._item(String(id))
		parts.append("%s %s %ds" % [String(itd.get("serve_key", "")), main._item_short(String(id)), int(round(main._steam_time(String(id))))])
	return " · ".join(parts) + " · Space: cook what is needed (auto to-go)"

func _build_toast() -> void:
	toast_panel = PanelContainer.new()
	toast_panel.theme_type_variation = &"Toast"
	toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_panel.offset_left = -260
	toast_panel.offset_right = 260
	toast_panel.offset_top = 96
	toast_panel.offset_bottom = 140
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.visible = false
	toast_label = _label("", &"Body")
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.add_theme_color_override("font_color", Palette.CREAM)
	toast_panel.add_child(toast_label)
	root.add_child(toast_panel)

func _build_settle() -> void:
	settle = Control.new()
	settle.set_anchors_preset(Control.PRESET_FULL_RECT)
	settle.mouse_filter = Control.MOUSE_FILTER_STOP
	settle.visible = false
	root.add_child(settle)
	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Palette.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	settle.add_child(scrim)

	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(760, 620)
	card.offset_left = -380
	card.offset_right = 380
	card.offset_top = -310
	card.offset_bottom = 310
	settle_card = card
	settle.add_child(card)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	card.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)

	var head := HBoxContainer.new()
	settle_title = _label("", &"Title")
	settle_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(settle_title)
	stamp = PanelContainer.new()
	stamp.add_theme_stylebox_override("panel", stamp_style)
	stamp.custom_minimum_size = Vector2(72, 44)
	stamp.rotation = deg_to_rad(-4.0)
	var stamp_label := _label("Close", &"Pixel")
	stamp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stamp_label.add_theme_color_override("font_color", Palette.SEAL_DEEP)
	stamp.add_child(stamp_label)
	head.add_child(stamp)
	v.add_child(head)

	# 正文进滚动区：内容多时卡内滚动，不把卡片撑出屏幕。
	settle_scroll = ScrollContainer.new()
	settle_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# RESERVE：滚动条出现时预留宽度，右对齐的金额不会被滚动条压住。
	settle_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	settle_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settle_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(settle_scroll)
	settle_body = VBoxContainer.new()
	settle_body.add_theme_constant_override("separation", 12)
	settle_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settle_scroll.add_child(settle_body)

	settle_gross = _label("", &"MoneyBig")
	settle_body.add_child(settle_gross)

	for i in range(7):
		var row := HBoxContainer.new()
		var lab := _label("", &"Sub")
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var val := _label("", &"Body")
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(lab)
		row.add_child(val)
		settle_body.add_child(row)
		settle_rows.append({"label": lab, "value": val})

	settle_body.add_child(HSeparator.new())
	for i in range(3):
		var l := _label("", &"Sub")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		settle_body.add_child(l)
		settle_logs.append(l)
	settle_rent = _label("", &"Sub")
	settle_body.add_child(settle_rent)
	settle_forecast = _label("", &"Sub")
	settle_forecast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settle_body.add_child(settle_forecast)

	# 底部动作区固定在卡片底：独立于滚动区，任何窗口高度下都完整可见。
	settle_footer = HBoxContainer.new()
	settle_footer.add_theme_constant_override("separation", 12)
	settle_hint = _label("", &"Body")
	settle_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settle_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	settle_hint.add_theme_color_override("font_color", Palette.SEAL_TEXT)
	settle_footer.add_child(settle_hint)
	settle_button = _button("", &"Primary", _on_settle_action)
	settle_button.custom_minimum_size = Vector2(200, 52)
	settle_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	settle_footer.add_child(settle_button)
	v.add_child(settle_footer)

## 收摊卡的底部按钮与回车等价；只在收摊态推进，连点不会跨过下一天。
func _on_settle_action() -> void:
	if main == null:
		return
	if int(main.phase) != int(main.Phase.SETTLE):
		return
	main._after_settle()

func _build_choice() -> void:
	choice_layer = Control.new()
	choice_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	choice_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	choice_layer.visible = false
	root.add_child(choice_layer)
	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Palette.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	choice_layer.add_child(scrim)

	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(720, 300)
	card.offset_left = -360
	card.offset_right = 360
	card.offset_top = -80
	card.offset_bottom = 220
	choice_card = card
	choice_layer.add_child(card)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	card.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	margin.add_child(v)

	var chip_row := HBoxContainer.new()
	var chip := PanelContainer.new()
	chip.theme_type_variation = &"Chip"
	choice_chip = _label("", &"BodyStrong")
	chip.add_child(choice_chip)
	chip_row.add_child(chip)
	chip_row.add_child(_spacer())
	v.add_child(chip_row)

	choice_body = _label("", &"Body")
	choice_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(choice_body)

	for i in range(3):
		var idx := i
		var b := _button("", &"Primary" if i == 0 else &"Secondary", func(): main._choose(idx))
		b.custom_minimum_size.y = 56
		b.visible = false
		v.add_child(b)
		choice_buttons.append(b)

# ---- 关卡选择（M1：一张账本纸上的 6 行清单） ------------------------------------------------

func _build_level_select() -> void:
	level_select = Control.new()
	level_select.set_anchors_preset(Control.PRESET_FULL_RECT)
	level_select.mouse_filter = Control.MOUSE_FILTER_STOP
	level_select.visible = false
	root.add_child(level_select)
	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Palette.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	level_select.add_child(scrim)

	level_select_card = PanelContainer.new()
	level_select_card.theme_type_variation = &"Card"
	level_select_card.set_anchors_preset(Control.PRESET_CENTER)
	level_select.add_child(level_select_card)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	level_select_card.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)

	var head := HBoxContainer.new()
	level_select_title = _label("", &"Title")
	level_select_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_select_sub = _label("", &"Sub")
	level_select_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(level_select_title)
	head.add_child(level_select_sub)
	v.add_child(head)
	v.add_child(HSeparator.new())

	# 地图与预览进滚动区：小窗放大字号时地图变高，卡片高度封顶后仍能看全。
	level_select_scroll = ScrollContainer.new()
	level_select_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	level_select_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	level_select_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	level_select_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(level_select_scroll)
	var map_box := VBoxContainer.new()
	map_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_box.add_theme_constant_override("separation", 10)
	level_select_scroll.add_child(map_box)

	# 完整老街地图：6 个关卡节点沿一条蛇形石板路排布（上排 1→2→3，下排 6←5←4）。
	level_map = Control.new()
	level_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_map.custom_minimum_size = Vector2(0, 292)
	map_box.add_child(level_map)
	level_map_path = LevelMapPath.new()
	level_map_path.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level_map_path.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_map.add_child(level_map_path)

	level_rows = []
	for i in range(6):
		var pnl := PanelContainer.new()
		pnl.mouse_filter = Control.MOUSE_FILTER_STOP
		pnl.add_theme_stylebox_override("panel", card_style)
		var m := MarginContainer.new()
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for side in ["left", "right"]:
			m.add_theme_constant_override("margin_" + side, 12)
		for side in ["top", "bottom"]:
			m.add_theme_constant_override("margin_" + side, 7)
		pnl.add_child(m)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 1)
		m.add_child(col)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 6)
		var idl := _label("", &"Pixel")
		var status := _label("", &"Micro")
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(idl)
		top.add_child(_spacer())
		top.add_child(status)
		var nm := _label("", &"BodyStrong")
		nm.clip_text = true
		var tag := _label("", &"Micro")
		tag.clip_text = true
		var dots := _label("", &"Pixel")
		col.add_child(top)
		col.add_child(nm)
		col.add_child(tag)
		col.add_child(dots)
		level_map.add_child(pnl)
		var idx := i
		pnl.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				main.select_level(idx))
		level_rows.append({"panel": pnl, "id": idl, "name": nm, "tag": tag, "dots": dots, "status": status})

	level_preview_label = _label("", &"Body")
	level_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_box.add_child(level_preview_label)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	foot.add_child(_spacer())
	level_back_btn = _button("Back", &"Secondary", func(): main.back_to_title())
	level_back_btn.custom_minimum_size = Vector2(120, 44)
	level_start_btn = _button("Open Cart", &"Primary", func(): main.start_selected_level())
	level_start_btn.custom_minimum_size = Vector2(200, 48)
	foot.add_child(level_back_btn)
	foot.add_child(level_start_btn)
	v.add_child(foot)


# ---- 关末结算（主目标 + 3 枚印章 + 结转预览） ------------------------------------------------

func _build_level_end() -> void:
	level_end = Control.new()
	level_end.set_anchors_preset(Control.PRESET_FULL_RECT)
	level_end.mouse_filter = Control.MOUSE_FILTER_STOP
	level_end.visible = false
	root.add_child(level_end)
	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Palette.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	level_end.add_child(scrim)

	level_end_card = PanelContainer.new()
	level_end_card.theme_type_variation = &"Card"
	level_end_card.set_anchors_preset(Control.PRESET_CENTER)
	level_end.add_child(level_end_card)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	level_end_card.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)

	var head := HBoxContainer.new()
	level_end_title = _label("", &"Title")
	level_end_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_end_sub = _label("", &"BodyStrong")
	level_end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(level_end_title)
	head.add_child(level_end_sub)
	v.add_child(head)
	v.add_child(HSeparator.new())

	level_end_scroll = ScrollContainer.new()
	level_end_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	level_end_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	level_end_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	level_end_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(level_end_scroll)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_end_scroll.add_child(body)
	level_end_body = body

	level_end_goal_labels = []
	for i in range(4):
		var l := _label("", &"Body")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.visible = false
		body.add_child(l)
		level_end_goal_labels.append(l)

	body.add_child(HSeparator.new())
	var stamp_row := HBoxContainer.new()
	stamp_row.add_theme_constant_override("separation", 14)
	body.add_child(stamp_row)
	level_end_stamp_panels = []
	for name in ["Pass", "Books", "Street"]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		var pnl := PanelContainer.new()
		pnl.custom_minimum_size = Vector2(108, 54)
		pnl.rotation = deg_to_rad(-3.0)
		pnl.add_theme_stylebox_override("panel", level_stamp_off)
		var lab := _label(name, &"BodyStrong")
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pnl.add_child(lab)
		var state := _label("", &"Micro")
		state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(pnl)
		col.add_child(state)
		stamp_row.add_child(col)
		level_end_stamp_panels.append({"panel": pnl, "label": lab, "state": state})

	# 结转/失败原因/章节结局都进滚动区：1-6 的结局回读很长，固定卡片高度装不下。
	# 底部按钮留在滚动区外，任何窗口高度下都完整可见。
	body.add_child(HSeparator.new())
	level_end_fail = _label("", &"Body")
	level_end_fail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_end_fail.add_theme_color_override("font_color", Palette.BAD)
	level_end_fail.visible = false
	body.add_child(level_end_fail)
	level_end_carry = _label("", &"Sub")
	level_end_carry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_end_carry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(level_end_carry)
	level_end_ending = _label("", &"Body")
	level_end_ending.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_end_ending.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_end_ending.visible = false
	body.add_child(level_end_ending)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	foot.add_child(_spacer())
	level_end_foot = foot
	le_btn_select = _button("Levels", &"Secondary", func(): main.open_level_select())
	le_btn_retry = _button("Retry Level", &"Secondary", func(): main.retry_level())
	le_btn_next = _button("Next Level", &"Primary", func(): main.enter_next_level())
	for b in [le_btn_select, le_btn_retry, le_btn_next]:
		b.custom_minimum_size.y = 46
	foot.add_child(le_btn_select)
	foot.add_child(le_btn_retry)
	foot.add_child(le_btn_next)
	v.add_child(foot)


func _layout_level_select() -> void:
	if level_select_card == null:
		return
	var box := _card_size(920.0, 660.0)
	var w := box.x
	var h := box.y
	level_select_card.custom_minimum_size = Vector2(w, h)
	level_select_card.offset_left = -w / 2.0
	level_select_card.offset_right = w / 2.0
	level_select_card.offset_top = -h / 2.0
	level_select_card.offset_bottom = h / 2.0
	# 三列两行，蛇形路线：1→2→3 后下折，4→5→6 向左走。
	# 56 = 左右 margin(28×2)，12 = 给滚动条预留，节点不会被竖条压住。
	var inner_w := maxf(300.0, w - 56.0 - 12.0)
	var gap := 32.0
	var node_w := floorf((inner_w - 2.0 * gap) / 3.0)
	# 字号先定（下面还要按 compact 覆盖），再按节点真实最小高度排布：
	# 节点里是「编号 / 关名 / 新元素 / 印章」四行，字号涨了还按旧高度摆，
	# PanelContainer 就会被内容撑出地图区，压住下面的预览文字。
	_apply_level_select_fonts()
	var base_h := (128.0 if compact else 140.0) * ui_scale
	var row_gap := (48.0 if compact else 56.0) * ui_scale
	# 每行高度取该行节点的真实最小高度，避免字号变大后节点互相压住。
	var row_h: Array = [base_h, base_h]
	for i in range(level_rows.size()):
		# +2×ui：面板尺寸落定前量到的高度略小，留一点余量防止第二行压到预览文字。
		var need: float = (level_rows[i]["panel"] as Control).get_combined_minimum_size().y + 4.0 * ui_scale
		row_h[0 if i < 3 else 1] = maxf(row_h[0 if i < 3 else 1], need)
	var y0 := 0.0
	var y1: float = float(row_h[0]) + row_gap
	var positions := [
		Vector2(0.0, y0),
		Vector2(node_w + gap, y0),
		Vector2(2.0 * (node_w + gap), y0),
		Vector2(2.0 * (node_w + gap), y1),
		Vector2(node_w + gap, y1),
		Vector2(0.0, y1),
	]
	var map_h: float = y1 + float(row_h[1])
	for i in range(level_rows.size()):
		var row: Dictionary = level_rows[i]
		var pnl: PanelContainer = row["panel"]
		var rh: float = float(row_h[0 if i < 3 else 1])
		pnl.position = positions[i] if i < positions.size() else Vector2.ZERO
		pnl.size = Vector2(node_w, rh)
		pnl.custom_minimum_size = Vector2(node_w, rh)
	level_map.custom_minimum_size = Vector2(inner_w, map_h)
	var pts: Array = []
	for i in range(level_rows.size()):
		var pos: Vector2 = positions[i] if i < positions.size() else Vector2.ZERO
		var ch: float = float(row_h[0 if i < 3 else 1])
		pts.append(pos + Vector2(node_w / 2.0, ch / 2.0))
	level_map_path.points = pts
	level_start_btn.custom_minimum_size = Vector2((160.0 if compact else 200.0) * ui_scale, (44.0 if compact else 48.0) * ui_scale)
	level_back_btn.custom_minimum_size = Vector2(120.0 * ui_scale, 44.0 * ui_scale)


## 选关页字号：紧凑窗口压到字号下限（约 9px 物理字），四行才塞得进节点高度。
func _apply_level_select_fonts() -> void:
	var floor := _font_floor()
	for l in [level_select_title, level_select_sub, level_preview_label]:
		if compact:
			l.add_theme_font_size_override("font_size", maxi(floor, 14 if l == level_preview_label else 18))
		else:
			l.remove_theme_font_size_override("font_size")
	var node_fs := maxi(floor, 14)
	for row in level_rows:
		for k in ["id", "name", "tag", "dots", "status"]:
			var l: Label = row[k]
			if compact:
				l.add_theme_font_size_override("font_size", node_fs)
			else:
				l.remove_theme_font_size_override("font_size")


func _layout_level_end() -> void:
	if level_end_card == null:
		return
	var box := _card_size(860.0, 640.0)
	var w := box.x
	var h := box.y
	level_end_card.custom_minimum_size = Vector2(w, h)
	level_end_card.offset_left = -w / 2.0
	level_end_card.offset_right = w / 2.0
	level_end_card.offset_top = -h / 2.0
	level_end_card.offset_bottom = h / 2.0
	for b in [le_btn_select, le_btn_retry, le_btn_next]:
		b.custom_minimum_size = Vector2((120.0 if compact else 150.0) * ui_scale, (42.0 if compact else 46.0) * ui_scale)
	var floor := _font_floor()
	for l in [level_end_title, level_end_sub, level_end_carry, level_end_fail, level_end_ending]:
		if compact:
			l.add_theme_font_size_override("font_size", maxi(floor, 14 if (l == level_end_carry or l == level_end_fail) else 18))
		else:
			l.remove_theme_font_size_override("font_size")
	for e in level_end_stamp_panels:
		e["panel"].custom_minimum_size = Vector2(92 if compact else 108, 48 if compact else 54)


func _layout_choice() -> void:
	if choice_card == null:
		return
	var box := _card_size(720.0, 300.0)
	choice_card.custom_minimum_size = box
	choice_card.offset_left = -box.x / 2.0
	choice_card.offset_right = box.x / 2.0
	choice_card.offset_top = -box.y / 2.0
	choice_card.offset_bottom = box.y / 2.0
	for b in choice_buttons:
		b.custom_minimum_size.y = 56.0 * ui_scale

func _stamp_dots(n: int) -> String:
	n = clampi(n, 0, 3)
	return "●".repeat(n) + "○".repeat(3 - n)


func _refresh_level_select() -> void:
	level_select_title.text = "Main Street Ledger · %s" % String(main.chapter_title)
	level_select_sub.text = "Stamps %d / %d · Cleared %d / %d levels" % [
		int(main._total_stamps()), int(main.level_order.size()) * 3,
		int(main._cleared_count()), int(main.level_order.size())]
	var items: Array = main.level_menu_items()
	var selected := int(main.level_select_index)
	for i in range(level_rows.size()):
		var row: Dictionary = level_rows[i]
		if i >= items.size():
			row["panel"].visible = false
			continue
		var it: Dictionary = items[i]
		row["panel"].visible = true
		var real := bool(it["real"])
		row["id"].text = String(it["id"])
		row["name"].text = String(it["title"])
		row["tag"].text = String(it["tag"]) if real else "Coming Soon"
		row["dots"].text = _stamp_dots(int(it["stamps"])) if real else "— — —"
		var st := ""
		if not real or bool(it["locked"]):
			st = "Locked"
		elif bool(it["is_current"]):
			st = "Current"
		elif bool(it["cleared"]):
			st = "Cleared"
		else:
			st = "Open"
		row["status"].text = st
		var style: StyleBox = card_style
		if i == selected and not bool(it["locked"]):
			style = level_sel_style
		elif not real or bool(it["locked"]):
			style = level_locked_style
		row["panel"].add_theme_stylebox_override("panel", style)
		var locked := not real or bool(it["locked"])
		var dim := Palette.INK_FAINT if locked else Palette.INK
		row["id"].add_theme_color_override("font_color",
			Palette.INK_FAINT if locked else Palette.SEAL_TEXT)
		row["name"].add_theme_color_override("font_color",
			Palette.SEAL_TEXT if i == selected and not locked else dim)
		row["tag"].add_theme_color_override("font_color", Palette.INK_FAINT if locked else Palette.INK_SOFT)
		row["dots"].add_theme_color_override("font_color",
			Palette.INK_FAINT if locked else (Palette.SEAL if int(it["stamps"]) > 0 else Palette.INK_SOFT))
		row["status"].add_theme_color_override("font_color",
			Palette.SEAL_TEXT if bool(it["is_current"]) else (Palette.INK_FAINT if locked else Palette.INK_SOFT))
	# 走过且下一关已解锁的路段用朱红线，没走过的保持墨色虚线。
	var done: Array = []
	for i in range(mini(items.size(), level_rows.size()) - 1):
		var a: Dictionary = items[i]
		var b: Dictionary = items[i + 1]
		done.append(bool(a.get("cleared", false)) and bool(b.get("real", false))
			and not bool(b.get("locked", true)))
	level_map_path.set_map(level_map_path.points, done)
	level_preview_label.text = main.level_preview(selected)
	var ok := selected >= 0 and selected < items.size() and bool(items[selected]["real"]) and not bool(items[selected]["locked"])
	level_start_btn.disabled = not ok
	level_start_btn.text = "Open Cart" if not ok or not bool(items[selected]["cleared"]) else "Replay Level"


func _refresh_level_end() -> void:
	var r: Dictionary = main.level_result
	if r.is_empty():
		return
	var cleared := bool(r.get("cleared", false))
	var stamps := int(r.get("stamps", 0))
	level_end_title.text = "%s %s · Level Results" % [r.get("level_id", ""), r.get("title", "")]
	level_end_sub.text = ("Passed · %d / 3 stamps" % stamps) if cleared else "Failed · 0/3 stamps"
	level_end_sub.add_theme_color_override("font_color", Palette.GOOD if cleared else Palette.BAD)
	var goals: Array = r.get("goals", [])
	for i in range(level_end_goal_labels.size()):
		var l: Label = level_end_goal_labels[i]
		if i < goals.size():
			var g: Dictionary = goals[i]
			l.visible = true
			l.text = "%s %s | %s" % ["✓" if bool(g.get("done", false)) else "×",
				String(g.get("label", "")), String(g.get("progress", ""))]
			l.add_theme_color_override("font_color", Palette.GOOD if bool(g.get("done", false)) else Palette.BAD)
		else:
			l.visible = false
	var fl: Dictionary = r.get("stamp_flags", {})
	var keys := ["primary", "stamp2", "stamp3"]
	for i in range(level_end_stamp_panels.size()):
		var e: Dictionary = level_end_stamp_panels[i]
		var ok := bool(fl.get(keys[i], false))
		e["panel"].add_theme_stylebox_override("panel", level_stamp_on if ok else level_stamp_off)
		e["label"].add_theme_color_override("font_color", Palette.SEAL_DEEP if ok else Palette.INK_FAINT)
		e["state"].text = "Stamped" if ok else "Not stamped"
		e["state"].add_theme_color_override("font_color", Palette.SEAL_TEXT if ok else Palette.INK_FAINT)
	var next_id := String(r.get("next_level", ""))
	var next_start := int(r.get("next_start_cash", 0))
	var ratio := int(round(float(r.get("carry_ratio", 0.30)) * 100.0))
	if cleared:
		level_end_fail.visible = false
		var end_cash := int(r.get("end_cash", 0))
		if next_id != "":
			var carry_in := next_start - int(main.level_by_id[next_id].get("start_money_base", next_start))
			level_end_carry.text = "Cash %s → %d%% carries over %s · next start %s | rep %.1f · %d regulars" % [
				main._yuan(end_cash), ratio, main._yuan(maxi(0, carry_in)), main._yuan(next_start),
				float(r.get("rep", 0.0)), int(r.get("familiar_count", 0))]
		elif bool(r.get("chapter_final", false)):
			level_end_carry.text = "Cash %s | rep %.1f · Chapter 1 'A Month on Main Street' complete." % [
				main._yuan(end_cash), float(r.get("rep", 0.0))]
		else:
			level_end_carry.text = "Cash %s | rep %.1f · more levels coming in M2." % [
				main._yuan(end_cash), float(r.get("rep", 0.0))]
	else:
		level_end_fail.visible = true
		var reasons: Array = r.get("fail_reasons", [])
		level_end_fail.text = "Missed: " + ("; ".join(reasons) if not reasons.is_empty() else "main goals")
		level_end_carry.text = "Pre-level snapshot: %s / rep %.1f. Retrying restarts from here; cleared records and stamps are kept." % [
			main._yuan(int(r.get("start_cash", 0))), float(r.get("start_rep", 0.0))]
	# 1-6 章节终局：无论通关还是失败，都回读 5 结局之一 + 3 条因果。
	var ce = r.get("chapter_ending", {})
	var show_ce: bool = ce is Dictionary and not (ce as Dictionary).is_empty()
	level_end_ending.visible = show_ce
	if show_ce:
		var lines: Array = ["Chapter ending · %s (%s)" % [ce.get("title", ""), ce.get("identity", "")]]
		lines.append(String(ce.get("para", "")))
		for line in ce.get("readback", []):
			lines.append(String(line))
		level_end_ending.text = "\n".join(lines)
		level_end_ending.add_theme_color_override("font_color", Palette.SEAL_TEXT)
	le_btn_next.visible = cleared and next_id != ""
	le_btn_next.text = "Next Level"
	le_btn_retry.visible = true
	le_btn_select.visible = true


func _build_portrait() -> void:
	portrait = Control.new()
	portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
	portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	portrait.visible = false
	root.add_child(portrait)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.07, 0.11, 0.92)
	portrait.add_child(bg)
	var l := _label("Rotate to Landscape", &"Title")
	l.set_anchors_preset(Control.PRESET_CENTER)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.offset_left = -120
	l.offset_right = 120
	l.offset_top = -30
	l.offset_bottom = 30
	l.add_theme_color_override("font_color", Palette.CREAM)
	portrait.add_child(l)

# ---- 自动断言：关键控件矩形 ----------------------------------------------------------------

## 导出关键控件矩形（CanvasLayer 逻辑坐标，与 _sync_scale 的视口同一空间），
## 供 --ui-rects 做「不超出视口」的自动断言。空数组 = 控件不存在/不可见。
func ui_rects() -> Dictionary:
	var vp := get_viewport().get_visible_rect().size
	var rows: Array = []
	for r in settle_rows:
		rows.append({
			"label": _rect_of(r["label"]),
			"value": _rect_of(r["value"]),
			"value_min": _min_of(r["value"]),
		})
	var stamps: Array = []
	for e in level_end_stamp_panels:
		stamps.append(_rect_of(e["panel"]))
	var nodes: Array = []
	for row in level_rows:
		nodes.append(_rect_of(row["panel"]))
	var le_buttons: Array = []
	for b in [le_btn_select, le_btn_retry, le_btn_next]:
		le_buttons.append(_rect_of(b))
	return {
		"viewport": [vp.x, vp.y],
		"window": [float(get_window().size.x), float(get_window().size.y)],
		"min_size": [float(get_window().min_size.x), float(get_window().min_size.y)],
		"ui_scale": ui_scale,
		"compact": compact,
		"settle": {
			"visible": settle != null and settle.visible,
			"card": _rect_of(settle_card),
			"scroll": _rect_of(settle_scroll),
			"body": _rect_of(settle_body),
			"body_min": _min_of(settle_body),
			"footer": _rect_of(settle_footer),
			"button": _rect_of(settle_button),
			"rent": _rect_of(settle_rent),
			"rows": rows,
		},
		"level_end": {
			"visible": level_end != null and level_end.visible,
			"card": _rect_of(level_end_card),
			"scroll": _rect_of(level_end_scroll),
			"body": _rect_of(level_end_body),
			"body_min": _min_of(level_end_body),
			"foot": _rect_of(level_end_foot),
			"buttons": le_buttons,
			"stamps": stamps,
		},
		"level_select": {
			"visible": level_select != null and level_select.visible,
			"card": _rect_of(level_select_card),
			"map": _rect_of(level_map),
			"nodes": nodes,
		},
		"hud": {
			"ledger": _rect_of(ledger),
			"open_button": _rect_of(open_button),
			"key_row": _rect_of(key_row),
			"footer_hint": _rect_of(footer_hint),
		},
	}

func _rect_of(c: Control) -> Array:
	if c == null or not c.is_visible_in_tree():
		return []
	var r := c.get_global_rect()
	return [r.position.x, r.position.y, r.size.x, r.size.y]

func _min_of(c: Control) -> Array:
	if c == null:
		return []
	var m := c.get_combined_minimum_size()
	return [m.x, m.y]

# ---- Scale (方案 A：UI 层反向缩放) --------------------------------------------------------

func _sync_scale(force: bool) -> void:
	var factor := maxf(1.0, DisplayServer.screen_get_scale())
	var win := size_override if size_override.x > 0.0 and size_override.y > 0.0 else Vector2(get_window().size) / factor
	if win.x <= 0 or win.y <= 0:
		return
	var s := minf(win.x / W, win.y / H)
	var ui := clampf(1.0 / maxf(s, 0.01), 1.0, 2.0)
	var comp := win.y < 480.0
	if comp:
		# 紧凑窗口不把字号放到 1.85：829×390 上一屏放不下 7 字段 + 请求。
		ui = minf(ui, 1.3)
	var vp := get_viewport().get_visible_rect().size
	if not force and is_equal_approx(ui, ui_scale) and comp == compact and is_equal_approx(s, last_s) and vp == last_vp:
		return
	ui_scale = ui
	compact = comp
	last_s = s
	last_vp = vp
	# Keep the canvas in 1280x720 logical space; compensate small windows by
	# enlarging UI units instead of transforming the layer (works with aspect=keep).
	transform = Transform2D.IDENTITY
	ZaodianTheme.apply_scale(theme, ui, _render_scale())
	var panel := (340.0 if comp else 440.0) * ui
	ledger.offset_left = -panel
	ledger.offset_right = 0
	footer_hint.visible = not comp
	key_row.visible = true
	if svc_key_hint != null:
		svc_key_hint.visible = not comp
	ledger_vbox.add_theme_constant_override("separation", 6 if comp else 8)
	if service_box != null:
		service_box.add_theme_constant_override("separation", 4 if comp else 8)
	for row in field_rows:
		row["minus"].custom_minimum_size = Vector2(32, 24) * ui
		row["plus"].custom_minimum_size = Vector2(32, 24) * ui
	open_button.custom_minimum_size.y = 48.0 if comp else 52.0 * ui
	for g in group_rules:
		var gb: VBoxContainer = g["box"]
		gb.add_theme_constant_override("separation", 1 if comp else 6)
		g["top"].custom_minimum_size = Vector2(0, 1 if comp else 2)
		g["bottom"].custom_minimum_size = Vector2(0, 1 if comp else 2)
	_layout_settle()
	_layout_level_select()
	_layout_level_end()
	_layout_choice()
	for b in key_row.get_children():
		if b is Button:
			b.custom_minimum_size = Vector2(72, 36) if comp else Vector2(72, 44) * ui
	rent_bar.custom_minimum_size.y = 8.0 * ui

## 画布(1280×720)到窗口物理像素的缩放；字号下限由 ZaodianTheme.font_floor 统一给出。
func _render_scale() -> float:
	# 截图时窗口是 shot_size × 屏幕缩放，最终图像会缩回 shot_size；
	# 字号下限按最终图像算，才能与真实小窗一致。
	if size_override.x > 0.0 and size_override.y > 0.0:
		return minf(size_override.x / W, size_override.y / H)
	var px := Vector2(main.shot_size) if main != null and String(main.shot_path) != "" else Vector2(get_window().size)
	return minf(px.x / W, px.y / H)


func _font_floor() -> int:
	return ZaodianTheme.font_floor(_render_scale())


## 收摊卡尺寸：高度上限 = 视口高度 − 上下边距（24×2），内容多时由滚动区承担。
## 底部动作区在滚动区之外，所以按钮不会被正文挤走。
## 卡片基准尺寸 × 字号补偿系数（ui_scale），再按视口留 48px 边距封顶。
## 拉伸模式是 canvas_items，get_visible_rect() 恒为 1280×720 逻辑画布；
## 真正随窗口变化的是 ui_scale（小窗放大字号），所以卡片要按同一系数放大，
## 否则字涨了、卡没涨，右列（金额/印章/按钮）就会溢出并被裁掉。
func _card_size(base_w: float, base_h: float) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	return Vector2(
		minf(base_w * ui_scale, maxf(320.0, vp.x - 48.0)),
		minf(base_h * ui_scale, maxf(260.0, vp.y - 48.0)))

func _layout_settle() -> void:
	if settle_card == null:
		return
	# 660：1280×720 下 7 行 + 日志 + 房租刚好装下，正文不必滚动（更小的窗口再滚）。
	var box := _card_size(760.0, 660.0)
	var w := box.x
	var ch := box.y
	settle_card.custom_minimum_size = Vector2(w, ch)
	settle_card.offset_left = -w / 2.0
	settle_card.offset_right = w / 2.0
	settle_card.offset_top = -ch / 2.0
	settle_card.offset_bottom = ch / 2.0
	if settle_button != null:
		# 触屏热区下限 44：紧凑模式不再缩小。
		settle_button.custom_minimum_size = Vector2(minf(200.0, w * 0.32), 44.0 if compact else 52.0)
	_apply_settle_compact(compact)

## 紧凑模式：字号与行距按现有规则压小；卡片高度由 _layout_settle 按视口封顶。
func _apply_settle_compact(comp: bool) -> void:
	var floor := _font_floor()
	var pairs := [[settle_title, 20], [settle_gross, 22], [settle_rent, 13], [settle_forecast, 13], [settle_hint, 15]]
	for pair in pairs:
		if comp:
			pair[0].add_theme_font_size_override("font_size", maxi(floor, int(pair[1])))
		else:
			pair[0].remove_theme_font_size_override("font_size")
	for row in settle_rows:
		for k in ["label", "value"]:
			if comp:
				row[k].add_theme_font_size_override("font_size", maxi(floor, 14))
			else:
				row[k].remove_theme_font_size_override("font_size")
	for l in settle_logs:
		if comp:
			l.add_theme_font_size_override("font_size", maxi(floor, 12))
		else:
			l.remove_theme_font_size_override("font_size")

# ---- Refresh (只读状态) ------------------------------------------------------------------

func refresh() -> void:
	if main == null:
		return
	var phase: int = int(main.phase)
	var win := size_override if size_override.x > 0.0 and size_override.y > 0.0 else Vector2(get_window().size)
	var is_portrait := win.x < win.y
	portrait.visible = is_portrait
	var show_ledger: bool = phase == main.Phase.PREP or phase == main.Phase.SERVICE
	ledger.visible = show_ledger
	hud.visible = show_ledger
	if hud_slip != null:
		hud_slip.visible = show_ledger
	settle.visible = phase == main.Phase.SETTLE
	level_select.visible = phase == main.Phase.LEVEL_SELECT
	level_end.visible = phase == main.Phase.LEVEL_END
	var has_choice: bool = not main.choice.is_empty()
	choice_layer.visible = has_choice
	if show_ledger:
		var sb = ledger.get_theme_stylebox("panel")
		_refresh_hud()
		prep_scroll.visible = phase == main.Phase.PREP
		prep_footer.visible = phase == main.Phase.PREP
		svc_scroll.visible = phase == main.Phase.SERVICE
		if phase == main.Phase.PREP:
			_refresh_prep()
		else:
			_refresh_service()
	if phase == main.Phase.SETTLE:
		_refresh_settle()
	if phase == main.Phase.LEVEL_SELECT:
		_refresh_level_select()
	if phase == main.Phase.LEVEL_END:
		_refresh_level_end()
	if has_choice:
		_refresh_choice()

func _refresh_hud() -> void:
	hud_money.text = "Cash %s" % main._yuan(main.money)
	if main.is_level_mode():
		hud_day.text = "%s %s · Day %d/%d · %s" % [
			main.level_id, main.level_title(), int(main.day), int(main.days_total()),
			main.morning_event.get("name", "Clear")]
	else:
		hud_day.text = "Day %d · %s" % [main.day, main.morning_event.get("name", "Clear")]

func _refresh_header() -> void:
	header_name.text = String(main.shop_name)
	if main.is_level_mode():
		header_day.text = "Day %d/%d" % [int(main.day), int(main.days_total())]
		header_goal.visible = true
		header_goal.text = "Goal: %s" % main.level_goal_text()
		header_goal.add_theme_color_override("font_color", Palette.SEAL_TEXT)
	else:
		header_day.text = "Day %d" % main.day
		header_goal.visible = false
	var ev: Dictionary = main.morning_event
	var eid := String(ev.get("id", "clear"))
	var art_name: String = {"rain": "event.rain", "rival": "event.newstall", "cold": "event.cold"}.get(eid, "")
	event_art.texture = ui_tex.get(art_name, null) if art_name != "" else null
	event_art.visible = event_art.texture != null and not compact
	var wname: String = {"rain": "weather.rain", "cold": "weather.cold", "exam": "weather.hot"}.get(eid, "weather.sun")
	event_weather.texture = ui_tex.get(wname, null)
	event_name.text = String(ev.get("name", ""))
	event_note.text = "%s · costs ×%.1f" % [ev.get("note", ""), float(main.cost_mul)]
	var risky := float(ev.get("cust", 1.0)) < 1.0 or float(ev.get("cost", 1.0)) > 1.0
	event_accent.color = Palette.BAD if risky else Color.TRANSPARENT

func _refresh_prep() -> void:
	_refresh_header()
	if _prep_day != int(main.day):
		_prep_day = int(main.day)
		prep_scroll.scroll_vertical = 0
	event_note.visible = not compact
	var carried := int(main.inherited_egg) + int(main.inherited_meat)
	carry_stock_label.visible = int(main.day) == 1 and carried > 0
	if carry_stock_label.visible:
		carry_stock_label.text = "Carried stock: egg %d bacon %d (to-go cleared)" % [int(main.inherited_egg), int(main.inherited_meat)]
	forecast_label.visible = String(main.forecast_text) != ""
	forecast_label.text = "Forecast: %s" % main.forecast_text
	var show_guests: bool = int(main.day) == 2 and not main.guest_commitment_defs.is_empty()
	if show_guests:
		show_guests = false
		for c in main.guest_commitment_defs:
			if main.is_guest_enabled(String(c.get("guest_id", ""))):
				show_guests = true
	guest_box.visible = show_guests
	if show_guests:
		var can_more: bool = main.can_accept_more()
		for entry in guest_rows:
			var cid := String(entry["id"])
			var c: Dictionary = main._guest_commitment(cid)
			var enabled: bool = main.is_guest_enabled(String(c.get("guest_id", "")))
			entry["row"].visible = enabled
			if not enabled:
				continue
			var st := String(main.commitment_status(cid))
			entry["offer"].text = String(c.get("body", ""))
			var decided := st != ""
			entry["accept"].visible = not decided
			entry["decline"].visible = not decided
			entry["accept"].disabled = not can_more
			entry["state"].visible = decided
			if decided:
				entry["state"].text = {"accepted": "Promised", "done": "Kept", "broken": "Broken", "declined": "Declined"}.get(st, "")
			var col: Color = Palette.GOOD if (st == "accepted" or st == "done") else (Palette.BAD if st == "broken" else Palette.INK_FAINT)
			entry["state"].add_theme_color_override("font_color", col)
		guest_limit.visible = not can_more
	var vline: String = main.verbal_guest_line()
	level_verbal_label.visible = vline != ""
	if vline != "":
		level_verbal_label.text = vline
		level_verbal_label.add_theme_color_override("font_color", Palette.SEAL_TEXT)
	var rline: String = main.reserve_line()
	reserve_label.visible = rline != ""
	reserve_label.text = rline
	var short: Array = main.reserve_shortfall()
	if not short.is_empty():
		var s0: Dictionary = short[0]
		reserve_label.text = "%s (need %d more %s)" % [rline, int(s0["need"]), String(s0["label"])]
		reserve_label.add_theme_color_override("font_color", Palette.BAD)
	else:
		reserve_label.add_theme_color_override("font_color", Palette.INK_FAINT)
	for entry in commit_buttons:
		var cid := String(entry["id"])
		var cc: Dictionary = main._commitment_by_id(cid)
		var sel := cid == String(main.daily_commitment_id)
		var b: Button = entry["button"]
		b.text = String(cc.get("name", cid))
		b.theme_type_variation = &"CommitSel" if sel else &"Compact"
	commit_box.visible = main.is_commitments_enabled()
	var cur: Dictionary = main._commitment()
	commit_desc.text = ("%s → %s" % [main._commit_desc(cur), main._commit_reward_text(cur)]) if not cur.is_empty() else ""
	commit_hint.text = String(cur.get("hint", "")) if not compact else ""
	var fs: Array = main._fields()
	for i in range(mini(fs.size(), field_rows.size())):
		var f: Dictionary = fs[i]
		var row: Dictionary = field_rows[i]
		var sel := (i + 1) == int(main.prep_focus)
		row["accent"].color = Palette.SEAL if sel else Color.TRANSPARENT
		row["label"].add_theme_color_override("font_color", Palette.SEAL_TEXT if sel else Palette.INK_SOFT)
		if String(f["kind"]) == "price":
			var id := String(f["item"])
			if row.has("row"):
				row["row"].visible = main._orderable_items().has(id)
			var item: Dictionary = main._item(id)
			row["label"].text = String(item.get("short", "")) if compact else String(item.get("name", ""))
			row["cost"].text = "Cost %s" % main._yuan(main._item_cost(id))
			row["value"].text = main._yuan(int(main.prices.get(id, 0)))
		else:
			var ing := String(f["ingredient"])
			row["label"].text = ("Egg" if ing == "egg" else "Bacon") if compact else (("Egg" if ing == "egg" else "Bacon") + " stock")
			var unit: int = main._unit_cost(ing)
			var n: int = int(main.stock_egg) if ing == "egg" else int(main.stock_meat)
			var free_n: int = int(main.inherited_egg) if ing == "egg" else int(main.inherited_meat)
			row["cost"].text = "×%s" % main._yuan(unit)
			if int(main.day) == 1 and free_n > 0:
				row["value"].text = "%d · %s (+%d free)" % [n, main._yuan(maxi(0, n - free_n) * unit), free_n]
			else:
				row["value"].text = "%d · %s" % [n, main._yuan(n * unit)]
		row["cost"].visible = not compact
		if row["icon"] != null:
			row["icon"].visible = not compact
	var rent: int = maxi(0, main.rent_total() - int(main.rent_cut))
	var gap: int = maxi(0, rent - int(main.money))
	if main.rent_total() <= 0:
		rent_label.text = "No rent this level"
		rent_gap.text = "—"
	else:
		rent_label.text = "Rent due Day %d: %s" % [int(main.days_total()), main._yuan(rent)]
		rent_gap.text = ("Short %s" % main._yuan(gap)) if gap > 0 else "Covered"
	rent_gap.add_theme_color_override("font_color", Palette.BAD if gap > 0 else Palette.GOOD)
	rent_bar.value = 100.0 * minf(1.0, float(main.money) / float(maxi(1, rent)))
	footer_hint.visible = not compact
	var prep_cost := int(main._prep_cost())
	var daily_cost := int(main._daily_cost())
	open_button.disabled = int(main.money) < prep_cost + daily_cost
	open_button.text = ("Open · %s (incl. %s stall fee)" % [main._yuan(prep_cost + daily_cost), main._yuan(daily_cost)]) if not compact else ("Open · %s" % main._yuan(prep_cost + daily_cost))

func _refresh_service() -> void:
	_refresh_header()
	if compact:
		svc_income.text = "Income +%s\nCosts −%s" % [main._yuan(main.income), main._yuan(main.cost)]
		svc_cost.visible = false
	else:
		svc_income.text = "Income +%s" % main._yuan(main.income)
		svc_cost.text = "Costs −%s" % main._yuan(main.cost)
		svc_cost.visible = true
	svc_gross.text = "Gross %s" % main._signed(int(main.income) - int(main.cost))
	svc_gross.add_theme_color_override("font_color", Palette.GOOD if int(main.income) - int(main.cost) >= 0 else Palette.BAD)
	for entry in stock_tiles:
		var id := String(entry["id"])
		var n: int = main._can_make(id)
		entry["tile"].visible = main._orderable_items().has(id)
		entry["count"].text = "%d" % n
		entry["count"].add_theme_color_override("font_color", Palette.BAD if n <= 0 else Palette.INK)
		entry["tile"].add_theme_stylebox_override("panel", tile_style_low if n <= 1 else tile_style)
	stock_can.text = "Sellable: Egg %d · Bacon %d" % [int(main.sellable_egg()), int(main.sellable_meat())]
	svc_reserve.visible = int(main.reserved_egg) > 0 or int(main.reserved_meat) > 0
	svc_reserve.text = "Held: Egg %d · Bacon %d" % [int(main.reserved_egg), int(main.reserved_meat)]
	svc_steamer.text = main._steamer_status_text(compact)
	var pack_total := 0
	for entry in pack_entries:
		var n: int = int(main.packed.get(String(entry["id"]), 0))
		pack_total += n
		entry["box"].visible = n > 0
		entry["count"].text = "×%d" % n
	pack_empty.visible = pack_total == 0
	svc_key_hint.text = _steam_hint_text()
	for entry in key_buttons:
		entry["button"].visible = main._orderable_items().has(String(entry["id"]))
	var leaves := int(main.stockouts)
	svc_stockout_row.visible = leaves > 0
	if leaves > 0:
		var rs: Dictionary = main.stockout_reasons
		if compact:
			svc_stockout.text = "Walkouts %d · stock%d full%d wrong%d late%d" % [leaves, int(rs.get("no_stock", 0)), int(rs.get("steamer_full", 0)), int(rs.get("wrong_ready", 0)), int(rs.get("late", 0))]
		else:
			svc_stockout.text = "Walkouts %d · no stock %d · full %d · wrong %d · late %d" % [leaves, int(rs.get("no_stock", 0)), int(rs.get("steamer_full", 0)), int(rs.get("wrong_ready", 0)), int(rs.get("late", 0))]
	var lines: Array = main.day_lines
	var start := maxi(0, lines.size() - log_rows.size())
	# M-E：紧凑模式多了蒸笼行，只留最近 1 条流水（有断货时让位给断货行）。
	var keep_log: int = log_rows.size() if not compact else (0 if leaves > 0 else 1)
	for i in range(log_rows.size()):
		var row: Dictionary = log_rows[i]
		var idx := start + i
		if idx < lines.size():
			var L: Dictionary = lines[idx]
			var parts := String(L["text"]).split(": ", true, 1)
			row["who"].text = parts[0]
			row["what"].text = parts[1] if parts.size() > 1 else ""
			var amt := int(L["amt"])
			row["amt"].text = "—" if amt == 0 else main._signed(amt)
			row["amt"].add_theme_color_override("font_color", Palette.GOOD if amt > 0 else (Palette.BAD if amt < 0 else Palette.INK_SOFT))
			var tex = main._icon(String(L.get("item", "")))
			row["icon"].texture = tex
			row["icon"].visible = tex != null
			row["row"].visible = i >= log_rows.size() - keep_log
		else:
			row["row"].visible = false
	svc_today.text = ("%d/%d" % [int(main.sold), int(main.target)]) if compact else ("Today %d/%d" % [int(main.sold), int(main.target)])
	svc_rep.text = ("%.1f" % float(main.rep)) if compact else ("Rep %.1f" % float(main.rep))
	svc_bar.value = 100.0 * float(main.sold) / float(maxi(1, int(main.target)))
	var rent: int = maxi(0, main.rent_total() - int(main.rent_cut))
	var days := int(main.days_total())
	var left := days - int(main.day)
	if main.rent_total() <= 0:
		svc_rent.text = "No rent this level"
	elif compact:
		svc_rent.text = ("Rent %s · %d day%s left" % [main._yuan(rent), left, "" if left == 1 else "s"]) if left > 0 else ("Rent due today %s" % main._yuan(rent))
	else:
		svc_rent.text = ("Rent Day %d: %s (%d day%s left)" % [days, main._yuan(rent), left, "" if left == 1 else "s"]) if left > 0 else ("Rent due today %s" % main._yuan(rent))
	var c: Dictionary = main._commitment()
	if not c.is_empty() and main.is_commitments_enabled():
		var p: Dictionary = main._commit_progress(c)
		var metric := String(p["metric"])
		var tail := ""
		if metric == "gross":
			tail = "Gross %s / %s" % [main._signed(int(p["value"])), main._yuan(int(p["goal"]))]
		elif metric == "stockouts":
			tail = "Walkouts %d" % int(p["value"])
		else:
			tail = "%d / %d items" % [int(p["value"]), int(p["goal"])]
		svc_bonus.text = "Daily vow: %s · %s" % [c.get("name", ""), tail]
		# M-E：紧凑模式把这一行让给蒸笼/断货行，进度仍由 0/10 与进度条表达。
		svc_bonus.visible = not compact
	else:
		svc_bonus.visible = false

func leftover_text() -> String:
	if int(main.leftover) <= 0:
		return "0 items"
	if compact:
		return "%d items" % int(main.leftover)
	return "Egg %d / bacon %d · %d to-go unsold · wasted %s" % [int(main.stock_egg), int(main.stock_meat), int(main.waste_units), main._yuan(main.leftover_cost)]

func _refresh_settle() -> void:
	settle_title.text = "Day %d · Closing the books at %s" % [int(main.day), main.shop_name]
	settle_gross.text = "Gross today %s" % main._signed(int(main.income) - int(main.cost))
	settle_gross.add_theme_color_override("font_color", Palette.GOOD if int(main.income) - int(main.cost) >= 0 else Palette.BAD)
	var c: Dictionary = main._commitment()
	var commit_row := "—"
	var commit_ok := false
	if not c.is_empty() and main.is_commitments_enabled():
		var p: Dictionary = main._commit_progress(c)
		commit_ok = bool(p["done"])
		var reward: Dictionary = c.get("reward", {})
		if commit_ok:
			if reward.has("cash"):
				commit_row = "%s · done +%s" % [c.get("name", ""), main._yuan(main._commit_reward_amount("commit_volume_cash", int(reward["cash"])))]
			elif reward.has("rent_cut"):
				commit_row = "%s · done, rent −%s" % [c.get("name", ""), main._yuan(main._commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"])))]
			else:
				commit_row = "%s · done" % c.get("name", "")
		else:
			var short := ""
			var metric := String(p["metric"])
			if metric == "gross":
				short = " (%s short)" % main._yuan(maxi(0, int(p["goal"]) - int(p["value"])))
			elif metric == "sold":
				short = " (%d items short)" % maxi(0, int(p["goal"]) - int(p["value"]))
			commit_row = "%s · missed%s" % [c.get("name", ""), short]
	var sold_parts: Array = []
	for id in main.item_ids:
		var nm := String(main._item(String(id)).get("short", id))
		sold_parts.append("%s %d" % [nm, int(main.sold_by_item.get(id, 0))])
	var sold_text := ("%d items" % int(main.sold_total_today())) if compact else " · ".join(sold_parts)
	var guest_parts: Array = []
	for a in main.accepted:
		if int(a.get("last_day", -1)) == int(main.day):
			var gc: Dictionary = main._guest_commitment(String(a.get("id", "")))
			guest_parts.append("%s %s" % [main._guest_name(gc), "kept" if bool(a.get("last_ok", false)) else "Broken"])
	var guest_row := "—" if guest_parts.is_empty() else " · ".join(guest_parts)
	var rows: Array = [
		["Income", "+" + main._yuan(main.income), Palette.GOOD],
		["Costs", "−" + main._yuan(main.cost), Palette.BAD],
		["Leftover", leftover_text(), Palette.BAD if int(main.leftover) > 0 else Palette.INK_SOFT],
		["Sold", sold_text, Palette.INK_SOFT],
		["Daily Vow", commit_row, Palette.GOOD if commit_ok else Palette.INK_SOFT],
		["Guest promises", guest_row, Palette.INK_SOFT],
		["On hand", main._yuan(main.money), Palette.INK],
	]
	# 关卡关闭每日承诺时，整行不显示（避免「今日承诺 —」占位）。
	if not main.is_commitments_enabled():
		rows[4] = ["", "", Palette.INK_SOFT]
	var ev_amt := int(main.morning_event.get("bonus", 0)) - int(main.morning_event.get("fee", 0))
	if ev_amt != 0:
		rows[6][1] = "%s (off-book %s)" % [main._yuan(main.money), main._signed(ev_amt)]
	for i in range(settle_rows.size()):
		var row: Dictionary = settle_rows[i]
		var data: Array = rows[i] if i < rows.size() else ["", "", Palette.INK_SOFT]
		row["label"].text = data[0]
		row["value"].text = data[1]
		row["value"].add_theme_color_override("font_color", data[2])
		row["label"].visible = data[0] != ""
		row["value"].visible = data[0] != ""
	var logs: Array = []
	for l in main.story_log:
		if String(l).begins_with("Day %d" % int(main.day)):
			logs.append(l)
	var start := maxi(0, logs.size() - settle_logs.size())
	for i in range(settle_logs.size()):
		var idx := start + i
		if idx < logs.size():
			settle_logs[i].text = logs[idx]
			settle_logs[i].visible = true
		else:
			settle_logs[i].visible = false
	var rent_now: int = maxi(0, main.rent_total() - int(main.rent_cut))
	var rent_gap: int = maxi(0, rent_now - int(main.money))
	if main.rent_total() <= 0:
		settle_rent.text = "No rent this level"
	else:
		settle_rent.text = ("Rent %s: short %s" % [main._yuan(rent_now), main._yuan(rent_gap)]) if rent_gap > 0 else ("Rent %s: covered" % main._yuan(rent_now))
	settle_rent.add_theme_color_override("font_color", Palette.SEAL_TEXT if rent_gap > 0 else Palette.GOOD)
	settle_forecast.visible = String(main.forecast_text) != ""
	settle_forecast.text = "Tomorrow's forecast: %s" % main.forecast_text
	var next_label := "Next Day" if int(main.day) < int(main.days_total()) else ("Level Results" if main.is_level_mode() else "Pay Rent")
	settle_hint.text = "Enter → " + next_label
	settle_button.text = next_label
	stamp.visible = true

func _refresh_choice() -> void:
	var kind := String(main.choice.get("kind", ""))
	choice_chip.text = {"reserve": "Promise hold", "event": String(main.morning_event.get("name", "Event"))}.get(kind, "Neighbor")
	choice_body.text = String(main.choice.get("text", ""))
	var opts: Array = main.choice.get("options", [])
	for i in range(choice_buttons.size()):
		var b: Button = choice_buttons[i]
		if i < opts.size():
			b.text = "%d. %s" % [i + 1, opts[i]]
			b.visible = true
		else:
			b.visible = false

func show_toast(text: String) -> void:
	toast_label.text = text
	toast_panel.visible = true
	toast_panel.modulate.a = 1.0
	if toast_tween != null and toast_tween.is_valid():
		toast_tween.kill()
	# --speed 也缩放 toast 停留时长，与 main.gd 的出餐/耐心缩放保持同一倍率。
	var spd := 1.0
	if main != null and main.get("sim_speed") != null:
		spd = maxf(0.1, float(main.get("sim_speed")))
	toast_tween = create_tween()
	toast_tween.tween_interval(1.6 / spd)
	toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.2 / spd)
	toast_tween.tween_callback(func(): toast_panel.visible = false)
