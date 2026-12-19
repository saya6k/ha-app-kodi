# ha-app-kodi SPEC

- 버전: 0.1-draft (2026-12-19)
- 상태: 설계 초안 — 구현/빌드/설치 전
- 관련 문서: [PLAN.md](PLAN.md) (단계별 계획), [poc/RESULTS.md](poc/RESULTS.md) (HA Pi 5 실측),
  [kodi/DOCS.md](kodi/DOCS.md) (사용자 문서 초안)

## 1. 목적과 범위

Home Assistant OS(HAOS)의 **App(Supervisor 컨테이너)** 으로 Kodi를 실행해,
HDMI로 연결된 TV에서 미디어 센터로 사용할 수 있게 한다.

### 필수 요구사항

| ID | 요구사항 |
| --- | --- |
| R1 | HDMI 영상 출력: X11/Wayland 없이 KMS/DRM GBM + EGL/GLES(V3D) |
| R2 | HDMI 오디오 출력: ALSA HDMI PCM |
| R3 | HDMI-CEC 리모컨 입력(탐색/선택/재생/뒤로) |
| R4 | 하드웨어 디코딩: Raspberry Pi 5 `rpi-hevc-dec`를 이용한 HEVC/H.265 4K |
| R5 | 입력: CEC, USB 리모컨/키보드, LAN 원격 제어(HTTP/JSON-RPC, EventServer) |
| R6 | 데이터 영속화: Kodi 프로필/DB를 `/data`에 저장, HA 백업에 포함 |
| R7 | Home Assistant Network Storage 공유: `usage: share`/`media` 마운트를 Kodi에서 경로로 접근 |
| R8 | HA App 수명주기 준수: 설치/시작/정지/재시작/업데이트/백업, 옵션 스키마와 번역 |
| R9 | HA OS Pi 5에서 기존 앱(특히 Assist Satellite/LVA)과 공존 |

### 비목표 (초기 버전)

- DRM 콘텐츠, Dolby Vision, HDR10+ 등 인증/독점 포맷
- Pi 5 이외 하드웨어 최적화(후보: generic-aarch64, amd64/VAAPI)
- Kodi 자체에 Assist/LVA 기능을 내장하는 것
- HA Core의 Kodi 통합을 대체하는 것 (선택적 연동은 Phase 4)
- Kodi 사용자 데이터 마이그레이션 도구

## 2. 용어

- **HAOS**: Home Assistant OS. 불변 호스트 + Supervisor + Docker 앱 컨테이너 구조.
- **App**: HA 애드온(현재 명칭 App). Supervisor가 컨테이너로 관리.
- **LVA**: OHF-Voice Linux Voice Assistant. HA OS에서는 Assist Satellite 앱으로 실행 가능.
- **Network Storage / Mount**: HA 설정(설정 → 시스템 → 저장소 → 네트워크 저장소 추가)으로
  Supervisor가 마운트하는 SMB/CIFS·NFS·디스크. `usage`는 `backup`, `media`, `share`.
- **GBM**: Generic Buffer Management. KMS/DRM 기반 Kodi 렌더링 경로.
- **V4L2 Request API**: Pi 5 HEVC 하드웨어 디코더(`rpi-hevc-dec`)를 사용하기 위한 stateless
  미디어 API. rpi-ffmpeg 패치가 필요하다.

## 3. 기준 환경 (실측)

2026-12-19 HA Pi 5 (`homeassistant.local`, HA_IP)에서 읽기 전용으로 확인했다.
상세는 [poc/RESULTS.md](poc/RESULTS.md).

