# Phase 0 프로브 결과 (HA Pi 5)

- 측정일: 2026-12-19
- 대상: `homeassistant.local` (HA_IP), Home Assistant OS 18.5,
  machine `raspberrypi5-64`, 커널 `6.18.59-haos-raspi` (aarch64)
- 방법: HA SSH 애드온에서 `ha hardware info --raw-json`, `ha audio info`,
  `/sys/class/*` 읽기 (읽기 전용, 호스트/HA 설정 변경 없음)

## 확인된 하드웨어

### DRM / GPU

| 경로 | 드라이버/내용 |
| --- | --- |
| `/dev/dri/card0` | `v3d` (`brcm,2712-v3d`), `/dev/dri/renderD128` |
| `/dev/dri/card1` | `vc4-drm` (`brcm,bcm2712-vc6`), 커넥터 `card1-HDMI-A-1`, `card1-HDMI-A-2`, writeback |

### 하드웨어 비디오 디코더

| 경로 | 이름 |
| --- | --- |
| `/dev/video19` | `rpi-hevc-dec` |
| `/dev/video20..35` | `pispbe-*` (PiSP ISP/Backend, 비디오 디코더 아님) |

→ HEVC/H.265 하드웨어 디코더(V4L2 stateless)가 HAOS 커널에 존재.
H.264 하드웨어 디코더는 없음(Pi 5 특성).

### HDMI-CEC

- `/dev/cec0`, `/dev/cec1` (하드웨어 정보 기준 2개)

### 오디오 (ALSA)

- `/dev/snd`: `card0`, `card1`, `pcmC0D0p`, `pcmC1D0p`, `controlC0`, `controlC1`
  (HDMI 출력 2개, 입력 PCM 없음)

### 입력

- `/dev/input/event0..4`, `/dev/input/mice`

## HA 오디오 상태 (`ha audio info`)

- `input: []` — 입력 장치 없음
- `output`: `Dummy Output` 하나 (`auto_null`)

→ USB 마이크/스피커를 HA Pi 5에 연결하면 HA 오디오에 장치가 추가될 것으로 예상.
Assist Satellite 앱은 이 HA 오디오(PulseAudio)를 사용하고, Kodi 앱은 ALSA HDMI를
직접 사용하는 분리 구성을 기본으로 한다.

## Home Assistant Network Storage 마운트 (`/api/mounts`)

 Supervisor `/mounts` 응답 (요약):

| 이름 | 타입 | usage | state | user_path | 비고 |
| --- | --- | --- | --- | --- | --- |
| `NAS_Backup` | cifs (NAS_IP/Backups) | `backup` | active | `null` | `default_backup_mount`, `/share`·`/media`에 노출 안 됨 |
| `Temp` | cifs (NAS_IP/Temp) | `share` | active | `/share/Temp` | HA SSH 앱 컨테이너 `/share/Temp`에서 실제 파일 확인 (약 595 GB 여유) |

Supervisor `mount.py` 기준 `media` → `<media>/<name>`, `share` → `<share>/<name>`,
`backup` → 경로 없음. 따라서 Kodi 앱이 `map: media:rw, share:rw`를 가지면 HA UI에서
추가한 Media/Share 네트워크 저장소가 별도 인증 없이 Kodi에 `/media/<name>`,
`/share/<name>`로 보인다. (SPEC.md §5)

## 아직 확인하지 않은 것 (Phase 0에서 컨테이너로 실행 필요)

HA SSH 애드온 컨테이너에서는 `/dev`와 호스트 프로세스가 보이지 않으므로 다음은
임시 테스트 컨테이너(`full_access: true`, `host_network: true`, Protection mode off)
에서 확인해야 한다.

- [ ] `card1`(vc4-drm) DRM master 획득 가능 여부 / HAOS 콘솔의 점유 여부 — TV 연결 필요
- [ ] GBM + EGL(V3D)로 실제 화면 출력(`modetest`, `kmscube` 등) — TV 연결 필요
- [x] HDMI-A-1 / HDMI-A-2 커넥터와 `/dev/cec0`/`/dev/cec1`, ALSA `card0`/`card1`의
      대응 관계 (아래 2026-12-21 결과)
