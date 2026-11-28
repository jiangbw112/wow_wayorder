#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build Wayorder bind-location table v0.1 and the in-addon Lua copy.

Source of truth is this file / the written JSON. Do not hand-edit
RouteData/BindLocations.lua without updating the source and regenerating.
Coordinates are zone-local /way 0-100; the addon converts them to C_Map 0-1.
uiMapId is left empty unless verified in Forever; the planner resolves it
from live/test C_Map name bindings. No Questie database is copied.
"""
import json
import os
from collections import OrderedDict, defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JSON_OUT = os.path.join(ROOT, "data", "bind-locations-v0.1.json")
LUA_OUT = os.path.join(ROOT, "RouteData", "BindLocations.lua")

META = OrderedDict([
    ("addon", "Wayorder"),
    ("dataId", "bind-locations"),
    ("dataVersion", "0.1.0"),
    ("updatedAt", "2026-11-28"),
    ("timezone", "Asia/Shanghai"),
    ("coordUnit", "zonePercent"),
    ("coordNotes", "源坐标为区域地图 0–100 的 /way，不是大陆世界坐标。规划器在使用时除以 100，转为 C_Map 0–1。mapId（uiMapId）本表一律留空：Forever 实机值尚未由插件回填，不编造。运行时用 C_Map.GetMapInfo 名称、请求中已出现的地图，或测试绑定 SetTestZoneMaps，把 zone / zoneCN 解析成 mapId；解析不到则不使用该绑定点，也不编造坐标。"),
    ("bindNameNotes", "官方 GetBindLocation() 返回本地化子区域名（例如 Goldshire / 闪金镇），不一定是旅店招牌。names 含子区域名、旅店全名与常见别名。匹配时去掉首尾空白、合并连续空白、统一引号，拉丁字母大小写不敏感；可用 leading The 的等效形式。不用过短或会跨条目撞车的别名（例如单独的 Inn、贸易区）。"),
    ("hearthCastSeconds", 10),
    ("hearthCastNotes", "经典炉石公开的施法时间约为 10 秒，只作为规划器内部代价假设，用来和步行/船运/飞点比较。不把加载屏时间当成官方数据写入路段 estSeconds 或 totalEstSeconds；炉石路段的 estSeconds 应为 nil，并标为 untimed。"),
    ("coverageNotes", "覆盖经典常见旅店/绑定点，以及能找到可核对坐标与名字的 Forever 新区旅店（河林三处、海加尔山诺达希尔、辛德拉、泽风岛瓦拉纳尔、达拉然在奥特兰克地图上的两处旅店）。暴风城与赤脊山在 Forever 中地图重绘，这两处使用 Forever 社区坐标，不用经典旧坐标。"),
])

SOURCES = [
    {"id": "api-getbindlocation", "title": "GetBindLocation API (Warcraft Wiki)", "url": "https://warcraft.wiki.gg/wiki/API_GetBindLocation", "usedFor": "确认接口在 Forever 1.60.1 可用，且返回本地化子区域名而非旅店招牌"},
    {"id": "wowpedia-innkeepers", "title": "Innkeeper list (Warcraft Wiki)", "url": "https://warcraft.wiki.gg/wiki/Innkeeper", "usedFor": "经典旅店/子区域英文名与旅店招牌"},
    {"id": "wiki-innkeeper-farley", "title": "Innkeeper Farley", "url": "https://warcraft.wiki.gg/wiki/Innkeeper_Farley", "usedFor": "闪金镇狮王之傲旅店 /way 43.8, 65.8（或 65.9）"},
    {"id": "outof-games-forever-inns", "title": "WoW Forever Innkeeper Locations (Out of Games)", "url": "https://outof.games/realms/forever/npcs/innkeepers/", "usedFor": "Forever 62 名旅店老板中有坐标的条目，含重绘后的暴风城/赤脊山与新区"},
    {"id": "wowcalc-riverglades", "title": "Riverglades map (wowcalc, build 1.60.1.70790)", "url": "https://wowcalc.net/en/forever/map/eastern-kingdoms/riverglades", "usedFor": "核河林旅店老板坐标：Farholde Keep 64.7, 84.2；Powderfuse Port 78.8, 54.0"},
    {"id": "wiki-zizplink", "title": "Innkeeper Zizplink (Forever)", "url": "https://warcraft.wiki.gg/wiki/Innkeeper_Zizplink", "usedFor": "火药熔港 / Powderfuse Port 旅店 78.8, 54.0"},
    {"id": "wiki-donaal", "title": "Donaal Downbreeze (Forever)", "url": "https://warcraft.wiki.gg/wiki/Donaal_Downbreeze", "usedFor": "泽风岛 Valanaar Calmbreeze Inn 62.2, 72.8"},
    {"id": "blizzard-cn-launch", "title": "《无限》全球上线", "url": "https://wow.blizzard.cn/news/24315820/", "usedFor": "官方中文地名：海加尔山、辛德拉、河林、泽风岛"},
    {"id": "foreverera-riverglades", "title": "河林 zone page (The Forever Era, client names)", "url": "https://theforeverera.com/zh-cn/zones/riverglades/", "usedFor": "客户端中文地名：法霍德要塞、洛格玛、爆破引线港（与项目既有译名一并作为别名）"},
    {"id": "transport-v0.1", "title": "Wayorder transport pack v0.1 zone names", "url": None, "usedFor": "与已有交通包一致的区域中英文名；不用飞点坐标冒充旅店坐标"},
]

UNRESOLVED = [
    {
        "id": "hyjal-caitir-flinthew",
        "name": "Caitir Flinthew",
        "zone": "Mount Hyjal",
        "coordsIfKnown": [15.7, 50.5],
        "reason": "社区给出联盟旅店老板坐标，但未核实 GetBindLocation 子区域名，不收录，以免错匹配到诺达希尔。",
    },
    {
        "id": "hyjal-ortak-lomgok",
        "name": "Ortak Lomgok",
        "zone": "Mount Hyjal",
        "coordsIfKnown": [12.9, 52.9],
        "reason": "社区给出部落旅店老板坐标，但未核实 GetBindLocation 子区域名，不收录。",
    },
    {
        "id": "zephras-coriella-calmbreeze",
        "name": "Coriella Calmbreeze",
        "zone": "Zephras Isle",
        "coordsIfKnown": [43.0, 43.2],
        "reason": "社区给出坐标，但未核实定居点/绑定点名字（与 Valanaar Calmbreeze Inn 不是同一处），不收录。",
    },
    {
        "id": "dalaran-horde-and-underbelly",
        "name": "The Filthy Animal / Cantrips & Crows and other Dalaran inns",
        "zone": "Dalaran / Alterac Mountains",
        "reason": "未在已核对的 Forever 旅店坐标表中找到这些绑定点的 /way，不编造。",
    },
    {
        "id": "moonglade-nighthaven",
        "name": "Nighthaven / Moonglade inns",
        "zone": "Moonglade",
        "reason": "已核对的 Forever 旅店表未给出月光林地旅店坐标，不收录。",
    },
    {
        "id": "outof-games-five-unlocated",
        "name": "(unlisted)",
        "reason": "Out of Games 称另有 5 名 Forever 旅店老板没有坐标，本表不收录无名无坐标条目。",
    },
    {
        "id": "classic-camps-without-forever-inn-row",
        "name": "Brackenwall Village, Refuge Pointe, Marshal's Refuge, and similar camps",
        "reason": "已核对的 Forever 旅店表未列出这些地点的旅店老板与坐标，不收录。",
    },
]


def E(**kw):
    d = OrderedDict()
    for k in (
        "id", "label", "labelCN", "names", "zone", "zoneCN", "continent",
        "faction", "x", "y", "mapId", "coordUnit", "confidence", "innkeeper",
        "sources", "notes",
    ):
        if k in kw and kw[k] is not None:
            d[k] = kw[k]
    d.setdefault("mapId", None)
    d.setdefault("coordUnit", "zonePercent")
    return d


# Coordinates are zone /way 0-100 from the cited sources.
# mapId always None (unverified Forever uiMapId).
entries = [
    E(id="goldshire", label="Goldshire", labelCN="闪金镇",
      names=["Goldshire", "Lion's Pride Inn", "The Lion's Pride Inn", "闪金镇", "狮王之傲旅店"],
      zone="Elwynn Forest", zoneCN="艾尔文森林", continent="eastern_kingdoms",
      faction="alliance", x=43.8, y=65.8, confidence="client",
      innkeeper="Innkeeper Farley",
      sources=["wiki-innkeeper-farley", "outof-games-forever-inns", "wowpedia-innkeepers"],
      notes="Warcraft Wiki 为 43.8, 65.8 / 65.9；Out of Games Forever 为 43.8, 65.8。"),
    E(id="stormwind_gilded_rose", label="The Gilded Rose", labelCN="镶金玫瑰",
      names=["The Gilded Rose", "Gilded Rose", "Stormwind", "Stormwind City", "镶金玫瑰", "暴风城"],
      zone="Stormwind City", zoneCN="暴风城", continent="eastern_kingdoms",
      faction="alliance", x=60.4, y=75.3, confidence="client",
      innkeeper="Innkeeper Allison",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"],
      notes="暴风城地图在 Forever 中重绘，不使用经典旧坐标。坐标来自 Forever 社区旅店表 60.4, 75.3。不用「贸易区」作别名，以免与幽暗城贸易区撞名。"),
    E(id="sentinel_hill", label="Sentinel Hill", labelCN="哨兵岭",
      names=["Sentinel Hill", "哨兵岭"],
      zone="Westfall", zoneCN="西部荒野", continent="eastern_kingdoms",
      faction="alliance", x=52.9, y=53.7, confidence="client",
      innkeeper="Innkeeper Heather",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="lakeshire", label="Lakeshire", labelCN="湖畔镇",
      names=["Lakeshire", "Lakeshire Inn", "The Lakeshire Inn", "湖畔镇", "湖畔镇旅店"],
      zone="Redridge Mountains", zoneCN="赤脊山", continent="eastern_kingdoms",
      faction="alliance", x=21.9, y=44.8, confidence="client",
      innkeeper="Innkeeper Brianna",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"],
      notes="赤脊山地图在 Forever 中重绘，不使用经典旧坐标。坐标来自 Forever 社区旅店表 21.9, 44.8。"),
    E(id="darkshire", label="Darkshire", labelCN="夜色镇",
      names=["Darkshire", "Scarlet Raven Tavern", "The Scarlet Raven Tavern", "夜色镇", "血色乌鸦旅店"],
      zone="Duskwood", zoneCN="暮色森林", continent="eastern_kingdoms",
      faction="alliance", x=73.9, y=44.4, confidence="client",
      innkeeper="Innkeeper Trelayne",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="ironforge", label="Ironforge", labelCN="铁炉堡",
      names=["Ironforge", "Stonefire Tavern", "The Stonefire Tavern", "铁炉堡", "石火旅店"],
      zone="Ironforge", zoneCN="铁炉堡", continent="eastern_kingdoms",
      faction="alliance", x=18.2, y=51.5, confidence="client",
      innkeeper="Innkeeper Firebrew",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="kharanos", label="Kharanos", labelCN="卡拉诺斯",
      names=["Kharanos", "Thunderbrew Distillery", "The Thunderbrew Distillery", "卡拉诺斯", "雷酒酿制厂"],
      zone="Dun Morogh", zoneCN="丹莫罗", continent="eastern_kingdoms",
      faction="alliance", x=47.4, y=52.5, confidence="client",
      innkeeper="Innkeeper Belm",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="thelsamar", label="Thelsamar", labelCN="塞尔萨玛",
      names=["Thelsamar", "Stoutlager Inn", "The Stoutlager Inn", "塞尔萨玛", "烈酒旅店"],
      zone="Loch Modan", zoneCN="洛克莫丹", continent="eastern_kingdoms",
      faction="alliance", x=35.5, y=48.4, confidence="client",
      innkeeper="Innkeeper Hearthstove",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="menethil_harbor", label="Menethil Harbor", labelCN="米奈希尔港",
      names=["Menethil Harbor", "Menethil", "Deepwater Tavern", "The Deepwater Tavern", "米奈希尔港", "米奈希尔", "深水旅店"],
      zone="Wetlands", zoneCN="湿地", continent="eastern_kingdoms",
      faction="alliance", x=10.7, y=61.0, confidence="client",
      innkeeper="Innkeeper Helbrek",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="southshore", label="Southshore", labelCN="南海镇",
      names=["Southshore", "南海镇"],
      zone="Hillsbrad Foothills", zoneCN="希尔斯布莱德丘陵", continent="eastern_kingdoms",
      faction="alliance", x=51.2, y=58.9, confidence="client",
      innkeeper="Innkeeper Anderson",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="tarren_mill", label="Tarren Mill", labelCN="塔伦米尔",
      names=["Tarren Mill", "塔伦米尔"],
      zone="Hillsbrad Foothills", zoneCN="希尔斯布莱德丘陵", continent="eastern_kingdoms",
      faction="horde", x=62.8, y=19.0, confidence="client",
      innkeeper="Innkeeper Shay",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers", "api-getbindlocation"]),
    E(id="brill", label="Brill", labelCN="布瑞尔",
      names=["Brill", "布瑞尔"],
      zone="Tirisfal Glades", zoneCN="提瑞斯法林地", continent="eastern_kingdoms",
      faction="horde", x=61.7, y=52.1, confidence="client",
      innkeeper="Innkeeper Renee",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers", "api-getbindlocation"]),
    E(id="undercity", label="Undercity", labelCN="幽暗城",
      names=["Undercity", "幽暗城"],
      zone="Undercity", zoneCN="幽暗城", continent="eastern_kingdoms",
      faction="horde", x=67.7, y=37.9, confidence="client",
      innkeeper="Innkeeper Norman",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="the_sepulcher", label="The Sepulcher", labelCN="瑟伯切尔",
      names=["The Sepulcher", "Sepulcher", "瑟伯切尔"],
      zone="Silverpine Forest", zoneCN="银松森林", continent="eastern_kingdoms",
      faction="horde", x=43.2, y=41.3, confidence="client",
      innkeeper="Innkeeper Bates",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="hammerfall", label="Hammerfall", labelCN="落锤镇",
      names=["Hammerfall", "落锤镇"],
      zone="Arathi Highlands", zoneCN="阿拉希高地", continent="eastern_kingdoms",
      faction="horde", x=73.8, y=32.5, confidence="client",
      innkeeper="Innkeeper Adegwa",
      sources=["outof-games-forever-inns"]),
    E(id="aerie_peak", label="Aerie Peak", labelCN="鹰巢山",
      names=["Aerie Peak", "Wildhammer Keep", "鹰巢山"],
      zone="The Hinterlands", zoneCN="辛特兰", continent="eastern_kingdoms",
      faction="alliance", x=14.2, y=41.6, confidence="client",
      innkeeper="Innkeeper Thulfram",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="revantusk_village", label="Revantusk Village", labelCN="恶齿村",
      names=["Revantusk Village", "恶齿村"],
      zone="The Hinterlands", zoneCN="辛特兰", continent="eastern_kingdoms",
      faction="horde", x=78.1, y=81.4, confidence="client",
      innkeeper="Lard",
      sources=["outof-games-forever-inns"]),
    E(id="kargath", label="Kargath", labelCN="卡加斯",
      names=["Kargath", "卡加斯"],
      zone="Badlands", zoneCN="荒芜之地", continent="eastern_kingdoms",
      faction="horde", x=2.8, y=45.9, confidence="client",
      innkeeper="Innkeeper Shul'kar",
      sources=["outof-games-forever-inns"]),
    E(id="stonard", label="Stonard", labelCN="斯通纳德",
      names=["Stonard", "斯通纳德"],
      zone="Swamp of Sorrows", zoneCN="悲伤沼泽", continent="eastern_kingdoms",
      faction="horde", x=45.2, y=56.7, confidence="client",
      innkeeper="Innkeeper Karakul",
      sources=["outof-games-forever-inns"]),
    E(id="lights_hope", label="Light's Hope Chapel", labelCN="圣光之愿礼拜堂",
      names=["Light's Hope Chapel", "Light's Hope", "圣光之愿礼拜堂"],
      zone="Eastern Plaguelands", zoneCN="东瘟疫之地", continent="eastern_kingdoms",
      faction="neutral", x=71.8, y=48.5, confidence="client",
      innkeeper="Jessica Chambers",
      sources=["outof-games-forever-inns"]),
    E(id="booty_bay", label="Booty Bay", labelCN="藏宝海湾",
      names=["Booty Bay", "The Salty Sailor Tavern", "Salty Sailor Tavern", "藏宝海湾", "水手之家旅店"],
      zone="Stranglethorn Vale", zoneCN="荆棘谷", continent="eastern_kingdoms",
      faction="neutral", x=27.0, y=77.3, confidence="client",
      innkeeper="Innkeeper Skindle",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="gromgol", label="Grom'gol Base Camp", labelCN="格罗姆高营地",
      names=["Grom'gol Base Camp", "Grom'gol", "Gromgol", "格罗姆高营地", "格罗姆高"],
      zone="Stranglethorn Vale", zoneCN="荆棘谷", continent="eastern_kingdoms",
      faction="horde", x=31.5, y=29.8, confidence="client",
      innkeeper="Innkeeper Thulbek",
      sources=["outof-games-forever-inns"]),
    E(id="orgrimmar", label="Orgrimmar", labelCN="奥格瑞玛",
      names=["Orgrimmar", "Valley of Strength", "奥格瑞玛", "力量谷"],
      zone="Orgrimmar", zoneCN="奥格瑞玛", continent="kalimdor",
      faction="horde", x=54.1, y=68.4, confidence="client",
      innkeeper="Innkeeper Gryshka",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="razor_hill", label="Razor Hill", labelCN="剃刀岭",
      names=["Razor Hill", "剃刀岭"],
      zone="Durotar", zoneCN="杜隆塔尔", continent="kalimdor",
      faction="horde", x=51.5, y=41.6, confidence="client",
      innkeeper="Innkeeper Grosk",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="bloodhoof_village", label="Bloodhoof Village", labelCN="血蹄村",
      names=["Bloodhoof Village", "血蹄村"],
      zone="Mulgore", zoneCN="莫高雷", continent="kalimdor",
      faction="horde", x=45.9, y=64.2, confidence="client",
      innkeeper="Innkeeper Kauth",
      sources=["outof-games-forever-inns"]),
    E(id="thunder_bluff", label="Thunder Bluff", labelCN="雷霆崖",
      names=["Thunder Bluff", "雷霆崖"],
      zone="Thunder Bluff", zoneCN="雷霆崖", continent="kalimdor",
      faction="horde", x=45.8, y=64.7, confidence="client",
      innkeeper="Innkeeper Pala",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="crossroads", label="The Crossroads", labelCN="十字路口",
      names=["The Crossroads", "Crossroads", "十字路口"],
      zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor",
      faction="horde", x=52.0, y=29.9, confidence="client",
      innkeeper="Innkeeper Boorand Plainswind",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers", "api-getbindlocation"]),
    E(id="camp_taurajo", label="Camp Taurajo", labelCN="陶拉祖营地",
      names=["Camp Taurajo", "陶拉祖营地"],
      zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor",
      faction="horde", x=45.6, y=59.0, confidence="client",
      innkeeper="Innkeeper Byula",
      sources=["outof-games-forever-inns"]),
    E(id="ratchet", label="Ratchet", labelCN="棘齿城",
      names=["Ratchet", "棘齿城"],
      zone="The Barrens", zoneCN="贫瘠之地", continent="kalimdor",
      faction="neutral", x=62.1, y=39.4, confidence="client",
      innkeeper="Innkeeper Wiley",
      sources=["outof-games-forever-inns"]),
    E(id="gadgetzan", label="Gadgetzan", labelCN="加基森",
      names=["Gadgetzan", "加基森"],
      zone="Tanaris", zoneCN="塔纳利斯", continent="kalimdor",
      faction="neutral", x=52.5, y=27.9, confidence="client",
      innkeeper="Innkeeper Fizzgrimble",
      sources=["outof-games-forever-inns"]),
    E(id="auberdine", label="Auberdine", labelCN="奥伯丁",
      names=["Auberdine", "奥伯丁"],
      zone="Darkshore", zoneCN="黑海岸", continent="kalimdor",
      faction="alliance", x=37.0, y=44.1, confidence="client",
      innkeeper="Innkeeper Shaussiy",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="dolanaar", label="Dolanaar", labelCN="多兰纳尔",
      names=["Dolanaar", "多兰纳尔"],
      zone="Teldrassil", zoneCN="泰达希尔", continent="kalimdor",
      faction="alliance", x=55.6, y=59.8, confidence="client",
      innkeeper="Innkeeper Keldamyr",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="darnassus", label="Darnassus", labelCN="达纳苏斯",
      names=["Darnassus", "Craftsmen's Terrace", "达纳苏斯", "工匠区"],
      zone="Darnassus", zoneCN="达纳苏斯", continent="kalimdor",
      faction="alliance", x=67.4, y=15.7, confidence="client",
      innkeeper="Innkeeper Saelienne",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="astranaar", label="Astranaar", labelCN="阿斯特兰纳",
      names=["Astranaar", "阿斯特兰纳"],
      zone="Ashenvale", zoneCN="灰谷", continent="kalimdor",
      faction="alliance", x=37.0, y=49.2, confidence="client",
      innkeeper="Innkeeper Kimlya",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="splintertree_post", label="Splintertree Post", labelCN="碎木岗哨",
      names=["Splintertree Post", "碎木岗哨"],
      zone="Ashenvale", zoneCN="灰谷", continent="kalimdor",
      faction="horde", x=74.0, y=60.7, confidence="client",
      innkeeper="Innkeeper Kaylisk",
      sources=["outof-games-forever-inns"]),
    E(id="nijels_point", label="Nijel's Point", labelCN="尼耶尔前哨站",
      names=["Nijel's Point", "Nijels Point", "尼耶尔前哨站"],
      zone="Desolace", zoneCN="凄凉之地", continent="kalimdor",
      faction="alliance", x=66.3, y=6.6, confidence="client",
      innkeeper="Innkeeper Lyshaerya",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="shadowprey_village", label="Shadowprey Village", labelCN="葬影村",
      names=["Shadowprey Village", "葬影村"],
      zone="Desolace", zoneCN="凄凉之地", continent="kalimdor",
      faction="horde", x=24.1, y=68.2, confidence="client",
      innkeeper="Innkeeper Sikewa",
      sources=["outof-games-forever-inns"]),
    E(id="theramore", label="Theramore Isle", labelCN="塞拉摩岛",
      names=["Theramore Isle", "Theramore", "塞拉摩岛", "塞拉摩"],
      zone="Dustwallow Marsh", zoneCN="尘泥沼泽", continent="kalimdor",
      faction="alliance", x=66.6, y=45.2, confidence="client",
      innkeeper="Innkeeper Janene",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="feathermoon", label="Feathermoon Stronghold", labelCN="羽月要塞",
      names=["Feathermoon Stronghold", "Feathermoon", "羽月要塞"],
      zone="Feralas", zoneCN="菲拉斯", continent="kalimdor",
      faction="alliance", x=31.0, y=43.5, confidence="client",
      innkeeper="Innkeeper Shyria",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"]),
    E(id="camp_mojache", label="Camp Mojache", labelCN="莫沙彻营地",
      names=["Camp Mojache", "莫沙彻营地"],
      zone="Feralas", zoneCN="菲拉斯", continent="kalimdor",
      faction="horde", x=74.8, y=45.2, confidence="client",
      innkeeper="Innkeeper Greul",
      sources=["outof-games-forever-inns"]),
    E(id="stonetalon_peak", label="Stonetalon Peak", labelCN="石爪峰",
      names=["Stonetalon Peak", "石爪峰"],
      zone="Stonetalon Mountains", zoneCN="石爪山脉", continent="kalimdor",
      faction="alliance", x=35.8, y=5.7, confidence="client",
      innkeeper="Innkeeper Faralia",
      sources=["outof-games-forever-inns"]),
    E(id="sun_rock_retreat", label="Sun Rock Retreat", labelCN="烈日石居",
      names=["Sun Rock Retreat", "烈日石居"],
      zone="Stonetalon Mountains", zoneCN="石爪山脉", continent="kalimdor",
      faction="horde", x=47.5, y=62.1, confidence="client",
      innkeeper="Innkeeper Jayka",
      sources=["outof-games-forever-inns"]),
    E(id="talrendis_point", label="Talrendis Point", labelCN="塔伦迪斯营地",
      names=["Talrendis Point", "塔伦迪斯营地"],
      zone="Azshara", zoneCN="艾萨拉", continent="kalimdor",
      faction="alliance", x=12.6, y=77.4, confidence="client",
      innkeeper="Berdun Cliffbrew",
      sources=["outof-games-forever-inns"]),
    E(id="cenarion_hold", label="Cenarion Hold", labelCN="塞纳里奥要塞",
      names=["Cenarion Hold", "塞纳里奥要塞"],
      zone="Silithus", zoneCN="希利苏斯", continent="kalimdor",
      faction="neutral", x=51.9, y=39.2, confidence="client",
      innkeeper="Calandrath",
      sources=["outof-games-forever-inns"]),
    E(id="everlook", label="Everlook", labelCN="永望镇",
      names=["Everlook", "永望镇"],
      zone="Winterspring", zoneCN="冬泉谷", continent="kalimdor",
      faction="neutral", x=61.4, y=38.8, confidence="client",
      innkeeper="Innkeeper Vizzie",
      sources=["outof-games-forever-inns"]),
    E(id="freewind_post", label="Freewind Post", labelCN="乱风岗",
      names=["Freewind Post", "乱风岗"],
      zone="Thousand Needles", zoneCN="千针石林", continent="kalimdor",
      faction="horde", x=46.1, y=51.5, confidence="client",
      innkeeper="Innkeeper Abeqwa",
      sources=["outof-games-forever-inns"]),
    # Forever new / relocated binds
    E(id="farholde_keep", label="Farholde Keep", labelCN="法霍德要塞",
      names=["Farholde Keep", "Farholde", "法霍德要塞", "远霍尔德", "远霍尔德堡"],
      zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms",
      faction="alliance", x=64.6, y=84.2, confidence="client",
      innkeeper="Barracks Master Harlan",
      sources=["outof-games-forever-inns", "wowcalc-riverglades", "foreverera-riverglades", "blizzard-cn-launch"],
      notes="河林为官方中文名。法霍德要塞来自社区整理的客户端名称；远霍尔德是项目文档中的常见写法，一并作为别名。不用「河林」作绑定名，因区内有三处旅店。"),
    E(id="rogmar", label="Rog'mar", labelCN="洛格玛",
      names=["Rog'mar", "Rogmar", "洛格玛"],
      zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms",
      faction="horde", x=58.0, y=45.1, confidence="client",
      innkeeper="Innkeeper Toka",
      sources=["outof-games-forever-inns", "wowcalc-riverglades", "foreverera-riverglades", "blizzard-cn-launch"]),
    E(id="powderfuse_port", label="Powderfuse Port", labelCN="爆破引线港",
      names=["Powderfuse Port", "爆破引线港", "火药熔港"],
      zone="Riverglades", zoneCN="河林", continent="eastern_kingdoms",
      faction="neutral", x=78.8, y=54.0, confidence="client",
      innkeeper="Innkeeper Zizplink",
      sources=["outof-games-forever-inns", "wiki-zizplink", "wowcalc-riverglades", "foreverera-riverglades", "blizzard-cn-launch"],
      notes="爆破引线港来自社区整理的客户端名称；火药熔港是本仓库文档中的既有写法，一并作为别名。"),
    E(id="shendralas", label="Shen'dralas", labelCN="辛德拉",
      names=["Shen'dralas", "Shendralas", "辛德拉"],
      zone="Shen'dralas", zoneCN="辛德拉", continent="kalimdor",
      faction="neutral", x=42.4, y=69.7, confidence="client",
      innkeeper="Adarien",
      sources=["outof-games-forever-inns", "blizzard-cn-launch"],
      notes="区内仅收录这一处旅店，故可用官方中文地名辛德拉作为别名。uiMapId 未核实，留空。"),
    E(id="nordrassil", label="Nordrassil", labelCN="诺达希尔",
      names=["Nordrassil", "Nordrassil Inn", "The Nordrassil Inn", "诺达希尔", "诺达希尔旅店"],
      zone="Mount Hyjal", zoneCN="海加尔山", continent="kalimdor",
      faction="neutral", x=70.9, y=51.6, confidence="provisional",
      innkeeper="Sebelia",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers", "blizzard-cn-launch"],
      notes="坐标来自 Forever 社区旅店表。诺达希尔/Nordrassil Inn 名称沿用公开的海加尔旅店叫法，仍待实机确认 GetBindLocation 返回值。不用「海加尔山」作别名，因山上另有未核实名字的旅店。"),
    E(id="valanaar", label="Valanaar", labelCN="Valanaar",
      names=["Valanaar", "Calmbreeze Inn", "The Calmbreeze Inn"],
      zone="Zephras Isle", zoneCN="泽风岛", continent="eastern_kingdoms",
      faction="neutral", x=62.2, y=72.6, confidence="client",
      innkeeper="Donaal Downbreeze",
      sources=["wiki-donaal", "outof-games-forever-inns", "blizzard-cn-launch"],
      notes="Wiki 为 62.2, 72.8，Out of Games 为 62.2, 72.6，相差 0.2，采用社区表 62.2, 72.6 并注明。未找到已核实的官方中文定居点译名，故不编造中文别名。不用「泽风岛」作别名，因岛上另有未核实名字的旅店。"),
    E(id="dalaran_heroes_welcome", label="A Hero's Welcome", labelCN="英雄之家",
      names=["A Hero's Welcome", "The Silver Enclave", "Silver Enclave", "英雄之家", "银色领地"],
      zone="Alterac Mountains", zoneCN="奥特兰克山脉", continent="eastern_kingdoms",
      faction="alliance", x=12.1, y=66.4, confidence="provisional",
      innkeeper="Isirami Fairwind",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"],
      notes="Forever 达拉然旅店在社区表中列于奥特兰克山脉地图。不用单独的「达拉然」作别名，以免与另一处旅店混淆。uiMapId 未核实（可能是奥特兰克或达拉然地图），留空。"),
    E(id="dalaran_legerdemain", label="Legerdemain Lounge", labelCN="魔术旅馆",
      names=["Legerdemain Lounge", "The Legerdemain Lounge", "Runeweaver Square", "魔术旅馆", "符文编织者广场"],
      zone="Alterac Mountains", zoneCN="奥特兰克山脉", continent="eastern_kingdoms",
      faction="neutral", x=18.2, y=66.6, confidence="provisional",
      innkeeper="Amisi Azuregaze",
      sources=["outof-games-forever-inns", "wowpedia-innkeepers"],
      notes="与英雄之家一样，社区表把该达拉然旅店放在奥特兰克山脉坐标下。不用「达拉然」作别名。"),
]


def normalize(name):
    s = " ".join(name.replace("’", "'").replace("‘", "'").replace("`", "'").split())
    return s.lower()


def check_unique(entries):
    seen = {}
    collisions = []
    for e in entries:
        variants = []
        for n in e["names"]:
            k = normalize(n)
            variants.append(k)
            if k.startswith("the "):
                variants.append(k[4:])
            else:
                variants.append("the " + k)
        for k in dict.fromkeys(variants):
            if k in seen and seen[k] != e["id"]:
                collisions.append((k, seen[k], e["id"]))
            else:
                seen[k] = e["id"]
    if collisions:
        raise SystemExit("alias collisions: " + ", ".join("%s (%s vs %s)" % c for c in collisions))


check_unique(entries)

pack = OrderedDict([
    ("meta", META),
    ("entries", entries),
    ("unresolved", UNRESOLVED),
    ("sources", SOURCES),
])


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_val(v, indent):
    sp = " " * indent
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int) and not isinstance(v, bool):
        return str(v)
    if isinstance(v, float):
        if v == int(v):
            return str(int(v)) + ".0"
        return repr(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, (list, tuple)):
        if not v:
            return "{}"
        parts = []
        for item in v:
            if isinstance(item, (dict, list, tuple, OrderedDict)):
                parts.append("\n" + sp + "  " + lua_val(item, indent + 2))
            else:
                parts.append(lua_val(item, indent + 2))
        if all(not isinstance(i, (dict, list, tuple, OrderedDict)) for i in v):
            return "{ " + ", ".join(parts) + " }"
        return "{ " + ",".join(parts) + ",\n" + sp + "}"
    if isinstance(v, dict):
        lines = ["{"]
        for k, val in v.items():
            if isinstance(k, str) and k.isidentifier() and k not in ("and", "or", "end", "nil", "repeat"):
                key = k
            else:
                key = "[" + lua_val(k, indent) + "]"
            lines.append(sp + "  " + key + " = " + lua_val(val, indent + 2) + ",")
        lines.append(sp + "}")
        return "\n".join(lines)
    raise TypeError(type(v))


LUA_FUNCTIONS = r'''
local BindLocations = addon.BindLocationData

local function trim(s)
    return (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", ""))
end

function BindLocations.Normalize(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = trim(name)
    if s == "" then
        return nil
    end
    s = string.gsub(s, "’", "'")
    s = string.gsub(s, "‘", "'")
    s = string.gsub(s, "`", "'")
    s = string.gsub(s, "%s+", " ")
    s = string.lower(s)
    return s
end

local nameIndex = {}
local function indexAlias(alias, entry)
    local key = BindLocations.Normalize(alias)
    if not key then
        return
    end
    local existing = nameIndex[key]
    if existing and existing.id ~= entry.id then
        return
    end
    nameIndex[key] = entry
end

do
    local i, j
    for i = 1, #BindLocations.entries do
        local e = BindLocations.entries[i]
        for j = 1, #e.names do
            indexAlias(e.names[j], e)
        end
    end
end

function BindLocations.Lookup(name)
    local key = BindLocations.Normalize(name)
    if not key then
        return nil
    end
    if nameIndex[key] then
        return nameIndex[key]
    end
    if string.sub(key, 1, 4) == "the " then
        return nameIndex[string.sub(key, 5)]
    end
    return nameIndex["the " .. key]
end

function BindLocations.Coord01(entry)
    if not entry or type(entry.x) ~= "number" or type(entry.y) ~= "number" then
        return nil, nil
    end
    if entry.coordUnit == "map01" then
        return entry.x, entry.y
    end
    -- zonePercent /way 0-100 -> C_Map 0-1
    return entry.x / 100, entry.y / 100
end

addon.BindLocations = BindLocations
return BindLocations
'''


def write_lua(pack):
    parts = []
    parts.append("-- Wayorder bind / inn locations v%s" % pack["meta"]["dataVersion"])
    parts.append("-- Generated from data/bind-locations-v0.1.json by data/build_bind_locations.py.")
    parts.append("-- Do not hand-edit this table; change the source and regenerate.")
    parts.append("-- Coordinates are zone-local /way 0-100. mapId is left empty on purpose.")
    parts.append("local addonName, addon = ...")
    parts.append("addon.BindLocationData = {")
    parts.append("  meta = " + lua_val(pack["meta"], 2) + ",")
    parts.append("  entries = " + lua_val(pack["entries"], 2) + ",")
    parts.append("  unresolved = " + lua_val(pack["unresolved"], 2) + ",")
    parts.append("  sources = " + lua_val(pack["sources"], 2) + ",")
    parts.append("}")
    parts.append(LUA_FUNCTIONS)
    text = "\n".join(parts)
    if not text.endswith("\n"):
        text += "\n"
    return text


with open(JSON_OUT, "w", encoding="utf-8") as f:
    json.dump(pack, f, ensure_ascii=False, indent=2)
    f.write("\n")

with open(LUA_OUT, "w", encoding="utf-8") as f:
    f.write(write_lua(pack))

print("entries", len(entries))
print("unresolved", len(UNRESOLVED))
print("written", JSON_OUT)
print("written", LUA_OUT)
