class_name ZaodianTheme
extends RefCounted
## 由代码构建的 Theme — design/ux/zaodian-ui-hud.md §4、§6。
## 规格写的是 ui/theme/zaodian.tres；这里用工厂函数生成同样的资源，
## 便于运行时按窗口缩放更新字号（§3.2.1），也避免手写 .tres 的 sub_resource。

const F_BODY := &"Body"
const F_BODY_STRONG := &"BodyStrong"
const F_SUB := &"Sub"
const F_ITEM := &"Item"
const F_TITLE := &"Title"
const F_BIG := &"MoneyBig"
const F_HUD_BIG := &"HudBig"
const F_HUD_SUB := &"HudSub"
const F_MICRO := &"Micro"
const F_PIXEL := &"Pixel"

const ALL_VARIATIONS := [F_BODY, F_BODY_STRONG, F_SUB, F_ITEM, F_TITLE, F_BIG, F_HUD_BIG, F_HUD_SUB, F_MICRO, F_PIXEL]

static func build(body_font: Font, pixel_font: Font) -> Theme:
	var t := Theme.new()
	t.default_font = body_font
	t.default_font_size = 20

	var bold := FontVariation.new()
	bold.base_font = body_font
	bold.variation_embolden = 0.35
	var pix: Font = pixel_font if pixel_font != null else body_font

	_label_type(t, F_BODY, body_font, 20)
	_label_type(t, F_BODY_STRONG, bold, 20)
	_label_type(t, F_SUB, body_font, 18)
	_label_type(t, F_ITEM, bold, 24)
	_label_type(t, F_TITLE, pix, 24)
	_label_type(t, F_BIG, bold, 40)
	_label_type(t, F_HUD_BIG, bold, 26)
	_label_type(t, F_HUD_SUB, body_font, 20)
	_label_type(t, F_MICRO, body_font, 16)
	_label_type(t, F_PIXEL, pix, 24)

	t.set_color(&"font_color", F_SUB, Palette.INK_SOFT)
	t.set_color(&"font_color", F_MICRO, Palette.INK_FAINT)
	t.set_color(&"font_color", F_HUD_BIG, Palette.HUD)
	t.set_color(&"font_color", F_HUD_SUB, Palette.HUD_SOFT)
	t.set_color(&"font_color", F_TITLE, Palette.INK)
	t.set_color(&"font_color", F_PIXEL, Palette.INK)

	# Paper panel：HD-2D 皮肤 = Blender 像素贴图九宫格（左侧 6px 书脊装订线）；缺图回退平面纸。
	t.set_type_variation(&"Paper", &"PanelContainer")
	var paper_skin := skin_tex("paper_panel", [12, 10, 10, 10], [0, 0, 0, 0])
	if paper_skin != null:
		t.set_stylebox(&"panel", &"Paper", paper_skin)
	else:
		var paper := _flat(Palette.PAPER)
		paper.border_width_left = 6
		paper.border_color = Palette.PAPER_EDGE
		t.set_stylebox(&"panel", &"Paper", paper)

	# Card：HD-2D 皮肤 = 卡纸（2px 墨线边 + 右下折角），内容边距保持 0 不动布局。
	t.set_type_variation(&"Card", &"PanelContainer")
	var card_skin := skin_tex("card_panel", [8, 8, 8, 8], [0, 0, 0, 0])
	if card_skin != null:
		t.set_stylebox(&"panel", &"Card", card_skin)
	else:
		var card := _flat(Palette.PAPER)
		card.set_border_width_all(2)
		card.border_color = Palette.INK_30
		card.set_corner_radius_all(2)
		card.set_content_margin_all(0)
		t.set_stylebox(&"panel", &"Card", card)

	# Ticket：HD-2D 皮肤 = 米黄券纸 + 左侧朱红印条；内容边距仍为 8。
	t.set_type_variation(&"Ticket", &"PanelContainer")
	var ticket_skin := skin_tex("ticket_panel", [6, 4, 4, 4], [8, 8, 8, 8])
	if ticket_skin != null:
		t.set_stylebox(&"panel", &"Ticket", ticket_skin)
	else:
		var ticket := _flat(Palette.PAPER_ALT)
		ticket.border_width_left = 4
		ticket.border_width_top = 1
		ticket.border_width_bottom = 1
		ticket.border_width_right = 1
		ticket.border_color = Palette.SEAL
		ticket.set_content_margin_all(8)
		t.set_stylebox(&"panel", &"Ticket", ticket)

	# Chip：HD-2D 皮肤 = 小纸签（选择框里的说话人名牌）。
	t.set_type_variation(&"Chip", &"PanelContainer")
	var chip_skin := skin_tex("chip_panel", [4, 4, 4, 4], [8, 2, 8, 2])
	if chip_skin != null:
		t.set_stylebox(&"panel", &"Chip", chip_skin)
	else:
		var chip := _flat(Palette.PAPER_ALT)
		chip.set_corner_radius_all(2)
		chip.set_content_margin_all(0)
		chip.content_margin_left = 8
		chip.content_margin_right = 8
		chip.content_margin_top = 2
		chip.content_margin_bottom = 2
		t.set_stylebox(&"panel", &"Chip", chip)

	# Toast：HD-2D 皮肤 = 深色墨条提示（左侧一点朱红记号）。
	t.set_type_variation(&"Toast", &"PanelContainer")
	var toast_skin := skin_tex("toast_panel", [6, 6, 6, 6], [16, 10, 16, 10])
	if toast_skin != null:
		t.set_stylebox(&"panel", &"Toast", toast_skin)
	else:
		var toast := _flat(Color(0.047, 0.071, 0.102, 0.78))
		toast.set_corner_radius_all(2)
		toast.content_margin_left = 16
		toast.content_margin_right = 16
		toast.content_margin_top = 10
		toast.content_margin_bottom = 10
		t.set_stylebox(&"panel", &"Toast", toast)

	_button_type(t, &"Primary", Palette.SEAL_DEEP, Palette.CREAM, true, Color.TRANSPARENT, "btn_primary")
	_button_type(t, &"Secondary", Palette.PAPER_ALT, Palette.INK, false, Palette.INK_45, "btn_secondary")
	_button_type(t, &"KeyCap", Palette.KEYCAP_BG, Palette.CREAM, false, Palette.KEYCAP_EDGE, "btn_keycap")
	# Compact: 账本里的加减键与承诺选项，内容边距更小，一行能塞下 5 品项。
	for pair in [[&"Compact", Palette.PAPER_ALT, Palette.INK, false, "btn_secondary"], [&"CompactPrimary", Palette.SEAL_DEEP, Palette.CREAM, true, "btn_primary"]]:
		_button_type(t, pair[0], pair[1], pair[2], pair[3], Palette.INK_45 if not pair[3] else Color.TRANSPARENT)
		for sname in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
			var sb := t.get_stylebox(sname, pair[0]) as StyleBoxFlat
			if sb != null:
				sb.set_content_margin_all(2)
				sb.content_margin_left = 4
				sb.content_margin_right = 4
		_apply_button_skin(t, pair[0], pair[4], [4, 2, 4, 2])
		t.set_font_size(&"font_size", pair[0], 16)

	# CommitSel: 今日承诺的选中态——纸底 + 朱红左竖条，把实底红留给唯一的主动作（开门）。
	_button_type(t, &"CommitSel", Palette.PAPER_ALT, Palette.SEAL_TEXT, false, Palette.SEAL)
	for sname in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		var sb2 := t.get_stylebox(sname, &"CommitSel") as StyleBoxFlat
		if sb2 != null:
			sb2.set_content_margin_all(2)
			sb2.content_margin_left = 8
			sb2.content_margin_right = 6
			sb2.border_width_left = 3
			sb2.border_color = Palette.SEAL
	_apply_button_skin(t, &"CommitSel", "btn_commit", [8, 2, 6, 2])
	t.set_font_size(&"font_size", &"CommitSel", 16)

	var bar_bg_skin := skin_tex("bar_bg", [2, 2, 2, 2], [0, 0, 0, 0])
	var bar_fill_skin := skin_tex("bar_fill", [2, 2, 2, 2], [0, 0, 0, 0])
	if bar_bg_skin != null and bar_fill_skin != null:
		t.set_stylebox(&"background", &"ProgressBar", bar_bg_skin)
		t.set_stylebox(&"fill", &"ProgressBar", bar_fill_skin)
	else:
		var bar_bg := _flat(Palette.PAPER_ALT)
		var bar_fill := _flat(Palette.SEAL)
		t.set_stylebox(&"background", &"ProgressBar", bar_bg)
		t.set_stylebox(&"fill", &"ProgressBar", bar_fill)
	t.set_constant(&"separation", &"ProgressBar", 0)

	var line_skin := skin_tex("rule", [4, 1, 4, 1], [0, 0, 0, 0])
	if line_skin != null:
		t.set_stylebox(&"separator", &"HSeparator", line_skin)
	else:
		var line := StyleBoxLine.new()
		line.thickness = 2
		line.color = Palette.RULE
		t.set_stylebox(&"separator", &"HSeparator", line)
	t.set_constant(&"separation", &"HSeparator", 0)

	return t