| 항목 | 값 |
| --- | --- |
| HA OS / 커널 | 18.5, `6.18.59-haos-raspi`, `raspberrypi5-64` (aarch64) |
| DRM/GPU | `/dev/dri/card0` = `v3d` (+ `renderD128`), `/dev/dri/card1` = `vc4-drm` (`HDMI-A-1`, `HDMI-A-2`, writeback) |
| HEVC 디코더 | `/dev/video19` = `rpi-hevc-dec` |
| CEC | `/dev/cec0`, `/dev/cec1` |
| ALSA | `card0`/`card1`, `pcmC0D0p`/`pcmC1D0p` (HDMI 출력 2개, 입력 없음) |
| 입력 | `/dev/input/event0..4`, `/dev/input/mice` |
| HA 오디오 | 입력 없음, 출력 `Dummy Output` (USB 마이크/스피커 연결 시 변동) |
| Supervisor 마운트 | `NAS_Backup` (cifs, `usage: backup`, `user_path: null`), `Temp` (cifs, `usage: share`, `user_path: /share/Temp`, active) |

HA OS 제약:

- 호스트 패키지 설치 불가, 공식 Kodi 앱 없음 → 컨테이너 안에서 모든 사용자 공간 제공.
- `config.yaml` 하드웨어 키: `devices`(경로 목록), `udev`, `video`, `audio`(HA PulseAudio),
  `uart`, `usb`, `gpio`, `kernel_modules`, `full_access`(Protection mode off, `devices`/
  `uart`/`usb`/`gpio`와 동시 사용 시 무시), `host_network`, `privileged`, `host_dbus`.
- `host_pid`는 S6 overlay 이미지에서 사용 불가.

## 4. 시스템 아키텍처

### 4.1 컨테이너 구성

```text
HAOS Supervisor
└─ App: kodi  (base-debian:trixie, S6, init:false)
   ├─ /dev/dri/card1 (vc4-drm) + card0/renderD128 (v3d) → Kodi GBM/EGL/GLES
   ├─ /dev/video19 (rpi-hevc-dec) → FFmpeg V4L2 Request / Kodi DRM PRIME
   ├─ /dev/cec0 | /dev/cec1 → libcec
   ├─ /dev/snd/pcmC?D0p → ALSA HDMI
   ├─ /dev/input/* + /run/udev → libinput
   ├─ /data/.kodi → 프로필·DB·로그 (앱 백업 포함)
   ├─ /media/<name> → HA Network Storage (usage: media)
   ├─ /share/<name> → HA Network Storage (usage: share)
   └─ host_network: Kodi HTTP/JSON-RPC 8080, EventServer 9777/udp, UPnP/zeroconf
```

- Kodi는 HA PulseAudio(`audio: true`)를 쓰지 않고 ALSA HDMI를 직접 사용한다.
  Assist Satellite 앱은 HA PulseAudio + USB 마이크/스피커를 사용하므로 출력 장치를
  분리하면 충돌이 없다. 같은 HDMI 장치를 공유해야 하는 경우는 Phase 3 이후 과제다.
- 컨테이너는 HAOS 커널 드라이버를 그대로 사용한다(커널/펌웨어 자체를 넣지 않음).

### 4.2 프로세스/서비스 수명주기

```text
Supervisor 컨테이너 시작 (init:false → /init S6)
└─ s6-rc service `kodi` (longrun, dependencies.d/base)
   1. 옵션 로드: /data/options.json (bashio::config)
   2. /data/.kodi 디렉터리 준비, 첫 실행 시 설정 시드(§6.3)
   3. 런타임 환경(장치 선택, CEC, HDMI/ALSA 옵션) 구성
   4. exec /usr/lib/kodi/kodi.bin --standalone --windowing=gbm [인자]
   5. 종료 시그널: Kodi 정상 종료 대기, 필요 시 CEC/TV 상태 정리(§6.4)
```

- 앱 정지는 Supervisor가 SIGTERM 후 `timeout`(기본 10초, 필요 시 상향) 내 종료를 요구한다.
- Kodi가 비정상 종료하면 S6 서비스 정책에 따라 재시작한다. 크래시 루프 시 로그를 남긴다.

