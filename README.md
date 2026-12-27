# ha-app-kodi

Home Assistant OS(Raspberry Pi 5)에서 **Kodi를 HA App(Supervisor 컨테이너)** 으로
실행하는 앱의 소스 저장소입니다. 설치는 [saya6k/ha-apps](https://github.com/saya6k/ha-apps)
카탈로그에서 합니다. 이 저장소에는 소스, Dockerfile, CI가 있습니다.

- App: [kodi/](kodi/) (`config.yaml`, `Dockerfile`, s6 `rootfs/`, `DOCS.md`)
- 실측 기록: [poc/RESULTS.md](poc/RESULTS.md)
- App 문서: [kodi/DOCS.md](kodi/DOCS.md)
- 상세 설계: [SPEC.md](SPEC.md)
- 계획/로드맵: [PLAN.md](PLAN.md)

## 기능

Raspberry Pi 5의 Home Assistant OS(HAOS 18.x, aarch64) 위에서 Kodi를 실행하고
다음을 지원합니다.

- **HDMI 출력**: HAOS 커널의 `vc4-drm` + `v3d`를 사용하는 KMS/DRM GBM 렌더링
- **HDMI-CEC**: `/dev/cec0`/`/dev/cec1` 기반 TV 리모컨 제어
- **하드웨어 디코딩**: `/dev/video19` (`rpi-hevc-dec`) + rpi-ffmpeg V4L2 Request API로
  HEVC/H.265 4K 하드웨어 디코딩 (Pi 5는 H.264 하드웨어 디코더가 없어 소프트웨어 디코딩)
- **HDMI 오디오**: ALSA HDMI PCM 출력과 패스스루
- **원격 제어/영속 데이터**: Kodi HTTP/JSON-RPC, 설정은 앱 설정 폴더(`app_config`)에, 애드온과 라이브러리는 `/data`에 보존

## 릴리스

1. `main`에 병합하면 release-drafter가 릴리스 초안을 갱신합니다.
2. 초안을 게시하면 `build.yml`이 `ghcr.io/saya6k/app-kodi:{버전}`을 올립니다.
3. 빌드가 ha-apps에 알리고, ha-apps가 버전 갱신 PR을 엽니다.

## 라이선스 및 상표

- MIT License
- Kodi는 XBMC Foundation의 상표입니다. 이 프로젝트는 독립적인 커뮤니티
  프로젝트이며 XBMC Foundation, Kodi, Home Assistant와 제휴하거나 보증받지
  않습니다.
