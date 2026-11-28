-- Wayorder: read-only flight master / taxi node snapshot for the route adapter.
-- Never starts a flight. This file must stay free of travel-execution APIs.
local addonName, addon = ...
local Taxi = {}
addon.Taxi = Taxi

local atFlightMaster = false
local lastOpenedSystem = nil

local function FactionLabel(faction)
    if Enum and Enum.FlightPathFaction then
        if faction == Enum.FlightPathFaction.Neutral then
            return "Neutral"
        end
        if faction == Enum.FlightPathFaction.Horde then
            return "Horde"
        end
        if faction == Enum.FlightPathFaction.Alliance then
            return "Alliance"
        end
    end
    if faction == 0 then
        return "Neutral"
    end
    if faction == 1 then
        return "Horde"
    end
    if faction == 2 then
        return "Alliance"
    end
    return nil
end

function Taxi.IsAtFlightMaster()
    return atFlightMaster
end

function Taxi.GetNodesForMap(uiMapID)
    local nodes = {}
    if not C_TaxiMap or not C_TaxiMap.GetTaxiNodesForMap or not addon.Util.IsReadable(uiMapID) then
        return nodes
    end
    local raw = C_TaxiMap.GetTaxiNodesForMap(uiMapID)
    if type(raw) ~= "table" then
        return nodes
    end
    local i
    for i = 1, #raw do
        local n = raw[i]
        local x, y = addon.Util.VectorXY(n.position)
        table.insert(nodes, {
            nodeID = n.nodeID,
            name = n.name,
            uiMapID = uiMapID,
            x = x,
            y = y,
            faction = n.faction,
            factionName = FactionLabel(n.faction),
            isUndiscovered = not not n.isUndiscovered,
            atlasName = n.atlasName,
        })
    end
    return nodes
end

function Taxi.GetNodesAtFlightMaster(uiMapID)
    local nodes = {}
    if not atFlightMaster or not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes or not addon.Util.IsReadable(uiMapID) then
        return nodes
    end
    local raw = C_TaxiMap.GetAllTaxiNodes(uiMapID)
    if type(raw) ~= "table" then
        return nodes
    end
    local i
    for i = 1, #raw do
        local n = raw[i]
        local x, y = addon.Util.VectorXY(n.position)
        table.insert(nodes, {
            nodeID = n.nodeID,
            name = n.name,
            uiMapID = uiMapID,
            x = x,
            y = y,
            state = n.state,
            slotIndex = n.slotIndex,
        })
    end
    return nodes
end

function Taxi.Snapshot(uiMapID)
    local mapID = uiMapID
    if not mapID then
        local pos = addon.Util.GetPlayerMapPosition()
        mapID = pos and pos.uiMapID or nil
    end
    return {
        mapID = mapID,
        nodes = Taxi.GetNodesForMap(mapID),
        atFlightMaster = atFlightMaster,
        reachable = Taxi.GetNodesAtFlightMaster(mapID),
    }
end

function Taxi.OnTaximapOpened(system)
    atFlightMaster = true
    lastOpenedSystem = system
    addon.Util.Notify("DISPLAY_UPDATED")
end

function Taxi.OnTaximapClosed()
    atFlightMaster = false
    lastOpenedSystem = nil
    addon.Util.Notify("DISPLAY_UPDATED")
end