static func _label_type(t: Theme, name: StringName, font: Font, size: int) -> void:
	t.set_type_variation(name, &"Label")
	t.set_font(&"font", name, font)
	t.set_font_size(&"font_size", name, size)
	t.set_color(&"font_color", name, Palette.INK)

static func _button_type(t: Theme, name: StringName, bg: Color, fg: Color, primary: bool, edge := Color.TRANSPARENT, skin := "") -> void:
	t.set_type_variation(name, &"Button")
	var normal := _flat(bg)
	normal.set_corner_radius_all(2)
	normal.set_content_margin_all(8)
	if edge.a > 0.0:
		normal.set_border_width_all(1)
		normal.border_color = edge
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.08 if primary else 0.03)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.08)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(bg.r, bg.g, bg.b, 0.4)
	var focus := _flat(Color.TRANSPARENT)
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(2)
	focus.border_color = Palette.CREAM if primary else Palette.SEAL
	focus.set_content_margin_all(8)

	t.set_stylebox(&"normal", name, normal)
	t.set_stylebox(&"hover", name, hover)
	t.set_stylebox(&"pressed", name, pressed)
	t.set_stylebox(&"disabled", name, disabled)
	t.set_stylebox(&"focus", name, focus)
	if skin != "":
		_apply_button_skin(t, name, skin, [8, 8, 8, 8])
	t.set_color(&"font_color", name, fg)
	t.set_color(&"font_hover_color", name, fg)
	t.set_color(&"font_pressed_color", name, fg)
	t.set_color(&"font_focus_color", name, fg)
	t.set_color(&"font_disabled_color", name, Color(fg.r, fg.g, fg.b, 0.55))
	t.set_font(&"font", name, t.default_font)
	t.set_font_size(&"font_size", name, 20)