## 5. Home Assistant Network Storage 공유 (조사 결과)

### 5.1 Supervisor 마운트 동작

HA의 네트워크 저장소는 HA Core가 아니라 **Supervisor `/mounts`** 가 관리하며,
`usage` 값에 따라 컨테이너에 노출되는 경로가 정해진다(Supervisor `mount.py` 기준).

| `usage` | 컨테이너 경로 (`user_path`) | HA 앱 매핑 | 비고 |
| --- | --- | --- | --- |
| `media` | `/media/<mount name>` | `map: media` | HA 미디어 브라우저와 공유 |
| `share` | `/share/<mount name>` | `map: share` | HA와 앱이 공유하는 파일 |
| `backup` | 없음 (`null`) | 불가(직접 경로 없음) | Supervisor/Core 백업 전용 (`default_backup_mount` 등) |

- 실측(`/api/mounts`): `Temp`는 `usage: share`, `user_path: /share/Temp`로 active이고
  HA SSH 앱 컨테이너의 `/share/Temp`에서 실제 내용(약 595 GB 여유)이 보였다.
- `NAS_Backup`은 `usage: backup`으로 `user_path`가 없어 `/share`·`/media`에
  노출되지 않는다.

### 5.2 Kodi 앱 요구사항

- `config.yaml`에 `map: - media: rw` 와 `- share: rw`를 유지한다.
  → 별도 인증/마운트 구현 없이 HA UI에서 추가한 네트워크 저장소(`media`/`share`)가
  Kodi 컨테이너의 `/media/<name>`, `/share/<name>`로 자동으로 보인다.
- 자격 증명은 HA Supervisor가 보관한다. Kodi 앱은 SMB/NFS 비밀번호를 저장하지 않는다.
- `read_only` 마운트는 Supervisor가 읽기 전용으로 마운트하므로 Kodi에서도 쓰기가
  거부된다. `mount.state`가 `active`가 아니면 경로가 비어 있을 수 있다.
- 사용자는 Kodi의 소스 추가에서 `/media/<name>/...`, `/share/<name>/...`를 선택하거나,
  Phase 3에서 이를 자동 감지해 Kodi 미디어 소스로 시드하는 기능을 검토한다
  (Kodi `sources.xml` 또는 JSON-RPC `Files.AddMedia` 사용; 사용자 기존 소스는 보존).
- `usage: backup` 마운트는 Kodi 미디어 경로로 직접 공유할 수 없다. 필요하면 HA에서
  같은 서버/공유를 `usage: media` 또는 `share`로 별도 마운트한다(Supervisor 제약).
- `usage: backup` 마운트를 Kodi에 노출하려고 앱이 직접 마운트하거나 Supervisor API로
  우회하지 않는다(자격 증명·마운트 수명주기는 Supervisor 책임).
- Kodi 자체의 SMB/NFS/UPnP 클라이언트도 사용할 수 있지만, 이 프로젝트의 기본
  경로는 HA Network Storage 공유(`/media`, `/share`)이다.

### 5.3 검증 기준

- HA에서 `usage: share` 마운트 추가 → Kodi 컨테이너 `/share/<name>`에 파일 표시 및 재생.
- HA에서 `usage: media` 마운트 추가 → Kodi 컨테이너 `/media/<name>`에 파일 표시 및 재생.
- 마운트 중지/비활성 시 Kodi가 크래시하지 않고 소스만 비어 있음.
- `read_only: true` 마운트에서 Kodi 쓰기 시도가 실패하고, 읽기는 정상.

### 5.4 Kodi 미디어 소스 경로 원칙

Kodi는 미디어를 "마운트"해서 재생하는 것이 아니라 **소스 경로**를 읽는다. 이 앱에서
소스 경로는 컨테이너 내부 경로를 기준으로 하며, 호스트 경로(`/mnt/data/...`)나
Supervisor 내부 경로를 쓰지 않는다.

