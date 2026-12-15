#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build Wayorder transport pack v0.1 from sourced tables. No invented coordinates or times."""
import json
from collections import OrderedDict

META = OrderedDict([
    ("addon", "Wayorder"),
    ("dataId", "transport"),
    ("dataVersion", "0.1.0"),
    ("clientBuildPrimary", "1.60.1.70862"),
    ("clientBuildsConsulted", ["1.60.1.70790", "1.60.1.70862", "1.60.1.70938"]),
    ("interface", 16001),
    ("updatedAt", "2026-11-28"),
    ("timezone", "Asia/Shanghai"),
    ("coordUnit", "zonePercent"),
    ("coordNotes", "静态坐标为区域地图 0–100 的 /way，不是大陆世界坐标，也不是 C_Map 的 0–1。uiMapId 一律留空，由插件在游戏内用 C_Map / C_TaxiMap 回填。运行时飞点位置与是否已发现，以 C_TaxiMap 为准，本表只作离线图与展示名。"),
    ("estSecondsPolicy", "本包不写入旅行秒数。客户端没有飞行时长；新航线也尚无实测。算法层可用步行/坐骑速度做粗估，结果里 estSeconds 可为空，须标为估算。不把飞行坐骑算进时间。"),
    ("goldCostPolicy", "绝大多数飞行费用不在已核对的完整表中。仅收录社区从 TaxiPath 读出的河林/海加尔新航线费用（铜），实际付款可能因折扣而不同。"),
    ("phase1Coverage", "覆盖东部王国与卡利姆多全部已列出的可用飞点及直飞边，以及三条官方新航线、经典船/飞艇/矿道地铁/达纳苏斯传送门。足以跑通联盟暴风城—奥伯丁—鲁瑟兰—达纳苏斯，部落奥格瑞玛—幽暗城/格罗姆高，以及双方经热砂港到河林。不含泽风岛飞艇与职业传送，也不含地形级步行路网。炉石改由独立的绑定点表与规划器在第一阶段按需比较，不写进本交通图的边。"),
])

CONFIDENCE = OrderedDict([
    ("official", "暴雪公开宣布（公告或专题文章）。"),
    ("client", "社区从 Forever 客户端或 wago.tools 导出读出，并注明版本；非暴雪官方完整表。"),
    ("provisional", "社区报告或尚未在游戏内复核；算法可用，但必须在结果中带上该信心度。"),
])

SOURCES = [
    {"id": "blizzard-found-photos", "title": "Found Photos Panel Recap", "url": "https://news.blizzard.com/en-gb/article/24304071/world-of-warcraft-forever-found-photos-panel-recap", "usedFor": "三条新航线、河林港口、辛德拉入口（白骨之谷）"},
    {"id": "blizzard-cn-launch", "title": "《无限》全球上线", "url": "https://wow.blizzard.cn/news/24315820/", "usedFor": "官方中文地名：海加尔山、辛德拉、河林、泽风岛、暗语峡谷、天裔"},
    {"id": "senseos-travel", "title": "SenseOS flight paths and travel", "url": "https://senseos.gg/guides/wow-forever/flight-paths-and-travel/", "usedFor": "发行版 1.60.1.70790 飞点规模、新飞点连边、无飞行坐骑；未列出全部 /way"},
    {"id": "wowforever-be", "title": "wowforever.be flight paths", "url": "https://wowforever.be/guides/flight-paths/", "usedFor": "build 1.60.1.70862 飞点、飞行管理员、/way、直飞目的地"},
    {"id": "bytetavern", "title": "ByteTavern flight paths", "url": "https://bytetavern.com/wow-forever-flight-paths/", "usedFor": "build 1.60.1.70790 飞点坐标、码头坐标、船/飞艇表；标明暴风城与赤脊山地图重绘"},
    {"id": "wowhead-riverglades", "title": "Wowhead Riverglades overview", "url": "https://www.wowhead.com/forever/guide/riverglades-zone-overview", "usedFor": "热砂港与 Powderfuse Port 码头 /way，河林飞点（更新于 2026-11-19）"},
    {"id": "wowforeverguides-fp", "title": "WoW Forever Guides flight paths", "url": "https://wowforeverguides.com/systems/flight-paths", "usedFor": "Wago TaxiPath 1.60.1.70862 新航线存储费用"},
    {"id": "wowforeveratlas-boats", "title": "Forever Atlas boat routes", "url": "https://wowforeveratlas.com/boat-routes-guide", "usedFor": "循环船方向（社区/Method，非官方原文）；经典船与飞艇清单"},
]

def N(**kw):
    d = OrderedDict()
    keys = [
        "id", "name", "nameCN", "kind", "zone", "zoneCN", "continent",
        "faction", "x", "y", "coordSource", "coordAlt", "flightMaster",
        "discoverable", "requiresClass", "routable", "guarded",
        "hardAvoidFor", "capital", "confidence", "notes",
    ]
    for k in keys:
        if k in kw:
            d[k] = kw[k]
    return d


def E(**kw):
    d = OrderedDict()
    keys = [
        "id", "from", "to", "mode", "faction", "oneWay", "requiresDiscovered",
        "requiresClass", "estSeconds", "goldCostCopper", "goldCostCopperReverse",
        "stayAboardHint", "confidence", "newInForever", "notes",
    ]
    for k in keys:
        if k in kw:
            d[k] = kw[k]
        elif k == "estSeconds":
            d[k] = None
        elif k == "oneWay":
            d[k] = False
        elif k == "requiresDiscovered":
            d[k] = False
        elif k == "newInForever":
            d[k] = False
    return d


# Primary /way from wowforever.be 70862 unless noted.
# Stormwind / Lakeshire / Light's Hope: prefer ByteTavern 70790 because that guide
# flags Forever map redraws; wowforever.be values kept as coordAlt.

nodes = []

def add(n):
    nodes.append(n)

