# ha-app-kodi

Home Assistant OS에서 **Kodi를 HA App(Supervisor 컨테이너)** 으로 실행하기 위한
초안 저장소입니다. 아직 구현 전 단계이며, 상세 설계는 [SPEC.md](SPEC.md),
단계별 계획은 [PLAN.md](PLAN.md), HA OS Pi 5 실측값은
[poc/RESULTS.md](poc/RESULTS.md)에 있습니다.

- App 초안: [kodi/](kodi/) (`config.yaml`, `Dockerfile`, s6 `rootfs/`, `DOCS.md`)
- App 문서: [kodi/DOCS.md](kodi/DOCS.md)
- 상세 설계: [SPEC.md](SPEC.md)
- 계획/로드맵: [PLAN.md](PLAN.md)

## 목표

Raspberry Pi 5의 Home Assistant OS(HAOS 18.x, aarch64) 위에서 Kodi를 실행하고
다음을 지원하는 것을 목표로 합니다.

- **HDMI 출력**: HAOS 커널의 `vc4-drm` + `v3d`를 사용하는 KMS/DRM GBM 렌더링
- **HDMI-CEC**: `/dev/cec0`/`/dev/cec1` 기반 TV 리모컨 제어
- **하드웨어 디코딩**: `/dev/video19` (`rpi-hevc-dec`) + rpi-ffmpeg V4L2 Request API로
  HEVC/H.265 4K 하드웨어 디코딩 (Pi 5는 H.264 하드웨어 디코더가 없어 소프트웨어 디코딩)
- **HDMI 오디오**: ALSA HDMI PCM 출력
- **원격 제어/영속 데이터**: Kodi JSON-RPC/EventServer, `/data`에 Kodi 프로필 보존

## 상태

| 항목 | 상태 |
| --- | --- |
| 요구사항/하드웨어 조사 | 완료 (HAOS 18.5 Pi 5 실측) |
| 계획/아키텍처 | 초안 작성 |
| HA App 스켈레톤 | 초안 (`kodi/`) — 빌드/설치 전 |
| Kodi 런타임/하드웨어 디코딩 | 미구현 (Phase 1–2) |

## 라이선스 및 상표

- MIT License
- Kodi는 XBMC Foundation의 상표입니다. 이 프로젝트는 독립적인 커뮤니티
  프로젝트이며 XBMC Foundation, Kodi, Home Assistant와 제휴하거나 보증받지
  않습니다.
