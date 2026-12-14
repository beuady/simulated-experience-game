class_name GameUI
extends CanvasLayer
## 账本 / 结算卡 / 选择框 / HUD / Toast — Control + Theme（规范 §2.2、§5）。
## 世界仍在 main.gd 的 _draw()；这里只读 main 的状态，不反写玩法。

const W := 1280.0
const H := 720.0

var main: Node
var theme: Theme
var ui_scale := 1.0
var compact := false
var last_s := 0.0
var last_vp := Vector2.ZERO
var _prep_day := -1

var root: Control
var hud: VBoxContainer
var hud_money: Label
var hud_day: Label
var ui_tex: Dictionary = {}

var ledger: PanelContainer
var ledger_vbox: VBoxContainer
var header_name: Label
var header_day: Label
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
var commit_buttons: Array = []
var commit_desc: Label
var commit_hint: Label
var forecast_label: Label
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
var choice_chip: Label
var choice_body: Label
var choice_buttons: Array = []

var portrait: Control

var tile_style: StyleBoxFlat
var tile_style_low: StyleBoxFlat
var stamp_style: StyleBoxFlat
var card_style: StyleBoxFlat

func build(owner_node: Node) -> void:
	main = owner_node
	layer = 10
	var body := _load_font("res://assets/fonts/NotoSansSC-Subset.ttf", true)
	var pixel := _load_font("res://assets/fonts/FusionPixel12.woff2", false)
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
	_build_portrait()
	_sync_scale(true)

func _process(_delta: float) -> void:
	_sync_scale(false)

