# ha-app-kodi SPEC

- 버전: 0.3-draft (2026-12-21)
- 상태: 설계 초안 — 구현/빌드/설치 전
- 문서 역할: 이 SPEC은 **무엇을 만들고 어떤 계약을 지키는지**를 정의한다. 순서·런타임 후보 비교·
  리스크는 [PLAN.md](PLAN.md), HA Pi 5 실측값은 [poc/RESULTS.md](poc/RESULTS.md),
  사용자 문서는 [kodi/DOCS.md](kodi/DOCS.md)에 둔다.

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
| R5 | 입력: CEC, USB 리모컨/키보드, LAN 원격 제어(인증된 HTTP/JSON-RPC) |
| R6 | 데이터 영속화: 설정은 `app_config`(`/config`), 애드온·DB는 `/data`에 저장. HA 백업에는 설정과 DB 포함 |
| R7 | Home Assistant Network Storage 공유: `usage: share`/`media` 마운트를 Kodi에서 경로로 접근 |
| R8 | HA App 수명주기 준수: 설치/시작/정지/재시작/업데이트/백업, 옵션 스키마와 번역 |
| R9 | HA OS Pi 5에서 기존 앱(특히 Assist Satellite/LVA)과 공존 |
| R10 | LAN 노출 최소화: 인증 없는 원격 제어 표면을 기본으로 열지 않음(§8) |

### 비목표 (초기 버전)

- DRM 콘텐츠, Dolby Vision, HDR10+ 등 인증/독점 포맷
- Pi 5 이외 하드웨어 최적화(후보: generic-aarch64, amd64/VAAPI)
- Kodi 자체에 Assist/LVA 기능을 내장하는 것
- HA Core의 Kodi 통합을 대체하는 것 (HA 쪽 통합 구성은 Phase 1에서 검증만 함)
- Kodi 사용자 데이터 마이그레이션 도구
- HDMI 출력 포트 선택(두 포트 동시 연결) — §7.1

## 2. 용어

- **HAOS**: Home Assistant OS. 불변 호스트 + Supervisor + Docker 앱 컨테이너 구조.
- **App**: HA 애드온(현재 명칭 App). Supervisor가 컨테이너로 관리.
- **LVA**: OHF-Voice Linux Voice Assistant. HA OS에서는 Assist Satellite 앱으로 실행 가능.
- **Network Storage / Mount**: HA 설정(설정 → 시스템 → 저장소 → 네트워크 저장소 추가)으로
  Supervisor가 마운트하는 SMB/CIFS·NFS·디스크. `usage`는 `backup`, `media`, `share`.
- **GBM**: Generic Buffer Management. KMS/DRM 기반 Kodi 렌더링 경로.
- **V4L2 Request API**: Pi 5 HEVC 하드웨어 디코더(`rpi-hevc-dec`)를 사용하기 위한 stateless
  미디어 API. Pi 패치가 들어간 FFmpeg(rpi-ffmpeg)가 필요하다.
- **rpt 패키지**: Raspberry Pi apt 저장소(`archive.raspberrypi.com/debian`)의 Pi 패치 빌드.
  버전 접미사 `+rpt`, epoch `3:`.

## 3. 기준 환경 (실측)

2026-12-19 HA Pi 5 (`homeassistant.local`)에서 읽기 전용으로 확인했다.
상세는 [poc/RESULTS.md](poc/RESULTS.md).

| 항목 | 값 |
| --- | --- |
| HA OS / 커널 | 18.5, `6.18.59-haos-raspi`, `raspberrypi5-64` (aarch64) |
| DRM/GPU | `/dev/dri/card0` = `v3d` (+ `renderD128`), `/dev/dri/card1` = `vc4-drm` (`HDMI-A-1`, `HDMI-A-2`, writeback) |
| HEVC 디코더 | `/dev/video19` = `rpi-hevc-dec` |
| CEC | `/dev/cec0`, `/dev/cec1` |
| ALSA | `card0`/`card1`, `pcmC0D0p`/`pcmC1D0p` (HDMI 출력 2개, 입력 없음) |
| 입력 | `/dev/input/event0..4`, `/dev/input/mice` |
| HA 오디오 | 입력 없음, 출력 `Dummy Output` (측정 시 TV 미연결 여부 미확인 — §7.3) |
| Supervisor 마운트 | `NAS_Backup` (cifs, `usage: backup`, `user_path: null`), `Temp` (cifs, `usage: share`, `user_path: /share/Temp`, active) |

HA OS 제약:

