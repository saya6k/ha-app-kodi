# ha-app-kodi 계획 (초안)

- 작성일: 2026-12-19
- 상태: 조사/설계 단계 — 실제 앱 빌드·설치·검증은 아직 안 함
- 대상: Home Assistant OS 18.x / Raspberry Pi 5 (`raspberrypi5-64`, aarch64)

## 1. 목표와 범위

Kodi를 Home Assistant OS의 **App(Supervisor가 관리하는 컨테이너)** 으로 실행한다.
TV에 HDMI로 연결된 Pi 5에서 일반 Kodi 미디어 센터처럼 동작해야 하며, 다음을
필수 지원 항목으로 둔다.

1. HDMI 영상 출력 — X11/Wayland 없이 KMS/DRM GBM + EGL/GLES (V3D)
2. HDMI 오디오 출력 — ALSA HDMI PCM
3. HDMI-CEC — TV 리모컨으로 Kodi 조작
4. 하드웨어 디코딩 — Pi 5 `rpi-hevc-dec`를 이용한 HEVC/H.265 4K 디코딩
5. 입력 — CEC 리모컨, USB 리모컨/키보드, LAN 원격(Kodi JSON-RPC/EventServer)
6. 영속 데이터 — Kodi 프로필/라이브러리 DB를 `/data`에 저장하고 HA 백업에 포함
7. 기존 HA OS 기능과 공존 — 특히 Assist Satellite 앱(LVA)의 USB 마이크/스피커
   오디오 경로와 Kodi HDMI 오디오 경로 분리
8. HA Network Storage 공유 — HA에서 추가한 Media/Share 마운트를 Kodi가
   `/media/<name>`, `/share/<name>`로 접근 (SPEC.md §5 참조)

범위 밖(초기): DRM 콘텐츠 재생, Dolby Vision, Pi 5 이외 보드 최적화,
LVA/Assist 위성 기능을 Kodi에 통합하는 작업. Kodi 앱은 미디어 센터 역할에 집중한다.

## 2. 확인된 기준 환경 (2026-12-19 HA Pi 5 실측)

`ha hardware info`와 sysfs에서 확인한 값 ([poc/RESULTS.md](poc/RESULTS.md)):

| 항목 | 확인 내용 |
| --- | --- |
| HA OS | 18.5, `raspberrypi5-64`, 커널 `6.18.59-haos-raspi` (aarch64), NVMe 128 GB (약 48 GB 여유) |
| DRM/GPU | `/dev/dri/card0` = `v3d` (renderD128), `/dev/dri/card1` = `vc4-drm`, 커넥터 `card1-HDMI-A-1`, `card1-HDMI-A-2`, writeback |
| HEVC 디코더 | `/dev/video19` 이름 `rpi-hevc-dec` (나머지 `/dev/video20..35`는 PiSP ISP/Be) |
| CEC | `/dev/cec0`, `/dev/cec1` (HDMI 포트 2개) |
| ALSA | `card0`/`card1`, `pcmC0D0p`/`pcmC1D0p`, `controlC0`/`controlC1` (HDMI 출력 2개, 입력 없음) |
| 입력 | `/dev/input/event0..4`, `/dev/input/mice` |
| HA 오디오 | 현재 입력 없음, 출력은 `Dummy Output` 하나뿐 — USB 마이크/스피커 연결 시 변동 |

HA OS 제약 사항:

- 공식 Kodi 앱 없음. 호스트에는 패키지를 설치할 수 없고, 앱은 Supervisor가
  만든 컨테이너 안에서만 실행해야 한다.
- HA 앱 `config.yaml`에서 하드웨어 접근에 쓸 수 있는 키:
  `devices`(경로 목록), `udev`(호스트 udev DB 읽기 전용 마운트), `video`, `audio`
  (HA PulseAudio 연결), `uart`, `usb`, `gpio`, `kernel_modules`, `full_access`
  (Protection mode 해제 필요, `devices`/`uart`/`usb`/`gpio`와 함께 쓰면 무시됨),
  `host_network`, `privileged`, `host_dbus` 등.