| 경로 | 성격 | Kodi 사용 원칙 |
| --- | --- | --- |
| `/media/<name>` | HA Network Storage `usage: media` | **미디어 라이브러리 기본 루트**(영화/드라마/음악) |
| `/share/<name>` | HA Network Storage `usage: share` | 공유 파일/녹화/다운로드 등 미디어 보조 경로 |
| `/data/.kodi` | 앱 전용 데이터 | Kodi 프로필·DB·썸네일·로그 전용. 미디어 저장 경로로 쓰지 않음 |
| `/data` | 앱 전용 데이터 | 영속 데이터. HA 백업에 포함(캐시 제외 검토) |
| `smb://`, `nfs://`, `upnp://` 등 | Kodi VFS 원격 소스 | Kodi가 직접 접속(OS 마운트 아님). 자격 증명은 Kodi 프로필에 저장됨 |

- Kodi `sources.xml`에는 `/media/...`, `/share/...` 컨테이너 경로를 기록한다.
- 같은 공유를 Kodi VFS로 직접 접속하는 것도 가능하지만, 기본 정책은 HA Supervisor
  마운트(`/media`, `/share`)를 통한 단일 경로 사용이다.
- 마운트 이름은 HA에서 붙인 `<name>`을 그대로 사용한다(예: `/share/Temp`).

## 6. HA App 계약

### 6.1 `config.yaml` (초안 확정안)

| 키 | 값 | 근거 |
| --- | --- | --- |
| `name` / `slug` / `version` | `Kodi` / `kodi` / 릴리스 버전 | HA 앱 메타데이터 |
| `stage` | `experimental` | 초기 단계 |
| `arch` | `[aarch64]` | HA Pi 5 |
| `machine` | `[raspberrypi5-64]` | 검증 대상 한정 |
| `init` | `false` | HA S6 이미지 사용 |
| `startup` / `boot` | `application` / `auto` | HA Core/서비스 뒤 시작, OS 부팅 시 자동 |
| `host_network` | `true` | Kodi 8080/9777, UPnP/zeroconf, LAN 원격 |
| `udev` | `true` | 호스트 udev DB (`/run/udev`) 읽기 전용 |
| `full_access` | `true` (프로토타입) | DRM master, CEC, ALSA, V4L2, input. Protection mode off 필요. Phase 3 최소 권한 검토 |
| `map` | `media: rw`, `share: rw` | Network Storage 공유, 미디어 접근 |
| `audio` | 미사용(false) | Kodi는 ALSA 직접, HA PulseAudio는 LVA 앱용 |

### 6.2 옵션/스키마

| 옵션 | 타입/기본값 | 의미 |
| --- | --- | --- |
| `hdmi_port` | `auto\|hdmi0\|hdmi1` = `auto` | 사용할 DRM 커넥터/HDMI 포트(`HDMI-A-1`/`HDMI-A-2` 매핑은 Phase 0에서 확정) |
| `audio_device` | `str?` = `""` | ALSA 출력 장치. 비우면 HDMI PCM 자동 감지 |
| `cec_enabled` | `bool` = `true` | libcec 사용 |
| `cec_port` | `auto\|cec0\|cec1` = `auto` | CEC 어댑터 선택 |
| `hardware_decode` | `auto\|hevc\|off` = `auto` | HEVC HW 디코드 사용/비활성 |
| `webserver` | `bool` = `true` | Kodi HTTP/JSON-RPC |
| `webserver_port` | `int(1,65535)` = `8080` | Kodi HTTP/JSON-RPC 포트 |
| `log_level` | `debug\|info` = `info` | 앱 로그 수준 |
| `extra_args` | `str?` = `""` | 추가 Kodi 인자(공백 분리) |

- 옵션 변경 시 앱 재시작 후 반영. translations(`en`, `ko`)의 이름/설명 키는 옵션과 1:1.
- `hdmi_port`/`cec_port`/`audio_device`의 실제 장치 매핑은 Phase 0 실측으로 확정한다.