- [x] `/dev/video19`(`rpi-hevc-dec`)로 HEVC 샘플 디코드 및 CPU 사용률 (ffmpeg, 아래 결과. Kodi 재생은 TV 연결 필요)
- [ ] `/dev/cec0`/`/dev/cec1`로 TV 리모컨 수신(`cec-ctl` 등) — TV 연결 필요
- [ ] `/dev/snd/pcmC?D0p`로 `aplay` HDMI 재생 — TV 연결 필요
- [ ] 컨테이너에서 udev/libinput으로 입력 장치 인식

## 2026-12-21 테스트 앱 컨테이너 결과 (HDMI 미연결)

`local_kodi`를 로컬 앱으로 설치(`full_access`, `host_network`, Protection mode off)해
확인했다. 측정 시 두 HDMI 커넥터 모두 `disconnected`, CEC 물리 주소 `f.f.f.f`였다(TV 미연결).
프로브는 `/share/kodi-hold` 모드의 `kodi-probe` 출력이다.

### 빌드

- `archive.raspberrypi.com/debian/raspberrypi.gpg.key`는 SHA1 바인딩 서명만 있어 trixie
  `sqv`가 2026-02-01부터 거부한다(`apt-get update` 실패, exit 100). 해시 고정한
  `raspberrypi-archive-keyring_2025.1+rpt1_all.deb`의 `raspberrypi-archive-keyring.pgp`로 해결.
- 설치 결과: `kodi-bin 3:21.3+dfsg-1+rpt3`, `libavcodec61`/`libavfilter10 8:7.1.6-0+deb13u1+rpt1`,
  `libcec7 7.0.0-1+rpt1`, Mesa(`libgl1-mesa-dri`/`libegl-mesa0`/`libgbm1`) `26.2.8-1~bpo13+0~rpt1`.
  로컬 이미지 304 MB.
- `--no-install-recommends`로 `kodi-data`의 Recommends 폰트(`fonts-noto-core`, `fonts-noto-mono`,
  `fonts-roboto-unhinted`)가 빠져 Estuary 폰트 로드 오류 → 명시 설치.
- Kodi 21.3 CLI: `--logging=console`, `--audio-backend=alsa` 지원.

### 장치 (컨테이너 내부)

| 항목 | 결과 |
| --- | --- |
| HEVC | `rpi-hevc-dec` = `/dev/video19` + **`/dev/media2`**. stateless HEVC 컨트롤, `S265` 입력 |
| 기타 V4L2 | `/dev/video20–35`, `/dev/media0–1` = `pispbe`(ISP, Kodi 불필요) |
| dma_heap | `/dev/dma_heap/{system,linux,cma,default_cma_region}` (root 전용 0600) |
| 포트 매핑 | `HDMI-A-1`(connector 35) ↔ `/dev/cec0`(`vc4-hdmi-0`) ↔ ALSA `vc4hdmi0`; `HDMI-A-2`(connector 44) ↔ `/dev/cec1` ↔ `vc4hdmi1` (cec-ctl의 DRM Connector Info) |
| ALSA | `hdmi:CARD=vc4hdmi0,DEV=0`, `hdmi:CARD=vc4hdmi1,DEV=0`. `/proc/asound`은 컨테이너에서 보이지 않음 |
| GPU | `GL_RENDERER = V3D 7.1.7.0`, OpenGL ES 3.1 |

### Kodi 동작 (HDMI 미연결)

- `CWinSystemGbm`: Atomic/Legacy DRM 초기화 실패 로그 후에도 1280x720 GUI로 기동해 계속 실행된다
  (크래시·앱 정지 없음). TV 연결 후 출력되는지는 미확인.
- 오디오: HDMI 싱크가 없어 `hdmi:CARD=vc4hdmi0` 열기 실패를 0.5초마다 재시도(로그 노이즈).
- 옵션 강제 전: `ES: Starting UDP Event server on port 9777`, `JSONRPC Server: Successfully initialized`
  (Kodi 기본 `services.esenabled=true`). LAN에서 TCP 8080/9090은 닫혀 있음(`esallinterfaces=false`).
  `kodi-apply-settings` 적용 후에는 둘 다 시작하지 않음.
- zeroconf: `CZeroconfAvahi::createClient() failed` (avahi/D-Bus 없음). D-Bus 미연결 경고 다수(무해).
- 정지: SIGTERM 후 약 6초 만에 `exited with code 0` — s6 기본 3초였다면 강제 종료됐을 시간.

### HEVC 하드웨어 디코딩 (2026-12-21, ffmpeg `-hwaccel drm`, 화면 출력 없음)