- `/addons` 로컬 앱은 Samba share 또는 별도 앱 저장소(git)로 설치한다.
- `host_pid`는 S6 overlay 기반 이미지에서 사용할 수 없다.
- 커널에 `rpi-hevc-dec`, `vc4-drm`, `v3d`, CEC, HDMI ALSA가 이미 들어와 있다.
  필요한 것은 **컨테이너 안의 사용자 공간(Kodi, Mesa, FFmpeg, libcec 등)** 이다.

Pi 5 미디어 특성(계획에 반영):

- HEVC/H.265: 하드웨어 디코딩(최대 4Kp60, 8/10/12-bit HDR 출력) — V4L2 Request API와
  rpi-ffmpeg 패치가 필요하며, LibreELEC 12+의 Pi 5 지원이 참고 기준이다.
- H.264: Pi 5에는 H.264 하드웨어 디코더가 없어 소프트웨어 디코딩(1080p는
  Cortex-A76으로 처리 가능, 4K H.264는 어려움). Vero V(Amlogic) 대비 한계이므로
  문서에 명시한다.
- HDR: KMS/GBM 경로에서 8/10/12-bit 출력 가능. Dolby Vision 등은 범위 밖.

## 3. 아키텍처 (목표)

```text
┌──────────────────────────── Home Assistant OS (Pi 5) ────────────────────────────┐
│ Supervisor                                                                         │
│   ├─ app: kodi (이 프로젝트)   host_network, full_access, udev                     │
│   │    ├─ /dev/dri/card1 (vc4-drm) + card0/renderD128 (v3d) ─▶ Kodi GBM/GLES      │
│   │    ├─ /dev/video19 (rpi-hevc-dec) ─▶ FFmpeg V4L2 Request / DRM PRIME           │
│   │    ├─ /dev/cec0 또는 cec1 ─▶ libcec ─▶ TV 리모컨                               │
│   │    ├─ /dev/snd/pcmC?D0p ─▶ ALSA HDMI 오디오                                   │
│   │    ├─ /dev/input/* + udev ─▶ libinput (USB 리모컨/키보드)                      │
│   │    ├─ /data/.kodi (프로필·DB·로그), /media·/share (미디어)                      │
│   │    └─ LAN: Kodi HTTP/JSON-RPC(8080), EventServer(9777/udp), UPnP/zeroconf      │
│   └─ app: Assist Satellite (LVA)  host_network, audio: true                        │
│        └─ USB 마이크/스피커(또는 HA audio 장치) ─▶ HA PulseAudio                     │
└────────────────────────────────────────────────────────────────────────────────────┘
```

- Kodi 컨테이너는 HA PulseAudio(`audio: true`)를 쓰지 않고 **ALSA HDMI를 직접**
  사용한다. Assist Satellite 앱은 HA 오디오(PulseAudio)로 USB 마이크/스피커를
  쓰므로 출력 장치를 분리하면 충돌이 적다. 같은 HDMI로 둘 다 출력해야 하면
  PulseAudio 경유/ALSA dmix를 별도 과제로 검토한다.
- Kodi 프로필을 `/data`에 두면 HA 앱 백업/복원에 포함된다. 캐시/썸네일 등은
  백업 제외 패턴을 검토한다.

## 4. Kodi 런타임 전략 (Phase 1의 핵심 결정)

요구 사항: Pi 5 V3D Mesa GLES/EGL + GBM, rpi-ffmpeg(V4L2 Request HEVC)와 연동된
Kodi, libcec, libinput/udev, ALSA.

