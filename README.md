# Xiaomi Air Purifier 3H - SmartThings Edge Driver (MQTT Bridge)

**개발자**: CodeKirin  
**버전**: 1.0.0

## 📌 개요

Samsung SmartThings Edge Driver를 이용한 Xiaomi Air Purifier 3H MQTT 브릿지입니다.  
Home Assistant의 Xiaomi Miot 인티그레이션과 MQTT를 통해 SmartThings에서 공기청정기를 완벽하게 제어할 수 있습니다.

### 주요 기능
- ✅ 전원 ON/OFF 제어
- ✅ 팬 속도 조절 (0-100%)
- ✅ 모드 변경 (자동/야간/선호/팬)
- ✅ PM2.5 미세먼지 수치 표시
- ✅ 온도/습도 모니터링
- ✅ 필터 수명 확인
- ✅ 차일드락 제어
- ✅ 부저음 ON/OFF

## 🚀 설치 가이드

### 1. SmartThings 채널 가입 및 드라이버 설치

채널 정보:
- **채널명**: Xiaomi MQTT Bridge V3
- **채널 ID**: `c9de9c15-f241-4d15-85ef-7caa29eb3090`
- **드라이버 ID**: `2084580d-47a0-4d62-abaf-cfd23cc27ff8`

> 초대 링크는 SmartThings Developer Workspace에서 생성이 필요합니다.

### 2. SmartThings 앱에서 기기 추가

1. SmartThings 앱 실행
2. 기기 추가 → **주변 검색(Scan Nearby)**
3. **Xiaomi Air Purifier (MQTT)** 가상 기기 선택
4. 기기 설정에서 MQTT 브로커 정보 입력

## ⚙️ MQTT 설정

### 기기 설정 (Preferences)

SmartThings 앱에서 기기 설정 진입:

| 항목                   | 설명                 | 예시             |
| ---------------------- | -------------------- | ---------------- |
| **Broker Host**        | MQTT 브로커 IP 주소  | `192.168.1.100`  |
| **Broker Port**        | MQTT 포트            | `1883`           |
| **Username**           | MQTT 사용자명 (선택) | `homeassistant`  |
| **Password**           | MQTT 비밀번호 (선택) | `password`       |
| **State base topic**   | 상태 수신 기본 토픽  | `st/air/office`  |
| **Command base topic** | 명령 발송 기본 토픽  | `cmd/air/office` |
| **MQTT QoS**           | 서비스 품질 수준     | `0`              |

### MQTT 토픽 구조

#### 상태 토픽 (Home Assistant → SmartThings)
- `{state_base}/power` - 전원 상태 (on/off)
- `{state_base}/pm25` - PM2.5 수치
- `{state_base}/temp` - 온도 (℃)
- `{state_base}/humidity` - 습도 (%)
- `{state_base}/filter_life` - 필터 수명 (%)
- `{state_base}/preset` - 현재 모드
- `{state_base}/buzzer` - 부저 상태 (on/off)
- `{state_base}/child_lock` - 차일드락 상태 (on/off)
- `{state_base}/fan_level` - 팬 레벨 (1-3)

#### 명령 토픽 (SmartThings → Home Assistant)
- `{cmd_base}/power` - 전원 제어 (on/off)
- `{cmd_base}/percentage` - 팬 속도 (0-100)
- `{cmd_base}/preset` - 모드 변경 (Auto/Silent/Favorite/Fan)
- `{cmd_base}/buzzer` - 부저 제어 (on/off)
- `{cmd_base}/child_lock` - 차일드락 제어 (on/off)

## 🏠 Home Assistant 설정

### Xiaomi Miot 인티그레이션 설정

```yaml
# configuration.yaml
xiaomi_miot:
  username: your_mi_account
  password: your_mi_password
  server_country: kr
```

### MQTT 자동화 예시

#### 1. 전원 제어 자동화

```yaml
# 전원 ON 자동화
alias: "Air Purifier - Power On"
trigger:
  - platform: mqtt
    topic: cmd/air/office/power
    payload: "on"
action:
  - service: fan.turn_on
    target:
      entity_id: fan.xiaomi_air_purifier_3h

# 전원 OFF 자동화
alias: "Air Purifier - Power Off"
trigger:
  - platform: mqtt
    topic: cmd/air/office/power
    payload: "off"
action:
  - service: fan.turn_off
    target:
      entity_id: fan.xiaomi_air_purifier_3h
```

#### 2. 모드 변경 자동화

