class_name Stage3D
extends SubViewport
## 《早点》HD-2D 3D 街景舞台。
##
## 把 Blender 产出的 assets/3d/street.glb（老街 + 早餐车 + 三格蒸笼）与 chars.glb（像素方块人）
## 放进一个独立 World3D 的 SubViewport 里渲染；main.gd 在 _draw() 里把它当一张 840×720 的
## 背景图贴出来，再叠 2D 的账本 UI、对话气泡、耐心条。
##
## 舞台只负责「看」：天气/天色、亮灯窗户数、蒸笼状态、排队客人、打包角标都通过 sync() 喂进来，
## 不改任何玩法数值。所有动画都只由 main.t 驱动（--shot 时 t 冻结 → 截图逐字节可复现）。

const VIEW_SIZE := Vector2i(840, 720)
const WORLD_W := 840.0

const STREET_PATH := "res://assets/3d/street.glb"
const CHARS_PATH := "res://assets/3d/chars.glb"

## 镜头：固定机位（与原 2D 一屏小店的构图对应：建筑在上有天际线，餐车在左，客人在右）。
const CAM_POS := Vector3(-1.5, 4.0, 11.0)
const CAM_PITCH_DEG := -6.0
const CAM_FOV := 43.6

## 餐车原点（与 tools/blender/build_street.py 的 CART_POS 一致）
const CART_POS := Vector3(-3.45, 0.0, 1.45)
const COUNTER_Y := 1.205

## 三位客人站位（与 main.gd 气泡/名字的锚点一致：x 约 505 / 629 / 753 px）
const CUSTOMER_SLOTS: Array[Vector3] = [
	Vector3(-0.47, 0.0, 0.40),
	Vector3(1.09, 0.0, 0.40),
	Vector3(2.65, 0.0, 0.40),
]
const CUSTOMER_BASE_YAW := -0.18

## 招牌 / 小黑板的像素字基准像素尺寸（英文店名更长，按实测宽度自动缩小，见 _fit_label）
const SIGN_PIXEL_SIZE := 0.0042
const PACK_PIXEL_SIZE := 0.0032

const NAMED_KINDS := ["wang", "li", "zhou", "student", "chen"]

## 天气 → 天色 / 太阳 / 环境（色调延续原 2D：清晨冷蓝顶 + 暖地平线）
const WEATHER_STYLE := {
	"clear": {
		"sky_top": "#5e93c4", "sky_horizon": "#f4c58f", "ground_horizon": "#cbb69a", "ground_bottom": "#5a6470",
		"sun": "#fff0da", "sun_energy": 0.38, "ambient": 0.40, "ambient_color": "#a9c2e0",
		"fog": "#cfd3da", "fog_density": 0.003, "sun_pitch": -32.0, "sun_yaw": 32.0,
	},
	"rain": {
		"sky_top": "#5b6b80", "sky_horizon": "#9aa6b4", "ground_horizon": "#8d959e", "ground_bottom": "#474f59",
		"sun": "#c6d2e2", "sun_energy": 0.16, "ambient": 0.50, "ambient_color": "#9fadc0",
		"fog": "#9aa6b4", "fog_density": 0.014, "sun_pitch": -50.0, "sun_yaw": 18.0,
	},
	"cold": {
		"sky_top": "#7d9cc0", "sky_horizon": "#ded8ca", "ground_horizon": "#bcbab4", "ground_bottom": "#5d6672",
		"sun": "#f2f5fb", "sun_energy": 0.26, "ambient": 0.50, "ambient_color": "#b6c9de",
		"fog": "#cdd4dc", "fog_density": 0.006, "sun_pitch": -38.0, "sun_yaw": 24.0,
	},
	"hot": {
		"sky_top": "#7fa8c9", "sky_horizon": "#ffd08a", "ground_horizon": "#d6b98f", "ground_bottom": "#6a6a62",
		"sun": "#fff0cc", "sun_energy": 0.34, "ambient": 0.46, "ambient_color": "#c8cabd",
		"fog": "#e6d2ae", "fog_density": 0.003, "sun_pitch": -26.0, "sun_yaw": 36.0,
	},
}

var ok := false
var world_root: Node3D
var camera: Camera3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var fill_light: DirectionalLight3D
var cart_light: OmniLight3D

var street: Node3D
var cart_node: Node3D
var windows: Array = []           # MeshInstance3D，按 Win_00… 排序
var win_on_mat: BaseMaterial3D
var win_off_mat: BaseMaterial3D
var slot_nodes: Array = []        # [{lid, inner, puffs: Array}]
var pack_nodes: Array = []
var pack_label: Label3D
var sign_label: Label3D

