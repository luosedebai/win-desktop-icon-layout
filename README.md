# 桌面图标布局：记录、还原、按规则重排

把 Windows 桌面图标的位置存成 JSON，之后从任何状态摆回去；也可以按分组规则重排。位置是直接读写桌面 ListView 的图标坐标（LVM_GETITEMPOSITION / LVM_SETITEMPOSITION），不需要第三方程序。

## 功能

**记录**：导出每个图标的显示名与坐标，DPI 感知，写入 `{count, clientW, clientH, style, autoArrange, items[{i,name,x,y}]}`。

**还原**：不要求当前桌面是什么样，逐项处理——

- 先清掉桌面 ListView 的「自动排列」位。不清的话每次写入都会被 shell 立刻还原，表现是"摆完又跳回去"。
- 保存的坐标按 `min(当前宽/快照宽, 当前高/快照高)` 等比缩放，再夹在可视区内。
- 现在有、快照里没有的图标，停到布局右侧的空列（结果里叫 `parked`）。
- 快照里有、现在没有的图标，列进 `missing`；放不下的进 `overflow`。
- 多轮下发并回读比对：一次下发总有几个没到位，循环最多 8 轮，实测 3~6 轮全部到位。

**三个槽位**：随时把当前布局存成一版，之后按编号恢复；最多留 3 版，第 4 次覆盖最旧的。

**按规则重排**：`layout_rules.json` 定义网格（原点、列宽、行高、每列行数、列距）和分组正则，把图标按用途摆成若干列。

**结果报告**：`verified`、`restored`、`totalOnDesktop`、`parked`、`missing`、`overflow`、`scale`、`autoArrangeOff`、`rounds`、`remaining`、`warnings`。

## 用法

```powershell
# 三槽位入口（不带参数就是交互菜单）
.\DesktopSnapshot.ps1
.\DesktopSnapshot.ps1 -Action record  -Slot 1
.\DesktopSnapshot.ps1 -Action restore -Slot 1
.\DesktopSnapshot.ps1 -Action list

# 底层脚本
.\DesktopLayout.ps1 -Mode dump    -Out layout.json
.\DesktopLayout.ps1 -Mode restore -Plan restore_point.json -Rules layout_rules.json -Out result.json
.\DesktopLayout.ps1 -Mode apply   -Plan plan.json          -Out result.json
```

`restore` 与 `apply` 的区别：`restore` 处理"多了/少了图标"的情况（停车、报缺失），`apply` 是严格模式，只摆 Plan 里点名的目标，其它一概不动。

## 环境与安装

Windows 10/11，系统自带 PowerShell 5.1 就够（不需要 PowerShell 7）。无第三方组件、不联网。解压即可运行，没有安装步骤。

## 配置

- `layout_rules.json`：`grid.x0/y0/colW/rowH/rows/gapCols` 是像素网格；`groups[].patterns` 是正则数组，未命中任何分组的进「其他」。
- 匹配的是**桌面显示名**，不是文件名：`DeepSeek-Harness.lnk` 在桌面上显示为 `DeepSeek Harness`，改名后要同步改规则。
- 槽位存档在 `snapshot\slots\`，文件名带时间，可直接拷走备份。
- 脚本里有中文字面量，必须保存为 **UTF-8 with BOM**；用记事本另存成 ANSI 会让 5.1 解析报错。

## 实测

74 个桌面图标、2560×1440、单显示器、网格 115×147、每列 9 行。四种还原场景全部 0/74 不一致：当前→整理布局、乱拖→原始布局、乱拖→整理布局、重启后恢复。19 个图标打乱再恢复，逐项比对 0 个不一致。

## 已知问题

- **多显示器未验证**，只在单屏上测过。
- 分辨率或 DPI 缩放改变时按比例换算，不保证和原来的视觉位置完全一致（图标网格本身也会随缩放变化）。
- 图标位置不写进注册表，属会话状态：explorer 重启后要重新下发一次（脚本会自己重试，但不保证成功）。
- 只对 Windows 桌面（SysListView32）有效，不处理开始菜单、任务栏、资源管理器窗口内的图标。