- 호스트 패키지 설치 불가, 공식 Kodi 앱 없음 → 컨테이너 안에서 모든 사용자 공간 제공.
- `config.yaml` 하드웨어 키: `devices`(경로 목록), `udev`, `video`, `audio`(HA PulseAudio),
  `uart`, `usb`, `gpio`, `kernel_modules`, `full_access`(Protection mode off, `devices`/
  `uart`/`usb`/`gpio`와 동시 사용 시 무시), `host_network`, `privileged`, `host_dbus`.
- `host_pid`는 S6 overlay 이미지에서 사용 불가.
- HAOS는 HDMI 콘솔(tty1)에 **로그인 없이** `ha` CLI를 띄운다(§7.5, §8).

## 4. 시스템 아키텍처

### 4.1 컨테이너 구성

```text
HAOS Supervisor
└─ App: kodi  (base-debian:trixie + Raspberry Pi apt 저장소, S6, init:false)
   ├─ /dev/dri/card1 (vc4-drm) + card0/renderD128 (v3d) → Kodi GBM/EGL/GLES
   ├─ /dev/video19 (rpi-hevc-dec) + /dev/media* → rpt FFmpeg V4L2 Request / Kodi DRM PRIME
   ├─ /dev/cec0 | /dev/cec1 → libcec (Linux CEC API)
   ├─ ALSA hdmi:CARD=vc4hdmi0|vc4hdmi1 → HDMI 오디오
   ├─ /dev/input/* + /run/udev → libinput
   ├─ /config (app_config) → 설정(userdata), 앱 백업 포함
   ├─ /data → DB (앱 백업 포함), 애드온·썸네일·로그 (앱 백업 제외)
   ├─ /media/<name> → HA Network Storage (usage: media)
   ├─ /share/<name> → HA Network Storage (usage: share)
   └─ host_network: HTTP/JSON-RPC 8080 (기본 off, 비밀번호 필수). EventServer 9777/udp와
      무인증 JSON-RPC 9090/tcp는 항상 off(§8.1)
```

- Kodi는 HA PulseAudio로 출력하지 않고 ALSA HDMI를 직접 사용한다(`audio: true`는 카드 전환용, §7.3).
  Assist Satellite 앱은 HA PulseAudio + USB 마이크/스피커를 사용한다. 단, HA audio
  플러그인이 vc4 HDMI 카드를 직접 열 수 있으므로 "충돌 없음"은 Phase 0 검증 대상이다(§7.3).
- 컨테이너는 HAOS 커널 드라이버를 그대로 사용한다(커널/펌웨어 자체를 넣지 않음).

### 4.2 프로세스/서비스 수명주기

```text
Supervisor 컨테이너 시작 (init:false → /init S6)
└─ s6-rc service `kodi` (longrun, dependencies.d/base)
   run:
   1. 옵션 로드: /data/options.json (bashio::config), 보안 검증(§8)
   2. /config·/data 준비(0.1.0의 userdata는 /config로 이전), 옵션 소유 키 적용(§6.3)
   3. kodi.bin 위치 탐색(/usr/lib/<multiarch>/kodi/kodi.bin)
   4. exec kodi.bin --standalone --windowing=gbm [인자]
   finish:
   5. Kodi 종료 코드에 따라 처리(아래 표). 65 외에는 S6 트리를 내려 앱을 정지
```

| Kodi 종료 코드 | 의미 | 앱 동작 |
| --- | --- | --- |
| `0` | 종료(Exit) | 앱 정지, 컨테이너 종료 코드 0 |
| `64` / `66` | 전원 끄기 / 재부팅 | Kodi가 HAOS 호스트를 끄거나 재부팅할 수 없으므로 `0`과 같이 정지 |
| `65` | 앱 재시작 | S6가 Kodi를 다시 실행(컨테이너 유지) |
| 그 밖 / 시그널 | 크래시 | 앱 정지, 컨테이너 종료 코드 = 서비스 코드 또는 128+시그널 |

- 앱 정지는 Supervisor가 SIGTERM 후 `timeout: 30` 내 종료를 요구한다(Kodi DB flush 여유).
  s6-overlay 기본 `S6_SERVICES_GRACETIME`은 3초이므로 이미지에서 `20000`으로 올린다
  (+ `S6_KILL_GRACETIME` 기본 3초 = 23초 < 30초).
- Kodi 크래시 시 컨테이너가 오류 코드로 종료되고, 재시작은 Supervisor watchdog/사용자가 결정한다.
  정상 종료(코드 0) 후 watchdog이 재시작하는지는 Phase 1에서 확인한다.
- Phase 0 진단 모드: `/share/kodi-hold` 파일이 있으면 Kodi를 실행하지 않고 컨테이너만 유지한다
  (SSH 앱에서 만들고 지울 수 있음).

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

