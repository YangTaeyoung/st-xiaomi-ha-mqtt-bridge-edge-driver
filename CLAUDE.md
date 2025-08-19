Use Korean

# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Samsung SmartThings Edge Driver written in Lua that bridges Xiaomi Air Purifiers between Home Assistant (via MQTT) and SmartThings. The driver enables bidirectional control and monitoring of air purifier devices.

## Development Commands

```bash
# Package the driver for distribution
smartthings edge:drivers:package

# Publish driver to SmartThings (requires authentication)
smartthings edge:drivers:publish

# Install driver on hub
smartthings edge:drivers:install
```

## 드라이버 업데이트 및 배포

드라이버 수정 후 완전한 배포 프로세스:

```bash
# 1. 드라이버 패키징
smartthings edge:drivers:package

# 2. 채널에 최신 버전 할당 (드라이버 ID와 버전 지정)
smartthings edge:channels:assign 2084580d-47a0-4d62-abaf-cfd23cc27ff8 [version] -C c9de9c15-f241-4d15-85ef-7caa29eb3090

# 3. 기존 디바이스 삭제 (필요시)
smartthings devices:delete [device-id]

# 4. 기존 드라이버 삭제
smartthings edge:drivers:uninstall 07094234-bd8c-449c-9b10-ad8257ea5fa7

# 5. 드라이버 재설치 (채널 7번 선택)
echo "7" | smartthings edge:drivers:install a7af4f5b-3d45-4d1a-b0a8-d31f8d922e07
```

**참고**: 디바이스가 사용 중이면 드라이버를 삭제할 수 없으므로, 먼저 디바이스를 삭제해야 합니다.

## Architecture

### Core Components

1. **Driver Entry Point** (`src/init.lua`):
   - Implements SmartThings capability handlers (switch, switchLevel, etc.)
   - Manages per-device MQTT connections
   - Maps between MQTT messages and SmartThings events
   - Handles device lifecycle (added, init, removed, info_changed)

2. **MQTT Client** (`src/mqtt/init.lua`):
   - Custom minimal MQTT v3.1.1 implementation
   - Uses cosock for cooperative socket operations within SmartThings runtime
   - QoS 0 only, no TLS support (LAN-only design)
   - Key methods: `connect()`, `subscribe()`, `publish()`, `receive_iteration()`

3. **Configuration** (`config.yaml`):
   - Defines driver metadata and required permissions (LAN, discovery)
   - References device profile

4. **Device Profile** (`profiles/airpurifier.yaml`):
   - Defines SmartThings capabilities and user preferences
   - MQTT broker settings configured per-device via preferences

### Data Flow

1. **SmartThings → MQTT**: Capability commands trigger MQTT publishes to `{cmd_base}/*` topics
2. **MQTT → SmartThings**: Subscribed `{state_base}/*` topics update device states via capability events
3. **Connection Lifecycle**: MQTT connections are recreated when preferences change

### MQTT Topic Mapping

State topics (HA → SmartThings):
- `power` → switch capability
- `pm25` → dustSensor capability  
- `temp` → temperatureMeasurement capability
- `humidity` → relativeHumidityMeasurement capability
- `filter_life` → filterState capability

Command topics (SmartThings → HA):
- Power: `{cmd_base}/power` (on/off)
- Fan speed: `{cmd_base}/percentage` (0-100)
- Presets: `{cmd_base}/preset` (Silent/Standard/Medium/High)

## Key Implementation Details

- All user-facing strings and documentation are in Korean
- Device uses cooperative multitasking via cosock - avoid blocking operations
- MQTT keepalive is handled automatically with 60-second interval
- Virtual devices share the same driver instance but have separate MQTT connections
- No external Lua dependencies - uses only SmartThings runtime libraries