var char_layer: Node3D
var char_templates: Dictionary = {}
var char_nodes: Array = []        # 每槽位：Node3D 或 null
var char_keys: Array = ["", "", ""]

## 给 main.gd 读取的屏幕锚点（SubViewport 像素坐标 = 840×720 画面坐标）
var customer_screen: Array = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var customer_height: Array = [120.0, 120.0, 120.0]
var float_point := Vector2(430.0, 300.0)

var _weather := ""
var _lit := -1
var _packed_shown := -1
var _packed_color := ""
var _time := 0.0
var _puff_mat: StandardMaterial3D
var _bar_mat: StandardMaterial3D
var _bars: Array = []


func setup() -> bool:
	size = VIEW_SIZE
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	msaa_3d = Viewport.MSAA_2X
	transparent_bg = false
	disable_3d = false
	gui_disable_input = true

	var street_scene := load(STREET_PATH) as PackedScene
	var chars_scene := load(CHARS_PATH) as PackedScene
	if street_scene == null or chars_scene == null:
		push_warning("[stage3d] missing 3D assets: %s / %s" % [STREET_PATH, CHARS_PATH])
		return false

	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	_build_env_and_lights()

	street = street_scene.instantiate() as Node3D
	world_root.add_child(street)
	_tune_materials(street)
	_bind_street_nodes()
	_build_steam_and_bars()
	_build_labels()

	char_layer = Node3D.new()
	char_layer.name = "Customers"
	world_root.add_child(char_layer)
	_load_characters(chars_scene)

	apply_weather("clear", true)
	ok = true
	return true


# ---------------------------------------------------------------------------
# 环境、灯光、镜头
# ---------------------------------------------------------------------------

func _build_env_and_lights() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_strength = 0.85
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_sky_affect = 0.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.03
	env.adjustment_saturation = 1.12

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = CAM_FOV
	camera.near = 0.5
	camera.far = 80.0
	camera.position = CAM_POS
	camera.rotation_degrees = Vector3(CAM_PITCH_DEG, 0.0, 0.0)
	camera.environment = env
	camera.current = true
	world_root.add_child(camera)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color("#ffdcb0")
	sun.light_energy = 0.38
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 34.0
	world_root.add_child(sun)

	# 天空冷色补光（背光面不至于死黑）
	fill_light = DirectionalLight3D.new()
	fill_light.name = "Fill"
	fill_light.light_color = Color("#a9c0da")
	fill_light.light_energy = 0.10
	fill_light.shadow_enabled = false
	fill_light.rotation_degrees = Vector3(-30.0, -140.0, 0.0)
	world_root.add_child(fill_light)

	# 餐车灯泡的暖光点
	cart_light = OmniLight3D.new()
	cart_light.name = "CartLight"
	cart_light.light_color = Color("#ffc987")
	cart_light.light_energy = 1.2
	cart_light.omni_range = 6.0
	cart_light.omni_attenuation = 1.4
	cart_light.shadow_enabled = false
	world_root.add_child(cart_light)