- `config.yaml`에 `map: - media:rw` 와 `- share:rw`(콜론 뒤 공백 없는 문자열)를 유지한다.
  `- media: rw`는 YAML 딕셔너리가 되고 `type` 키가 없어 Supervisor가 경고만 남기고
  **건너뛴다**(`supervisor/apps/validate.py`).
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
| `/config` | 앱 설정 폴더(`app_config`) | Kodi 설정(userdata) 전용. HA 백업에 포함 |
| `/data/.kodi`, `/data/Database`, `/data/Thumbnails` | 앱 전용 데이터 | 애드온·DB·썸네일·로그 전용. 미디어 저장 경로로 쓰지 않음. DB만 백업 |
| `/data` | 앱 전용 데이터 | 영속 데이터. 위 항목(`backup_exclude`) 외에는 HA 백업에 포함 |
| `smb://`, `nfs://`, `upnp://` 등 | Kodi VFS 원격 소스 | Kodi가 직접 접속(OS 마운트 아님). 자격 증명은 Kodi 프로필에 저장됨 |

- Kodi `sources.xml`에는 `/media/...`, `/share/...` 컨테이너 경로를 기록한다.
- 같은 공유를 Kodi VFS로 직접 접속하는 것도 가능하지만, 기본 정책은 HA Supervisor
  마운트(`/media`, `/share`)를 통한 단일 경로 사용이다.
- 마운트 이름은 HA에서 붙인 `<name>`을 그대로 사용한다(예: `/share/Temp`).

## 6. HA App 계약

### 6.1 `config.yaml`

| 키 | 값 | 근거 |
| --- | --- | --- |
| `name` / `slug` / `version` | `Kodi` / `kodi` / 릴리스 버전 | HA 앱 메타데이터 |
| `stage` | `experimental` | 초기 단계 |
| `arch` | `[aarch64]` | HA Pi 5 |
| `machine` | `[raspberrypi5-64]` | 검증 대상 한정 |
| `init` | `false` | HA S6 이미지 사용 |
| `startup` / `boot` | `application` / `auto` | HA Core/서비스 뒤 시작, OS 부팅 시 자동 |
| `timeout` | `30` | Kodi 정상 종료/DB flush. 이미지 `S6_SERVICES_GRACETIME=20000`과 짝(§4.2) |
| `host_network` | `true` | Kodi HTTP/JSON-RPC 8080, LAN 원격(HA Kodi 통합) |
| `udev` | `true` | 호스트 udev DB (`/run/udev`) 읽기 전용 |
| `video` / `devices` | `true` / 목록 | `video`가 DRM·V4L2·media·CEC를 허용하고, `devices`로 ALSA HDMI, `/dev/dma_heap/system`(HEVC), `/dev/input/event0`–`15`를 허용. `full_access` 없이 4K HEVC, 패스스루, CEC 확인 (2026-12-26) |
| `map` | `media:rw`, `share:rw`, `app_config:rw` (문자열) | Network Storage 공유, 미디어 접근(§5.2), Kodi 설정(§6.3) |
| `backup_exclude` | `*/.kodi/addons`, `*/.kodi/temp`, `*/*_kodi/Thumbnails` | 설정과 라이브러리 DB(시청 기록)만 백업. 압축 전 애드온 약 125 MB, 비디오 DB 약 168 MB, 설정 2–3 MB (2026-12-27 백업). 복원하면 애드온은 다시 설치 |
| `backup` | 기본(hot) — 미정 | SQLite 핫 백업 정합성 vs cold 백업 시 재생 중단 vs `backup_pre`/`backup_post` 훅. §10 |
| `audio` | `true` | HA PulseAudio의 HDMI 카드 점유를 푸는 데만 사용(§7.3). Kodi는 ALSA 직접 |

### 6.2 옵션/스키마

| 옵션 | 타입/기본값 | 의미 |
| --- | --- | --- |
| `audio_device` | `str?` = `""` | ALSA 출력 장치(예: `hdmi:CARD=vc4hdmi0,DEV=0`). 비우면 연결된 HDMI 자동 감지(§7.3). Kodi에는 `ALSA:` 접두사를 붙여 기록 |
| `webserver` | `bool` = `false` | Kodi HTTP/JSON-RPC |
| `webserver_port` | `int(1,65535)` = `8080` | Kodi HTTP/JSON-RPC 포트(`host_network`라 다른 앱과 충돌 시 변경) |
| `webserver_password` | `password?` = `""` | `webserver: true`일 때 필수. 비어 있으면 앱 시작 실패. 사용자명은 `kodi` 고정 |
| `log_level` | `debug\|info` = `info` | 앱 로그 수준 |

