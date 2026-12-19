# PoC / Phase 0 프로브

이 폴더는 HA OS Pi 5에서 Kodi HA App이 HDMI/DRM/CEC/ALSA/하드웨어 디코딩을 실제로
사용할 수 있는지 확인하는 읽기 전용 프로브와 결과를 둔다.

- [RESULTS.md](RESULTS.md): 2026-12-19 HAOS 18.5 Pi 5 실측 결과와 남은 확인 항목
- [`scripts/probe-haos.sh`](../scripts/probe-haos.sh): HA SSH 애드온에서 실행하는 읽기 전용 정보 수집 스크립트

## 실행 방법 (HA SSH 애드온)

```sh
sh probe-haos.sh
```

컨테이너 내부 `/dev` 접근, DRM master, GBM 출력, CEC 제어, V4L2 디코드, ALSA 재생은
SSH 애드온에서 보이지 않으므로 Phase 0에서 임시 테스트 앱 컨테이너로 별도 확인한다.
결과는 `RESULTS.md`에 갱신한다.