### 6.3 Kodi 프로필/설정 시드

- `HOME=/data`, 프로필은 `/data/.kodi`.
- 첫 실행 시(또는 관리 대상 키가 없을 때) 다음을 옵션에 맞게 시드한다. 기존 사용자
  설정은 덮어쓰지 않는다.
  - `userdata/guisettings.xml`: 오디오 출력 장치(ALSA HDMI), CEC 활성/어댑터,
    하드웨어 디코딩, 웹서버 활성/포트/바인딩(`0.0.0.0`), 화면 출력 관련 설정.
  - `userdata/advancedsettings.xml`: 필요한 경우 비디오/오디오/네트워크 튜닝.
- 옵션 변경 시 시드된 키만 갱신하는 방식을 우선 검토하고, Kodi가 실행 중일 때는
  JSON-RPC/재시작 정책을 명시한다.
- 로그: `/data/.kodi/temp/kodi.log`, 앱 stdout/stderr는 HA 앱 로그로 전달.

### 6.4 종료/대기 동작

- SIGTERM 시 Kodi 정상 종료를 기다린다(Supervisor `timeout` 범위 내).
- CEC TV 전원 정책(선택): TV가 꺼지면 앱 정지/대기할지, HA 앱은 유지할지 Phase 3에서 결정.
- 컨테이너 종료 후 재시작 시 DRM/CEC 장치 재획득과 프로필 무결성 보장.

## 7. 미디어/하드웨어 세부 설계

### 7.1 디스플레이 (HDMI/GBM)

- `vc4-drm` KMS + `v3d` EGL/GLES. Kodi `--windowing=gbm`.
- `hdmi_port`로 커넥터 선택. `auto`는 연결된(connected) HDMI 커넥터 우선.
- HAOS 호스트 콘솔/fbcon의 DRM master 점유 여부를 Phase 0에서 확인하고, 필요 시
  Kodi 시작 전 master 획득/콘솔 정리 절차를 둔다.
- 해상도/주사율/EDID는 Kodi와 커널 KMS에 맡기고, HDR 출력은 Phase 2에서 검증한다.

### 7.2 하드웨어 디코딩

- Pi 5: HEVC/H.265 하드웨어 디코드(`/dev/video19`, `rpi-hevc-dec`, V4L2 Request API).
- H.264: 하드웨어 디코더 없음 → 소프트웨어 디코딩(1080p 목표, 4K는 비권장).
- Kodi/FFmpeg는 rpi-ffmpeg의 V4L2 Request 패치와 DRM PRIME 출력을 사용하는 빌드가
  필요하다. 런타임 후보:
  - A: LibreELEC Pi 5 사용자 공간(Kodi + rpi-ffmpeg + Mesa + libcec)을 컨테이너화
  - B: Debian trixie + 직접 빌드한 rpi-ffmpeg/Kodi
- `hardware_decode=off`는 소프트웨어 디코딩 폴백. `auto`는 디바이스/빌드 지원 시 활성.
- 검증: 4K HEVC 8/10-bit 샘플, Kodi 디버그 OSD의 하드웨어 디코드 표시,
  `/dev/video19` 사용, CPU 사용률/드롭프레임 측정.

### 7.3 오디오

- Kodi 출력: ALSA HDMI(`pcmC0D0p`/`pcmC1D0p`). `hdmi_port`와 같은 물리 HDMI 포트의
  PCM을 우선 선택하고, `audio_device`로 수동 지정 가능.
- card index는 부팅 순서에 따라 변할 수 있으므로 card 이름/경로 기반 감지 + 수동
  override를 둔다. Phase 0에서 `/proc/asound/cards`와 HDMI 포트 매핑을 확정한다.