- 옵션 변경 시 앱 재시작 후 반영. translations(`en`, `ko`)의 이름/설명 키는 옵션과 1:1.
- 의도적으로 두지 않는 옵션:
  - `hdmi_port`: Kodi GBM은 첫 번째로 연결된 커넥터를 쓰며 컨테이너에서 커넥터를 강제할
    방법이 확인되지 않았다(§7.1).
  - `hardware_decode`: Kodi GUI 설정(재생 → 하드웨어 가속)과 중복. 런타임 확정 전에는 의미 없음.
  - `cec_port`: libcec가 Linux CEC 어댑터를 자동 감지한다. 두 포트 모두 연결하는 경우가
    확인되면 Phase 3에서 재검토.
  - `cec_enabled`: Kodi는 CEC 설정을 `guisettings.xml`이 아니라 어댑터별로 생성되는
    `userdata/peripheral_data/*CEC*.xml`에 저장한다. 첫 실행 전에는 파일명도 정해지지
    않으므로 GUI 소유로 둔다(§7.4).
  - `eventserver`: Kodi의 `services.esenabled`는 EventServer(9777/udp)와 함께 **인증 없는
    JSON-RPC(9090/tcp)**도 연다. `full_access` 앱에서는 호스트 장악 경로이므로 옵션을 두지
    않고 항상 끈다(§8.1). 원격 앱과 HA 통합은 인증된 HTTP JSON-RPC를 쓴다.
  - `extra_args`: 디버깅은 `log_level: debug`로 충분하고, 자유 인자는 `--windowing=gbm`
    충돌·셸 분리 문제만 만든다.

### 6.3 Kodi 프로필/설정 소유권

- `HOME=/data`, 프로필은 `/data/.kodi`. 그 안의 `userdata`는 `/config`(app_config)로, `userdata`의
  `Database`와 `Thumbnails`는 다시 `/data`로 가는 심볼릭 링크다. 설정 파일은 목록을 정해 두지 않아도
  모두 `/config`에 생기고, 애드온·DB·썸네일은 `/data`에 남는다. 0.1.0의 `userdata`는 첫 시작 때
  옮긴다. Samba 등에서 설정 안의 평문 비밀번호가 보이므로 DOCS에 알린다.
- **기준(source of truth) 규칙**: 설정 키를 두 그룹으로 나눈다.
  - **옵션 소유 키**: 앱이 **매 시작 시 Kodi 실행 전에** `userdata/guisettings.xml`에
    적용한다.
    - `audiooutput.audiodevice` = `ALSA:` + `audio_device`(또는 자동 감지 값).
      앱은 `--audio-backend=alsa`로 실행한다(PipeWire/PulseAudio 미사용).
    - `audiooutput.passthroughdevice` = 위와 같은 장치. Kodi 기본값 `Default`는 실제 장치와 맞지
      않아 패스스루가 오류 없이 디코딩으로 바뀐다. 패스스루 사용 여부와 형식은 GUI 소유.
    - `services.webserver`, `services.webserverport`, `services.webserverauthentication=true`,
      `services.webserverusername=kodi`, `services.webserverpassword`.
    - `services.esenabled=false`, `services.esallinterfaces=false` (옵션 없이 항상 강제).
    - 앱은 이 값들을 로그에 출력하지 않는다(비밀번호 보호, `log_level: debug` 포함). Kodi가 실행 중이 아니므로 Kodi의 종료 시 덮어쓰기와 경쟁하지 않는다.
    Kodi GUI에서 바꾼 값은 다음 시작 때 옵션 값으로 되돌아간다(DOCS에 명시).
  - **GUI 소유 키**: 그 밖의 모든 설정(하드웨어 가속, 해상도/주사율, 자막, 스킨, CEC,
    패스스루 사용 여부와 형식 등).
    앱은 첫 실행 시에도 쓰지 않는다. 필요한 튜닝은 `advancedsettings.xml`로만 한다.
- 웹서버 관련 키는 보안 계약(§8)이므로 반드시 옵션 소유로 둔다.
- 로그: `/data/.kodi/temp/kodi.log`, 앱 stdout/stderr는 HA 앱 로그로 전달.

### 6.4 종료/대기 동작

- SIGTERM 시 Kodi 정상 종료를 기다린다(`timeout: 30`).
- CEC TV 전원 정책(선택): TV가 꺼지면 앱 정지/대기할지, HA 앱은 유지할지 Phase 3에서 결정.
- 컨테이너 종료 후 재시작 시 DRM/CEC 장치 재획득과 프로필 무결성 보장.

## 7. 미디어/하드웨어 세부 설계

### 7.1 디스플레이 (HDMI/GBM)

