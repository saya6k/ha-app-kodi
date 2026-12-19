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

- [ ] `card1`(vc4-drm) DRM master 획득 가능 여부 / HAOS 콘솔의 점유 여부
- [ ] GBM + EGL(V3D)로 실제 화면 출력(`modetest`, `kmscube` 등)
- [ ] HDMI-A-1 / HDMI-A-2 커넥터와 `/dev/cec0`/`/dev/cec1`, ALSA `card0`/`card1`의
      물리 HDMI 포트 대응 관계
- [ ] `/dev/video19`(`rpi-hevc-dec`)로 HEVC 샘플 디코드 및 CPU 사용률
- [ ] `/dev/cec0`/`/dev/cec1`로 TV 리모컨 수신(`cec-ctl` 등)
- [ ] `/dev/snd/pcmC?D0p`로 `aplay` HDMI 재생
- [ ] 컨테이너에서 udev/libinput으로 입력 장치 인식
