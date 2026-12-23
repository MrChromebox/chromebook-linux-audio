-- Banshee. Headphones and the headset mic become available when the jack
-- is plugged, but a saved Speakers or Internal Microphone default keeps
-- priority over them. Switch the configured default on the jack edge only,
-- so a later manual choice stays until the next plug or unplug.

cutils = require("common-utils")
log = Log.open_topic("s-jack-autoswitch")

local last_headphones = nil
local last_headset = nil

devices_om = ObjectManager {
  Interest {
    type = "device",
    Constraint { "device.name", "matches", "alsa_card.*" },
  },
}

nodes_om = ObjectManager {
  Interest { type = "node" },
}

metadata_om = ObjectManager {
  Interest {
    type = "metadata",
    Constraint { "metadata.name", "=", "default" },
  },
}

local function find_node(pattern)
  for node in nodes_om:iterate() do
    local name = node.properties["node.name"] or ""
    if name:find(pattern) then
      return name
    end
  end
  return nil
end

local function set_configured(key, node_name)
  if not node_name then
    return
  end
  for metadata in metadata_om:iterate() do
    local current = metadata:find(0, key)
    if current ~= node_name then
      metadata:set(0, key, "Spa:String:JSON",
        '{"name":"' .. node_name .. '"}')
      log:info("jack set " .. key .. " to " .. node_name)
    end
  end
end

local function route_available(device, description)
  for param in device:iterate_params("EnumRoute") do
    local route = cutils.parseParam(param, "EnumRoute")
    if route and route.description == description then
      return route.available
    end
  end
  return nil
end

local function apply(device)
  local headphones = route_available(device, "Headphones")
  local headset = route_available(device, "Headset Microphone")
  if not headphones or not headset then
    return false
  end

  local sink = nil
  local source = nil
  if last_headphones == nil then
    if headphones == "yes" then
      sink = find_node("HiFi__Headphones__sink")
      if not sink then
        return false
      end
    end
  elseif headphones ~= last_headphones then
    if headphones == "yes" then
      sink = find_node("HiFi__Headphones__sink")
    else
      sink = find_node("HiFi__Speaker__sink")
    end
    if not sink then
      return false
    end
  end

  if last_headset == nil then
    if headset == "yes" then
      source = find_node("HiFi__Headset__source")
      if not source then
        return false
      end
    end
  elseif headset ~= last_headset then
    if headset == "yes" then
      source = find_node("HiFi__Headset__source")
    else
      source = find_node("HiFi__Mic__source")
    end
    if not source then
      return false
    end
  end

  if sink then
    set_configured("default.configured.audio.sink", sink)
  end
  if source then
    set_configured("default.configured.audio.source", source)
  end

  last_headphones = headphones
  last_headset = headset
  return true
end

local function watch(device)
  local function try_apply()
    if apply(device) then
      return false
    end
    return true
  end
  if not apply(device) then
    local tries = 0
    Core.timeout_add(100, function()
      tries = tries + 1
      if apply(device) or tries > 30 then
        return false
      end
      return true
    end)
  end
  device:connect("params-changed", function(_, param)
    if param == "EnumRoute" or param == "Route" then
      if not apply(device) then
        Core.timeout_add(100, try_apply)
      end
    end
  end)
end

devices_om:connect("object-added", function(_, device)
  watch(device)
end)

devices_om:activate()
nodes_om:activate()
metadata_om:activate()