- `vc4-drm` KMS + `v3d` EGL/GLES(Mesa kmsro). Kodi `--windowing=gbm`.
- Kodi GBM은 첫 번째로 연결된 HDMI 커넥터를 사용한다. 지원 구성은 **HDMI 한 포트만 연결**이다.
  커넥터를 비활성화하려면 HAOS 커널 cmdline(`video=HDMI-A-n:d`)이 필요하므로 앱 범위 밖이다.
- HAOS 콘솔(fbcon)은 커널 내부 DRM 클라이언트라 DRM master를 잡지 않는 것으로 예상되지만,
  Phase 0에서 실측한다. Kodi 종료 시 콘솔 화면이 복구되는지도 확인한다.
- 해상도/주사율/EDID는 Kodi와 커널 KMS에 맡기고, HDR 출력은 Phase 2에서 검증한다.

### 7.2 하드웨어 디코딩

- Pi 5: HEVC/H.265 하드웨어 디코드(`/dev/video19`, `rpi-hevc-dec`, V4L2 Request API).
- H.264: 하드웨어 디코더 없음 → 소프트웨어 디코딩(1080p 목표, 4K는 비권장).
- Kodi/FFmpeg는 V4L2 Request 패치와 DRM PRIME 출력을 쓰는 빌드여야 한다.
  stock Debian `kodi`(2:21.2)/`ffmpeg`는 이 조건을 충족하지 않는 것으로 본다.
- **현재 유력 런타임(후보 0)**: `base-debian:trixie` + Raspberry Pi apt 저장소의 rpt 빌드.
  2026-12-20 기준 trixie에 `kodi 3:21.3+dfsg-1+rpt3`, `ffmpeg 8:7.1.6-0+deb13u1+rpt1`,
  `libcec7 7.0.0-1+rpt1`이 있고, `kodi-bin`은 rpt `libavfilter10`에 의존한다.
  V4L2 Request HEVC 실제 동작은 Phase 0에서 확인한다. 후보 비교와 폴백은 PLAN.md §3.
- HW 디코딩 on/off는 Kodi GUI 설정으로 한다(앱 옵션 없음, §6.2).
- 디코더 프레임 버퍼: rpi-ffmpeg는 `/dev/dma_heap/vidbuf_cached`(Pi 5에서는 system heap)를 찾고
  없으면 `linux,cma`를 쓴다. HAOS CMA는 64 MB라 부족하고 컨테이너에서 노드를 만들 수 없으므로,
  앱은 `LD_PRELOAD` shim으로 그 경로를 `/dev/dma_heap/system`으로 돌린다(실측: poc/RESULTS.md).
- 검증: 4K HEVC 8/10-bit 샘플, Kodi 디버그 OSD의 하드웨어 디코드 표시,
  `/dev/video19` 사용, CPU 사용률/드롭프레임 측정.

### 7.3 오디오

- Kodi 출력: ALSA **카드 이름 기반** 장치 `hdmi:CARD=vc4hdmi0,DEV=0` / `vc4hdmi1`.
  vc4 HDMI는 IEC958 서브프레임 포맷만 받으므로 `hw:N,0` 직접 지정은 실패하기 쉽고,
  alsa-lib의 `hdmi:` 정의가 변환을 맡는다. 카드 이름을 쓰면 card index 변동 문제도 없다.
- `audio_device`가 비어 있으면 `/sys/class/drm/card1-HDMI-A-N/status`가 `connected`인
  포트의 `vc4hdmiN`을 선택한다(커넥터 ↔ 카드 매핑은 Phase 0에서 확정). 연결된 포트가
  없으면(TV 꺼짐 상태로 부팅) `vc4hdmi0`으로 둔다.
- **HA audio 플러그인 점유 (2026-12-26 확인)**: TV를 연결하면 HA PulseAudio가 유휴 상태에서도
  HDMI sink를 열어 두어 Kodi의 ALSA 출력이 실패한다. 패스스루를 위해 ALSA 직접 출력을 유지하고,
  `kodi-pulse-card`가 Kodi 시작 전 해당 카드의 PulseAudio 프로필만 `off`로 바꿨다가 종료 시
  되돌린다. 이전 프로필은 `/data`에 저장해 강제 종료로 `off`가 남아도 다음 종료 때 복원한다.
  `audio: true`는 이 제어에만 쓴다. Supervisor가 ALSA `default`를 PulseAudio로 돌려 놓으므로
  앱이 `/data/.asoundrc`에서 `default`를 같은 HDMI 장치로 바꾼다(주사율 전환 중 열기에 실패한
  Kodi가 소리 없는 출력으로 넘어가는 것을 막는다). Kodi 실행 중에는 HA가 HDMI로 소리를 낼 수 없다.
- LVA Assist Satellite 앱은 HA PulseAudio(`audio: true`)로 USB 마이크/스피커 사용.

### 7.4 HDMI-CEC