# ----- Eastern Kingdoms flight points -----
add(N(id="aerie_peak", name="Aerie Peak", nameCN="鹰巢山", kind="flight", zone="The Hinterlands", zoneCN="辛特兰", continent="eastern_kingdoms", faction="alliance", x=11.0, y=46.0, coordSource="wowforever-be", flightMaster="Guthrum Thunderfist", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="booty_bay_alliance", name="Booty Bay", nameCN="藏宝海湾", kind="flight", zone="Stranglethorn Vale", zoneCN="荆棘谷", continent="eastern_kingdoms", faction="alliance", x=27.4, y=77.8, coordSource="wowforever-be", flightMaster="Gyll", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="中立城镇；联盟与部落各有飞行管理员。"))
add(N(id="booty_bay_horde", name="Booty Bay", nameCN="藏宝海湾", kind="flight", zone="Stranglethorn Vale", zoneCN="荆棘谷", continent="eastern_kingdoms", faction="horde", x=26.8, y=77.0, coordSource="wowforever-be", flightMaster="Gringer", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="chillwind_camp", name="Chillwind Camp", nameCN="冰风岗", kind="flight", zone="Western Plaguelands", zoneCN="西瘟疫之地", continent="eastern_kingdoms", faction="alliance", x=42.8, y=85.0, coordSource="wowforever-be", flightMaster="Bibilfaz Featherwhistle", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="darkshire", name="Darkshire", nameCN="夜色镇", kind="flight", zone="Duskwood", zoneCN="暮色森林", continent="eastern_kingdoms", faction="alliance", x=77.4, y=44.4, coordSource="wowforever-be", flightMaster="Felicia Maline", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="farholde_keep", name="Farholde Keep", nameCN="法霍德要塞", kind="flight", zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms", faction="alliance", x=60.6, y=81.4, coordSource="wowforever-be", coordAlt={"x": 60.6, "y": 81.6, "source": "bytetavern/wowhead"}, flightMaster="Gretchen Mayberry", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client", notes="新飞点。中文名「法霍德要塞」来自客户端飞点列表（「法霍德要塞，河林」）。连边同时被 SenseOS（70790）与 wowforever.be（70862）列出。"))
add(N(id="flame_crest", name="Flame Crest", nameCN="烈焰峰", kind="flight", zone="Burning Steppes", zoneCN="燃烧平原", continent="eastern_kingdoms", faction="horde", x=65.6, y=24.2, coordSource="wowforever-be", flightMaster="Vahgruk", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="gromgol", name="Grom'gol", nameCN="格罗姆高", kind="flight", zone="Stranglethorn Vale", zoneCN="荆棘谷", continent="eastern_kingdoms", faction="horde", x=32.4, y=29.2, coordSource="wowforever-be", flightMaster="Thysta", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="hammerfall", name="Hammerfall", nameCN="落锤镇", kind="flight", zone="Arathi Highlands", zoneCN="阿拉希高地", continent="eastern_kingdoms", faction="horde", x=73.0, y=32.6, coordSource="wowforever-be", flightMaster="Urda", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="ironforge", name="Ironforge", nameCN="铁炉堡", kind="flight", zone="Ironforge", zoneCN="铁炉堡", continent="eastern_kingdoms", faction="alliance", x=55.8, y=48.0, coordSource="wowforever-be", flightMaster="Gryth Thurden", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=True, confidence="client"))
add(N(id="kargath", name="Kargath", nameCN="卡加斯", kind="flight", zone="Badlands", zoneCN="荒芜之地", continent="eastern_kingdoms", faction="horde", x=4.0, y=44.8, coordSource="wowforever-be", flightMaster="Gorrik", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="lakeshire", name="Lakeshire", nameCN="湖畔镇", kind="flight", zone="Redridge Mountains", zoneCN="赤脊山", continent="eastern_kingdoms", faction="alliance", x=25.3, y=59.0, coordSource="bytetavern", coordAlt={"x": 30.6, "y": 59.4, "source": "wowforever-be"}, flightMaster="Ariena Stormfeather", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client", notes="ByteTavern 指出 Forever 重绘了赤脊山地图，经典坐标会偏；此处优先用其 70790 读数，wowforever.be 备查。运行时以 C_TaxiMap 为准。"))
add(N(id="lights_hope_alliance", name="Light's Hope Chapel", nameCN="圣光之愿礼拜堂", kind="flight", zone="Eastern Plaguelands", zoneCN="东瘟疫之地", continent="eastern_kingdoms", faction="alliance", x=71.7, y=49.6, coordSource="bytetavern", coordAlt={"x": 81.6, "y": 59.2, "source": "wowforever-be"}, flightMaster="Khaelyn Steelwing", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="两源坐标差异较大，须游戏内或 C_TaxiMap 复核。"))
add(N(id="lights_hope_horde", name="Light's Hope Chapel", nameCN="圣光之愿礼拜堂", kind="flight", zone="Eastern Plaguelands", zoneCN="东瘟疫之地", continent="eastern_kingdoms", faction="horde", x=70.5, y=47.6, coordSource="bytetavern", coordAlt={"x": 80.2, "y": 57.0, "source": "wowforever-be"}, flightMaster="Georgia", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="两源坐标差异较大，须游戏内或 C_TaxiMap 复核。"))
add(N(id="menethil_harbor", name="Menethil Harbor", nameCN="米奈希尔港", kind="flight", zone="Wetlands", zoneCN="湿地", continent="eastern_kingdoms", faction="alliance", x=9.4, y=59.6, coordSource="wowforever-be", flightMaster="Shellei Brondir", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="morgans_vigil", name="Morgan's Vigil", nameCN="摩根的岗哨", kind="flight", zone="Burning Steppes", zoneCN="燃烧平原", continent="eastern_kingdoms", faction="alliance", x=84.4, y=68.2, coordSource="wowforever-be", flightMaster="Borgus Stoutarm", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="nethergarde_keep", name="Nethergarde Keep", nameCN="守望堡", kind="flight", zone="Blasted Lands", zoneCN="诅咒之地", continent="eastern_kingdoms", faction="alliance", x=65.4, y=24.4, coordSource="wowforever-be", flightMaster="Alexandra Constantine", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="refuge_pointe", name="Refuge Pointe", nameCN="避难谷地", kind="flight", zone="Arathi Highlands", zoneCN="阿拉希高地", continent="eastern_kingdoms", faction="alliance", x=45.6, y=46.0, coordSource="wowforever-be", flightMaster="Cedrik Prose", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="revantusk_village", name="Revantusk Village", nameCN="恶齿村", kind="flight", zone="The Hinterlands", zoneCN="辛特兰", continent="eastern_kingdoms", faction="horde", x=81.6, y=81.8, coordSource="wowforever-be", flightMaster="Gorkas", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="rogmar", name="Rog'mar", nameCN="洛格玛", kind="flight", zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms", faction="horde", x=59.6, y=45.2, coordSource="wowforever-be", coordAlt={"x": 59.6, "y": 45.0, "source": "wowhead"}, flightMaster="Grakna", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client", notes="新飞点。中文名「洛格玛」来自客户端飞点列表（「洛格玛，河林」）与社区整理的客户端名称。"))
add(N(id="sentinel_hill", name="Sentinel Hill", nameCN="哨兵岭", kind="flight", zone="Westfall", zoneCN="西部荒野", continent="eastern_kingdoms", faction="alliance", x=56.4, y=52.6, coordSource="wowforever-be", flightMaster="Thor", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="southshore", name="Southshore", nameCN="南海镇", kind="flight", zone="Hillsbrad Foothills", zoneCN="希尔斯布莱德丘陵", continent="eastern_kingdoms", faction="alliance", x=49.4, y=52.2, coordSource="wowforever-be", flightMaster="Darla Harris", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client", notes="码头在镇南海岸，见 southshore_dock，勿与飞点坐标混用。"))
add(N(id="stormwind", name="Stormwind", nameCN="暴风城", kind="flight", zone="Stormwind City", zoneCN="暴风城", continent="eastern_kingdoms", faction="alliance", x=71.6, y=72.2, coordSource="bytetavern", coordAlt={"x": 66.2, "y": 62.4, "source": "wowforever-be"}, flightMaster="Dungar Longdrink", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=True, confidence="client", notes="ByteTavern 指出 Forever 重绘了暴风城地图；优先用其城市地图坐标。港口另见 stormwind_harbor。"))
add(N(id="stonard", name="Stonard", nameCN="斯通纳德", kind="flight", zone="Swamp of Sorrows", zoneCN="悲伤沼泽", continent="eastern_kingdoms", faction="horde", x=46.0, y=54.6, coordSource="wowforever-be", flightMaster="Breyk", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="tarren_mill", name="Tarren Mill", nameCN="塔伦米尔", kind="flight", zone="Hillsbrad Foothills", zoneCN="希尔斯布莱德丘陵", continent="eastern_kingdoms", faction="horde", x=60.2, y=18.6, coordSource="wowforever-be", flightMaster="Zarise", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="the_sepulcher", name="The Sepulcher", nameCN="瑟伯切尔", kind="flight", zone="Silverpine Forest", zoneCN="银松森林", continent="eastern_kingdoms", faction="horde", x=45.6, y=42.4, coordSource="wowforever-be", flightMaster="Karos Razok", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="thelsamar", name="Thelsamar", nameCN="塞尔萨玛", kind="flight", zone="Loch Modan", zoneCN="洛克莫丹", continent="eastern_kingdoms", faction="alliance", x=33.8, y=50.8, coordSource="wowforever-be", flightMaster="Thorgrum Borrelson", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="thorium_point_alliance", name="Thorium Point", nameCN="瑟银哨塔", kind="flight", zone="Searing Gorge", zoneCN="灼热峡谷", continent="eastern_kingdoms", faction="alliance", x=37.8, y=30.6, coordSource="wowforever-be", flightMaster="Lanie Reed", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="thorium_point_horde", name="Thorium Point", nameCN="瑟银哨塔", kind="flight", zone="Searing Gorge", zoneCN="灼热峡谷", continent="eastern_kingdoms", faction="horde", x=34.8, y=30.8, coordSource="wowforever-be", flightMaster="Grisha", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="undercity", name="Undercity", nameCN="幽暗城", kind="flight", zone="Undercity", zoneCN="幽暗城", continent="eastern_kingdoms", faction="horde", x=63.4, y=48.6, coordSource="wowforever-be", flightMaster="Michael Garrett", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=True, confidence="client"))

# ----- Kalimdor flight points -----
add(N(id="astranaar", name="Astranaar", nameCN="阿斯特兰纳", kind="flight", zone="Ashenvale", zoneCN="灰谷", continent="kalimdor", faction="alliance", x=34.4, y=48.0, coordSource="wowforever-be", flightMaster="Daelyshia", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="auberdine", name="Auberdine", nameCN="奥伯丁", kind="flight", zone="Darkshore", zoneCN="黑海岸", continent="kalimdor", faction="alliance", x=36.4, y=45.6, coordSource="wowforever-be", flightMaster="Caylais Moonfeather", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="bloodvenom_post", name="Bloodvenom Post", nameCN="血毒岗哨", kind="flight", zone="Felwood", zoneCN="费伍德森林", continent="kalimdor", faction="horde", x=34.4, y=53.8, coordSource="wowforever-be", flightMaster="Brakkar", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="brackenwall_village", name="Brackenwall Village", nameCN="蕨墙村", kind="flight", zone="Dustwallow Marsh", zoneCN="尘泥沼泽", continent="kalimdor", faction="horde", x=35.6, y=31.8, coordSource="wowforever-be", flightMaster="Shardi", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="camp_mojache", name="Camp Mojache", nameCN="莫沙彻营地", kind="flight", zone="Feralas", zoneCN="菲拉斯", continent="kalimdor", faction="horde", x=75.4, y=44.2, coordSource="wowforever-be", flightMaster="Shyn", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="camp_taurajo", name="Camp Taurajo", nameCN="陶拉祖营地", kind="flight", zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor", faction="horde", x=44.4, y=59.0, coordSource="wowforever-be", flightMaster="Omusa Thunderhorn", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="cenarion_hold_alliance", name="Cenarion Hold", nameCN="塞纳里奥要塞", kind="flight", zone="Silithus", zoneCN="希利苏斯", continent="kalimdor", faction="alliance", x=50.6, y=34.4, coordSource="wowforever-be", flightMaster="Cloud Skydancer", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="cenarion_hold_horde", name="Cenarion Hold", nameCN="塞纳里奥要塞", kind="flight", zone="Silithus", zoneCN="希利苏斯", continent="kalimdor", faction="horde", x=48.8, y=36.6, coordSource="wowforever-be", flightMaster="Runk Windtamer", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="crossroads", name="Crossroads", nameCN="十字路口", kind="flight", zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor", faction="horde", x=51.4, y=30.2, coordSource="wowforever-be", flightMaster="Devrak", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="everlook_alliance", name="Everlook", nameCN="永望镇", kind="flight", zone="Winterspring", zoneCN="冬泉谷", continent="kalimdor", faction="alliance", x=62.2, y=36.6, coordSource="wowforever-be", flightMaster="Maethrya", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="everlook_horde", name="Everlook", nameCN="永望镇", kind="flight", zone="Winterspring", zoneCN="冬泉谷", continent="kalimdor", faction="horde", x=60.4, y=36.4, coordSource="wowforever-be", flightMaster="Yugrek", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="feathermoon", name="Feathermoon", nameCN="羽月要塞", kind="flight", zone="Feralas", zoneCN="菲拉斯", continent="kalimdor", faction="alliance", x=30.2, y=43.2, coordSource="wowforever-be", flightMaster="Fyldren Moonfeather", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="freewind_post", name="Freewind Post", nameCN="乱风岗", kind="flight", zone="Thousand Needles", zoneCN="千针石林", continent="kalimdor", faction="horde", x=45.0, y=49.2, coordSource="wowforever-be", flightMaster="Nyse", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="gadgetzan_alliance", name="Gadgetzan", nameCN="加基森", kind="flight", zone="Tanaris", zoneCN="塔纳利斯", continent="kalimdor", faction="alliance", x=51.0, y=29.2, coordSource="wowforever-be", flightMaster="Bera Stonehammer", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="gadgetzan_horde", name="Gadgetzan", nameCN="加基森", kind="flight", zone="Tanaris", zoneCN="塔纳利斯", continent="kalimdor", faction="horde", x=51.6, y=25.4, coordSource="wowforever-be", flightMaster="Bulkrek Ragefist", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="marshals_refuge", name="Marshal's Refuge", nameCN="马绍尔营地", kind="flight", zone="Un'Goro Crater", zoneCN="安戈洛环形山", continent="kalimdor", faction="neutral", x=45.2, y=5.8, coordSource="wowforever-be", flightMaster="Gryfe", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="双方共用同一飞行管理员。"))
add(N(id="moonglade_alliance", name="Moonglade", nameCN="月光林地", kind="flight", zone="Moonglade", zoneCN="月光林地", continent="kalimdor", faction="alliance", x=48.0, y=67.2, coordSource="wowforever-be", flightMaster="Sindrayl", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="通往费伍德与冬泉谷（联盟还通黑海岸）。与只限德鲁伊的 Nighthaven 不是同一点。"))
add(N(id="moonglade_horde", name="Moonglade", nameCN="月光林地", kind="flight", zone="Moonglade", zoneCN="月光林地", continent="kalimdor", faction="horde", x=32.2, y=66.4, coordSource="wowforever-be", flightMaster="Faustron", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client"))
add(N(id="nighthaven_alliance", name="Nighthaven", nameCN="永夜港", kind="flight", zone="Moonglade", zoneCN="月光林地", continent="kalimdor", faction="alliance", x=None, y=None, coordSource=None, flightMaster="Druids only", discoverable=True, routable=True, requiresClass="DRUID", guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="wowforever.be 写明只限德鲁伊，坐标尚缺；仅通鲁瑟兰村。"))
add(N(id="nighthaven_horde", name="Nighthaven", nameCN="永夜港", kind="flight", zone="Moonglade", zoneCN="月光林地", continent="kalimdor", faction="horde", x=None, y=None, coordSource=None, flightMaster="Druids only", discoverable=True, routable=True, requiresClass="DRUID", guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="只限德鲁伊，坐标尚缺；仅通雷霆崖。"))
add(N(id="nijels_point", name="Nijel's Point", nameCN="尼耶尔前哨站", kind="flight", zone="Desolace", zoneCN="凄凉之地", continent="kalimdor", faction="alliance", x=64.6, y=10.4, coordSource="wowforever-be", flightMaster="Baritanas Skyriver", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="orgrimmar", name="Orgrimmar", nameCN="奥格瑞玛", kind="flight", zone="Orgrimmar", zoneCN="奥格瑞玛", continent="kalimdor", faction="horde", x=45.2, y=63.8, coordSource="wowforever-be", flightMaster="Doras", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=True, confidence="client"))
add(N(id="ratchet", name="Ratchet", nameCN="棘齿城", kind="flight", zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor", faction="neutral", x=63.0, y=37.2, coordSource="wowforever-be", flightMaster="Bragok", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="中立飞点，联盟与部落连边不同。"))
add(N(id="ruttheran_village", name="Rut'theran Village", nameCN="鲁瑟兰村", kind="flight", zone="Teldrassil", zoneCN="泰达希尔", continent="kalimdor", faction="alliance", x=58.4, y=94.0, coordSource="wowforever-be", flightMaster="Vesprystus", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="shadowprey_village", name="Shadowprey Village", nameCN="葬影村", kind="flight", zone="Desolace", zoneCN="凄凉之地", continent="kalimdor", faction="horde", x=21.6, y=74.0, coordSource="wowforever-be", flightMaster="Thalon", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="splintertree_post", name="Splintertree Post", nameCN="碎木岗哨", kind="flight", zone="Ashenvale", zoneCN="灰谷", continent="kalimdor", faction="horde", x=73.2, y=61.6, coordSource="wowforever-be", flightMaster="Vhulgra", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="stonetalon_peak", name="Stonetalon Peak", nameCN="石爪峰", kind="flight", zone="Stonetalon Mountains", zoneCN="石爪山", continent="kalimdor", faction="alliance", x=36.4, y=7.2, coordSource="wowforever-be", flightMaster="Teloren", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="summit_of_eternity", name="Summit of Eternity", nameCN="永恒之巅", kind="flight", zone="Mount Hyjal", zoneCN="海加尔山", continent="kalimdor", faction="neutral", x=68.6, y=44.0, coordSource="wowforever-be", flightMaster="Fayran Elthas", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="新飞点，双方可用。中文名「永恒之巅」来自客户端飞点列表（「永恒之巅，海加尔山」）。仅通 Tainted Foothills。"))
add(N(id="sun_rock_retreat", name="Sun Rock Retreat", nameCN="烈日石居", kind="flight", zone="Stonetalon Mountains", zoneCN="石爪山", continent="kalimdor", faction="horde", x=45.2, y=59.8, coordSource="wowforever-be", flightMaster="Tharm", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="tainted_foothills", name="Tainted Foothills", nameCN="污染山麓", kind="flight", zone="Mount Hyjal", zoneCN="海加尔山", continent="kalimdor", faction="neutral", x=55.0, y=82.8, coordSource="wowforever-be", coordAlt={"x": 55.1, "y": 82.5, "source": "bytetavern"}, flightMaster="Bluebell", discoverable=True, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="新飞点，双方可用。中文名「污染山麓」来自客户端飞点列表（「污染山麓，海加尔山」）。通永望镇与 Summit of Eternity。"))
add(N(id="talonbranch_glade", name="Talonbranch Glade", nameCN="刺枝林地", kind="flight", zone="Felwood", zoneCN="费伍德森林", continent="kalimdor", faction="alliance", x=62.4, y=24.2, coordSource="wowforever-be", flightMaster="Mishellena", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="talrendis_point", name="Talrendis Point", nameCN="塔伦迪斯营地", kind="flight", zone="Azshara", zoneCN="艾萨拉", continent="kalimdor", faction="alliance", x=11.8, y=77.4, coordSource="wowforever-be", flightMaster="Jarrodenus", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="thalanaar", name="Thalanaar", nameCN="萨兰纳尔", kind="flight", zone="Feralas", zoneCN="菲拉斯", continent="kalimdor", faction="alliance", x=89.4, y=45.8, coordSource="wowforever-be", flightMaster="Thyssiana", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="theramore", name="Theramore", nameCN="塞拉摩", kind="flight", zone="Dustwallow Marsh", zoneCN="尘泥沼泽", continent="kalimdor", faction="alliance", x=67.4, y=51.2, coordSource="wowforever-be", flightMaster="Baldruc", discoverable=True, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client"))
add(N(id="thunder_bluff", name="Thunder Bluff", nameCN="雷霆崖", kind="flight", zone="Thunder Bluff", zoneCN="雷霆崖", continent="kalimdor", faction="horde", x=46.8, y=50.0, coordSource="wowforever-be", flightMaster="Tal", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=True, confidence="client"))
add(N(id="valormok", name="Valormok", nameCN="瓦罗莫克", kind="flight", zone="Azshara", zoneCN="艾萨拉", continent="kalimdor", faction="horde", x=22.0, y=49.6, coordSource="wowforever-be", flightMaster="Kroum", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))
add(N(id="zoramgar_outpost", name="Zoram'gar Outpost", nameCN="佐拉姆加前哨站", kind="flight", zone="Ashenvale", zoneCN="灰谷", continent="kalimdor", faction="horde", x=12.2, y=33.8, coordSource="wowforever-be", flightMaster="Andruk", discoverable=True, routable=True, guarded=True, hardAvoidFor="alliance", capital=False, confidence="client"))

# ----- Docks, tram, portal (not flight masters) -----
add(N(id="stormwind_harbor", name="Stormwind Harbor", nameCN="暴风城港口", kind="dock", zone="Stormwind City", zoneCN="暴风城", continent="eastern_kingdoms", faction="alliance", x=21.8, y=56.8, coordSource="bytetavern", flightMaster=None, discoverable=False, routable=True, guarded=True, hardAvoidFor="horde", capital=True, confidence="client", notes="ByteTavern：客户端路径数据中，新船从城市地图西侧港口出发。官方宣布有暴风城港口至奥伯丁航线。"))
add(N(id="southshore_dock", name="Southshore Dock", nameCN="南海镇码头", kind="dock", zone="Hillsbrad Foothills", zoneCN="希尔斯布莱德丘陵", continent="eastern_kingdoms", faction="alliance", x=50.7, y=70.5, coordSource="bytetavern", flightMaster=None, discoverable=False, routable=True, guarded=True, hardAvoidFor="horde", capital=False, confidence="client", notes="镇南海岸，与南海镇飞点不是同一位置。"))
add(N(id="steamwheedle_port", name="Steamwheedle Port", nameCN="热砂港", kind="dock", zone="Tanaris", zoneCN="塔纳利斯", continent="kalimdor", faction="neutral", x=68.6, y=23.0, coordSource="wowhead-riverglades", flightMaster=None, discoverable=False, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="Wowhead 与 ByteTavern 均为 68.6, 23.0。加基森以东。"))
add(N(id="powderfuse_port", name="Powderfuse Port", nameCN="爆破引线港", kind="dock", zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms", faction="neutral", x=80.6, y=54.6, coordSource="wowhead-riverglades", flightMaster=None, discoverable=False, routable=True, guarded=False, hardAvoidFor=None, capital=False, confidence="client", notes="官方宣布的蒸汽港航线终点。中文名「爆破引线港」来自社区整理的客户端名称。客户端有飞点行但无航线，见 unroutedNodes。"))
add(N(id="darnassus", name="Darnassus", nameCN="达纳苏斯", kind="portal", zone="Darnassus", zoneCN="达纳苏斯", continent="kalimdor", faction="alliance", x=None, y=None, coordSource=None, discoverable=False, routable=True, guarded=True, hardAvoidFor="horde", capital=True, confidence="client", notes="达纳苏斯无飞行管理员；由鲁瑟兰村传送门进城。传送门坐标待游戏内补。"))
add(N(id="forgotten_coast", name="Forgotten Coast", nameCN="遗忘海岸", kind="dock", zone="Feralas", zoneCN="菲拉斯", continent="kalimdor", faction="alliance", x=None, y=None, coordSource=None, discoverable=False, routable=True, guarded=False, hardAvoidFor="horde", capital=False, confidence="client", notes="羽月要塞对岸渡船，码头坐标待补。"))

# ----- Flight edges from wowforever.be "Flies to" (undirected unless noted) -----
ADJ = {
    "aerie_peak": ["chillwind_camp", "ironforge", "lights_hope_alliance", "refuge_pointe", "southshore"],
    "booty_bay_alliance": ["darkshire", "sentinel_hill", "stormwind"],
    "chillwind_camp": ["aerie_peak", "ironforge", "lights_hope_alliance", "southshore"],
    "darkshire": ["booty_bay_alliance", "lakeshire", "nethergarde_keep", "sentinel_hill", "stormwind"],
    "farholde_keep": ["lakeshire", "morgans_vigil", "thelsamar"],
    "ironforge": ["aerie_peak", "chillwind_camp", "lights_hope_alliance", "menethil_harbor", "refuge_pointe", "southshore", "stormwind", "thelsamar", "thorium_point_alliance"],
    "lakeshire": ["darkshire", "farholde_keep", "morgans_vigil", "sentinel_hill", "stormwind"],
    "lights_hope_alliance": ["aerie_peak", "chillwind_camp", "ironforge"],
    "menethil_harbor": ["ironforge", "refuge_pointe", "southshore", "thelsamar"],
    "morgans_vigil": ["farholde_keep", "lakeshire", "nethergarde_keep", "stormwind", "thorium_point_alliance"],
    "nethergarde_keep": ["darkshire", "morgans_vigil", "stormwind"],
    "refuge_pointe": ["aerie_peak", "ironforge", "menethil_harbor", "southshore", "thelsamar"],
    "sentinel_hill": ["booty_bay_alliance", "darkshire", "lakeshire", "stormwind"],
    "southshore": ["aerie_peak", "chillwind_camp", "ironforge", "menethil_harbor", "refuge_pointe"],
    "stormwind": ["booty_bay_alliance", "darkshire", "ironforge", "lakeshire", "morgans_vigil", "nethergarde_keep", "sentinel_hill"],
    "thelsamar": ["farholde_keep", "ironforge", "menethil_harbor", "refuge_pointe"],
    "thorium_point_alliance": ["ironforge", "morgans_vigil"],
    "booty_bay_horde": ["gromgol", "kargath", "stonard"],
    "flame_crest": ["kargath", "rogmar", "stonard", "thorium_point_horde"],
    "gromgol": ["booty_bay_horde", "kargath", "stonard"],
    "hammerfall": ["kargath", "revantusk_village", "rogmar", "tarren_mill", "undercity"],
    "kargath": ["booty_bay_horde", "flame_crest", "gromgol", "hammerfall", "rogmar", "stonard", "thorium_point_horde", "undercity"],
    "lights_hope_horde": ["revantusk_village", "undercity"],
    "revantusk_village": ["hammerfall", "lights_hope_horde", "tarren_mill", "undercity"],
    "rogmar": ["flame_crest", "hammerfall", "kargath", "stonard"],
    "stonard": ["booty_bay_horde", "flame_crest", "gromgol", "kargath", "rogmar"],
    "tarren_mill": ["hammerfall", "revantusk_village", "the_sepulcher", "undercity"],
    "the_sepulcher": ["tarren_mill", "undercity"],
    "thorium_point_horde": ["flame_crest", "kargath"],
    "undercity": ["hammerfall", "kargath", "lights_hope_horde", "revantusk_village", "tarren_mill", "the_sepulcher"],
    "astranaar": ["auberdine", "stonetalon_peak", "talrendis_point"],
    "auberdine": ["astranaar", "feathermoon", "moonglade_alliance", "nijels_point", "ruttheran_village", "stonetalon_peak", "talonbranch_glade", "talrendis_point", "theramore"],
    "cenarion_hold_alliance": ["feathermoon", "gadgetzan_alliance", "marshals_refuge"],
    "everlook_alliance": ["moonglade_alliance", "tainted_foothills", "talonbranch_glade", "talrendis_point"],
    "feathermoon": ["auberdine", "cenarion_hold_alliance", "nijels_point", "thalanaar"],
    "gadgetzan_alliance": ["cenarion_hold_alliance", "marshals_refuge", "thalanaar", "theramore"],
    "marshals_refuge": ["cenarion_hold_alliance", "cenarion_hold_horde", "gadgetzan_alliance", "gadgetzan_horde"],
    "moonglade_alliance": ["auberdine", "everlook_alliance", "talonbranch_glade"],
    "nijels_point": ["auberdine", "feathermoon", "stonetalon_peak", "theramore"],
    "ratchet": ["talrendis_point", "theramore", "crossroads"],
    "ruttheran_village": ["auberdine", "nighthaven_alliance"],
    "stonetalon_peak": ["astranaar", "auberdine", "nijels_point"],
    "summit_of_eternity": ["tainted_foothills"],
    "tainted_foothills": ["everlook_alliance", "everlook_horde", "summit_of_eternity"],
    "talonbranch_glade": ["auberdine", "everlook_alliance", "moonglade_alliance", "talrendis_point"],
    "talrendis_point": ["astranaar", "auberdine", "everlook_alliance", "ratchet", "talonbranch_glade", "theramore"],
    "thalanaar": ["feathermoon", "gadgetzan_alliance", "theramore"],
    "theramore": ["auberdine", "gadgetzan_alliance", "nijels_point", "ratchet", "talrendis_point", "thalanaar"],
    "bloodvenom_post": ["crossroads", "everlook_horde", "moonglade_horde", "orgrimmar", "valormok"],
    "brackenwall_village": ["crossroads", "gadgetzan_horde", "orgrimmar", "thunder_bluff"],
    "camp_mojache": ["cenarion_hold_horde", "crossroads", "freewind_post", "gadgetzan_horde", "shadowprey_village", "thunder_bluff"],
    "camp_taurajo": ["crossroads", "freewind_post", "thunder_bluff"],
    "cenarion_hold_horde": ["camp_mojache", "gadgetzan_horde", "marshals_refuge"],
    "crossroads": ["bloodvenom_post", "brackenwall_village", "camp_mojache", "camp_taurajo", "freewind_post", "gadgetzan_horde", "orgrimmar", "ratchet", "splintertree_post", "sun_rock_retreat", "thunder_bluff", "valormok", "zoramgar_outpost"],
    "everlook_horde": ["bloodvenom_post", "moonglade_horde", "orgrimmar", "tainted_foothills", "valormok"],
    "freewind_post": ["camp_mojache", "camp_taurajo", "crossroads", "gadgetzan_horde", "thunder_bluff"],
    "gadgetzan_horde": ["brackenwall_village", "camp_mojache", "cenarion_hold_horde", "crossroads", "freewind_post", "marshals_refuge", "orgrimmar", "thunder_bluff"],
    "moonglade_horde": ["bloodvenom_post", "everlook_horde"],
    "nighthaven_alliance": ["ruttheran_village"],
    "nighthaven_horde": ["thunder_bluff"],
    "orgrimmar": ["bloodvenom_post", "brackenwall_village", "crossroads", "everlook_horde", "gadgetzan_horde", "splintertree_post", "thunder_bluff", "valormok"],
    "shadowprey_village": ["camp_mojache", "sun_rock_retreat", "thunder_bluff"],
    "splintertree_post": ["crossroads", "orgrimmar", "valormok", "zoramgar_outpost"],
    "sun_rock_retreat": ["crossroads", "shadowprey_village", "thunder_bluff"],
    "thunder_bluff": ["brackenwall_village", "camp_mojache", "camp_taurajo", "crossroads", "freewind_post", "gadgetzan_horde", "nighthaven_horde", "orgrimmar", "shadowprey_village", "sun_rock_retreat", "valormok"],
    "valormok": ["bloodvenom_post", "crossroads", "everlook_horde", "orgrimmar", "splintertree_post", "thunder_bluff"],
    "zoramgar_outpost": ["crossroads", "splintertree_post"],
}

NEW_FLIGHT = {
    frozenset(["farholde_keep", "lakeshire"]): ("alliance", 630, None),
    frozenset(["farholde_keep", "morgans_vigil"]): ("alliance", 630, None),
    frozenset(["farholde_keep", "thelsamar"]): ("alliance", 630, None),
    frozenset(["rogmar", "stonard"]): ("horde", 630, None),
    frozenset(["rogmar", "kargath"]): ("horde", 630, None),
    frozenset(["rogmar", "flame_crest"]): ("horde", 630, None),
    frozenset(["rogmar", "hammerfall"]): ("horde", 830, None),
    frozenset(["tainted_foothills", "summit_of_eternity"]): ("neutral", 510, None),
    # 3s 30c Everlook -> Tainted Foothills; 10s 20c back. Apply to both faction Everlook nodes.
    frozenset(["everlook_alliance", "tainted_foothills"]): ("alliance", 330, 1020),
    frozenset(["everlook_horde", "tainted_foothills"]): ("horde", 330, 1020),
}

id_to_node = {n["id"]: n for n in nodes}

def edge_faction(a, b):
    fa, fb = id_to_node[a]["faction"], id_to_node[b]["faction"]
    if fa == fb:
        return fa
    if fa == "neutral":
        return fb
    if fb == "neutral":
        return fa
    return "mixed"

flight_edges = []
seen = set()
for a, dests in ADJ.items():
    for b in dests:
        key = tuple(sorted([a, b]))
        if key in seen:
            continue
        seen.add(key)
        fs = frozenset(key)
        extra = NEW_FLIGHT.get(fs)
        conf_class = None
        if "nighthaven" in a or "nighthaven" in b:
            conf_class = "DRUID"
        e = E(
            id=f"flight:{key[0]}__{key[1]}",
            **{"from": key[0], "to": key[1]},
            mode="flight",
            faction=edge_faction(a, b) if not extra else extra[0],
            oneWay=False,
            requiresDiscovered=True,
            requiresClass=conf_class,
            confidence="client",
            newInForever=extra is not None,
        )
        if extra:
            e["goldCostCopper"] = extra[1]
            if extra[2] is not None:
                e["goldCostCopperReverse"] = extra[2]
                e["notes"] = "费用来自 wowforeverguides.com 所引 Wago TaxiPath 1.60.1.70862。Everlook→Tainted Foothills 为 330 铜，反向 1020 铜。goldCostCopper 是 from=everlook 方向。"
            else:
                e["notes"] = "费用来自 wowforeverguides.com 所引 Wago TaxiPath 1.60.1.70862，双向同价。实际付款可能因传承专长而不同。"
        if conf_class:
            e["notes"] = "wowforever.be：Nighthaven 只限德鲁伊。"
        flight_edges.append(e)

# Verify adjacency is symmetric
missing = []
for a, dests in ADJ.items():
    for b in dests:
        if a not in ADJ.get(b, []):
            missing.append((a, b))

transit = []

def T(**kw):
    transit.append(E(**kw))

T(id="boat:stormwind_harbor__auberdine", **{"from": "stormwind_harbor", "to": "auberdine"}, mode="boat", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="official", newInForever=True, notes="暴雪 Found Photos：Stormwind Harbor to Auberdine。SenseOS 任务记录称从港口最南侧码头出发，并有返程。码头坐标为社区客户端路径数据。")
T(id="boat:auberdine__menethil_harbor", **{"from": "auberdine", "to": "menethil_harbor"}, mode="boat", faction="alliance", oneWay=True, requiresDiscovered=False, stayAboardHint=True, confidence="provisional", newInForever=True, notes="暴雪宣布米奈希尔、南海镇与奥伯丁为一条航线（official 存在性）。单向循环奥伯丁→米奈希尔→南海镇→奥伯丁来自 Method / ConquestCapped / 玩家乘坐报告（Forever Atlas 汇总），不是暴雪原文。ByteTavern 写明米奈希尔北码头为这条奥伯丁船。不收录单独的米奈希尔↔奥伯丁直航。")
T(id="boat:menethil_harbor__southshore_dock", **{"from": "menethil_harbor", "to": "southshore_dock"}, mode="boat", faction="alliance", oneWay=True, requiresDiscovered=False, stayAboardHint=True, confidence="provisional", newInForever=True, notes="同上循环的第二段。目的地用南海镇码头，不是飞点。")
T(id="boat:southshore_dock__auberdine", **{"from": "southshore_dock", "to": "auberdine"}, mode="boat", faction="alliance", oneWay=True, requiresDiscovered=False, stayAboardHint=True, confidence="provisional", newInForever=True, notes="同上循环的第三段。从南海镇回米奈希尔须在奥伯丁留在船上，或改用飞点。")
T(id="boat:steamwheedle_port__powderfuse_port", **{"from": "steamwheedle_port", "to": "powderfuse_port"}, mode="boat", faction="neutral", oneWay=False, requiresDiscovered=False, confidence="official", newInForever=True, notes="暴雪 Found Photos：Tanaris / Steamwheedle 至 Powderfuse Port，进入河林的海路。双方可用。")
T(id="boat:menethil_harbor__theramore", **{"from": "menethil_harbor", "to": "theramore"}, mode="boat", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="多份上线后指南仍列出。ByteTavern：塞拉摩船从米奈希尔南码头出发。")
T(id="boat:auberdine__ruttheran_village", **{"from": "auberdine", "to": "ruttheran_village"}, mode="boat", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="经典航线，上线后指南仍列出。若两边飞点已发现，也可飞。")
T(id="boat:booty_bay__ratchet", **{"from": "booty_bay_alliance", "to": "ratchet"}, mode="boat", faction="neutral", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="中立船。藏宝海湾停靠用城镇码头，联盟/部落飞点都靠近港口；图中 from 用 booty_bay_alliance 仅作地点，双方可乘。")
T(id="boat:feathermoon__forgotten_coast", **{"from": "feathermoon", "to": "forgotten_coast"}, mode="boat", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="菲拉斯短途渡船。遗忘海岸码头坐标待补。")
T(id="zeppelin:orgrimmar__undercity", **{"from": "orgrimmar", "to": "undercity"}, mode="zeppelin", faction="horde", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="经典飞艇。塔在奥格瑞玛正门外星区和幽暗城以北的提瑞斯法林地。塔坐标待补。Forever 没有雷霆崖飞艇。")
T(id="zeppelin:orgrimmar__gromgol", **{"from": "orgrimmar", "to": "gromgol"}, mode="zeppelin", faction="horde", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False)
T(id="zeppelin:undercity__gromgol", **{"from": "undercity", "to": "gromgol"}, mode="zeppelin", faction="horde", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False)
T(id="tram:stormwind__ironforge", **{"from": "stormwind", "to": "ironforge"}, mode="tram", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="矿道地铁。车站精确坐标待补。")
T(id="portal:ruttheran_village__darnassus", **{"from": "ruttheran_village", "to": "darnassus"}, mode="portal", faction="alliance", oneWay=False, requiresDiscovered=False, confidence="client", newInForever=False, notes="达纳苏斯无飞点，须经鲁瑟兰村传送门。")

land_notes = [
    OrderedDict([
        ("id", "land:powderfuse_port__farholde_keep"),
        ("from", "powderfuse_port"),
        ("to", "farholde_keep"),
        ("mode", "ride"),
        ("faction", "alliance"),
        ("mesh", False),
        ("confidence", "client"),
        ("notes", "Powderfuse Port 无可用飞点航线。联盟上岸后骑行前往 Farholde Keep。无地形路网，只作换乘提示。"),
    ]),
    OrderedDict([
        ("id", "land:powderfuse_port__rogmar"),
        ("from", "powderfuse_port"),
        ("to", "rogmar"),
        ("mode", "ride"),
        ("faction", "horde"),
        ("mesh", False),
        ("confidence", "client"),
        ("notes", "部落上岸后骑行前往 Rog'mar。无地形路网，只作换乘提示。"),
    ]),
    OrderedDict([
        ("id", "land:desolace__shendralas"),
        ("from", "desolace_valley_of_bones"),
        ("to", "shendralas"),
        ("mode", "walk"),
        ("faction", "neutral"),
        ("mesh", False),
        ("confidence", "official"),
        ("notes", "暴雪：经凄凉之地以南的白骨之谷，从莫高雷与凄凉之地之间进入辛德拉。无飞点，坐标待补。"),
    ]),
    OrderedDict([
        ("id", "land:everlook__tainted_foothills"),
        ("from", "everlook_alliance"),
        ("to", "tainted_foothills"),
        ("mode", "ride"),
        ("faction", "neutral"),
        ("mesh", False),
        ("confidence", "client"),
        ("notes", "未开通海加尔飞点前，可从永望镇经暗语峡谷骑行至 Tainted Foothills 再开飞点。之后可直飞。无路网。"),
    ]),
]

unrouted = [
    OrderedDict([
        ("id", "powderfuse_port_flight"),
        ("name", "Powderfuse Port"),
        ("kind", "flight"),
        ("zone", "Riverglades"),
        ("zoneCN", "河林"),
        ("x", 76.8),
        ("y", 53.0),
        ("coordSource", "bytetavern"),
        ("routable", False),
        ("confidence", "client"),
        ("notes", "客户端有飞点行（ByteTavern：甚至有狮鹫/风骑管理员），实装后无航线。beta 中曾有至 Farholde Keep 的联盟航线，上线客户端已去掉。不要当作可飞边。码头是 80.6, 54.6。"),
    ]),
    OrderedDict([
        ("id", "tidegear_coast"),
        ("name", "Tidegear Coast"),
        ("kind", "flight"),
        ("zone", "Dun Morogh"),
        ("zoneCN", "丹莫罗"),
        ("x", None),
        ("y", None),
        ("routable", False),
        ("confidence", "client"),
        ("notes", "wowforever.be / ByteTavern：客户端有未用飞点，无航线、无阵营标记。用途不明，不纳入第一阶段图。"),
    ]),
]

deferred = [
    OrderedDict([
        ("id", "skyship:valanaar__dalaran"),
        ("mode", "skyship"),
        ("phase", 2),
        ("confidence", "provisional"),
        ("notes", "天裔离开泽风岛的联盟飞艇，主要来自 beta 任务与社区路径数据。返程、其他种族能否搭乘、是否双方可用，来源互有出入（SenseOS / wowforever.be / ByteTavern）。第一阶段图不收录。ByteTavern 给出达拉然北侧码头 Alterac 12.8, 51.2，待复核后再用。"),
    ]),
    OrderedDict([
        ("id", "skyship:valanaar__skywatcher_plateau"),
        ("mode", "skyship"),
        ("phase", 2),
        ("confidence", "provisional"),
        ("notes", "部落天裔飞艇至莫高雷 Skywatcher Plateau。ByteTavern：Mulgore 34.3, 26.1。第一阶段不收录。"),
    ]),
    OrderedDict([
        ("id", "hearth_and_class_teleports"),
        ("phase", 2),
        ("confidence", "client"),
        ("notes", "法师传送/传送门（含社区能力数据中的 50 级传送：达拉然）、德鲁伊传送：月光林地等，第一阶段不算进本交通图。炉石已改由 bind-locations 表在规划器中按需比较，不再留到第二阶段。"),
    ]),
]

open_questions = [
    "wowforever.be 的东部王国联盟飞点明细为 17 个，概览写 18 个，相差 1 个未在表中出现，不以猜测补上。SenseOS 在 70790 还列出了东瘟疫哨塔与奥特兰克战场飞点，并写明基本不能用来跨大陆，本包未收录。",
    "湖畔镇、圣光之愿礼拜堂、暴风城飞点坐标在 wowforever.be 与 ByteTavern 之间不一致；后两者因地图重绘，本包优先 ByteTavern，但仍须 C_TaxiMap 复核。",
    "未收录米奈希尔↔奥伯丁直航。wowforever.be 船表仍单独列出该边，与 Forever Atlas / Method 的单向循环说法冲突。按更具体的乘坐报告处理，待游戏内确认。",
    "没有旅行秒数，也没有完整金币表。新循环船的方向为 provisional。",
    "C_TaxiMap 节点数字 ID、规则集返回值、新区域 uiMapId，须由插件开发在游戏内确认后回填。",
    "敌对有守卫岗哨目前按阵营城镇/飞点标记 guarded，没有守卫半径几何。",
]

avoid_rules = OrderedDict([
    ("hard", ["enemy_capital", "enemy_flight_point", "enemy_guarded_outpost"]),
    ("soft", ["pvp_zone_when_pvp_ruleset_or_avoidHostilePlayers"]),
    ("midRouteDanger", "warn_only_no_reroute"),
    ("midRouteDangerNotes", "规划时硬删除或不可走敌对主城、敌对飞点、有守卫的敌对岗哨；若目的地就在其中，仍可规划并加警告。途中新遇到的危险区只在路段上标记提醒，不擅自改线；改线须玩家点重新规划。普通规则集默认不加争夺区软惩罚，除非玩家打开「躲开敌对玩家」。不把飞行坐骑算进时间估算。"),
])

pack = OrderedDict([
    ("meta", META),
    ("confidence", CONFIDENCE),
    ("avoidRules", avoid_rules),
    ("nodes", nodes),
    ("flightEdges", flight_edges),
    ("transitEdges", transit),
    ("landNotes", land_notes),
    ("unroutedNodes", unrouted),
    ("deferred", deferred),
    ("openQuestions", open_questions),
    ("sources", SOURCES),
])

out = "/workspace/wayorder/data/transport-v0.1.json"
with open(out, "w", encoding="utf-8") as f:
    json.dump(pack, f, ensure_ascii=False, indent=2)
    f.write("\n")

print("nodes", len(nodes))
print("flightEdges", len(flight_edges))
print("transitEdges", len(transit))
print("asymmetry", missing)
print("written", out)