- HAOS의 CMA는 64 MB(`CmaTotal`)이고 평소 여유는 수십 MB 이하다. rpi-ffmpeg는
  `/dev/dma_heap/vidbuf_cached`가 없으면 `linux,cma`에서 프레임을 할당하므로 1080p HEVC조차
  `Failed to alloc ... from dma-heap: Cannot allocate memory`로 멈췄다(SIGTERM도 무시).
- Raspberry Pi OS는 udev로 `vidbuf_cached → system`(Pi 5 HEVC는 IOMMU 뒤)을 만든다. 컨테이너의
  `/dev/dma_heap`은 읽기 전용, `/run`은 nodev, `mount`는 AppArmor가 거부 → `LD_PRELOAD`
  shim(`kodi/dmaheap-shim/`)으로 그 경로만 `system`으로 돌려 해결.
- shim 적용 후 `Hwaccel V4L2 HEVC stateless V4; devices: /dev/media2,/dev/video19`:

| 샘플 (Mac에서 인코딩한 합성 영상) | HW | SW |
| --- | --- | --- |
| 4K HEVC Main10 24fps 40 Mb/s | 119 fps (5.0x), user CPU 0.39 s, 오류 0 | 21 fps (0.89x), user CPU 72.6 s |
| 4K HEVC Main 60fps 40 Mb/s | 146 fps (2.4x), user CPU 0.54 s, 오류 0 | 38 fps (0.63x), user CPU 85.3 s |
| 1080p HEVC Main10 30fps 15 Mb/s | 450 fps (15x) | 57 fps (1.9x) |
| 1080p H.264 High 30fps 10 Mb/s | (HW 없음) | 199–223 fps (6.6–7.4x) |

- 결론: 4K HEVC는 HW 디코딩이 필수(SW는 실시간 미달), shim으로 4K60까지 여유. Kodi의 DRM PRIME
  재생·표시와 GBM 4K 스캔아웃 버퍼(CMA 사용 가능성)는 TV 연결 후 확인.
- 참고: 같은 시간대에 다른 앱 컨테이너의 python3가 반복 OOM-kill되고 스왑 2.2/2.6 GB 사용 중이었다.

### Phase 1 기능 테스트 (2026-12-21, HDMI 미연결)

| 항목 | 결과 |
| --- | --- |
| `webserver: true` + 빈 비밀번호 | `FATAL: webserver is enabled but webserver_password is empty`, 앱 상태 `error` |
| JSON-RPC 인증 (LAN, 8080) | 인증 없음/틀린 비밀번호 401, `kodi`/비밀번호 200 (`JSONRPC.Version` 13.5.0) |
| 9090/tcp, 9777 | LAN에서 닫힘. Kodi 로그에 EventServer/TCP JSON-RPC 미기동 |
| 옵션 소유 키 | JSON-RPC로 `services.esenabled=true` 설정 → 재시작 후 `false`로 복원 |
| GUI 소유 키 | `videoplayer.adjustrefreshrate=2` 재시작 후 유지 |
| `audiooutput.audiodevice` | `ALSA:hdmi:CARD=vc4hdmi0,DEV=0` (미연결 폴백) |
| 종료 코드 | `Application.Quit` → `exited with code 0` → 앱 `stopped` (watchdog off) |
| 재시작 | `hab app restart` 약 10초 |
| HA Kodi 통합 | 호스트/포트/`kodi`/비밀번호로 등록. **`ws_port` 단계**에서 9090 WebSocket 연결 실패 → 빈 값으로 진행하면 HTTP 폴링 모드로 생성. `media_player.volume_set 0.37` → Kodi 음량 37 |
| Network Storage | 컨테이너에서 `/media/NAS_Media`, `/share/Temp`(cifs) 확인. JSON-RPC `Files.GetDirectory`는 Kodi 소스 밖 경로라 `Invalid params`(정상 제한) |
| 백업 제외 | 부분 백업 `local_kodi.tar.gz` 85개 항목에 `.kodi/temp`, `userdata/Thumbnails`, `addons/packages` 없음. DB·`guisettings.xml` 포함 |
| 백업 크기 | 로컬 빌드 앱이라 `image.tar`(~300 MB) 포함, 총 316 MB. 기본 위치가 `NAS_Backup` |
| 복원 | 백업 후 바꾼 GUI 설정이 앱 단독 복원으로 백업 시점 값으로 돌아오고 앱 `started` |
| 비밀번호 저장 | `options.json`(백업 포함)에 평문 |

