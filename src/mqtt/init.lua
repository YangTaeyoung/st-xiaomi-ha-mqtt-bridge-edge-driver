-- src/mqtt.lua
-- Minimal MQTT v3.1.1 client for SmartThings Edge (QoS 0 only)
-- Uses cosock.socket; supports connect/subscribe/publish and keepalive.
-- No TLS; use on trusted LAN only.

local cosock = require "cosock"
local socket = require "cosock.socket"

local M = {}

local function u16(n) return string.char((n >> 8) & 0xFF, n & 0xFF) end
local function enc_str(s) return u16(#s) .. s end
local function enc_rem_len(len)
  local out = ""
  repeat
    local d = len % 128
    len = (len - d) / 128
    if len > 0 then d = d | 0x80 end
    out = out .. string.char(d)
  until len <= 0
  return out
end

local function readn(sock, n)
  local buf, err, part = sock:receive(n)
  return buf or part, err
end

local function read_rem_len(sock)
  local multiplier, value = 1, 0
  while true do
    local b = sock:receive(1)
    if not b then return nil, "rl" end
    b = b:byte()
    value = value + (b % 128) * multiplier
    if (b & 128) == 0 then break end
    multiplier = multiplier * 128
    if multiplier > 128*128*128 then return nil, "rl_ovf" end
  end
  return value
end

local function build_connect(opts)
  local vh = enc_str("MQTT") .. string.char(4) -- protocol level 4 (3.1.1)
  local flags = 0x02 -- clean session
  if opts.username and opts.username ~= "" then flags = flags | 0x80 end
  if opts.password and opts.password ~= "" then flags = flags | 0x40 end
  vh = vh .. string.char(flags) .. u16(opts.keep_alive or 30)

  local payload = enc_str(opts.client_id or ("st-" .. tostring(os.time())))
  if opts.username and opts.username ~= "" then payload = payload .. enc_str(opts.username) end
  if opts.password and opts.password ~= "" then payload = payload .. enc_str(opts.password) end

  local rl = enc_rem_len(#vh + #payload)
  return string.char(0x10) .. rl .. vh .. payload
end

local function build_subscribe(pkid, topics, qos)
  qos = qos or 0
  local payload = ""
  for _, t in ipairs(topics) do payload = payload .. enc_str(t) .. string.char(qos) end
  local vh = u16(pkid)
  local rl = enc_rem_len(#vh + #payload)
  return string.char(0x82) .. rl .. vh .. payload
end

local function build_publish(topic, payload, retain)
  local vh = enc_str(topic)
  local rl = enc_rem_len(#vh + #payload)
  local flags = 0x30 -- QoS0 PUBLISH
  if retain then flags = flags | 0x01 end
  return string.char(flags) .. rl .. vh .. payload
end

local function build_pingreq() return string.char(0xC0, 0x00) end

local Client = {}
Client.__index = Client

function Client:on_message(cb) self._on_message = cb end

function Client:connect()
  local s = socket.tcp()
  assert(s:connect(self.host, self.port))
  s:settimeout(5)

  assert(s:send(build_connect{
    client_id = self.client_id,
    username = self.username,
    password = self.password,
    keep_alive = self.keep_alive
  }))

  local _ = readn(s, 1)               -- fixed header
  local rl = read_rem_len(s)
  local body = rl and readn(s, rl) or nil
  if not body or (#body < 2) or (body:byte(2) ~= 0) then error("CONNACK failed") end

  self.sock = s
  self.alive = true

  cosock.spawn(function()
    local last = os.time()
    while self.alive do
      if os.time() - last >= math.max(10, math.floor(self.keep_alive/2)) then
        pcall(function() s:send(build_pingreq()) end)
        last = os.time()
      end
      s:settimeout(1)
      local b = s:receive(1)
      if b then
        last = os.time()
        local ptype = (b:byte() >> 4) & 0x0F
        local rl2 = read_rem_len(s)
        local body2 = rl2 and readn(s, rl2) or nil
        if body2 and ptype == 3 then
          local tlen = body2:byte(1)*256 + body2:byte(2)
          local topic = body2:sub(3, 2 + tlen)
          local payload = body2:sub(3 + tlen)
          if self._on_message then pcall(self._on_message, topic, payload) end
        end
      end
      cosock.socket.select(nil, nil, 0.05)
    end
  end, "mqtt_rx")
end

function Client:subscribe(topics, qos)
  self.pkid = (self.pkid % 65535) + 1
  assert(self.sock:send(build_subscribe(self.pkid, topics, qos or 0)))
end

function Client:publish(topic, payload, qos, retain)
  assert(self.sock:send(build_publish(topic, payload or "", retain)))
end

function Client:close()
  self.alive = false
  if self.sock then pcall(function() self.sock:close() end) end
end

function M.client(opts)
  return setmetatable({
    host = opts.host, port = tonumber(opts.port) or 1883,
    username = opts.username, password = opts.password,
    client_id = opts.client_id or ("st-" .. tostring(os.time())),
    keep_alive = opts.keep_alive or 30,
    pkid = 0, alive = false, _on_message = nil, sock = nil
  }, Client)
end

return M