| 후보 | 내용 | 장점 | 단점/검증 필요 |
| --- | --- | --- | --- |
| **A. LibreELEC 파생 사용자 공간** (유력) | LibreELEC 12/13 Pi 5 빌드에서 Kodi + rpi-ffmpeg + Mesa + libcec 사용자 공간을 추출/재패키징해 HA 컨테이너로 실행. HAOS 커널은 그대로 사용 | Pi 5 HEVC HW 디코드/HDR/CEC가 이미 검증된 조합. Kodi 21/22 최신 | 사용자 공간을 컨테이너 base와 정합(glibc/경로/udev/dbus), LibreELEC init 대신 자체 entrypoint, GPL 소스 공개 의무, 이미지 크기/빌드 파이프라인 |
| **B. Debian trixie + 직접 빌드** | HA `base-debian:trixie`에 Debian Kodi 설치 후, rpi-ffmpeg(Kodi용 V4L2 Request 패치)와 필요 시 Kodi를 멀티스테이지 CI에서 빌드해 교체 | 표준 HA 베이스와 정합, 보안 업데이트 용이 | Pi 5 HEVC HW 디코드용 패치 유지보수와 빌드 시간 부담. Debian 기본 Kodi는 Pi 5 HW 디코드 미지원 가능성 큼 |
| C. 커뮤니티 Docker Kodi 이미지 참고 | `nordewal/docker-kodi-gbm`, `p-boon/docker-kodi-rpi` 등 GBM/CEC/장치 매핑 패턴 참고 | entrypoint/장치 설정 참고 | Pi 5 HEVC/최신 Kodi 검증 불명; 그대로 의존하기보다 패턴 참고 |

결정 기준: 4K HEVC 10-bit 재생 시 CPU 사용률/드롭프레임, 실제 V4L2 디바이스 사용
확인, 빌드 재현성/CI 시간, 이미지 크기, 업데이트 용이성. Phase 1에서 후보 A를
먼저 PoC하고, 막히면 B로 전환한다.

## 5. HA App 초안 (`kodi/`)

### 5.1 `config.yaml` 초안

- `arch: [aarch64]`, `machine: [raspberrypi5-64]`, `stage: experimental`
- `init: false` (HA S6 이미지), `startup: application`, `boot: auto`
- `host_network: true` — LAN 리모컨/UPnP/zeroconf, Kodi 8080/9777 직접 사용
- `udev: true`, `full_access: true` — DRM master, CEC, ALSA, V4L2, input 접근
  (프로토타입 한정, Protection mode 해제 필요. Phase 3에서 `devices`/`video`/
  `privileged` 최소 권한으로 축소 검토)
- `map: media:rw, share:rw` (`/data`는 자동)
- 옵션 초안:
  - `hdmi_port`: `auto|hdmi0|hdmi1` — 사용할 HDMI 출력/커넥터 선택
  - `audio_device`: 빈 값이면 자동 감지, 또는 ALSA 장치명 직접 지정
  - `cec_enabled`, `cec_port`: `auto|cec0|cec1`
  - `hardware_decode`: `auto|hevc|off`
  - `webserver`, `webserver_port`: Kodi HTTP/JSON-RPC (기본 8080)
  - `log_level`: `debug|info`, `extra_args`: 추가 Kodi 인자

### 5.2 컨테이너/서비스 초안

- 베이스: `ghcr.io/home-assistant/base-debian:trixie` (다른 `ha-app-*`와 동일)
- `rootfs/etc/s6-overlay/s6-rc.d/kodi/run`: 옵션(`/data/options.json`, bashio)을
  읽어 Kodi 프로필/설정을 시드하고 GBM으로 Kodi 실행.
  - 초기 draft는 Debian `kodi` 패키지로 GBM/화면/CEC/오디오 bring-up (HW 디코드
    제외) — Phase 1 확인용.
  - Phase 2에서 런타임 전략 A/B에 따라 Kodi 바이너리/FFmpeg를 교체.
- `/data/.kodi`를 `HOME=/data`로 사용해 프로필 영속화. 첫 실행 시
  `guisettings.xml`/`advancedsettings.xml`에 ALSA HDMI, CEC 어댑터, HW 디코드,
  웹서버 설정을 시드하는 방식을 검토.
- 로그는 Kodi 자체 로그(`/data/.kodi/temp/kodi.log`)와 HA 앱 로그(stdout/stderr)를
  함께 사용.

## 6. 단계별 계획

### Phase 0 — 조사/프로브 (반나절~1일)

목표: HAOS Pi 5에서 컨테이너가 DRM/CEC/V4L2/ALSA를 실제로 제어할 수 있는지 확인.