```yaml
alias: "Air Purifier - Mode Change"
trigger:
  - platform: mqtt
    topic: cmd/air/office/preset
action:
  - choose:
    - conditions:
        - condition: template
          value_template: "{{ trigger.payload == 'Auto' }}"
      sequence:
        - service: fan.set_preset_mode
          target:
            entity_id: fan.xiaomi_air_purifier_3h
          data:
            preset_mode: Auto
    - conditions:
        - condition: template
          value_template: "{{ trigger.payload == 'Silent' }}"
      sequence:
        - service: fan.set_preset_mode
          target:
            entity_id: fan.xiaomi_air_purifier_3h
          data:
            preset_mode: Silent
    - conditions:
        - condition: template
          value_template: "{{ trigger.payload == 'Favorite' }}"
      sequence:
        - service: fan.set_preset_mode
          target:
            entity_id: fan.xiaomi_air_purifier_3h
          data:
            preset_mode: Favorite
```

#### 3. 팬 속도 조절 자동화

```yaml
alias: "Air Purifier - Fan Speed Control"
trigger:
  - platform: mqtt
    topic: cmd/air/office/percentage
action:
  - service: fan.set_percentage
    target:
      entity_id: fan.xiaomi_air_purifier_3h
    data:
      percentage: "{{ trigger.payload | int }}"
```

#### 4. 상태 발행 자동화

```yaml
# PM2.5 상태 발행
alias: "Publish PM2.5 Status"
trigger:
  - platform: state
    entity_id: sensor.xiaomi_air_purifier_3h_pm2_5
action:
  - service: mqtt.publish
    data:
      topic: st/air/office/pm25
      payload: "{{ states('sensor.xiaomi_air_purifier_3h_pm2_5') }}"

# 온도 상태 발행
alias: "Publish Temperature"
trigger:
  - platform: state
    entity_id: sensor.xiaomi_air_purifier_3h_temperature
action:
  - service: mqtt.publish
    data:
      topic: st/air/office/temp
      payload: "{{ states('sensor.xiaomi_air_purifier_3h_temperature') }}"

# 전원 상태 발행
alias: "Publish Power Status"
trigger:
  - platform: state
    entity_id: fan.xiaomi_air_purifier_3h
action:
  - service: mqtt.publish
    data:
      topic: st/air/office/power
      payload: "{{ 'on' if is_state('fan.xiaomi_air_purifier_3h', 'on') else 'off' }}"
```

#### 5. 차일드락 제어 자동화

```yaml
alias: "Air Purifier - Child Lock Control"
trigger:
  - platform: mqtt
    topic: cmd/air/office/child_lock
action:
  - service: "xiaomi_miot.set_property"
    data:
      entity_id: fan.xiaomi_air_purifier_3h
      siid: 7
      piid: 1
      value: "{{ 1 if trigger.payload == 'on' else 0 }}"
```

#### 6. 부저 제어 자동화

```yaml
alias: "Air Purifier - Buzzer Control"
trigger:
  - platform: mqtt
    topic: cmd/air/office/buzzer
action:
  - service: "xiaomi_miot.set_property"
    data:
      entity_id: fan.xiaomi_air_purifier_3h
      siid: 13
      piid: 1
      value: "{{ 1 if trigger.payload == 'on' else 0 }}"
```

## 🔧 문제 해결

### 드라이버 업데이트 방법

```bash
# 1. 드라이버 패키징
smartthings edge:drivers:package

# 2. 채널에 최신 버전 할당
smartthings edge:channels:assign [channel-id]

# 3. 기존 디바이스 삭제 (필요시)
smartthings devices:delete [device-id]

# 4. 기존 드라이버 삭제
smartthings edge:drivers:uninstall [hub-id]

# 5. 드라이버 재설치
echo "7" | smartthings edge:drivers:install [hub-id]
```

### 로그 확인

```bash
# 실시간 로그 모니터링
smartthings edge:drivers:logcat [hub-id] --all
```

### 자주 묻는 질문

**Q: 가상 기기가 생성되지 않아요**  
A: 드라이버 설치 후 SmartThings 앱에서 "주변 검색"을 실행하세요.

**Q: MQTT 연결이 안 돼요**  
A: 브로커 IP와 포트가 정확한지, 방화벽 설정을 확인하세요.

**Q: PM10 값이 PM2.5와 같게 나와요**  
A: Xiaomi Air Purifier 3H는 PM2.5 센서만 있어서 PM10에도 같은 값을 표시합니다.

## 📝 라이선스

MIT License

## 🤝 기여

문제 신고 및 기능 제안은 GitHub Issues를 이용해주세요.

---

**개발자**: CodeKirin  
**GitHub**: [xiaomi-airpurifier-composite](https://github.com/CodeKirin/xiaomi-airpurifier-composite)  
**SmartThings 채널**: [초대 링크](https://api.smartthings.com/invitation-web/accept?id=a1a83bea-6f2b-4a02-82d9-ed4451bd537e)