- 같은 시점에 HA 장기 토큰으로 Supervisor 프록시(`/api/hassio/*`)가 401을 반환(Core `/api/`는 200).
  부분 백업은 SSH 앱의 `ha backups new --app local_kodi`로 만들었다.
- 테스트 후 백업·통합 항목 삭제, 옵션 기본값 복원, 앱 정지.

### 바이너리 애드온 (2026-12-21)

- `kodi-inputstream-adaptive` 21.5.9, `kodi-inputstream-ffmpegdirect` 21.3.7, `kodi-pvr-iptvsimple`
  21.10.2(Debian trixie main)가 rpt Kodi 21.3과 함께 설치되고 Kodi가 인식한다. adaptive는 기본
  활성, 나머지 둘은 기본 비활성(의존하는 애드온 설치 시 Kodi가 활성화).
- `.strm`의 `#KODIPROP:inputstream=...`로 HLS 테스트 스트림을 adaptive·ffmpegdirect 각각으로
  열어 `Dll` 로드, 디먹스, H.264 DRM PRIME 디코더 생성까지 확인. HDMI·오디오 싱크가 없어 재생
  속도·화면은 미확인(TV 연결 후).
- 용도: kodi-extras의 `plugin.video.chzzk`(두 inputstream 필수, 실시간 TV는 iptvsimple).
  threadbridge·atmos67은 systemd/sudo/OSMC `.deb`에 의존해 이 앱에서는 동작하지 않는다.

## 2026-12-26 TV 연결 결과

HDMI-A-2에 1080p SDR TV(KTC 43인치, EDID 오디오: LPCM 2ch, AC-3 5.1)를 연결해 확인했다.

| 항목 | 결과 |
| --- | --- |
| 영상 | GBM 1920x1080@60, `HDMI-A-2` 자동 선택, 홈 화면 표시(육안 확인) |
| HA PulseAudio 점유 | 유휴(`IDLE`)에서도 `vc4hdmi1`을 열어 두어 Kodi 오디오 실패. 카드 프로필 `off`로 해결(`kodi-pulse-card`), 종료 시 복원 |
| CEC | `/dev/cec1`로 TV 끄기 약 6초, 켜기 약 16초(Kodi는 계속 실행) |
| HEVC 1080p30 10-bit / 4K24 10-bit / 4K60 8-bit | 모두 `ff-hevc-drm_prime`, 실시간 재생, CPU 약 2/3/5%. 출력은 1080p, 드롭프레임 미측정 |
| PCM 디코딩 | E-AC-3, DTS, DTS-HD MA, TrueHD, AAC, FLAC 재생 |
| AC-3 패스스루 | `pt-ac3`, ALSA `AES0=0x06`, 49초 전체 재생(소리는 직접 들어 확인하지 않음). 저장된 `passthroughdevice=Default`로는 디코딩으로 바뀌어 옵션 소유 키로 옮김 |
| AV 싱크 | 플래시와 소리 일치(육안) |
| 주사율 전환 중 오디오 | HDMI 장치를 순간적으로 열지 못하면 Kodi가 ALSA `default`(PulseAudio 빈 출력)로 넘어가 무음. `/data/.asoundrc`로 `default`를 HDMI로 지정. HDMI를 약 0.25초 가로채 실패를 만들면 0.5초 뒤 다시 열고 재생이 약 4초 늦게 시작, 5초 가로채면 그 재생은 멈춘 채 회복하지 못함(다시 재생하면 정상) |
| `full_access` 제거 | `video: true` + `devices` 목록으로 4K HEVC(`ff-hevc-drm_prime`), H.264, `pt-ac3`, CEC 켜기/끄기 모두 동작. Supervisor 등급 1 → 4. 입력 장치를 나중에 꽂는 경우는 미확인 |
| 치지직 라이브 | FFmpeg 7.1.1+가 `.m4v` HLS 세그먼트를 거부해 실패. `plugin.video.chzzk` 0.8.1에서 해결 |

미확인: CEC 리모컨 입력(TV 리모컨이 없어 사운드바 리모컨으로 음량만 조작), 리모컨 전원 키, 4K/HDR 출력, E-AC-3·DTS·TrueHD 패스스루(지원 리시버 필요), USB 키보드 입력의 tty1 누출,
TV를 끈 채 부팅, 강제 종료 후 PulseAudio 프로필 복원(스텁으로만 확인).
