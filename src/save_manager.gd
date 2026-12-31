class_name SaveManager
extends RefCounted
## 《早点》v3.0 本地存档（M1 先落地，M2 关卡地图直接复用）。
##
## 文件：user://zaodian_save.json（可用 --save=<path> 覆盖，测试/截图各用各的）。
## 结构按 design/gdd/zaodian-v3-levels-spec.md §2.2：
##   save_version / updated_at / current_chapter / current_level_id /
##   unlocked_levels / campaign_state / level_records
##
## 容错：文件缺失、JSON 损坏、版本不符、字段类型不对，一律回退默认新档并
## push_warning，不抛错、不崩溃（AC-L7）。

const SAVE_VERSION := 1
const DEFAULT_PATH := "user://zaodian_save.json"


## 默认新档：只解锁第一关（由 main.gd 在加载后按章节配置补全）。
static func default_state(rep_start: float) -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"updated_at": "",
		"current_chapter": "",
		"current_level_id": "",
		"unlocked_levels": [],
		"campaign_state": {
			"last_end_cash": 0,
			"rep": rep_start,
			"guest_relations": {},
		},
		"level_records": {},
	}


## 读档；任何异常都返回默认新档。返回的字典一定是完整且类型正确的。
func load_state(path: String, rep_start: float) -> Dictionary:
	var state := default_state(rep_start)
	if not FileAccess.file_exists(path):
		return state
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("[save] save corrupted, starting fresh: %s" % path)
		return state
	if int(parsed.get("save_version", -1)) != SAVE_VERSION:
		push_warning("[save] unsupported save version %s, starting fresh: %s" % [
			str(parsed.get("save_version", "?")), path])
		return state
	state["updated_at"] = String(parsed.get("updated_at", ""))
	state["current_chapter"] = String(parsed.get("current_chapter", ""))
	state["current_level_id"] = String(parsed.get("current_level_id", ""))
	var unlocked = parsed.get("unlocked_levels", [])
	if unlocked is Array:
		var clean: Array = []
		for x in unlocked:
			if typeof(x) == TYPE_STRING and not clean.has(x):
				clean.append(x)
		state["unlocked_levels"] = clean
	var campaign = parsed.get("campaign_state", {})
	if campaign is Dictionary:
		state["campaign_state"] = _clean_campaign(campaign, rep_start)
	var records = parsed.get("level_records", {})
	if records is Dictionary:
		var clean_records: Dictionary = {}
		for lid in records:
			if typeof(lid) == TYPE_STRING and records[lid] is Dictionary:
				clean_records[lid] = _clean_record(records[lid])
		state["level_records"] = clean_records
	return state


## 写档：先写 .tmp 再改名，避免写到一半崩溃留下半个文件。
func save_state(path: String, state: Dictionary) -> int:
	var out: Dictionary = state.duplicate(true)
	out["save_version"] = SAVE_VERSION
	out["updated_at"] = Time.get_datetime_string_from_system(true) + "Z"
	var dir := path.get_base_dir()
	if dir != "" and dir != "user:":
		var abs_dir := ProjectSettings.globalize_path(dir)
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var text := JSON.stringify(out, "\t", false)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text + "\n")
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(path))
	if err != OK:
		push_warning("[save] rename failed %s (error %d)" % [path, err])
		return err
	return OK


## 删档（「重新开档」用；M1 只提供接口，标题页在 M2 接按钮）。
func clear_state(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _clean_campaign(src: Dictionary, rep_start: float) -> Dictionary:
	var out := {
		"last_end_cash": int(src.get("last_end_cash", 0)) if _is_number(src.get("last_end_cash", 0)) else 0,
		"rep": float(src.get("rep", rep_start)) if _is_number(src.get("rep", rep_start)) else rep_start,
		"guest_relations": {},
	}
	var rel = src.get("guest_relations", {})
	if rel is Dictionary:
		for gid in rel:
			if typeof(gid) != TYPE_STRING or not (rel[gid] is Dictionary):
				continue
			var r: Dictionary = rel[gid]
			out["guest_relations"][gid] = {
				"status": String(r.get("status", "unmet")),
				"fulfilled_count": int(r.get("fulfilled_count", 0)) if _is_number(r.get("fulfilled_count", 0)) else 0,
				"broken_count": int(r.get("broken_count", 0)) if _is_number(r.get("broken_count", 0)) else 0,
			}
	# 生料继承（M1.1）：字段存在才写回，避免新档凭空出现「0 份继承」而跳过首关默认备货。
	for key in ["carry_stock_egg", "carry_stock_meat"]:
		if src.has(key):
			out[key] = maxi(0, int(src[key])) if _is_number(src[key]) else 0
	return out


func _clean_record(src: Dictionary) -> Dictionary:
	var out := {
		"cleared": bool(src.get("cleared", false)),
		"best_stamps": int(src.get("best_stamps", 0)) if _is_number(src.get("best_stamps", 0)) else 0,
		"best_cash": int(src.get("best_cash", 0)) if _is_number(src.get("best_cash", 0)) else 0,
	}
	var snap = src.get("pre_snapshot", {})
	if snap is Dictionary:
		var clean_snap := {
			"cash": int(snap.get("cash", 0)) if _is_number(snap.get("cash", 0)) else 0,
			"rep": float(snap.get("rep", 2.5)) if _is_number(snap.get("rep", 2.5)) else 2.5,
			"guest_relations": (snap.get("guest_relations", {}) as Dictionary).duplicate(true) if snap.get("guest_relations", {}) is Dictionary else {},
		}
		if snap.has("stock_from_carry"):
			clean_snap["stock_from_carry"] = bool(snap.get("stock_from_carry", false))
		for key in ["stock_egg", "stock_meat"]:
			if snap.has(key):
				clean_snap[key] = maxi(0, int(snap[key])) if _is_number(snap[key]) else 0
		out["pre_snapshot"] = clean_snap
	return out


func _is_number(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT
