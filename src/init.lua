-- src/init.lua
local log          = require "log"
log.error("[INIT v2] Starting Xiaomi Air Purifier driver init.lua - VERSION 2")

local Driver       = require "st.driver"
local caps         = require "st.capabilities"
local cosock       = require "cosock"

log.error("[INIT] Basic modules loaded")

-- Load MQTT module from src/mqtt/init.lua  
local mqtt = require("mqtt")
log.error("[INIT] MQTT module loaded")

-- Helper: build topics
local function topics_for(device)
  local base = device.preferences.stateBase or ""
  return {
    power      = base .. "/power",
    pm25       = base .. "/pm25",
    temp       = base .. "/temp",
    hum        = base .. "/humidity",
    filter     = base .. "/filter_life",
    rpm        = base .. "/rpm",     -- optional
    preset     = base .. "/preset",
    buzzer     = base .. "/buzzer",
    child_lock = base .. "/child_lock",
    fan_level  = base .. "/fan_level",
  }
end

local function cmd_topics_for(device)
  local base = device.preferences.cmdBase or ""
  return {
    power      = base .. "/power",
    percentage = base .. "/percentage",
    preset     = base .. "/preset",
    buzzer     = base .. "/buzzer",
    child_lock = base .. "/child_lock",
    fan_level  = base .. "/fan_level",
  }
end

-- Process inbound MQTT state → emit capabilities
local function handle_message(device, topic, payload)
  log.debug(string.format("[%s] %s => %s", device.label, topic, payload))
  local T = topics_for(device)

  if topic == T.power then
    local v = (payload == "on") and caps.switch.switch.on() or caps.switch.switch.off()
    device:emit_event(v)

  elseif topic == T.pm25 then
    local n = tonumber(payload)
    if n then 
      device:emit_event(caps.dustSensor.fineDustLevel(n))  -- PM2.5
      device:emit_event(caps.dustSensor.dustLevel(n))      -- PM10에도 같은 값 표시
    end

  elseif topic == T.temp then
    local n = tonumber(payload)
    if n then device:emit_event(caps.temperatureMeasurement.temperature({ value = n, unit = "C" })) end

  elseif topic == T.hum then
    local n = tonumber(payload)
    if n then device:emit_event(caps.relativeHumidityMeasurement.humidity(n)) end

  elseif topic == T.filter then
    local n = tonumber(payload)
    if n then device:emit_event(caps.filterState.filterLifeRemaining({ value = n, unit = "%" })) end

  elseif topic == T.rpm then
    -- No standard capability for RPM on Air Purifier; log only (add custom cap if needed)
    log.trace("RPM=" .. tostring(payload))

  elseif topic == T.preset then
    -- 모드 변경 (Auto, Silent, Favorite, Fan)
    local mode = payload:lower()
    if mode == "auto" then
      device:emit_event(caps.airPurifierFanMode.airPurifierFanMode.auto())
    elseif mode == "silent" then
      device:emit_event(caps.airPurifierFanMode.airPurifierFanMode.sleep())
    elseif mode == "favorite" then
      device:emit_event(caps.airPurifierFanMode.airPurifierFanMode.low())
    elseif mode == "fan" then
      device:emit_event(caps.airPurifierFanMode.airPurifierFanMode.high())
    end

  elseif topic == T.buzzer then
    -- 부저 on/off
    local v = (payload == "on") and caps.switch.switch.on() or caps.switch.switch.off()
    device:emit_component_event(device.profile.components.buzzer, v)

  elseif topic == T.child_lock then
    -- 차일드락 on/off
    local v = (payload == "on") and caps.switch.switch.on() or caps.switch.switch.off()
    device:emit_component_event(device.profile.components.childLock, v)

  elseif topic == T.fan_level then
    -- 팬 레벨 (1-3)
    local n = tonumber(payload)
    if n then 
      local pct = math.floor((n / 3) * 100)  -- 1-3을 0-100%로 변환
      device:emit_event(caps.switchLevel.level(pct))
    end
  end
end

-- Maintain one MQTT client per device
local function ensure_mqtt(device)
  if not mqtt then
    log.error("MQTT module not available; ensure src/mqtt/init.lua is packaged")
    device:emit_event(caps.healthCheck.healthStatus.offline())
    return nil, "mqtt_missing"
  end
  local host = device.preferences.brokerHost
  local port = tonumber(device.preferences.brokerPort or 1883)
  if not host or host == "" then 
    device:emit_event(caps.healthCheck.healthStatus.offline())
    return nil, "missing host" 
  end

  local client = device:get_field("mqtt_client")
  if client and client.alive then 
    device:emit_event(caps.healthCheck.healthStatus.online())
    return client 
  end

  client = mqtt.client{
    host = host,
    port = port,
    username = device.preferences.brokerUser,
    password = device.preferences.brokerPass,
    client_id = "st-xiaomi-" .. device.device_network_id,
    keep_alive = 30,
  }

  client:on_message(function(topic, payload)
    handle_message(device, topic, payload)
  end)

  local success, err = pcall(function()
    client:connect()
  end)
  
  if not success then
    log.error(string.format("%s: MQTT connection failed: %s", device.label, tostring(err)))
    device:emit_event(caps.healthCheck.healthStatus.offline())
    return nil, err
  end
  
  -- Subscribe to all state topics
  local topics = {}
  for _, t in pairs(topics_for(device)) do
    if t and t ~= "" then table.insert(topics, t) end
  end
  client:subscribe(topics, tonumber(device.preferences.mqttQos or 0))

  device:set_field("mqtt_client", client, {persist=false})
  device:emit_event(caps.healthCheck.healthStatus.online())
  log.info(string.format("%s: MQTT connected to %s:%s", device.label, host, port))
  return client
end

-- Refresh handler
local function cmd_refresh(driver, device, cmd)
  log.info(string.format("%s: Refresh requested", device.label))
  
  -- MQTT 재연결 시도
  local client = device:get_field("mqtt_client")
  if client then
    pcall(function() client:close() end)
    device:set_field("mqtt_client", nil, {persist=false})
  end
  
  -- 재연결
  local new_client, err = ensure_mqtt(device)
  if not new_client then
    log.error(string.format("%s: Failed to reconnect: %s", device.label, tostring(err)))
    device:emit_event(caps.healthCheck.healthStatus.offline())
  else
    log.info(string.format("%s: Successfully reconnected", device.label))
    device:emit_event(caps.healthCheck.healthStatus.online())
    
    -- 상태 요청 토픽 발송 (선택적 - HA에서 지원하는 경우)
    local t = cmd_topics_for(device)
    if t.refresh then
      publish(device, t.refresh, "refresh")
    end
  end
end

-- Publish helper
local function publish(device, topic, payload)
  log.error(string.format("[PUBLISH] Attempting to publish: %s = %s", tostring(topic), tostring(payload)))
  local client = ensure_mqtt(device)
  if not client or not client.alive then
    log.error("[PUBLISH] MQTT not connected!")
    log.warn("publish skipped: MQTT not connected")
    return
  end
  local qos = tonumber(device.preferences.mqttQos or 0)
  client:publish(topic, tostring(payload), qos, false)
end

-- Capability handlers
local function cmd_switch_on(driver, device, cmd)
  log.error("[CMD] Switch ON command received")
  local t = cmd_topics_for(device)
  log.error("[CMD] Publishing to topic: " .. tostring(t.power))
  publish(device, t.power, "on")
end

local function cmd_switch_off(driver, device, cmd)
  log.error("[CMD] Switch OFF command received")
  local t = cmd_topics_for(device)
  log.error("[CMD] Publishing to topic: " .. tostring(t.power))
  publish(device, t.power, "off")
end

local function cmd_set_level(driver, device, cmd)
  local value = math.max(0, math.min(100, cmd.args.level))
  device:emit_event(caps.switchLevel.level(value))  -- local reflect
  local t = cmd_topics_for(device)
  publish(device, t.percentage, value)
end

-- 모드 변경 핸들러
local function cmd_set_fan_mode(driver, device, cmd)
  local mode = cmd.args.airPurifierFanMode
  local t = cmd_topics_for(device)
  local preset_map = {
    auto = "Auto",
    sleep = "Silent",
    low = "Favorite",
    high = "Fan"
  }
  local preset = preset_map[mode] or "Auto"
  publish(device, t.preset, preset)
  -- UI에 즉시 반영
  device:emit_event(caps.airPurifierFanMode.airPurifierFanMode[mode]())
end

-- 차일드락 핸들러
local function cmd_child_lock_on(driver, device, cmd)
  local t = cmd_topics_for(device)
  publish(device, t.child_lock, "on")
  -- UI에 즉시 반영
  device:emit_component_event(device.profile.components.childLock, caps.switch.switch.on())
end

local function cmd_child_lock_off(driver, device, cmd)
  local t = cmd_topics_for(device)
  publish(device, t.child_lock, "off")
  -- UI에 즉시 반영
  device:emit_component_event(device.profile.components.childLock, caps.switch.switch.off())
end

-- 부저 핸들러
local function cmd_buzzer_on(driver, device, cmd)
  local t = cmd_topics_for(device)
  publish(device, t.buzzer, "on")
  -- UI에 즉시 반영
  device:emit_component_event(device.profile.components.buzzer, caps.switch.switch.on())
end

local function cmd_buzzer_off(driver, device, cmd)
  local t = cmd_topics_for(device)
  publish(device, t.buzzer, "off")
  -- UI에 즉시 반영
  device:emit_component_event(device.profile.components.buzzer, caps.switch.switch.off())
