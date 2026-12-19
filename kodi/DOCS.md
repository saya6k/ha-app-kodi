# Kodi

> **실험적 초안 (WIP).** 아직 설치 가능한 릴리스가 아니며, HDMI/GBM/CEC/하드웨어
> 디코딩은 Phase 1–2에서 구현·검증할 예정입니다. 설계와 로드맵은 저장소의
> [PLAN.md](https://github.com/saya6k/ha-app-kodi/blob/main/PLAN.md)를 참고하세요.

Home Assistant OS(Raspberry Pi 5)에서 Kodi를 실행하는 앱입니다.

## 요구 사항 (목표)

- Home Assistant OS 18.x, Raspberry Pi 5 (`raspberrypi5-64`, aarch64)
- TV에 연결된 HDMI 케이블 (영상/오디오, HDMI-CEC 리모컨)
- 보호 모드(Protection mode) 해제 — 초안은 하드웨어 전체 접근(`full_access`)을
  사용합니다 (DRM/KMS, `/dev/cec*`, `/dev/snd`, `/dev/video19`, `/dev/input`).
- 미디어 파일은 `/media` 또는 `/share`에 두고 Kodi에서 소스로 추가합니다.

## 옵션 (초안)

| 옵션 | 기본값 | 설명 |
| --- | --- | --- |
| `hdmi_port` | `auto` | 사용할 HDMI 출력 (`auto`, `hdmi0`, `hdmi1`) |
| `audio_device` | (비움) | ALSA 출력 장치. 비우면 HDMI 자동 감지 |
| `cec_enabled` | `true` | HDMI-CEC 리모컨 사용 |
| `cec_port` | `auto` | CEC 어댑터 (`auto`, `cec0`, `cec1`) |
| `hardware_decode` | `auto` | 하드웨어 디코딩 (`auto`, `hevc`, `off`) |
| `webserver` | `true` | Kodi HTTP/JSON-RPC 서버 사용 |
| `webserver_port` | `8080` | Kodi HTTP/JSON-RPC 포트 |
| `log_level` | `info` | 앱 로그 수준 (`debug`, `info`) |
| `extra_args` | (없음) | Kodi 실행 인자 추가 |

## 데이터와 네트워크 저장소

- Kodi 프로필과 라이브러리 DB는 앱 데이터(`/data/.kodi`)에 저장됩니다.
- `/media`와 `/share`가 마운트됩니다.
- Home Assistant에서 **설정 → 시스템 → 저장소 → 네트워크 저장소 추가**로 만든 마운트 중
  용도가 **Media**인 것은 `/media/<이름>`, **Share**인 것은 `/share/<이름>` 경로로
  Kodi에서 바로 보입니다. 자격 증명은 Home Assistant(Supervisor)가 관리하므로 Kodi에
  따로 입력할 필요가 없습니다. Kodi의 파일 관리자/소스 추가에서 해당 경로를 선택하세요.
- 용도가 **Backup**인 마운트는 백업 전용이라 `/media`·`/share`에 노출되지 않습니다.
  Kodi 미디어로 쓰려면 같은 공유를 Media 또는 Share 용도로 추가하세요.

## 알려진 제약

- Raspberry Pi 5는 HEVC/H.265만 하드웨어 디코딩하며 H.264는 소프트웨어
  디코딩입니다. 4K H.264, Dolby Vision 등은 재생되지 않거나 성능이 부족할 수 있습니다.
- HA OS 호스트 콘솔/다른 앱과 DRM·CEC·ALSA 장치를 공유하므로 첫 버전은 실험적입니다.
- Kodi는 XBMC Foundation의 상표입니다. 이 앱은 독립적인 커뮤니티 프로젝트이며
  XBMC Foundation, Kodi, Home Assistant와 제휴하거나 보증받지 않습니다.