func _flat(bg: Color, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(2)
	s.set_content_margin_all(pad)
	return s

func _load_font(path: String, smooth: bool) -> Font:
	if ResourceLoader.exists(path):
		var res = load(path)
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
	hud = VBoxContainer.new()
	hud.position = Vector2(32, 28)
	hud.add_theme_constant_override("separation", 4)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud)
	hud_money = _label("", &"HudBig")
	hud_day = _label("", &"HudSub")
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

	# 明日预报（第 2、3 天）
	var forecast_row := HBoxContainer.new()
	forecast_row.add_theme_constant_override("separation", 6)
	forecast_row.add_child(_ui_icon("ui.forecast", 16))
	forecast_label = _label("", &"Sub")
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
	guest_head_row.add_child(_label("街坊的请求（最多答应 2 件）", &"Sub"))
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
		var acc := _button("答应", &"Compact", func(): main.accept_commitment(cid))
		acc.custom_minimum_size = Vector2(48, 24)
		var dec := _button("婉拒", &"Compact", func(): main.decline_commitment(cid))
		dec.custom_minimum_size = Vector2(48, 24)
		var state := _label("", &"Micro")
		row.add_child(acc)
		row.add_child(dec)
		row.add_child(state)
		guest_box.add_child(row)
		guest_rows.append({"id": cid, "offer": offer, "accept": acc, "decline": dec, "state": state})
	guest_limit = _label("最多答应 2 件", &"Micro")
	guest_box.add_child(guest_limit)

	# 今日承诺（三选一，横排：一行放得下 5 品项的账本）
	var commit_head_row := HBoxContainer.new()
	commit_head_row.add_theme_constant_override("separation", 6)
	commit_head_row.add_child(_ui_icon("ui.goal", 16))
	commit_head_row.add_child(_label("今日承诺（选一个）", &"Sub"))
	prep_box.add_child(commit_head_row)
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
	prep_box.add_child(crow)
	commit_desc = _label("", &"Micro")
	prep_box.add_child(commit_desc)
	commit_hint = _label("", &"Micro")
	prep_box.add_child(commit_hint)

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
	for ing in [["egg", "蛋"], ["meat", "肉"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var accent := ColorRect.new()
		accent.custom_minimum_size = Vector2(2, 28)
		accent.color = Color.TRANSPARENT
		row.add_child(accent)
		var nm := _label(String(ing[1]) + "备货", &"Micro")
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

	open_button = _button("开门（空格）", &"Primary", func(): main._open_shop())
	open_button.custom_minimum_size.y = 48
	prep_footer.add_child(open_button)

	footer_hint = _label("↑↓ 选行 · ←→ 调整 · 空格 开门", &"Micro")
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
		var tc := _label("0 份", &"Item")
		tc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var tn := _label(String(it.get("name", "")), &"Micro")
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
	pack_row.add_child(_label("打包", &"Micro"))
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
		parts.append("%s %s %ds" % [String(itd.get("serve_key", "")), String(itd.get("name", "")), int(round(main._steam_time(String(id))))])
	return " · ".join(parts) + " · 空格 蒸急需的（自动打包出餐）"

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
	var stamp_label := _label("对账", &"Pixel")
	stamp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stamp_label.add_theme_color_override("font_color", Palette.SEAL_DEEP)
	stamp.add_child(stamp_label)
	head.add_child(stamp)
	v.add_child(head)

	# 正文进滚动区：内容多时卡内滚动，不把卡片撑出屏幕。
	settle_scroll = ScrollContainer.new()
	settle_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settle_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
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
	var l := _label("请横屏", &"Title")
	l.set_anchors_preset(Control.PRESET_CENTER)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.offset_left = -120
	l.offset_right = 120
	l.offset_top = -30
	l.offset_bottom = 30
	l.add_theme_color_override("font_color", Palette.CREAM)
	portrait.add_child(l)

# ---- Scale (方案 A：UI 层反向缩放) --------------------------------------------------------

func _sync_scale(force: bool) -> void:
	var factor := maxf(1.0, DisplayServer.screen_get_scale())
	var win := Vector2(get_window().size) / factor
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
	ZaodianTheme.apply_scale(theme, ui)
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
	for b in key_row.get_children():
		if b is Button:
			b.custom_minimum_size = Vector2(72, 36) if comp else Vector2(72, 44) * ui
	rent_bar.custom_minimum_size.y = 8.0 * ui

## 收摊卡尺寸：高度上限 = 视口高度 − 上下边距（24×2），内容多时由滚动区承担。
## 底部动作区在滚动区之外，所以按钮不会被正文挤走。
func _layout_settle() -> void:
	if settle_card == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var w := minf(760.0, maxf(320.0, vp.x - 48.0))
	var max_h := maxf(240.0, vp.y - 48.0)
	var ch := minf(620.0, max_h)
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
	var pairs := [[settle_title, 20], [settle_gross, 22], [settle_rent, 13], [settle_forecast, 13], [settle_hint, 15]]
	for pair in pairs:
		if comp:
			pair[0].add_theme_font_size_override("font_size", pair[1])
		else:
			pair[0].remove_theme_font_size_override("font_size")
	for row in settle_rows:
		for k in ["label", "value"]:
			if comp:
				row[k].add_theme_font_size_override("font_size", 14)
			else:
				row[k].remove_theme_font_size_override("font_size")
	for l in settle_logs:
		if comp:
			l.add_theme_font_size_override("font_size", 12)
		else:
			l.remove_theme_font_size_override("font_size")

# ---- Refresh (只读状态) ------------------------------------------------------------------

func refresh() -> void:
	if main == null:
		return
	var phase: int = int(main.phase)
	var win := get_window().size
	var is_portrait := win.x < win.y
	portrait.visible = is_portrait
	var show_ledger: bool = phase == main.Phase.PREP or phase == main.Phase.SERVICE
	ledger.visible = show_ledger
	hud.visible = show_ledger
	settle.visible = phase == main.Phase.SETTLE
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
	if has_choice:
		_refresh_choice()

func _refresh_hud() -> void:
	hud_money.text = "手头 %s" % main._yuan(main.money)
	hud_day.text = "第 %d 天 · %s" % [main.day, main.morning_event.get("name", "晴")]

func _refresh_header() -> void:
	header_name.text = String(main.shop_name)
	header_day.text = "第 %d 天" % main.day
	var ev: Dictionary = main.morning_event
	var eid := String(ev.get("id", "clear"))
	var art_name: String = {"rain": "event.rain", "rival": "event.newstall", "cold": "event.cold"}.get(eid, "")
	event_art.texture = ui_tex.get(art_name, null) if art_name != "" else null
	event_art.visible = event_art.texture != null and not compact
	var wname: String = {"rain": "weather.rain", "cold": "weather.cold", "exam": "weather.hot"}.get(eid, "weather.sun")
	event_weather.texture = ui_tex.get(wname, null)
	event_name.text = String(ev.get("name", ""))
	event_note.text = "%s · 进价 ×%.1f" % [ev.get("note", ""), float(main.cost_mul)]
	var risky := float(ev.get("cust", 1.0)) < 1.0 or float(ev.get("cost", 1.0)) > 1.0
	event_accent.color = Palette.BAD if risky else Color.TRANSPARENT

func _refresh_prep() -> void:
	_refresh_header()
	if _prep_day != int(main.day):
		_prep_day = int(main.day)
		prep_scroll.scroll_vertical = 0
	event_note.visible = not compact
	forecast_label.visible = String(main.forecast_text) != ""
	forecast_label.text = "预报：%s" % main.forecast_text
	var show_guests: bool = int(main.day) == 2 and not main.guest_commitment_defs.is_empty()
	guest_box.visible = show_guests
	if show_guests:
		var can_more: bool = main.can_accept_more()
		for entry in guest_rows:
			var cid := String(entry["id"])
			var c: Dictionary = main._guest_commitment(cid)
			var st := String(main.commitment_status(cid))
			entry["offer"].text = String(c.get("body", ""))
			var decided := st != ""
			entry["accept"].visible = not decided
			entry["decline"].visible = not decided
			entry["accept"].disabled = not can_more
			entry["state"].visible = decided
			if decided:
				entry["state"].text = {"accepted": "已答应", "done": "已兑现", "broken": "已违约", "declined": "已婉拒"}.get(st, "")
			var col: Color = Palette.GOOD if (st == "accepted" or st == "done") else (Palette.BAD if st == "broken" else Palette.INK_FAINT)
			entry["state"].add_theme_color_override("font_color", col)
		guest_limit.visible = not can_more
	var rline: String = main.reserve_line()
	reserve_label.visible = rline != ""
	reserve_label.text = rline
	var short: Array = main.reserve_shortfall()
	if not short.is_empty():
		var s0: Dictionary = short[0]
		reserve_label.text = "%s（还差 %d 份%s）" % [rline, int(s0["need"]), String(s0["label"])]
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
			row["label"].text = (String(item.get("short", "")) + "价") if compact else String(item.get("name", ""))
			row["cost"].text = "成本 %s" % main._yuan(main._item_cost(id))
			row["value"].text = main._yuan(int(main.prices.get(id, 0)))
		else:
			var ing := String(f["ingredient"])
			row["label"].text = ("蛋备" if ing == "egg" else "肉备") if compact else (("蛋" if ing == "egg" else "肉") + "备货")
			var unit: int = main._unit_cost(ing)
			var n: int = int(main.stock_egg) if ing == "egg" else int(main.stock_meat)
			row["cost"].text = "×%s" % main._yuan(unit)
			row["value"].text = "%d 份 · %s" % [n, main._yuan(n * unit)]
		row["cost"].visible = not compact
		if row["icon"] != null:
			row["icon"].visible = not compact
	var rent: int = maxi(0, main._b_fen("rent", 105.0) - int(main.rent_cut))
	var gap: int = maxi(0, rent - int(main.money))
	rent_label.text = "房租 第 %d 天 %s" % [int(main.balance.get("days", 3)), main._yuan(rent)]
	rent_gap.text = ("还差 %s" % main._yuan(gap)) if gap > 0 else "够了"
	rent_gap.add_theme_color_override("font_color", Palette.BAD if gap > 0 else Palette.GOOD)
	rent_bar.value = 100.0 * minf(1.0, float(main.money) / float(maxi(1, rent)))
	footer_hint.visible = not compact
	var prep_cost := int(main._prep_cost())
	var daily_cost := int(main._daily_cost())
	open_button.disabled = int(main.money) < prep_cost + daily_cost
	open_button.text = ("开门 · %s（含出摊 %s）" % [main._yuan(prep_cost + daily_cost), main._yuan(daily_cost)]) if not compact else ("开门 · %s" % main._yuan(prep_cost + daily_cost))

func _refresh_service() -> void:
	_refresh_header()
	if compact:
		svc_income.text = "收入 +%s\n成本 −%s" % [main._yuan(main.income), main._yuan(main.cost)]
		svc_cost.visible = false
	else:
		svc_income.text = "收入 +%s" % main._yuan(main.income)
		svc_cost.text = "成本 −%s" % main._yuan(main.cost)
		svc_cost.visible = true
	svc_gross.text = "毛利 %s" % main._signed(int(main.income) - int(main.cost))
	svc_gross.add_theme_color_override("font_color", Palette.GOOD if int(main.income) - int(main.cost) >= 0 else Palette.BAD)
	for entry in stock_tiles:
		var id := String(entry["id"])
		var n: int = main._can_make(id)
		entry["count"].text = "%d 份" % n
		entry["count"].add_theme_color_override("font_color", Palette.BAD if n <= 0 else Palette.INK)
		entry["tile"].add_theme_stylebox_override("panel", tile_style_low if n <= 1 else tile_style)
	stock_can.text = "可卖 蛋 %d · 肉 %d" % [int(main.sellable_egg()), int(main.sellable_meat())]
	svc_reserve.visible = int(main.reserved_egg) > 0 or int(main.reserved_meat) > 0
	svc_reserve.text = "预留 蛋 %d · 肉 %d" % [int(main.reserved_egg), int(main.reserved_meat)]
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
			svc_stockout.text = "断货 %d · 没料%d 满格%d 蒸错%d 来不及%d" % [leaves, int(rs.get("no_stock", 0)), int(rs.get("steamer_full", 0)), int(rs.get("wrong_ready", 0)), int(rs.get("late", 0))]
		else:
			svc_stockout.text = "断货 %d 次 · 没料 %d · 满格 %d · 蒸错 %d · 来不及 %d" % [leaves, int(rs.get("no_stock", 0)), int(rs.get("steamer_full", 0)), int(rs.get("wrong_ready", 0)), int(rs.get("late", 0))]
	var lines: Array = main.day_lines
	var start := maxi(0, lines.size() - log_rows.size())
	# M-E：紧凑模式多了蒸笼行，只留最近 1 条流水（有断货时让位给断货行）。
	var keep_log: int = log_rows.size() if not compact else (0 if leaves > 0 else 1)
	for i in range(log_rows.size()):
		var row: Dictionary = log_rows[i]
		var idx := start + i
		if idx < lines.size():
			var L: Dictionary = lines[idx]
			var parts := String(L["text"]).split("：", true, 1)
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
	svc_today.text = ("%d/%d" % [int(main.sold), int(main.target)]) if compact else ("今日 %d/%d" % [int(main.sold), int(main.target)])
	svc_rep.text = ("%.1f" % float(main.rep)) if compact else ("口碑 %.1f" % float(main.rep))
	svc_bar.value = 100.0 * float(main.sold) / float(maxi(1, int(main.target)))
	var rent: int = maxi(0, main._b_fen("rent", 105.0) - int(main.rent_cut))
	var days := int(main.balance.get("days", 3))
	var left := days - int(main.day)
	if compact:
		svc_rent.text = ("房租 %s · 还有%d天" % [main._yuan(rent), left]) if left > 0 else ("今天交房租 %s" % main._yuan(rent))
	else:
		svc_rent.text = ("房租 第%d天 %s（还有%d天）" % [days, main._yuan(rent), left]) if left > 0 else ("今天交房租 %s" % main._yuan(rent))
	var c: Dictionary = main._commitment()
	if not c.is_empty():
		var p: Dictionary = main._commit_progress(c)
		var metric := String(p["metric"])
		var tail := ""
		if metric == "gross":
			tail = "毛利 %s / %s" % [main._signed(int(p["value"])), main._yuan(int(p["goal"]))]
		elif metric == "stockouts":
			tail = "断货 %d 次" % int(p["value"])
		else:
			tail = "%d / %d 份" % [int(p["value"]), int(p["goal"])]
		svc_bonus.text = "今日承诺：%s · %s" % [c.get("name", ""), tail]
		# M-E：紧凑模式把这一行让给蒸笼/断货行，进度仍由 0/10 与进度条表达。
		svc_bonus.visible = not compact
	else:
		svc_bonus.visible = false

func leftover_text() -> String:
	if int(main.leftover) <= 0:
		return "0 份"
	if compact:
		return "%d 份" % int(main.leftover)
	return "原料 蛋%d/肉%d · 打包未售 %d 份 · 白花 %s" % [int(main.stock_egg), int(main.stock_meat), int(main.waste_units), main._yuan(main.leftover_cost)]

func _refresh_settle() -> void:
	settle_title.text = "第 %d 天 · 「%s」收摊" % [int(main.day), main.shop_name]
	settle_gross.text = "今日毛利 %s" % main._signed(int(main.income) - int(main.cost))
	settle_gross.add_theme_color_override("font_color", Palette.GOOD if int(main.income) - int(main.cost) >= 0 else Palette.BAD)
	var c: Dictionary = main._commitment()
	var commit_row := "—"
	var commit_ok := false
	if not c.is_empty():
		var p: Dictionary = main._commit_progress(c)
		commit_ok = bool(p["done"])
		var reward: Dictionary = c.get("reward", {})
		if commit_ok:
			if reward.has("cash"):
				commit_row = "%s · 达成 +%s" % [c.get("name", ""), main._yuan(main._commit_reward_amount("commit_volume_cash", int(reward["cash"])))]
			elif reward.has("rent_cut"):
				commit_row = "%s · 达成 房租 −%s" % [c.get("name", ""), main._yuan(main._commit_reward_amount("commit_nostock_rent_cut", int(reward["rent_cut"])))]
			else:
				commit_row = "%s · 达成" % c.get("name", "")
		else:
			var short := ""
			var metric := String(p["metric"])
			if metric == "gross":
				short = "（差 %s）" % main._yuan(maxi(0, int(p["goal"]) - int(p["value"])))
			elif metric == "sold":
				short = "（差 %d 份）" % maxi(0, int(p["goal"]) - int(p["value"]))
			commit_row = "%s · 未达成%s" % [c.get("name", ""), short]
	var sold_parts: Array = []
	for id in main.item_ids:
		var nm := String(main._item(String(id)).get("short", id))
		sold_parts.append("%s%d" % [nm, int(main.sold_by_item.get(id, 0))])
	var sold_text := ("%d 份" % int(main.sold_total_today())) if compact else " · ".join(sold_parts)
	var guest_parts: Array = []
	for a in main.accepted:
		if int(a.get("last_day", -1)) == int(main.day):
			var gc: Dictionary = main._guest_commitment(String(a.get("id", "")))
			guest_parts.append("%s %s" % [main._guest_name(gc), "兑现" if bool(a.get("last_ok", false)) else "违约"])
	var guest_row := "—" if guest_parts.is_empty() else " · ".join(guest_parts)
	var rows: Array = [
		["收入", "+" + main._yuan(main.income), Palette.GOOD],
		["成本", "−" + main._yuan(main.cost), Palette.BAD],
		["剩货", leftover_text(), Palette.BAD if int(main.leftover) > 0 else Palette.INK_SOFT],
		["卖出", sold_text, Palette.INK_SOFT],
		["今日承诺", commit_row, Palette.GOOD if commit_ok else Palette.INK_SOFT],
		["街坊承诺", guest_row, Palette.INK_SOFT],
		["手上", main._yuan(main.money), Palette.INK],
	]
	var ev_amt := int(main.morning_event.get("bonus", 0)) - int(main.morning_event.get("fee", 0))
	if ev_amt != 0:
		rows[6][1] = "%s（账外 %s）" % [main._yuan(main.money), main._signed(ev_amt)]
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
		if String(l).begins_with("第%d天" % int(main.day)):
			logs.append(l)
	var start := maxi(0, logs.size() - settle_logs.size())
	for i in range(settle_logs.size()):
		var idx := start + i
		if idx < logs.size():
			settle_logs[i].text = logs[idx]
			settle_logs[i].visible = true
		else:
			settle_logs[i].visible = false
	var rent_now: int = maxi(0, main._b_fen("rent", 105.0) - int(main.rent_cut))
	var rent_gap: int = maxi(0, rent_now - int(main.money))
	settle_rent.text = ("房租 %s：还差 %s" % [main._yuan(rent_now), main._yuan(rent_gap)]) if rent_gap > 0 else ("房租 %s：够了" % main._yuan(rent_now))
	settle_rent.add_theme_color_override("font_color", Palette.SEAL_TEXT if rent_gap > 0 else Palette.GOOD)
	settle_forecast.visible = String(main.forecast_text) != ""
	settle_forecast.text = "明日预报：%s" % main.forecast_text
	var next_label := "下一天" if int(main.day) < int(main.balance.get("days", 3)) else "交房租"
	settle_hint.text = "回车 → " + next_label
	settle_button.text = next_label
	stamp.visible = true

func _refresh_choice() -> void:
	var kind := String(main.choice.get("kind", ""))
	choice_chip.text = {"reserve": "承诺预留", "event": String(main.morning_event.get("name", "事件"))}.get(kind, "街坊")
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