- libcec(rpt `libcec7`) + Linux CEC API(`/dev/cec0`, `/dev/cec1`). Pi 5에는 펌웨어
  (`bcm_host`) CEC 경로가 없으므로 libcec는 Linux CEC API로 빌드되어 있어야 한다(Phase 0 확인).
- TV 리모컨 입력(방향/확인/뒤로/재생 등)을 Kodi가 수신.
- CEC 설정(활성 여부, TV 전원 연동 등)은 Kodi가 `userdata/peripheral_data/`에 저장하는
  GUI 소유 설정이다(§6.2).
- CEC 어댑터는 독점 사용이다. HA Core의 **`hdmi_cec` 통합**이나 `cec-follower` 등 다른
  사용자와 동시에 쓸 수 없으며, DOCS에 명시한다.
- Phase 0에서 `cec-ctl`로 물리 포트 매핑과 리모컨 수신을 확인한다.

### 7.5 입력/원격 제어

- 로컬: `/dev/input/*` + `udev`, libinput (USB 리모컨/키보드/마우스).
- **tty1 입력 누출 리스크**: libinput은 장치를 독점(EVIOCGRAB)하지 않으므로, Kodi에서 친
  USB 키보드 입력이 HAOS tty1의 로그인 없는 `ha` CLI에도 전달될 수 있다. Phase 0에서
  확인하고, 누출되면 USB 키보드를 미지원으로 두거나 grab/VT 전환 방안을 찾는다.
  확인 전까지 DOCS는 CEC/원격 앱 사용을 권장한다.
- LAN: Kodi HTTP/JSON-RPC(`8080/tcp`, 옵션으로 켬, 비밀번호 필수, 평문 HTTP).
  EventServer(`9777/udp`)와 TCP JSON-RPC(`9090/tcp`)는 항상 off(§8.1).
- zeroconf 광고는 Kodi가 D-Bus로 `avahi-daemon`과 통신해야 하므로 현재 이미지에서는
  동작하지 않는 것으로 본다(실측: Avahi 클라이언트 생성 실패). HA Kodi 통합은 호스트/포트
  **수동 등록**을 기준으로 하고, 통합의 `ws_port`(9090 WebSocket) 단계는 비워 HTTP 폴링으로
  쓴다(9090은 무인증이라 열지 않음, 실측 동작 확인),
  `host_dbus` + 호스트 Avahi 경유 자동 발견은 Phase 3에서 검토한다.
- UPnP 서버/렌더러, AirPlay는 Kodi 기본값(off)을 유지하고 Phase 1에서 실제 상태를 확인한다.
- CEC 리모컨이 기본 사용자 인터페이스이며, Kodi 공식 리모컨 앱과 HA Kodi 통합을 보조로 지원한다.

### 7.6 Network Storage 공유

- §5 참조. `map: media:rw, share:rw`로 `/media/<name>`, `/share/<name>` 접근.
- 앱은 자체 SMB/NFS 마운트를 수행하지 않는다(자격 증명/마운트 수명주기는 Supervisor 책임).

## 8. 보안/권한

### 8.1 위협 모델

- 이 앱은 `host_network` + root로 실행되고 `/media`·`/share`에 쓸 수 있다(`full_access`는 2026-12-26에 제거). **Kodi에서 임의 코드가 실행되면
  허용된 장치, 호스트 네트워크, 공유 폴더가 모두 노출된다.**
- Kodi에서 코드를 실행하는 경로: JSON-RPC로 애드온 설치/스크립트 실행(HTTP 8080과
  **무인증 TCP 9090** — Kodi 기본값 `services.esenabled=true`라 `host_network`의 다른 앱이
  `127.0.0.1:9090`으로 접근 가능), EventServer 입력으로 UI 조작, 신뢰할 수 없는 애드온 저장소,
  Kodi/FFmpeg 미디어 파서 취약점, tty1 입력 누출(§7.5 — 방향은 반대지만 같은 경계 문제).
- 따라서 다음을 **Phase 1부터** 계약으로 둔다.
  - 웹서버 기본 off. 켜면 비밀번호 필수(비어 있으면 앱 시작 실패), 인증 키는 옵션 소유(§6.3).
  - `services.esenabled`/`services.esallinterfaces`는 매 시작 시 `false`로 강제(옵션 없음).
  - DOCS에 앱이 쓰는 권한의 의미, 웹서버 비밀번호의 평문 HTTP 전송과
    백업 내 평문 저장, 신뢰할 수 없는 애드온 저장소 금지를 명시.
- `full_access`는 `video: true` + `devices` 목록으로 대체했다(§6.1, 실측 통과). `devices`는
  glob을 지원하지 않아 경로를 나열한다. 추가 capability는 필요 없었다. AppArmor 프로파일과
  컨테이너 내 비루트 사용자로 `kodi.bin` 실행은 아직 검토하지 않았다.
