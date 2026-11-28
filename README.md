# Wayorder（路书）

《魔兽世界：无限》（WoW Forever）的免费、开源、不混淆 Lua 插件。根据玩家选择的停靠点（待交任务、进行中任务或地图自定义点），在地图上显示建议路线与访问顺序。玩家自己走路、自己点飞点和坐船。

当前版本：**0.1.2**。插件发出的 `RouteRequest` 使用已定稿 `0.1` 字段名。规划器用静态交通数据 v0.1 给出最多三条真正不同的建议路线；玩家查看走法和特点后选用一条。界面不向玩家展示预估时间。没有停靠点、缺坐标或超硬顶时返回明确失败原因，不会编造访问顺序。

许可为 MIT（见 `LICENSE`），**尚待团队最终确认**。

## 安装方法

本仓库根目录就是插件（`Wayorder.toc` 在仓库根下）。只用于《魔兽世界：无限》，不要装到正式服（`_retail_`）或经典旧世（`_classic_*`）。

### 1. 获取文件

- 在本仓库页面点击 **Code → Download ZIP** 并解压；或执行 `git clone https://github.com/jiangbw112/wow_wayorder.git`。
- 把解压或克隆得到的文件夹改名为 `Wayorder`。GitHub 下载的 ZIP 通常叫 `wow_wayorder-main`，必须改名，并与其中的 `Wayorder.toc` 同名。

### 2. 放到游戏目录