func _tune_materials(root: Node) -> void:
	# 像素贴图：最近邻 + mipmap，避免远处糊成一片 / 近处闪烁
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		for si in range(m.get_surface_count()):
			var mat := m.surface_get_material(si)
			if mat is BaseMaterial3D:
				(mat as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
				(mat as BaseMaterial3D).texture_repeat = true


func _bind_street_nodes() -> void:
	cart_node = street.find_child("Cart", true, false) as Node3D
	var found: Array = []
	for n in street.find_children("Win_*", "MeshInstance3D", true, false):
		var nm := String(n.name)
		if nm.begins_with("Win_") and nm != "WinOnSample" and nm != "WinOffSample":
			found.append(n)
	found.sort_custom(func(a, b): return String(a.name) < String(b.name))
	windows = found
	var on_sample := street.find_child("WinOnSample", true, false) as MeshInstance3D
	var off_sample := street.find_child("WinOffSample", true, false) as MeshInstance3D
	if on_sample != null:
		win_on_mat = on_sample.mesh.surface_get_material(0) as BaseMaterial3D
	if off_sample != null:
		win_off_mat = off_sample.mesh.surface_get_material(0) as BaseMaterial3D
	if win_on_mat != null:
		win_on_mat.emission_enabled = true
		win_on_mat.emission_energy_multiplier = 2.4
	for s in [on_sample, off_sample]:
		if s != null:
			s.visible = false
	# 打包纸袋（默认全部收起）
	pack_nodes = []
	for i in range(6):
		var p := street.find_child("Pack_%d" % i, true, false) as MeshInstance3D
		if p != null:
			p.visible = false
			pack_nodes.append(p)


func _build_steam_and_bars() -> void:
	# 蒸汽：每格 5 片白色小方片，位置由 t 解析算出（确定性）
	_puff_mat = StandardMaterial3D.new()
	_puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_puff_mat.albedo_color = Color(1.0, 0.98, 0.94, 1.0)
	_puff_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_puff_mat.disable_fog = true
	_puff_mat.no_depth_test = false

	_bar_mat = StandardMaterial3D.new()
	_bar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bar_mat.albedo_color = Color("#e08a3c")
	_bar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	slot_nodes = []
	for i in range(3):
		var slot := street.find_child("Slot_%d" % i, true, false) as Node3D
		var entry := {"lid": null, "inner": null, "puffs": [], "bar": null, "anchor": Vector3.ZERO}
		if slot != null:
			entry["lid"] = slot.find_child("Slot_%d_Lid" % i, true, false) as Node3D
			entry["inner"] = slot.find_child("Slot_%d_Inner" % i, true, false) as Node3D
			var sp := slot.find_child("Slot_%d_SteamPoint" % i, true, false) as Node3D
			var ba := slot.find_child("Slot_%d_BarAnchor" % i, true, false) as Node3D
			if sp != null:
				entry["steam_pos"] = sp.global_position
			if ba != null:
				entry["anchor"] = ba.global_position
			for k in range(5):
				var q := MeshInstance3D.new()
				var qm := QuadMesh.new()
				qm.size = Vector2(1.0, 1.0)
				q.mesh = qm
				var m: StandardMaterial3D = _puff_mat.duplicate()
				q.material_override = m
				q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				q.visible = false
				world_root.add_child(q)
				entry["puffs"].append(q)
		# 蒸制进度条（底板 + 橙色进度，浮在蒸笼盖上方，始终面向镜头）
		var bar_back := MeshInstance3D.new()
		var bbm := QuadMesh.new()
		bbm.size = Vector2(0.30, 0.07)
		bar_back.mesh = bbm
		var back_mat := StandardMaterial3D.new()
		back_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		back_mat.albedo_color = Color(0.08, 0.09, 0.11, 0.78)
		back_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		back_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		bar_back.material_override = back_mat
		bar_back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar_back.visible = false
		world_root.add_child(bar_back)
		entry["bar_back"] = bar_back
		var bar := MeshInstance3D.new()
		var bm := QuadMesh.new()
		bm.size = Vector2(0.26, 0.042)
		bar.mesh = bm
		bar.material_override = _bar_mat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar.visible = false
		world_root.add_child(bar)
		entry["bar"] = bar
		slot_nodes.append(entry)


func _build_labels() -> void:
	var f := _pixel_font()
	# 招牌「早点」：贴在 SignFace 前面
	sign_label = Label3D.new()
	sign_label.name = "SignLabel"
	sign_label.font = f
	sign_label.font_size = 48
	sign_label.pixel_size = SIGN_PIXEL_SIZE
	sign_label.modulate = Color("#fff3dc")
	sign_label.outline_size = 0
	sign_label.no_depth_test = true
	sign_label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sign_label.shaded = false
	sign_label.text = "Early Bird"
	sign_label.position = CART_POS + Vector3(-0.68, 1.70, 0.545)
	world_root.add_child(sign_label)

	# 小黑板：打包 N
	pack_label = Label3D.new()
	pack_label.name = "PackLabel"
	pack_label.font = f
	pack_label.font_size = 24
	pack_label.pixel_size = PACK_PIXEL_SIZE
	pack_label.modulate = Color("#c9c2ae")
	pack_label.outline_size = 0
	pack_label.no_depth_test = true
	pack_label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pack_label.shaded = false
	pack_label.text = "To-go 0"
	pack_label.position = CART_POS + Vector3(-1.04, 1.44, 0.445)
	world_root.add_child(pack_label)


## 按像素字体实测宽度，把 Label3D 的 pixel_size 缩到文本不超过 max_w 米（保持基准像素尺寸上限）。
func _fit_label(label: Label3D, max_w: float, base_pixel: float) -> void:
	var px_w := 0.0
	if label.font != null:
		px_w = label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
	label.pixel_size = base_pixel if px_w <= 0.0 else minf(base_pixel, max_w / px_w)


func _pixel_font() -> Font:
	var path := "res://assets/fonts/FusionPixel12.woff2"
	if ResourceLoader.exists(path):
		var f := load(path)
		if f is Font:
			return f
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC"])
	return sf


func _load_characters(chars_scene: PackedScene) -> void:
	var inst := chars_scene.instantiate()
	char_templates = {}
	for key in ["generic_a", "generic_b", "generic_c", "generic_d", "generic_e", "generic_f", "wang", "li", "zhou", "student", "chen"]:
		var n := inst.find_child(key, true, false) as Node3D
		if n != null:
			char_templates[key] = n.duplicate()
	if char_templates.is_empty():
		push_warning("[stage3d] no character nodes found in chars.glb")
	inst.free()
	char_nodes = [null, null, null]
	char_keys = ["", "", ""]

	# 餐车上方（收入飘字位置）
	float_point = camera.unproject_position(CART_POS + Vector3(0.35, 1.95, 0.65))


# ---------------------------------------------------------------------------
# 天气
# ---------------------------------------------------------------------------

func apply_weather(w: String, force := false) -> void:
	if not force and w == _weather:
		return
	if not WEATHER_STYLE.has(w):
		w = "clear"
	_weather = w
	var st: Dictionary = WEATHER_STYLE[w]
	sky_mat.sky_top_color = Color(st["sky_top"])
	sky_mat.sky_horizon_color = Color(st["sky_horizon"])
	sky_mat.sky_curve = 0.06
	sky_mat.ground_horizon_color = Color(st["ground_horizon"])
	sky_mat.ground_bottom_color = Color(st["ground_bottom"])
	sky_mat.sun_angle_max = 8.0
	sky_mat.sun_curve = 0.08
	sun.light_color = Color(st["sun"])
	sun.light_energy = float(st["sun_energy"])
	sun.rotation_degrees = Vector3(float(st["sun_pitch"]), float(st["sun_yaw"]), 0.0)
	fill_light.light_energy = 0.10 if w != "rain" else 0.06
	env.ambient_light_energy = float(st["ambient"])
	env.ambient_light_color = Color(st["ambient_color"])
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_light_color = Color(st["fog"])
	env.fog_density = float(st["fog_density"])
	env.background_energy_multiplier = 1.0
	cart_light.light_energy = 1.1 if w != "rain" else 1.5


# ---------------------------------------------------------------------------
# 每帧同步
# ---------------------------------------------------------------------------

## state 键：weather, windows_lit, slots[{state,t_left,t_total}], queue[], packed_total,
##          packed_detail, t, shop_name, serving
func sync(state: Dictionary) -> void:
	if not ok:
		return
	_time = float(state.get("t", 0.0))
	apply_weather(String(state.get("weather", "clear")))

	# 亮灯窗
	var lit := clampi(int(state.get("windows_lit", 0)), 0, windows.size())
	if lit != _lit:
		_lit = lit
		for i in range(windows.size()):
			var w := windows[i] as MeshInstance3D
			w.set_surface_override_material(0, win_on_mat if i < lit else win_off_mat)

	# 招牌 / 打包角标
	var shop := String(state.get("shop_name", "Early Bird"))
	if sign_label.text != shop:
		sign_label.text = shop
		_fit_label(sign_label, 0.82, SIGN_PIXEL_SIZE)
	var pt := int(state.get("packed_total", 0))
	if pt != _packed_shown:
		_packed_shown = pt
		for i in range(pack_nodes.size()):
			(pack_nodes[i] as MeshInstance3D).visible = i < pt
		pack_label.text = "To-go %d" % pt
		_fit_label(pack_label, 0.26, PACK_PIXEL_SIZE)
		var col := Color("#ffb066") if pt > 0 else Color("#b9b3a0")
		pack_label.modulate = col

	# 蒸笼三格 + 蒸汽 + 进度条
	var slots: Array = state.get("slots", [])
	for i in range(slot_nodes.size()):
		var entry: Dictionary = slot_nodes[i]
		var sl: Dictionary = slots[i] if i < slots.size() else {}
		var st := String(sl.get("state", "empty"))
		var steaming := st == "steaming"
		var lid := entry["lid"] as Node3D
		var inner := entry["inner"] as Node3D
		if lid != null:
			lid.visible = steaming
		if inner != null:
			inner.visible = not steaming
		var bar := entry["bar"] as MeshInstance3D
		var bar_back := entry["bar_back"] as MeshInstance3D
		if bar != null and bar_back != null:
			bar.visible = steaming
			bar_back.visible = steaming
			if steaming:
				var total := maxf(0.05, float(sl.get("t_total", 1.0)))
				var prog := clampf(1.0 - float(sl.get("t_left", 0.0)) / total, 0.02, 1.0)
				var ax: float = entry["anchor"].x
				var ay: float = entry["anchor"].y
				var az: float = float(entry["anchor"].z) + 0.26
				bar.position = Vector3(ax - 0.13 * (1.0 - prog), ay, az)
				bar.scale = Vector3(prog, 1.0, 1.0)
				bar_back.position = Vector3(ax, ay, az - 0.01)
		var puffs: Array = entry["puffs"]
		var sp: Vector3 = entry.get("steam_pos", Vector3.ZERO)
		for k in range(puffs.size()):
			var q := puffs[k] as MeshInstance3D
			if not steaming:
				q.visible = false
				continue
			q.visible = true
			var ph := fposmod(_time * 0.9 + float(k) * 0.2 + float(i) * 0.31, 1.0)
			var base_x := sp.x - 0.085 + 0.085 * float(k)
			var px := sp.x + (float(k) - 2.0) * 0.055 + sin(ph * TAU + float(i)) * 0.035
			var py := sp.y + ph * 0.62
			var pz := sp.z + 0.02
			q.position = Vector3(px, py, pz)
			var sc := 0.09 + ph * 0.22
			q.scale = Vector3(sc, sc, sc)
			var mat := q.material_override as StandardMaterial3D
			mat.albedo_color = Color(1.0, 0.98, 0.94, 0.62 * (1.0 - ph))

	# 客人
	_sync_customers(state.get("queue", []) if bool(state.get("serving", false)) else [])


func _customer_key(c: Dictionary) -> String:
	var kind := String(c.get("kind", ""))
	if NAMED_KINDS.has(kind):
		return kind
	var sp := String(c.get("sprite", "a"))
	return "generic_" + sp


func _sync_customers(queue: Array) -> void:
	for i in range(3):
		var c: Dictionary = queue[i] if i < queue.size() else {}
		var key := _customer_key(c) if not c.is_empty() else ""
		if not char_templates.has(key):
			key = "generic_a" if key != "" else ""
		if key != char_keys[i]:
			if char_nodes[i] != null:
				(char_nodes[i] as Node3D).queue_free()
				char_nodes[i] = null
			char_keys[i] = key
			if key != "":
				var n := (char_templates[key] as Node3D).duplicate() as Node3D
				(char_layer as Node3D).add_child(n)
				char_nodes[i] = n
		var node := char_nodes[i] as Node3D
		if node == null:
			continue
		var slot: Vector3 = CUSTOMER_SLOTS[i]
		var hop := clampf(float(c.get("hop", 0.0)) / 0.18, 0.0, 1.0)
		var bob := 0.012 * sin(_time * 2.4 + float(i) * 1.3)
		var jump := sin(hop * PI) * 0.24
		node.position = slot + Vector3(0.0, bob + jump, 0.0)
		node.rotation = Vector3(0.0, CUSTOMER_BASE_YAW + float(i) * 0.05, 0.0)
		# 出餐瞬间微微放大（像 2D 的小跳）
		var s := 1.0 + sin(hop * PI) * 0.04
		node.scale = Vector3(s, s, s)
		var feet_px := camera.unproject_position(slot)
		var head_px := camera.unproject_position(slot + Vector3(0.0, 1.57, 0.0))
		customer_screen[i] = feet_px
		customer_height[i] = maxf(40.0, feet_px.y - head_px.y)


## 还没排到屏幕的朋友：给出小队列尾（arrivals 里下一位）的可选展示位。
func customer_anchor(i: int) -> Vector2:
	return customer_screen[i] if i >= 0 and i < customer_screen.size() else Vector2(520.0 + float(i) * 128.0, 600.0)


## 退出 / 截图后清理：停渲染、放掉离树的人物模板（否则 Godot 退出时报泄漏）。
func shutdown() -> void:
	ok = false
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	for k in char_templates.keys():
		var t := char_templates[k] as Node3D
		if t != null and is_instance_valid(t):
			t.free()
	char_templates.clear()
	for i in range(char_nodes.size()):
		var n := char_nodes[i] as Node3D
		if n != null and is_instance_valid(n):
			n.free()
		char_nodes[i] = null
	char_keys = ["", "", ""]

