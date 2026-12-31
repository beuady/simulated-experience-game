class_name LevelGoals
extends RefCounted
## 关卡目标判定与 3 印章结算（v3.0 M1）。
##
## 纯函数模块：只读 summary 字典，不改任何游戏状态。main.gd 与 econ_sim.gd 共用，
## 方便 headless 自检（tools/level_check.gd）。
##
## summary 契约（由 main.gd / econ_sim.gd 在每日收摊或关末组装）：
## {
##   "rent_paid": bool,                  # 本关房租是否交上（免租关恒 true）
##   "end_cash": int,                    # 交租后剩余现金（分）
##   "rep": float,                       # 收摊口碑
##   "total_sold": int,                  # 本关累计卖出份数
##   "total_gross": int,                 # 本关累计毛利（分）
##   "nostock_days": int,                # 本关零断货天数
##   "nostock_streak_max": int,          # 本关最长连续零断货天数（M2 目标用）
##   "daily_commit_done": int,           # 本关达成的每日承诺次数（M2 目标用）
##   "guest_fulfilled": Array[String],   # 本关兑现的 guest_id
##   "guest_broken": Array[String],      # 本关违约的 guest_id
##   "event_days": Dictionary            # event_id -> {"survived": bool, "stockouts": int}（M2 目标用）
## }

## M1 实现的 8 种目标类型；其它类型在加载关卡时即报错（未知类型启动失败）。
const M1_TYPES := [
	"rent_paid",
	"total_sold",
	"min_rep",
	"min_end_cash",
	"nostock_days_min",
	"guest_specific_fulfilled",
	"guest_zero_breach_and_min",
	"daily_commit_done_min",
]

## M2 补齐的 5 种目标类型（1-4 ~ 1-6）。
## guest_zero_breach_and_met = 街坊 0 违约 + 指定口头街坊（小陈）未流失。
const M2_TYPES := [
	"nostock_streak",
	"total_gross",
	"guest_fulfilled_min",
	"event_survived",
	"guest_zero_breach_and_met",
]

const GOAL_KEYS := ["primary_goals", "stamp2", "stamp3"]


static func known_types() -> Array:
	var out: Array = M1_TYPES.duplicate()
	out.append_array(M2_TYPES)
	return out


static func is_known(type: String) -> bool:
	return M1_TYPES.has(type) or M2_TYPES.has(type)


## 校验一关的全部目标与印章规则；返回错误字符串数组，空数组表示合法。
static func validate_level(level: Dictionary) -> Array:
	var errors: Array = []
	var lid := String(level.get("id", "?"))
	for g in level.get("primary_goals", []):
		if g is Dictionary:
			errors.append_array(validate_goal(g, lid, "primary_goals"))
		else:
			errors.append("[level %s] primary_goals contains a non-object entry" % lid)
	var rules = level.get("stamp_rules", {})
	if rules is Dictionary:
		for key in ["stamp2", "stamp3"]:
			if rules.has(key):
				if rules[key] is Dictionary:
					errors.append_array(validate_goal(rules[key], lid, "stamp_rules.%s" % key))
				else:
					errors.append("[level %s] stamp_rules.%s is not an object" % [lid, key])
	return errors


static func validate_goal(goal: Dictionary, level_id: String = "?", where: String = "goal") -> Array:
	var errors: Array = []
	var t := String(goal.get("type", ""))
	if not is_known(t):
		errors.append("[level %s] %s uses unknown goal type '%s' (supported: %s)" % [
			level_id, where, t, ",".join(known_types())])
	if not goal.has("target"):
		errors.append("[level %s] %s (%s) missing target" % [level_id, where, t])
	if t in ["guest_specific_fulfilled", "guest_zero_breach_and_met"] \
			and String(goal.get("guest_id", "")) == "":
		errors.append("[level %s] %s (%s) missing guest_id" % [level_id, where, t])
	if t == "event_survived":
		if String(goal.get("event_id", "")) == "":
			errors.append("[level %s] %s (%s) missing event_id" % [level_id, where, t])
		if not goal.has("max_stockouts"):
			errors.append("[level %s] %s (%s) missing max_stockouts" % [level_id, where, t])
	return errors