- 앱은 HA 토큰/네트워크 저장소 자격 증명을 저장하지 않는다. `hassio_api`는 기본 불필요.
- 보안 등급 영향(Supervisor security rating)을 DOCS에 명시한다.

### 8.2 HA 사용자/인증/권한과의 공유 범위

Kodi 앱은 HA의 사용자 풀이나 다른 앱의 권한을 자동으로 상속하지 않는다. Supervisor는
앱마다 별도 컨테이너·계정·권한 집합을 부여한다.

| 항목 | 공유 여부 | 설명/정책 |
| --- | --- | --- |
| HA 사용자 계정/로그인(People, Users) | 기본 공유 안 함 | Kodi 프로필/잠금은 Kodi 자체 프로필(`/data/.kodi`)로 관리. HA 계정과 자동 SSO 없음 |
| HA `auth_api` 자격 증명 검증 | 선택(미사용) | 앱이 `auth_api: true`일 때 Supervisor `/auth`로 HA 사용자명/비밀번호를 검증할 수 있으나, Kodi 프로필 잠금과 연결하려면 별도 Kodi 애드온/스크립트 개발 필요 |
| `homeassistant_api` (Core API 프록시) | 미사용(false) | 켜면 앱이 HA 관리자로 동작하므로 보안상 기본 비활성. 필요 시 HA가 Kodi를 제어하는 공식 Kodi 연동(JSON-RPC)을 HA 쪽에서 구성 |
| `hassio_api` / `hassio_role` | 미사용(false) | `/mounts` API 조회는 `manager` 역할이 필요해 보안 등급이 낮아짐. `/media`·`/share` 파일시스템 경로와 `/proc/self/mountinfo`로 충분하므로 API 권한 불필요 |
| Linux capabilities / `privileged` | 앱별 독립 | 다른 앱(Assist Satellite 등)의 권한을 물려받지 않음. Kodi 앱 자체의 `video`/`devices`/`udev`로만 부여 |
| HA 오디오(PulseAudio, `audio: true`) | 카드 제어에만 사용 | 출력은 ALSA HDMI 직접 사용. Kodi 실행 중 HDMI 카드를 PulseAudio에서 넘겨받는다(§7.3) |
| Network Storage 자격 증명/uid·gid | Supervisor가 관리 | Kodi 앱은 마운트된 경로만 사용. 마운트 소유권/읽기 전용은 Supervisor 마운트 옵션을 따르고, 앱 컨테이너는 root로 실행되어 접근 |
| HA 장기 액세스 토큰 | 기본 저장 안 함 | Kodi 내부 HA 연동 애드온이 필요하면 해당 애드온 설정(=`/config`)에 최소 권한 토큰을 두는 방안을 별도 검토. 앱 `config.yaml`/옵션에는 두지 않음 |

## 9. 검증 및 인수 기준

### Phase 0 (프로브, 후보 0 런타임 테스트 컨테이너)

- [ ] 이미지의 `kodi-bin`·`libavcodec*`·`libcec7`이 `+rpt` 빌드(빌드 가드 + `apt-cache policy`)
- [ ] 컨테이너에서 `/dev/dri/card1` DRM master 획득/GBM 출력 성공, Kodi 종료 후 콘솔 복구
- [ ] `/dev/media*` 존재와 `rpi-hevc-dec`와의 연결(`media-ctl -p`), `/dev/dma_heap/*` 필요 여부
- [ ] `HDMI-A-1/2` ↔ `/dev/cec0/1` ↔ ALSA `vc4hdmi0/1` 물리 포트 매핑 확정
- [ ] rpt Kodi로 4K HEVC 재생 시 `/dev/video19` 사용 확인 및 CPU 사용률 측정
- [ ] libcec가 `/dev/cec*`로 TV 리모컨 수신
- [ ] TV 연결 상태에서 HA audio 플러그인의 HDMI 점유 여부, `hdmi:CARD=vc4hdmiN` 재생
- [ ] USB 키보드 입력이 HAOS tty1 `ha` CLI로 누출되는지 여부
- [ ] TV 전원 OFF 상태로 앱 시작 → Kodi GBM 동작(크래시/정지 여부), 이후 TV ON 시 출력

### Phase 1 (최소 동작)