end

-- Lifecycle handlers
local function device_added(driver, device)
  device:emit_event(caps.switch.switch.off())
  device:emit_event(caps.switchLevel.level(0))
end

local function device_init(driver, device)
  log.error("[INIT] Device init called for: " .. device.label)
  ensure_mqtt(device)
  
  -- 주기적 연결 상태 체크 (30초마다)
  device.thread:call_on_schedule(30, function()
    local client = device:get_field("mqtt_client")
    if client and client.alive then
      device:emit_event(caps.healthCheck.healthStatus.online())
    else
      device:emit_event(caps.healthCheck.healthStatus.offline())
      ensure_mqtt(device)
    end
  end)
end

local function device_info_changed(driver, device, event, args)
  -- Reconnect on prefs change
  local client = device:get_field("mqtt_client")
  if client and client.alive then
    pcall(function() client:close() end)
    device:set_field("mqtt_client", nil, {persist=false})
  end
  ensure_mqtt(device)
end

-- Discovery: create one virtual device when scanning (or auto-start below)
local function discovery(driver, opts, cons)
  log.error("[DISCOVERY] discovery() function called")
  log.info("discovery(): called")
  local count = 0
  for _, d in pairs(driver:get_devices() or {}) do
    count = count + 1
    log.info(string.format("discovery(): existing device label=%s", d.label or "?"))
  end
  if count > 0 then
    log.info("discovery(): device already exists → skip create")
    return
  end
  log.error("[DISCOVERY] Creating new virtual device")
  log.info("discovery(): creating default virtual device")
  local success, err = pcall(function()
    driver:try_create_device({
    type = "LAN",
    device_network_id = "xiaomi-air-" .. os.time(),
    label = "Xiaomi Air Purifier (MQTT)",
    profile = "xiaomiAirPurifier",
    manufacturer = "Community",
    model = "MQTT-AirPurifier"
  })
  end)
  if not success then
    log.error("[DISCOVERY] Failed to create device: " .. tostring(err))
  else
    log.error("[DISCOVERY] Device creation initiated successfully")
  end
end

log.error("[DRIVER] Creating driver instance...")

local driver = Driver("xiaomi-airpurifier-composite", {
  discovery = discovery,
  lifecycle_handlers = {
    init          = device_init,
    added         = device_added,
    infoChanged   = device_info_changed,
  },
  capability_handlers = {
    [caps.switch.ID] = {
      [caps.switch.commands.on.NAME]  = cmd_switch_on,
      [caps.switch.commands.off.NAME] = cmd_switch_off,
    },
    [caps.switchLevel.ID] = {
      [caps.switchLevel.commands.setLevel.NAME] = cmd_set_level,
    },
    [caps.airPurifierFanMode.ID] = {
      [caps.airPurifierFanMode.commands.setAirPurifierFanMode.NAME] = cmd_set_fan_mode,
    },
    [caps.refresh.ID] = {
      [caps.refresh.commands.refresh.NAME] = cmd_refresh,
    },
  },
  component_capability_handlers = {
    childLock = {
      [caps.switch.ID] = {
        [caps.switch.commands.on.NAME]  = cmd_child_lock_on,
        [caps.switch.commands.off.NAME] = cmd_child_lock_off,
      },
    },
    buzzer = {
      [caps.switch.ID] = {
        [caps.switch.commands.on.NAME]  = cmd_buzzer_on,
        [caps.switch.commands.off.NAME] = cmd_buzzer_off,
      },
    },
  },
  supported_capabilities = {
    caps.switch,
    caps.switchLevel,
    caps.airPurifierFanMode,
    caps.temperatureMeasurement,
    caps.relativeHumidityMeasurement,
    caps.dustSensor,
    caps.filterState,
  },
})

log.error("[DRIVER] Driver instance created successfully")

-- Immediate startup log
log.error("[DRIVER] Xiaomi Air Purifier driver starting...")

-- Auto-discovery at driver start: create one device if none exists (no Scan Nearby required)
local function auto_discovery_start()
  log.error("[AUTO-DISCOVERY] Starting auto-discovery")
  local count = 0
  for _ in pairs(driver:get_devices() or {}) do count = count + 1 end
  if count == 0 then
    log.error("[AUTO-DISCOVERY] No devices found, creating default device")
    log.info("auto-discovery: no devices found → creating 1 default device")
    pcall(discovery, driver, nil, nil)
  else
    log.error("[AUTO-DISCOVERY] Devices already present: " .. tostring(count))
    log.info("auto-discovery: devices already present (" .. tostring(count) .. ")")
  end
end

log.error("[DRIVER] Scheduling auto-discovery in 2 seconds")
driver:call_with_delay(2, auto_discovery_start)

log.error("[DRIVER] Starting driver:run()")
driver:run()
log.error("[DRIVER] driver:run() completed (should not reach here)")