- [ ] HAOS 호스트 콘솔/fbcon이 `/dev/dri/card1` DRM master를 점유하는지 확인.
  임시 테스트 컨테이너(`full_access`, `host_network`)에서 `modetest`/`kmscube`로
  GBM/EGL 화면 출력 확인.
- [ ] `/dev/video19`(`rpi-hevc-dec`) V4L2 capabilities 확인, `v4l2-ctl`/`ffmpeg`
  샘플로 HEVC 디코드 및 CPU 사용률 확인.
- [ ] `/dev/cec0`, `/dev/cec1`의 물리 HDMI 포트 매핑 확인, `cec-ctl`/`cec-client`로
  TV 리모컨 수신 테스트. 다른 프로세스의 CEC 점유 여부 확인.
- [ ] ALSA HDMI PCM(`pcmC0D0p`, `pcmC1D0p`)의 card 이름/매핑 확인, `aplay`로 재생.
- [ ] 참고 프로젝트(`nordewal/docker-kodi-gbm`, `p-boon/docker-kodi-rpi`,
  LibreELEC Pi 5/Kodi 22 V4L2 Request 빌드) 조사 및 재사용 범위 정리.
- 산출물: `poc/RESULTS.md` 갱신, 필요 시 프로브 스크립트.

### Phase 1 — 최소 Kodi GBM 부팅

목표: HA App으로 설치해 TV에 Kodi가 뜨고 CEC/오디오/원격제어가 되는 최소 동작.

- [ ] 런타임 전략 A/B 결정, Dockerfile/빌드 파이프라인 확정.
- [ ] `kodi` 앱을 HAOS 로컬 앱(또는 테스트 저장소)으로 설치/기동.
- [ ] HDMI 영상 출력(GBM), CEC 리모컨 조작, HDMI 오디오 재생 확인.
- [ ] Kodi JSON-RPC/HTTP(8080) 및 EventServer(9777) 동작, LAN 원격 앱 연결.
- [ ] `/data/.kodi` 프로필 영속화, 앱 재시작/HA 재부팅 후 유지.
- [ ] 앱 시작/중지/재시작, 로그, HA 백업 포함 여부 확인.
- [ ] HA Network Storage(`usage: share`/`media`) 파일이 `/share/<name>`,
  `/media/<name>`로 보이고 Kodi에서 재생되는지 확인 (`backup` 용도는 제외).
- 성공 기준: TV에 Kodi 홈 표시, CEC 리모컨으로 탐색·재생 가능, 오디오 출력 정상,
  재부팅 후 설정 유지, HA 앱 수명주기 정상, HA Network Storage 파일 재생 가능.

### Phase 2 — 하드웨어 디코딩/미디어 품질

목표: Pi 5 `rpi-hevc-dec`를 실제로 사용하는 HEVC HW 디코딩과 안정적 재생.

- [ ] rpi-ffmpeg(V4L2 Request API) + Kodi DRM PRIME 통합(후보 A 또는 B).
- [ ] HEVC 8-bit/10-bit 4K 재생, HDR 출력(가능 범위), H.264 1080p 소프트웨어 폴백.
- [ ] 오디오 포맷(AAC/AC3/DTS 디코드·패스스루), HDMI 오디오, AV sync.
- [ ] 주사율 전환(23.976/24/25/50/60), 디인터레이스, 자막(한글 폰트 포함) 확인.
- [ ] 검증: Kodi 디버그 OSD에서 하드웨어 디코드 표시, 재생 중 `/dev/video19`
  사용 확인, CPU 사용률/드롭프레임 측정.
- 성공 기준: 4K HEVC 10-bit에서 드롭프레임 없이 낮은 CPU 사용률.

### Phase 3 — 제품화

- [ ] 옵션/스키마/영문·한글 번역/DOCS/아이콘 정리.
- [ ] CEC TV 전원 연동, suspend/standby 정책, HDMI 핫플러그 처리.
- [ ] 보안 최소화(`devices`/`udev`/`privileged`/AppArmor, `full_access` 제거 검토),
  보안 등급/경고 문서화.