- LVA Assist Satellite 앱은 HA PulseAudio(`audio: true`)로 USB 마이크/스피커 사용.
  Kodi는 `audio: true`를 쓰지 않아 PulseAudio 점유를 피한다.

### 7.4 HDMI-CEC

- libcec + Linux CEC(`/dev/cec0`, `/dev/cec1`).
- `cec_port`로 어댑터 선택(`auto`: `hdmi_port`와 같은 물리 포트 우선).
- TV 리모컨 입력(방향/확인/뒤로/재생 등)을 Kodi가 수신.
- CEC 어댑터는 독점 사용이므로 다른 프로세스(`cec-follower` 등)와 충돌하지 않아야 한다.
- Phase 0에서 `cec-ctl`로 물리 포트 매핑과 리모컨 수신을 확인한다.

### 7.5 입력/원격 제어

- 로컬: `/dev/input/*` + `udev`, libinput (USB 리모컨/키보드/마우스).
- LAN: `host_network: true`로 Kodi HTTP/JSON-RPC(`8080/tcp`), EventServer(`9777/udp`),
  UPnP/zeroconf. HAOS의 다른 서비스와 포트 충돌 시 옵션으로 변경.
- CEC 리모컨이 기본 사용자 인터페이스이며, Kodi 공식 리모컨 앱을 보조로 지원한다.

### 7.6 Network Storage 공유

- §5 참조. `map: media:rw, share:rw`로 `/media/<name>`, `/share/<name>` 접근.
- 앱은 자체 SMB/NFS 마운트를 수행하지 않는다(자격 증명/마운트 수명주기는 Supervisor 책임).
- Kodi 소스 경로는 `/media/...`와 `/share/...`를 사용한다. 선택적으로 Phase 3에서
  활성 마운트를 감지해 Kodi 소스를 자동 제안/시드한다.

## 8. 보안/권한

- 초안은 `full_access: true`(Protection mode off 필요)로 하드웨어 전체 접근.
- Phase 3에서 `devices`(`/dev/dri/*`, `/dev/cec*`, `/dev/snd/*`, `/dev/video19`,
  `/dev/input/*`), `udev`, `video`, `privileged` 최소 조합으로 축소 가능한지 검증하고,
  불가한 항목과 사유를 문서화한다. AppArmor 프로파일 적용도 검토한다.
- 앱은 HA 토큰/네트워크 저장소 자격 증명을 저장하지 않는다. `hassio_api`는 기본 불필요.
- 보안 등급 영향(Supervisor security rating)을 DOCS에 명시한다.

### 8.1 HA 사용자/인증/권한과의 공유 범위

Kodi 앱은 HA의 사용자 풀이나 다른 앱의 권한을 자동으로 상속하지 않는다. Supervisor는
앱마다 별도 컨테이너·계정·권한 집합을 부여한다.