- [ ] HA 앱 설치/시작 후 TV에 Kodi GBM 화면 표시
- [ ] CEC 리모컨 탐색/선택/뒤로 동작
- [ ] HDMI 오디오 재생
- [ ] 웹서버 off 기본값, `webserver: true` + 빈 비밀번호 시 시작 실패, 비밀번호 설정 시 JSON-RPC 인증 동작
- [ ] 9090/tcp(JSON-RPC)와 9777/udp(EventServer)가 열려 있지 않음(`ss -lntup`)
- [ ] HA Kodi 통합을 호스트/포트 수동 등록 후 인증해 제어
- [ ] `/config`·`/data` 재시작 후 유지, 앱 중지(30초 내, DB 손상 없음)/재시작 정상
- [ ] 종료 코드 정책(§4.2): Exit → 앱 정지, 크래시 → 오류 코드로 앱 정지
- [ ] `backup_exclude` 패턴이 실제로 애드온/썸네일/temp를 제외하고 DB는 포함(백업 tar 목록 확인)
- [ ] 백업 **복원** 후 설정/라이브러리 DB 정상, 애드온 재설치 가능
- [ ] `/share/<name>`, `/media/<name>`의 HA Network Storage 파일 재생
- [ ] 마운트 비활성 시 무크래시, `read_only: true` 마운트 쓰기 거부, 앱 실행 중 추가한 마운트의 반영 여부
- [ ] TV 꺼진 상태에서 HAOS 재부팅 후 TV를 켜면 Kodi 화면 표시
- [ ] R9: Kodi 재생 중 Assist Satellite(USB 오디오) 동시 동작, 오디오 충돌·OOM 없음

### Phase 2 (미디어 품질)

- [ ] 4K HEVC 8/10-bit 하드웨어 디코딩, 드롭프레임 0, 낮은 CPU 사용률
- [ ] H.264 1080p 소프트웨어 디코딩 정상
- [ ] HDMI 오디오/AV sync, 주사율 전환, 한글 자막(CJK 폰트)
- [ ] 4K HEVC 장시간 재생 시 메모리/CMA 여유

### Phase 3 (제품화)

- [x] `full_access` 없이(또는 불가 사유 문서화) Phase 1–2 기준 통과, Supervisor 보안 등급 기록
- [ ] GHCR 이미지로 설치, 버전 업그레이드/롤백 후 `/config`·`/data` 유지

### 공통

- [ ] `config.yaml` 옵션/스키마/번역 일치, HA 앱 로그/헬스체크 정상
- [ ] HAOS 재부팅 후 자동 시작

## 10. 열린 질문과 결정 로그

| 항목 | 상태 | 비고 |
| --- | --- | --- |
| Kodi 런타임 | 후보 0(RPi apt rpt) 우선, Phase 0 검증 | 실패 시 PLAN.md §3의 A/B로 폴백 |
| `hdmi_port`/`hardware_decode`/`cec_port` 옵션 | 제거 (2026-12-20) | §6.2 |
| `cec_enabled`/`eventserver`/`extra_args` 옵션 | 제거 (2026-12-21) | §6.2. Antigravity 리뷰 반영 |
| `services.esenabled`/`esallinterfaces` | 항상 false 강제 (2026-12-21) | 무인증 9090/tcp 차단(§8.1) |
| `map` 문자열 형식 | 수정 (2026-12-21) | `media:rw`/`share:rw` (§5.2) |
| S6 종료 유예 | 결정 (2026-12-21) | `S6_SERVICES_GRACETIME=20000` (§4.2) |
| Kodi 종료 코드 정책 | 결정 (2026-12-21) | §4.2 표 |
| HA Kodi 통합 발견 | 수동 등록 기준 (2026-12-21) | zeroconf는 avahi/D-Bus 필요, Phase 3 검토(§7.5) |
| 설정 소유권 | 결정 (2026-12-20) | 옵션 소유 키는 매 시작 적용, 나머지는 GUI 소유(§6.3) |
| 웹서버 기본값/인증 | 결정 (2026-12-20) | 기본 off, 비밀번호 필수(§8.1) |
| `backup: cold` vs hot | 미정 | cold면 백업 중 재생 중단. hot이면 SQLite 사본 정합성 리스크. `backup_pre`/`backup_post` 훅도 후보 |
| HDMI-A-1/2와 cec0/1, vc4hdmi0/1 매핑 | 미확인 | Phase 0 |
| DRM master/콘솔 점유 | 미확인 | Phase 0 |
| HA audio 플러그인의 HDMI 점유 | 미확인 | Phase 0, TV 연결 상태 |
| tty1 입력 누출 | 미확인 | Phase 0. 누출 시 USB 키보드 정책 결정 |
| Kodi 소스 자동 시드(Network Storage) | 보류 | Phase 3 선택 기능 |
| `full_access` 최소 권한 대체 | 완료 (2026-12-26) | `video` + `devices` |
| 대상 TV HDMI 포트 | 사용자 확인 필요 | HDMI0/HDMI1 (한 포트만 연결) |