## 判定一条目标。返回 {type, done, value, target, label}。
static func evaluate(goal: Dictionary, s: Dictionary) -> Dictionary:
	var t := String(goal.get("type", ""))
	var target := float(goal.get("target", 0))
	var value := 0.0
	var done := false
	match t:
		"rent_paid":
			done = bool(s.get("rent_paid", false))
			value = 1.0 if done else 0.0
		"total_sold":
			value = float(s.get("total_sold", 0))
			done = value >= target
		"min_rep":
			value = float(s.get("rep", 0.0))
			done = value >= target - 0.0001
		"min_end_cash":
			value = float(s.get("end_cash", 0))
			done = value >= target
		"nostock_days_min":
			value = float(s.get("nostock_days", 0))
			done = value >= target
		"guest_specific_fulfilled":
			var gid := String(goal.get("guest_id", ""))
			var fulfilled: Array = s.get("guest_fulfilled", [])
			done = fulfilled.has(gid)
			value = 1.0 if done else 0.0
		"guest_zero_breach_and_min":
			var broken: Array = s.get("guest_broken", [])
			var fulf: Array = s.get("guest_fulfilled", [])
			value = float(fulf.size())
			done = broken.is_empty() and fulf.size() >= int(target)
		"daily_commit_done_min":
			value = float(s.get("daily_commit_done", 0))
			done = value >= target
		"nostock_streak":
			value = float(s.get("nostock_streak_max", 0))
			done = value >= target
		"total_gross":
			value = float(s.get("total_gross", 0))
			done = value >= target
		"guest_fulfilled_min":
			value = float((s.get("guest_fulfilled", []) as Array).size())
			done = value >= target
		"event_survived":
			var eid := String(goal.get("event_id", ""))
			var max_out := int(goal.get("max_stockouts", 0))
			var days: Dictionary = s.get("event_days", {}) if s.get("event_days", {}) is Dictionary else {}
			if days.has(eid) and days[eid] is Dictionary:
				var rec: Dictionary = days[eid]
				value = float(rec.get("stockouts", 0))
				done = int(rec.get("stockouts", 0)) <= max_out and not bool(s.get("bankrupt", false))
			else:
				value = 0.0
				done = false
		"guest_zero_breach_and_met":
			var gid := String(goal.get("guest_id", ""))
			var broken2: Array = s.get("guest_broken", [])
			var fulf2: Array = s.get("guest_fulfilled", [])
			var met: Array = s.get("guests_met", [])
			value = float(fulf2.size())
			done = broken2.is_empty() and met.has(gid) and fulf2.size() >= int(target)
		_:
			push_error("[level_goals] unknown goal type: %s" % t)
			return {"type": t, "done": false, "value": 0.0, "target": target,
				"label": String(goal.get("label", "")), "error": true}
	return {"type": t, "done": done, "value": value, "target": target,
		"label": String(goal.get("label", ""))}


## 0–3 印独立判定：未过主目标固定 0 印；过主目标后第 2/3 印各自独立。
static func stamp_flags(level: Dictionary, s: Dictionary) -> Dictionary:
	var primary := true
	for g in level.get("primary_goals", []):
		if not bool(evaluate(g, s)["done"]):
			primary = false
	var rules: Dictionary = level.get("stamp_rules", {}) if level.get("stamp_rules", {}) is Dictionary else {}
	var s2 := false
	var s3 := false
	if primary and rules.has("stamp2") and rules["stamp2"] is Dictionary:
		s2 = bool(evaluate(rules["stamp2"], s)["done"])
	if primary and rules.has("stamp3") and rules["stamp3"] is Dictionary:
		s3 = bool(evaluate(rules["stamp3"], s)["done"])
	var count := 0
	if primary:
		count = 1 + (1 if s2 else 0) + (1 if s3 else 0)
	return {"primary": primary, "stamp2": s2, "stamp3": s3, "count": count}