- [ ] CI 빌드/릴리스(`ghcr.io/saya6k/app-kodi`), `ha-apps` 카탈로그 메타데이터,
  버전/릴리스 노트.
- [ ] 업그레이드/롤백, 백업 제외 패턴, 이미지 크기 최적화.

### Phase 4 — 확장 (선택)

- [ ] generic-aarch64/amd64 빌드(VAAPI/NVDEC 등) 지원 검토.
- [ ] 다른 보드/커널에서 DRM/CEC/디코더 매트릭스 정리.
- [ ] HA 연동(선택): Kodi 미디어 플레이어/원격제어, Assist Satellite 앱과의 오디오
  공존 옵션.

## 7. 검증 매트릭스 (목표 기준)

| 기능 | 테스트 | 성공 기준 |
| --- | --- | --- |
| HDMI 영상 | Kodi 홈/영상 재생 | TV에 정상 출력, GBM/EGL 사용, 재부팅 후 복구 |
| HDMI 오디오 | 음악/영상 재생 | ALSA HDMI 출력, AV sync 정상 |
| CEC | TV 리모컨으로 탐색/재생 | Kodi가 리모컨 입력 수신, TV 전원 연동 정책 동작 |
| HW 디코딩 | 4K HEVC 8/10-bit 샘플 | `rpi-hevc-dec` 사용, 낮은 CPU, 드롭프레임 0 |
| H.264 | 1080p 샘플 | 소프트웨어 디코딩으로 정상 재생 |
| 원격 제어 | JSON-RPC 8080, EventServer 9777 | LAN에서 제어/상태 조회 가능 |
| 영속성 | 앱/HA 재시작 | `/data/.kodi` 설정·DB 유지 |
| 공존 | LVA Assist Satellite 앱과 동시 실행 | USB 마이크/스피커 LVA와 HDMI Kodi 출력 충돌 없음 |

## 8. 리스크와 완화

| 리스크 | 영향 | 완화 |
| --- | --- | --- |
| HAOS 콘솔/fbcon의 DRM master 점유 | Kodi GBM 시작 실패 | Phase 0에서 확인, VT/콘솔 정리 또는 GBM master 획득 방법 검증 |
| CEC 어댑터 독점/포트 매핑 | 리모컨 미동작 | `/dev/cec0/1` 물리 포트 매핑 확인, CEC 옵션 제공, `cec-ctl` 진단 |
| ALSA card 번호 변동 | HDMI 오디오 실패 | card 이름/경로 기반 설정 및 `audio_device` 수동 옵션 |
| HW 디코드 패치/런타임 유지보수 | Kodi 업데이트 시 깨짐 | LibreELEC/FFmpeg 패치 추적, CI 빌드/버전 고정, GPL 소스 공개 |
| `full_access` + Protection mode | 보안 경고/설치 장벽 | 프로토타입 한정 사용, Phase 3 최소 권한 전환 |
| HAOS 업데이트로 커널/ABI 변경 | 컨테이너 런타임 호환성 | Pi 5 HAOS 버전별 스모크 테스트, 롤백 절차 |
| Pi 5 성능/포맷 한계 | H.264 4K/DV 등 미지원 | 지원 매트릭스 문서화, Vero V 대비 한계 명시 |
| HA 오디오와 Kodi 동시 출력 | 장치 충돌/무음 | USB(HA) vs HDMI(Kodi) 출력 분리 기본값, 공유 시 PulseAudio/dmix 검토 |
| 이미지 크기/빌드 시간 | 배포 부담 | 멀티스테이지, 런타임 페이로드 분리, 캐시 |

## 9. 열린 질문

- TV가 Pi 5의 어느 HDMI 포트(HDMI0/HDMI1)에 연결될 예정인가? (CEC도 그 포트 기준)
- USB 마이크/스피커(LVA Assist Satellite 앱용)와 Kodi HDMI 출력을 분리할 계획인가?
- Kodi 목표 버전(21.x 유지 vs 22.x), 한국어 자막/폰트 요구사항은?
- Phase 0 프로브는 HA Pi 5에서 실제 임시 컨테이너 실행이 필요하므로 진행 전 확인 필요.