| 항목 | 공유 여부 | 설명/정책 |
| --- | --- | --- |
| HA 사용자 계정/로그인(People, Users) | 기본 공유 안 함 | Kodi 프로필/잠금은 Kodi 자체 프로필(`/data/.kodi`)로 관리. HA 계정과 자동 SSO 없음 |
| HA `auth_api` 자격 증명 검증 | 선택(미사용) | 앱이 `auth_api: true`일 때 Supervisor `/auth`로 HA 사용자명/비밀번호를 검증할 수 있으나, Kodi 프로필 잠금과 연결하려면 별도 Kodi 애드온/스크립트 개발 필요 |
| `homeassistant_api` (Core API 프록시) | 미사용(false) | 켜면 앱이 HA 관리자로 동작하므로 보안상 기본 비활성. 필요 시 HA가 Kodi를 제어하는 공식 Kodi 연동(JSON-RPC)을 HA 쪽에서 구성 |
| `hassio_api` / `hassio_role` | 미사용(false) | `/mounts` API 조회는 `manager` 역할이 필요해 보안 등급이 낮아짐. `/media`·`/share` 파일시스템 경로와 `/proc/self/mountinfo`로 충분하므로 API 권한 불필요 |
| Linux capabilities / `privileged` | 앱별 독립 | 다른 앱(Assist Satellite 등)의 권한을 물려받지 않음. Kodi 앱 자체의 `full_access`(초안) 또는 Phase 3의 `devices`/`udev`/`privileged` 조합으로만 부여 |
| HA 오디오(PulseAudio, `audio: true`) | 선택(미사용) | 기본은 ALSA HDMI 직접 사용. 필요 시 `audio: true`로 HA 오디오 장치를 공유할 수 있으나 LVA Assist Satellite 앱과 출력 장치 공유 정책을 별도 설계해야 함 |
| Network Storage 자격 증명/uid·gid | Supervisor가 관리 | Kodi 앱은 마운트된 경로만 사용. 마운트 소유권/읽기 전용은 Supervisor 마운트 옵션을 따르고, 앱 컨테이너는 root로 실행되어 접근 |
| HA 장기 액세스 토큰 | 기본 저장 안 함 | Kodi 내부 HA 연동 애드온이 필요하면 해당 애드온 설정(=`/data/.kodi`)에 최소 권한 토큰을 두는 방안을 별도 검토. 앱 `config.yaml`/옵션에는 두지 않음 |

## 9. 검증 및 인수 기준

### Phase 0 (프로브)

- [ ] 컨테이너에서 `/dev/dri/card1` DRM master 획득/GBM 출력 성공
- [ ] `HDMI-A-1/2` ↔ `/dev/cec0/1` ↔ ALSA `card0/1` 물리 포트 매핑 확정
- [ ] `/dev/video19`로 HEVC 디코드 성공 및 CPU 사용률 측정
- [ ] `/dev/cec*`로 TV 리모컨 수신, `/dev/snd`로 HDMI 재생

### Phase 1 (최소 동작)

- [ ] HA 앱 설치/시작 후 TV에 Kodi GBM 화면 표시
- [ ] CEC 리모컨 탐색/선택/뒤로 동작
- [ ] HDMI 오디오 재생
- [ ] JSON-RPC 8080/EventServer 9777 원격 제어
- [ ] `/data/.kodi` 재시작 후 유지, 앱 중지/재시작 정상
- [ ] `/share/<name>`, `/media/<name>`의 HA Network Storage 파일 재생

### Phase 2 (미디어 품질)

- [ ] 4K HEVC 8/10-bit 하드웨어 디코딩, 드롭프레임 0, 낮은 CPU 사용률
- [ ] H.264 1080p 소프트웨어 디코딩 정상
- [ ] HDMI 오디오/AV sync, 주사율 전환, 한글 자막

### 공통

- [ ] `config.yaml` 옵션/스키마/번역 일치, HA 앱 로그/헬스체크 정상
- [ ] HA 백업 포함/제외 동작 확인, HAOS 재부팅 후 자동 시작

## 10. 열린 질문과 결정 로그

| 항목 | 상태 | 비고 |
| --- | --- | --- |
| Kodi 런타임 A(LibreELEC 파생) vs B(Debian 직접 빌드) | 미정 | Phase 1 결정 기준은 PLAN.md §4 |
| HDMI-A-1/2와 cec0/1, ALSA card0/1 매핑 | 미확인 | Phase 0 실측 필요 |
| DRM master/콘솔 점유 | 미확인 | Phase 0 실측 필요 |
| Kodi 소스 자동 시드(Network Storage) | 보류 | Phase 3 선택 기능 |
| `full_access` 최소 권한 대체 | 보류 | Phase 3 |
| 대상 TV HDMI 포트 | 사용자 확인 필요 | HDMI0/HDMI1 |
| USB 마이크/스피커(LVA)와 오디오 분리 | 기본 분리 가정 | 필요 시 PulseAudio/dmix 검토 |
