# 早点 · 试玩说明

1. 启动：`"/Applications/Godot.app/Contents/MacOS/Godot" --path . --windowed --resolution 1280x720`；想直达某个界面加 `-- --state=prep|service|settle|ending`，看街坊请求用 `--state=choice`，看蒸笼布景用 `--state=steamer`，看断货原因行用 `--state=steamer_stockout`，看现成剩货结算用 `--state=settle_steamer`；旧脚本里的 `--state=name` 会直接进 PREP。
2. 三天流程：店名固定「早点」（`balance.json` 的 `shop_name`）→ 选今日承诺（走量 / 毛利 / 零断货）→ 第 2 天答应最多 2 条街坊请求 → 定价备货（留意「承诺预留 / 今天可卖」）→ 开门：`1–5` 上蒸笼（单 3s / 蛋肉 4s / 双料 5s），`空格` 蒸队首缺的那份，蒸好的“现成”匹配队首后自动 FIFO 出餐，客人耐心 12s → 收摊对账（剩货含“现成”）→ 交房租看结局。
3. 重点看：蒸笼 3 格是否始终可见（空 / 蒸制中 / 现成）、上笼是否立即扣「今天可卖」、客人离开原因（没料 / 满格 / 蒸错 / 来不及）是否对得上、收摊「现成 N 份」是否计入剩货，以及 844×390 紧凑窗口下蒸笼状态行与键位是否完整。
