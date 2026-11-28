-- Alias for the v0.1 transport pack. The pack itself is RouteData/TransportData.lua
-- (TOC + route-team tests load that name). Keep this file so either load order works.
local addonName, addon = ...
addon.Transport = addon.Transport or addon.TransportData
addon.TransportData = addon.TransportData or addon.Transport