## 关内实时目标文本，如「卖出 16 / 24 份」「口碑 3.1 / 3.3」。
static func format_progress(goal: Dictionary, s: Dictionary) -> String:
	var r := evaluate(goal, s)
	var t := String(goal.get("type", ""))
	match t:
		"total_sold":
			return "Sold %d / %d items" % [int(r["value"]), int(r["target"])]
		"min_rep":
			return "Rep %.1f / %.1f" % [float(r["value"]), float(r["target"])]
		"min_end_cash":
			return "Cash %s / %s" % [_yuan(int(r["value"])), _yuan(int(r["target"]))]
		"nostock_days_min":
			return "Zero-stockout days %d / %d" % [int(r["value"]), int(r["target"])]
		"rent_paid":
			return "Rent %s" % ("paid" if bool(r["done"]) else "unpaid")
		"guest_specific_fulfilled":
			return "Guest promises %s" % ("Kept" if bool(r["done"]) else "Not kept")
		"guest_zero_breach_and_min":
			var broken: Array = s.get("guest_broken", [])
			var fulf: Array = s.get("guest_fulfilled", [])
			return "Guests breached %d · kept %d / %d" % [broken.size(), fulf.size(), int(r["target"])]
		"daily_commit_done_min":
			return "Daily vows %d / %d" % [int(r["value"]), int(r["target"])]
		"nostock_streak":
			return "Zero-stockout streak %d / %d days" % [int(r["value"]), int(r["target"])]
		"total_gross":
			return "Gross %s / %s" % [_yuan(int(r["value"])), _yuan(int(r["target"]))]
		"guest_fulfilled_min":
			return "Guest promises kept %d / %d" % [int(r["value"]), int(r["target"])]
		"event_survived":
			var eid := String(goal.get("event_id", ""))
			var days: Dictionary = s.get("event_days", {}) if s.get("event_days", {}) is Dictionary else {}
			if not days.has(eid):
				return "Morning Rush not yet"
			return "Rush walkouts %d / %d" % [int(r["value"]), int(goal.get("max_stockouts", 0))]
		"guest_zero_breach_and_met":
			var broken: Array = s.get("guest_broken", [])
			var fulf: Array = s.get("guest_fulfilled", [])
			var met: Array = s.get("guests_met", [])
			var gid := String(goal.get("guest_id", ""))
			return "Guests breached %d · kept %d/%d · Chen %s" % [
				broken.size(), fulf.size(), int(r["target"]), "ok" if met.has(gid) else "lost"]
		_:
			return String(goal.get("label", ""))


## 一关主目标的实时进度串（" · " 连接）。
static func progress_text(level: Dictionary, s: Dictionary) -> String:
	var parts: Array = []
	for g in level.get("primary_goals", []):
		parts.append(format_progress(g, s))
	return " · ".join(parts)


## 跨关结转公式：clamp(base + floor(prev_cash * ratio), min, max)。
## prev_cash <= 0 时结转增量为 0，直接用 base（仍受 min/max 钳制）。
static func carryover_cash(level: Dictionary, prev_cash: int, carry_cfg: Dictionary) -> int:
	var base := int(level.get("start_money_base", 4500))
	var lo := int(level.get("start_money_min", base))
	var hi := int(level.get("start_money_max", base))
	if hi < lo:
		hi = lo
	var ratio := float(carry_cfg.get("cash_ratio", 0.30)) if carry_cfg is Dictionary else 0.30
	var carry := 0
	if prev_cash > 0:
		carry = int(floor(float(prev_cash) * maxf(0.0, ratio)))
	return clampi(base + carry, lo, hi)


static func _yuan(fen: int) -> String:
	return "$%.2f" % (float(fen) / 100.0)