## ---- HD-2D 界面皮肤（assets/ui/hd2d/*.png，由 tools/blender/build_ui.py 生成） ----------------

const SKIN_DIR := "res://assets/ui/hd2d/"

## 全局开关：--render=2d 时 game_ui 会关掉皮肤，连同 3D 街景一起回到旧平面像素画面。
static var skin_enabled := true

## 把 Blender 产出的像素图包成九宫格 StyleBoxTexture；缺图返回 null（调用方回退 StyleBoxFlat）。
## margins = [左, 上, 右, 下] 九宫格切片宽度；content = 同顺序的内容边距（缺省 0）。
static func skin_tex(name: String, margins: Array, content: Array = [], modulate := Color.WHITE) -> StyleBoxTexture:
	if not skin_enabled:
		return null
	var path := SKIN_DIR + name + ".png"
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = float(margins[0])
	sb.texture_margin_top = float(margins[1])
	sb.texture_margin_right = float(margins[2])
	sb.texture_margin_bottom = float(margins[3])
	sb.content_margin_left = float(content[0]) if content.size() == 4 else 0.0
	sb.content_margin_top = float(content[1]) if content.size() == 4 else 0.0
	sb.content_margin_right = float(content[2]) if content.size() == 4 else 0.0
	sb.content_margin_bottom = float(content[3]) if content.size() == 4 else 0.0
	sb.modulate_color = modulate
	# 平铺而不是拉伸：像素纸纹 / 噪点保持 1:1 密度，不被拉成大色块
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return sb

## 按现有 StyleBoxFlat 的内容边距做一块皮肤（保证布局尺寸与原平面样式一致）。
static func skin_like(flat: StyleBox, tex_name: String, margins: Array, modulate := Color.WHITE) -> StyleBoxTexture:
	var content := [
		maxf(0.0, flat.get_content_margin(SIDE_LEFT)),
		maxf(0.0, flat.get_content_margin(SIDE_TOP)),
		maxf(0.0, flat.get_content_margin(SIDE_RIGHT)),
		maxf(0.0, flat.get_content_margin(SIDE_BOTTOM)),
	]
	return skin_tex(tex_name, margins, content, modulate)

static func _apply_button_skin(t: Theme, name: StringName, prefix: String, content: Array) -> bool:
	var n := skin_tex(prefix + "_normal", [8, 8, 8, 8], content)
	if n == null:
		return false
	t.set_stylebox(&"normal", name, n)
	var h := skin_tex(prefix + "_hover", [8, 8, 8, 8], content)
	if h != null:
		t.set_stylebox(&"hover", name, h)
	var p := skin_tex(prefix + "_pressed", [8, 8, 8, 8], content)
	if p != null:
		t.set_stylebox(&"pressed", name, p)
	var d := skin_tex(prefix + "_normal", [8, 8, 8, 8], content, Color(1.0, 1.0, 1.0, 0.42))
	if d != null:
		t.set_stylebox(&"disabled", name, d)
	return true

static func _flat(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_content_margin_all(0)
	return s

## 窗口变化时只改字号（§3.2.1）。像素字只落在 12/24/36。
## render_scale = 画布(1280×720)到窗口物理像素的缩放；字号下限 = ceil(9 / render_scale)，
## 保证 640×360 窗口里最小号文案仍有约 8–9px，而不放大整体布局。
const MIN_FONT_PX := 9.0

static func font_floor(render_scale: float) -> int:
	return int(ceil(MIN_FONT_PX / maxf(render_scale, 0.01)))

static func apply_scale(t: Theme, ui: float, render_scale: float = 1.0) -> void:
	var floor := font_floor(render_scale)
	t.set_font_size(&"font_size", F_BODY, maxi(floor, roundi(20.0 * ui)))
	t.set_font_size(&"font_size", F_BODY_STRONG, maxi(floor, roundi(20.0 * ui)))
	t.set_font_size(&"font_size", F_SUB, maxi(floor, roundi(18.0 * ui)))
	t.set_font_size(&"font_size", F_ITEM, maxi(floor, roundi(24.0 * ui)))
	t.set_font_size(&"font_size", F_BIG, maxi(floor, roundi(40.0 * ui)))
	t.set_font_size(&"font_size", F_HUD_BIG, maxi(floor, roundi(26.0 * ui)))
	t.set_font_size(&"font_size", F_HUD_SUB, maxi(floor, roundi(20.0 * ui)))
	t.set_font_size(&"font_size", F_MICRO, maxi(floor, maxi(16, roundi(16.0 * ui))))
	var px := 12 * clampi(roundi(24.0 * ui / 12.0), 1, 3)
	px = maxi(px, 12 * maxi(1, int(ceil(float(floor) / 12.0))))
	t.set_font_size(&"font_size", F_TITLE, px)
	t.set_font_size(&"font_size", F_PIXEL, px)
	for name in [&"Primary", &"Secondary", &"KeyCap"]:
		t.set_font_size(&"font_size", name, maxi(floor, roundi(20.0 * ui)))
	t.set_font_size(&"font_size", &"Compact", maxi(floor, maxi(14, roundi(16.0 * ui))))
	t.set_font_size(&"font_size", &"CompactPrimary", maxi(floor, maxi(14, roundi(16.0 * ui))))
	t.set_font_size(&"font_size", &"CommitSel", maxi(floor, maxi(14, roundi(16.0 * ui))))
