-- SPDX-License-Identifier: MIT
-- Installed as /usr/local/share/wireplumber/scripts/jmsc200a/hdmi-default-volume.lua
-- (desktop image), loaded by /etc/wireplumber/wireplumber.conf.d/53-jmsc200a-hdmi-volume.conf.
--
-- Desktop programs (mpv, Firefox, ...) play through PipeWire. On a new device route
-- WirePlumber 0.5 starts at device.routes.default-sink-volume (0.064 linear, shown as
-- 40 %), far too quiet on a TV. That setting is global and would also start new
-- Bluetooth headphones at full volume, so this hook sets 1.0 (100 %, 0 dB) only for
-- the output routes of the JMSC200A HDMI card, and only when WirePlumber has no stored
-- volume for the route yet (first use): the TV's remote sets the level, and changes the
-- user makes are stored and restored by WirePlumber as usual (device/state-routes).
-- Runs in the "select-routes" event after the stored route properties were added
-- (device/apply-route-props) and before they are applied (device/apply-routes).

local devinfo = require ("device-info-cache")
local log = Log.open_topic ("s-jmsc200a")

local CARD = "JMSC200A"

local function is_hdmi_card (device)
  local p = device.properties
  if not p or p ["device.api"] ~= "alsa" then
    return false
  end
  return p ["alsa.card_name"] == CARD or p ["api.alsa.card.name"] == CARD
end

SimpleEventHook {
  name = "jmsc200a/hdmi-default-volume",
  after = { "device/find-stored-routes", "device/find-best-routes",
            "device/apply-route-props" },
  before = { "device/apply-routes" },
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "select-routes" },
    },
  },
  execute = function (event)
    local device = event:get_subject ()
    if not is_hdmi_card (device) then
      return
    end
    local selected_routes = event:get_data ("selected-routes")
    if not selected_routes or next (selected_routes) == nil then
      return
    end
    local dev_info = devinfo:get_device_info (device)
    if not dev_info then
      return
    end

    local new_selected_routes = {}
    local changed = false
    for device_id, route_json in pairs (selected_routes) do
      new_selected_routes [device_id] = route_json
      local route = Json.Raw (route_json):parse ()
      local route_info = devinfo.find_route_info (dev_info, route, false)
      local props = route.props or {}
      if route_info and route_info.direction == "Output" and props.channelVolumes == nil then
        -- one value for all channels, as WirePlumber's own default
        props.channelVolumes = { 1.0 }
        if props.channelMap then
          props.channelMap = Json.Array (props.channelMap)
        end
        if props.iec958Codecs then
          props.iec958Codecs = Json.Array (props.iec958Codecs)
        end
        props.channelVolumes = Json.Array (props.channelVolumes)
        new_selected_routes [device_id] = Json.Object {
          index = route_info.index,
          props = Json.Object (props),
        }:to_string ()
        changed = true
        log:info (device, "first use of route " .. tostring (route_info.name) ..
            ": volume 100 %")
      end
    end
    if changed then
      event:set_data ("selected-routes", new_selected_routes)
    end
  end
}:register ()
