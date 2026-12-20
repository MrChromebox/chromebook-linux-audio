-- Puff Chromeboxes have no DMIC. ACP can still publish the raw capture PCM
-- as a source. Hide that node from apps. There is no public mic loopback
-- on these boards, so hiding the raw node does not silence a real input.

log = Log.open_topic("s-hide-dmic-raw")

clients_om = ObjectManager {
  Interest { type = "client" }
}

hidden = {}

local function hide(node)
  local bound = node["bound-id"]
  if not bound or hidden[bound] then
    return bound ~= nil
  end
  hidden[bound] = true
  for client in clients_om:iterate{ type = "client" } do
    if not client.properties["wireplumber.daemon"] then
      client:update_permissions{ [bound] = "-" }
    end
  end
  log:info(node, "hid raw DMIC node from clients")
  return true
end

local function hide_when_bound(node)
  if hide(node) then
    return
  end
  local tries = 0
  Core.timeout_add(50, function()
    tries = tries + 1
    if hide(node) or tries > 40 then
      return false
    end
    return true
  end)
end

local om = ObjectManager {
  Interest {
    type = "node",
    Constraint { "node.name", "equals", "alsa_input.hw_sofrt5682_1" },
  },
}
om:connect("object-added", function(_, node)
  hide_when_bound(node)
end)
om:activate()

clients_om:connect("object-added", function(_, client)
  if client.properties["wireplumber.daemon"] then
    return
  end
  for bound, _ in pairs(hidden) do
    client:update_permissions{ [bound] = "-" }
  end
end)

clients_om:activate()