1. 打开暴雪战网桌面应用，选中「魔兽世界：无限」，点旁边的设置，选择「在资源管理器中显示」（或等价项），进入游戏目录。
2. 把整个 `Wayorder` 文件夹放到：

   `World of Warcraft\_forever_\Interface\AddOns\Wayorder\`

3. 若还没有 `Interface\AddOns`，请先创建这两层文件夹。
4. 确认最终路径是 `AddOns\Wayorder\Wayorder.toc`，中间不要多套一层文件夹（例如不要出现 `AddOns\Wayorder\wow_wayorder-main\Wayorder.toc`）。
5. 游戏加载只需要 `Wayorder.toc` 以及它列出的插件文件。`data\`、`.git\` 和测试脚本不必拷进插件文件夹；拷进去也不会被加载。

### 3. 启用

1. **首次安装、更改 `.toc` 或新增文件后，需要完全退出再进游戏**。只改已有 `.lua` 时，在游戏里输入 `/reload` 即可。
2. 在角色选择或游戏内的插件列表中启用 Wayorder（中文标题：**路书**）。
3. 进入游戏后，打开世界地图，点右上角「路书 停靠点」，或点小地图旁的「路书」按钮。也可以输入 `/wayorder`。

可选：若已安装 Questie 和 QuestieDB，官方路点缺失时会向它们查询任务坐标；未安装时插件仍可使用，只是部分任务可能显示「缺坐标」。

本插件 TOC 为 `Interface: 16001`，并声明 `AllowLoadGameType: forever`、`ExcludeLoadGameType: standard, classic`。

## 命令

只注册 **`/wayorder`**，没有短别名，避免与其他插件冲突。

| 命令 | 作用 |
| --- | --- |
| `/wayorder` | 打开世界地图与路书面板 |
| `/wayorder help` | 帮助与当前状态 |
| `/wayorder list` | 列出待交任务（`ReadyForTurnIn` / `IsComplete`） |
| `/wayorder list all` | 列出待交和进行中任务 |
| `/wayorder add <序号或任务ID>` | 把任务加入停靠点。序号相对最近一次 `list` |
| `/wayorder addhere` | 把当前角色位置加为地图点（读不到坐标则失败，不编造） |
| `/wayorder addpin` | 把当前官方用户路点加为地图自定义点 |
| `/wayorder remove <序号或stopId>` | 移除一个停靠点 |
| `/wayorder stops` | 查看已选停靠点（`>` 为当前焦点） |
| `/wayorder clearstops` | 只清空停靠点（已规划路线和官方路点仍保留） |
| `/wayorder clearall` | 清除全部停靠、已规划路线和官方用户路点 |
| `/wayorder route` | 规划最多三条建议路线，打印每条的特点和走法（不打印预估时间） |
| `/wayorder route confirm` | 停靠点为 9–12 时，确认使用近似访问顺序后再规划 |
| `/wayorder pick 1`（或 2、3） | 选用其中一条，并按当前段设置官方路点 |
| `/wayorder set [序号]` | 将焦点（或指定序号）设为官方用户路点 |
| `/wayorder clear` | 清除官方用户路点 |
| `/wayorder toggle` | 一键开关显示（偏离不会强制拉回路点） |
| `/wayorder ui` | 打开/关闭正式路书面板（同时打开世界地图） |
| `/wayorder status` | 版本、客户端接口号、停靠点、规划器与 GameRule 检查 |
| `/wayorder dumpids` | 回填：当前 uiMapID、C_TaxiMap 节点 ID、规则集探测值 |
| `/wayorder avoidpvp [on/off]` | 开关 `player.avoidHostilePlayers`（更躲开敌对区域） |

默认从待交任务多选起步，可再添加进行中目标和地图点。默认上限 **8**，硬顶 **12**。9–12 个停靠时，`/wayorder route` 会先提示缩范围；确认后用 `/wayorder route confirm` 按近似访问顺序规划。达到 12 则拒绝再加。第一阶段不会自动把区内所有可接任务塞进路线。飞行、船运、传送不报时刻。界面和聊天都不向玩家展示预估时间（包括「时间未估」「约 N 分钟」这类占位），也不会虚构飞点或船班时间。

## 能做 / 不能做

**能做**

- 读取 Forever 官方任务日志与官方任务路点（`C_QuestLog`）。`GetNextWaypoint` 没有可读坐标时，若已安装的 Questie 已就绪（`Questie.API.isReady`），再向 QuestieDB 查询交任务/目标点作为补充；仍没有可读坐标时说明「缺坐标」，不编造，也不把 Questie 的点标成官方坐标。
- 多停靠点选择，并向路线适配器提交 `RouteRequest`（含选择顺序、玩家位置、只读飞点快照）。
- 消费 `RouteResult` 中的 `status`、`visitOrder`、`segments[].legs`（含 `mode`、`confidence`、`warnings`）。`provisional` 路段可供界面降低不透明度并标注。
- `/wayorder route` 最多给出三条真正不同的路线（最快、少换乘/少坐船、更躲开敌对），列出特点，由玩家用 `/wayorder pick` 选用。只有一条合理走法时只返回一条，不造近似重复路线。不向玩家打印预估时间。
- 没有规划器、缺少坐标或超过硬顶时给出机器可读 + 中文原因。
- 在 `CanSetUserWaypointOnMap` 为真时调用 `C_Map.SetUserWaypoint` 打官方路点；并尝试任务超级追踪。若用户路点超级追踪无法确认，会明确说明，不报假成功。
- 只读 `C_TaxiMap` 飞点（地图节点；若正在飞行管理员界面，附加可达状态）。
- 为界面提供只读展示快照：目的地选择、按 visitOrder 推导的停靠状态（未到/当前/已过）、大地图全程 `segments[].legs`、小地图仅当前段、备选路线、一键开关、偏离不强制拉回。

**不能做 / 不会做**

- 不代替玩家走路、起飞、乘船、上下坐骑或使用炉石/物品，不自动接交任务。
- 路线规划由 `RouteData/Planner.lua` 在启动时注册；插件侧负责组请求、展示快照和三选一，不另起一套规划器。
- 不做 1–60 练级指南，不做地形级步行路网，不把飞行坐骑算进时间估算。
- 不调用未证实的 `C_Navigation`。
- 不付费解锁，不混淆代码，不读写内存，不使用非官方接口。

## 模块职责

| 路径 | 职责 |
| --- | --- |
| `Core/` | 常量、工具、中文文案、`/wayorder` 与事件、一键开关 |
| `QuestLog/` | `C_QuestLog` 读取；待交判定；官方路点；可选 Questie 坐标回退 |
| `Destinations/` | 停靠点选择与 8/12 上限 |
| `Waypoints/` | 官方用户路点与 `C_SuperTrack` |
| `Arrow/` | 朝向数据（实例内或机密值时隐藏） |
| `Taxi/` | `C_TaxiMap` 只读快照 |
| `RouteData/` | 已定稿 `0.1` 字段约定、静态交通数据 v0.1 与规划器 |
| `UI/` | 只读展示快照、正式路书面板、大地图全程覆盖与小地图当前段 |

规划器已在 `RouteData/Planner.lua` 启动时调用 `Wayorder.RouteData.RegisterPlanner` 完成注册。完整字段见 `RouteData/Contract.lua`。

玩家界面读取 `Wayorder.UI.GetDisplayState()`，并用 `Wayorder.Util.Register("DISPLAY_UPDATED", fn)` 刷新面板与地图覆盖。选中备选路线后走与 `/wayorder pick` 同一套 `Wayorder.RouteData.Pick` 和 `Wayorder.Waypoints.SetToCurrentSegment`，不另写一套路点 API。

## 接口约定（0.1 已定稿）

第一阶段对接标准为合约 `0.1`，完整注释见 `RouteData/Contract.lua`。规划器同时接受第一刀的 `0.1-provisional` 请求字段，便于过渡。

### RouteRequest

- `contractVersion`, `requestedAt`（可选）
- `origin`：`mapId`, `x`, `y`（C_Map 0–1；也可从 `player.uiMapID/x/y` 读取）
- `player`：`faction`, `level`, 可选 `classToken` / `discoveredTaxiNodes` / `ruleSet` / `avoidHostilePlayers`；已启用 `bindLocation`（`GetBindLocation()` 的本地化名字）以及炉石冷却字段 `hearthCooldownKnown`、`hearthReady`、可选 `hearthCooldownRemaining`（秒）
- `stops[]`：`id`, `source`（`quest_turnin` / `quest_objective` / `user`）, `questId`, `mapId`, `x`, `y`, `label`, `hasOfficialCoords`, `missingCoordsReason`
- 兼容别名：`stopId`→`id`，`kind`（`quest_progress`→`quest_objective`，`map_point`→`user`），`questID`，`uiMapID`，`title`
- `taxi`：只读 `C_TaxiMap` 快照（`nodes` / `atFlightMaster` / `reachable`）
- `options`：`defaultStopLimit`（8）, `hardStopLimit`（12）, `allowApproximateOrder`, `avoidHostileTaxi`（敌对飞点始终硬躲开）

### RouteResult

- `status`：`ok` / `empty` / `over_cap` / `infeasible`；同时提供 `ok` / `reason` / `message` 供当前插件读取
- `defaultStopLimit`, `hardStopLimit`, `stopCount`, `orderExact`
- `infeasibleReason`：`no_path` / `hostile_block` / `missing_coords` / `too_many_stops`
- `requestStopIds[]`, `missingCoords[]`（缺坐标的停靠点；有坐标的仍会规划）
- `visitOrder[]`：规划器计算的访问顺序（失败时为空，插件不编造）。有坐标的勾选目标必须全部出现在这里，缺坐标的仍只进 `missingCoords`，不会悄悄丢掉有坐标的目标。飞点/码头等交通节点只出现在路段 `legs` 里，不是必须走访的停靠点。
- `segments[]`：`fromStopId`, `toStopId`, `estSeconds`（第一阶段通常为空）, `confidence`, `warnings`, `legs[]`
- 路段 `mode`：`walk` / `ride` / `flight` / `boat` / `zeppelin` / `tram` / `portal` / `hearth`（`hearth` 不要投影成 `portal`）
- `legs[]`：把 `segments[].legs` 展平，供当前展示快照使用；`kind` 仅为兼容投影（`flight`→`taxi` 等）
- `totalEstSeconds`, 行程级 `warnings`
- **不**把 `currentStopIndex` / `currentLegIndex` 写入正式合约；展示层按 `visitOrder` 和玩家位置推导。规划器可能临时填 `currentLegIndex = 1`，仅兼容当前快照，不作准。

规划失败原因还包括 `NO_STOPS`、`MISSING_COORDS`、`NO_PLAYER_POSITION`、`NO_PATH`、`STOP_LIMIT_EXCEEDED`。路点模块自身仍可能返回 `CANNOT_SET_ON_MAP`、`SET_FAILED`、`NO_OFFICIAL_WAYPOINT`、`WAYPOINT_SET_SUPERTRACK_UNCONFIRMED`。

### RouteBundle（第一阶段正式输出）

`0.1` 的 RouteRequest / RouteResult 主字段不变。一次规划的正式输出是 `Planner.PlanBundle(request)` 返回的 RouteBundle，不再当作待对齐扩展：

- `primary`：默认建议；有备选时等于 `alternatives[1].result`，否则为失败结果
- `alternatives[]`：0–3 条真正不同的路线，不凑数。每条含 `id`（`alt1`…）、`profile`（`fastest` / `fewer_transfers` / `avoid_hostile`）、`title`、`traits[]`、`totalEstSeconds`、完整 `result`（仍是 0.1 的 RouteResult）
- 三条档案的含义：最快（时间最可比，成功时作为默认）、少坐船或少换乘、更躲开敌对。敌对主城 / 敌对飞点 / 有守卫岗哨对所有档案都硬躲开
- 按 `visitOrder` 与路段 mode、节点 id 去重；只留更靠前的档案。走法只有一条时只返回一条
- 最快档案不是 `ok` 时：`primary` 为该失败结果，`alternatives` 为空，不编造后备路线
- `needsApproximateConfirmation`：规划器本身返回 false；9–12 个停靠且玩家尚未 `/wayorder route confirm` 时，由插件适配层置 true 并先不规划
- `selectedId` 不属于 RouteBundle 或 RouteResult。玩家用 `/wayorder pick 1|2|3` 选用后，展示层切换到该条的 `result`，不重新规划，也不移动角色

`RouteData.RequestRoute` 返回 `(当前选用的 RouteResult, RouteBundle)`。完整注释见 `RouteData/Contract.lua`。

### 界面展示快照（`GetDisplayState`）

- `enabled`：一键开关
- `destinations[]`：目的地选择（含是否焦点、是否有坐标、`coordSource`：`official` / `questie` / `user`）。`hasOfficialCoords` 只表示官方 `GetNextWaypoint` 有坐标。
- `stopLimit`：当前数量与上下限
- `status`, `visitOrder`, `segments`：与定稿 `RouteResult` 一致；大地图请消费 `worldMapRoute.segments[].legs`（含 `mode`、`confidence`、`warnings`、`estSeconds`）
- `stops[]`：展示层按 `visitOrder` 和玩家位置推导的 `status` / `statusLabel`（未到 / 当前 / 已过），以及 `hasOfficialCoords`、`coordSource`
- `worldMapRoute`：全程 `visitOrder` + `segments`
- `minimap.currentSegment`：仅当前段（由 visitOrder + 玩家位置推导，不以 `currentLegIndex` 为准）
- `alternatives[]` / `selectedId`：最多三条备选；`pick` 切换后地图数据随所选结果更新
- `waypoint`：官方路点是否设置成功、超级追踪是否确认
- `arrow`：可见性、朝向/偏离，或 `hiddenReason`（`INSTANCE` / `SECRET` / `NO_TARGET` 等）
- `route`：当前选用的 RouteResult。绕路目标列表在 `route.detourStops`（尚未提到快照顶层；没有绕路时为空表）。`extraInternalCost` / `costRatio` 是规划器内部代价，界面不得当成分钟、秒数或「多花多少时间」展示。
- `hearth`：把当前选用的 `RouteResult.hearth` 摘要直接露出（`considered` / `used` / `bindLocation` / `bindResolved` / `reason` / `cooldown`），不另造字段、不改规划规则。
- 快照仍可带 `estSeconds` / `totalEstSeconds`，但玩家界面（面板、路段清单、备选、提示条、大小地图、聊天）不渲染预估时间。
- `offRoute.forceReroute = false`：偏离不强制拉回

## 实机请留意

- `GetPlayerFacing` 与部分地图坐标在副本/战场等实例内不可用，自定义箭头会隐藏，仍可使用官方路点（若该地图允许）。
- Forever 继承机密值机制：不能对不可读数值做运算。箭头在这种情况下隐藏。
- 客户端 GameRule 中可能存在关闭超级追踪或世界地图钉的开关；`/wayorder status` 会尝试打印检查结果，需以实机为准。
- 用户路点超级追踪若在实机上无效，插件只会报告「未得到确认」，地图路点成功时仍算设点成功。

## 玩家界面（0.1.2）

打开世界地图后，右上角有「路书 停靠点」按钮；小地图旁也有「路书」按钮。点击即可打开面板，不必先敲命令。`/wayorder` 同样会打开世界地图和面板。登录只提示这两个入口，完整命令列表见 `/wayorder help`。

在面板里可以：

- 勾选待交任务（打开且尚无停靠时默认勾选有可读坐标的待交任务（官方优先，可选 Questie 回退）），再加进行中目标、地图选点或当前位置
- 一键规划；9–12 个停靠需先确认近似顺序；第 13 个会被拒绝
- 当快照给出 2–3 条真正不同的备选时，在面板里点选（调用 `Wayorder.RouteData.Pick`，并按新的当前段设置官方路点）。备选条目展示规划器给出的 `traits`（可能已含「明显绕路 N 处（仍会前往）」），但会去掉「预计时间…」「部分路段无计时」这类预估时间文案；其余特点原样保留。
- 若当前路线有绕路目标，面板单独列出「绕路目标（仍会前往）」，并写出全部中文原因（跨大陆折返 / 跨区折返 / 明显绕路）。这些点仍是这条路线的一部分，不是被丢掉的点。单目标或没有绕路时不画空的「绕路」区块。列表只读 `state.route.detourStops`。
- 规划成功后，在同一面板按顺序列出完整路段（`segments[].legs` 的 `mode` 与已有 `instruction`）。不向玩家展示 `estSeconds` / `totalEstSeconds` 或「时间未估」等占位。若人已经在该路段目的地的城市或区域内，且下一段是坐地铁、船、飞艇或飞行，地面提示会写成前往矿道地铁 / 码头 / 飞点，而不是再写「前往该城」。若能根据 `minimap.currentSegment` 判断当前步骤，会标出「当前」一段。停靠勾选与备选路线仍保留。
- 同一面板显示炉石状态（只读 `state.hearth` / `route.hearth`）：是否建议先回炉、绑定点名称、冷却就绪/未就绪/未知，以及未使用时的原因。只做建议，不会出现「点击使用炉石」，也不会调用使用炉石的 API。
- 用「路书  显示中 / 已隐藏」开关图层；关闭后收起路线、编号、提示和由 Wayorder 写入的官方路点，仍记住停靠与进度
- 「清除全部」（或 `/wayorder clearall`）一次清掉全部停靠、已规划路线和官方用户路点，地图与小地图上的航线也会消失。不会动 Questie 等其他插件的标记。

大地图画出当前选中路线的全程 `worldMapRoute.segments[].legs`（线型由 `leg.mode` 与 `confidence` 决定；`provisional` 降低不透明度）。若某段或其 `legs` 标了 `isDetour`，该段改用醒目的暖色虚线，并在附近标「绕路」及对应原因短文案。小地图只画 `minimap.currentSegment`；当前段若是绕路，线段与「下一步」提示都会标明。偏离路线只提示，可点「重新规划」，不强制拉回。

命令仍可用作备用，但不再是唯一用法。

## 下一步

- 实机核对大地图投影、小地图缩放旋转、提示条锚点，以及官方路点与任务超级追踪的优先级。
- 实机用 `/wayorder dumpids` 回填：`C_TaxiMap` 节点 ID、规则集返回值、新区域（河湾林地、远霍尔德、火药熔港等）的 `uiMapID`，以及个别飞点坐标核对。
- 第一阶段不含泽风岛飞艇和职业传送，也不含地形级步行路网。

### 炉石（0.1 增量）

计算路线时会把炉石纳入比较，但仍只建议使用，绝不自动施放或代替玩家点击。只做回到当前绑定点；不加职业传送或其他传送物品。三条档案都会比较「不用炉石」和「先回炉再走」，仅当后者按该档案内部代价更优时才加入最多一段 `mode=hearth` 的路段（只能从起点回到绑定点，不在中途停靠点之间重复插入）。已在绑定点附近时不硬插。

`GetBindLocation()` 只返回名字。静态表见 `data/bind-locations-v0.1.json`（生成 `RouteData/BindLocations.lua`）。匹配不到名字、解析不到地图，或绑定点本身在硬躲开的敌对区域时，不用炉石，并在 `warnings` / `result.hearth` 中说明，不编造坐标。仅当请求明确表示「冷却已知且当前不可用」时才禁用炉石边；冷却未知时仍可建议，并提醒玩家自行确认。内部代价按经典公开的约 10 秒施法计算，不把加载屏秒数写入 `totalEstSeconds`（炉石路段 `estSeconds` 为 nil）。

插件侧请把 `player.bindLocation` 与冷却字段写入请求（可用 `GetBindLocation()` 与炉石物品冷却）。

### 飞点发现（0.1 修订）

只有确认已开通的飞点才能进入飞行路段。发现状态为 unknown 时一律视为未开通，不再「暂可用」。还没开飞点时，路线应走走路、坐船或炉石，不要出现不可用的飞点。仍可建议走到未开通的飞行管理员处学习飞点，但不能从其上飞。

已开通状态只在玩家打开飞行管理员的飞点图时记录到本地 `WayorderDB.discoveredTaxi`。每次再次打开或唤出飞点图，都会用官方 `TAXIMAP_OPENED` 与 `C_TaxiMap.GetAllTaxiNodes` 的 Current / Reachable 状态刷新一次该记录。没有状态的节点不会被写成已开通。规划时读取这份本地记录，并补全相关地图的只读快照（不要只用当前地图），同时把已确认的数字 `nodeID`（若客户端提供）写入 `player.discoveredTaxiNodes`。

静态交通包没有数字 nodeID，因此本地记录也会按名字保存。快照会用交通包里已有的 `name` / `nameCN` 做保守的中英文对应（同一标签只对应一对名称时才填上），以便客户端中文名能对上规划器里的英文名，反之亦然。不会把未知或无状态的快照当成已开通，也不会用这样的快照覆盖或清空已经确认的本地记录。

登录或加载插件时，默认聊天框会提示一次：请先找飞行管理员打开飞点图，路书才能读取已开通飞点（每个登录/加载最多一次，换区、打开飞点图或规划时不会再刷）。若从未在飞行管理员处打开过飞点图，本地记录会是空的，规划会按全部未开通处理（例如在灼热峡谷规划去灰谷时，可能变成一路骑到藏宝海湾再坐船）。请先打开一次飞点图，再用 `/wayorder dumpids` 或 `/wayorder status` 确认本地已记录的飞点，然后重新规划。本插件不会替玩家点击飞点或调用 `TakeTaxiNode`。

`C_TaxiMap.GetTaxiNodesForMap` 仍用于读取相关地图上的飞点位置和名称，但不用来确认「已开通」：无限服上该接口可能不带 `isUndiscovered`。确认路径只有打开飞点图时的 `GetAllTaxiNodes`。

### 多目标顺序与明显绕路（0.1 增量）

规划器对玩家勾选的全部有坐标目标求一条总代价最低的访问路线（多模态交通图上两站 Dijkstra，再在目标点上排访问顺序：≤8 精确，9–12 最近邻+2-opt）。起点是玩家当前位置，不必回到起点。所有有坐标的勾选目标都要出现在 `visitOrder` 里，不会丢掉。飞点、码头、船、传送门等只作为沿途交通出现在 `segments[].legs`，不会变成必须走访的 stops。

明显绕路的目标仍留在 `visitOrder`，并写入增量字段（不改 `status` / `visitOrder` / `segments[].legs` / `mode` / `confidence` 的含义，也不升主版本号）。三条档案的每条 `RouteResult` 各自计算，因为内部代价不同。

- `detourStops[]`：`id`、`label`、`reason`（主因）、`reasons[]`（全部成因）、以及算得出时的 `extraInternalCost` / `remainingInternalCost` / `costRatio` / `costUnit="internal"`。单位是规划器内部代价，不是官方旅行秒数；算不出就留空，不编造 `estSeconds`。
- `reason` 取值：`cost_increase`（代价增加）、`zone_reversal`（跨区折返）、`continent_reversal`（跨大陆折返）。主因优先级为大陆折返 > 跨区折返 > 代价增加。
- `isDetour`：同时标在 **segment 和其下全部 leg**。到达该绕路停靠（`toStopId`）或从该停靠前往下一站（`fromStopId`）的段都会标；其余段为 `false`。

判定规则（v0）：

1. 单目标不标绕路（没有「去掉它」的对照）。
2. 代价：对每个目标再算「去掉它之后其余目标的最优路线」。若加回来使内部总代价增加不少于其余路线的 **20%**，则作为 `cost_increase` 候选。20% 表示「其余行程的五分之一」，足够明显又不会只抓住极端值。因为 v0.1 静态包大多没有 `totalEstSeconds`，比较一律用图上的内部代价，不编造时间。
3. 校准（不改变 20% 本身）：若行程里每一个目标都单独超过 20%，说明短途各段比较均匀，去掉任何一站都会占其余路线的很大比例，这不是「某一处明显绕路」，因此不标 `cost_increase`。只有一部分目标超过 20% 时才标那些目标。最后一站如果单独就会让其余目标的路线增加 ≥20%，仍会标出（相对其余目标它确实绕得远）。若超过一半的目标都会超过 20%、且全部与起点在同一张地图，也不标 `cost_increase`（同图近点的端点不是明显绕路）；地理折返仍生效。
4. 跨区折返：把起点当作第 0 个点、`visitOrder` 为第 1…n 个点。目标 T 在位置 k 时，若存在 i < k < j，使 i 与 j 的 `mapId` 相同且 T 的 `mapId` 不同，则标 `zone_reversal`（为了 T 离开某区域后，又为了后面的目标回到该区域）。大陆已知时（`eastern_kingdoms` / `kalimdor`），同样模式标 `continent_reversal`；三者任一缺少大陆信息则该三元组不算跨大陆折返。地理原因在代价校准被抑制时仍然生效。

玩家界面只消费 `GetDisplayState()`：面板列出 `route.detourStops`，大地图按 `isDetour` 路段加标记，不把内部代价展示为时间。

### 陆上保底与过海（0.1 增量）

同一大陆上，起点和各有坐标的目标必须能规划出陆上路线（`walk` 或 `ride`，仍按现有等级：40 级以下步行，40 级及以上骑乘）。同一张地图、双方都有坐标时，直接连一条地面边，不必绕静态飞点。跨区陆上保底标 `confidence=provisional`，不编造 `estSeconds`，并警告这是粗略建议、可能需自行寻路；不做地形级路网，不编造坐标。

规划分阶段：先只建正规交通图（飞行/船/飞艇/传送/电车，加上同图直连的 walk/ride，包括短途走到本地飞点）。只有这条图仍不通时，才补「到同大陆已核实交通节点」的接驳边（代价低于直连目的地的跨区骑乘，以免挤掉「先到飞点再飞」）；再不通才补起点与目的地之间的跨区陆上保底。陆上保底是最后手段，不能比正规交通更便宜。

大陆判断优先用静态交通包里的 `zone` / `zoneCN` → `continent`（例如「灰谷」/ Ashenvale 是卡利姆多），不只靠 `C_Map` 父地图名称。大陆未知时不要直接给跨海骑乘；先按区名匹配大陆，再走港口接驳。东部王国到灰谷必须先到已核实港口再坐船，不能「骑乘前往灰谷」。

过海不是失败理由。人在内陆时，先走路或骑马到已有、已核实坐标的港口/码头（或已作为航线端点的点），再坐已收录的船或飞艇；人不在码头也可以这样接。没有坐标的码头不虚构位置。航线数据不完整、但两岸都有已核实的港口点时，仍给出到港口的陆上路段，再加上一段 `provisional` 的坐船建议。敌对硬限制（敌对首都、敌对飞点、有守卫岗哨）仍优先绕开；绕不开时改为带 `danger_zone` 警告的陆上保底，整条路线不是 `infeasible`。途中危险区仍只警告，不自动改线。炉石与飞点发现规则不变。

只有用已核实的坐标和交通数据仍然接不上时才保持 `infeasible`（例如对岸没有已核实坐标的港口，也没有可用航线或传送，又不能用陆上保底）。失败文案要说明缺的是已核实的港口/航线/传送，不会编造码头，不要只写「不存在路线」或「交通图找不到路」。
