# ha-app-kodi 계획 (초안)

- 작성일: 2026-12-19, 갱신: 2026-12-21 (Antigravity 리뷰 반영)
- 상태: 조사/설계 단계 — 실제 앱 빌드·설치·검증은 아직 안 함
- 문서 역할: 이 PLAN은 **순서, 런타임 후보 비교, 리스크**를 다룬다. 요구사항·아키텍처·
  `config.yaml`/옵션 계약·인수 기준은 [SPEC.md](SPEC.md), 기준 환경 실측은
  [poc/RESULTS.md](poc/RESULTS.md)에 있다. 내용을 중복해 적지 않는다.

## 1. 목표

HAOS 18.x / Raspberry Pi 5에서 Kodi를 HA App으로 실행해 HDMI 영상·오디오, CEC 리모컨,
HEVC 하드웨어 디코딩, 설정(`app_config`)·데이터(`/data`) 영속화, HA Network Storage 공유를 지원한다(SPEC §1 R1–R10).

## 2. 현재 상태와 우선순위

- 하드웨어/HAOS 제약 조사, Network Storage 경로 조사 완료(SPEC §3, §5).
- 가장 큰 기술 리스크는 **Pi 5 HEVC HW 디코드를 지원하는 Kodi 런타임 확보**다. 따라서
  런타임 결정을 Phase 0으로 당겨, 테스트 컨테이너 하나로 GBM·CEC·ALSA·HW 디코드를 함께 확인한다.
- 앱 초안(`kodi/`)은 후보 0 런타임 기준으로 작성되어 있다.

## 3. Kodi 런타임 전략

요구 사항: Pi 5 V3D Mesa GLES/EGL + GBM, V4L2 Request HEVC를 지원하는 FFmpeg와 연동된
Kodi, Linux CEC API를 지원하는 libcec, libinput/udev, ALSA.

| 후보 | 내용 | 장점 | 단점/검증 필요 |
| --- | --- | --- | --- |
| **0. Debian trixie + Raspberry Pi apt 저장소** (최우선) | `base-debian:trixie`에 `archive.raspberrypi.com/debian trixie main` 추가 후 `kodi` 설치. 2026-12-20 기준 `kodi 3:21.3+rpt3`, `ffmpeg 8:7.1.6+rpt1`, `libcec7 7.0.0+rpt1` (epoch 3으로 Debian보다 우선) | 빌드 없음. 표준 HA 베이스와 정합. Pi 공식이 Pi 5용으로 유지보수. Kodi 21.3 | V4L2 Request HEVC/DRM PRIME이 컨테이너에서 실제 동작하는지, libcec Linux API 지원, rpt Mesa 필요 여부. RPi 저장소 가용성에 의존 |
| A. LibreELEC 사용자 공간 | LibreELEC 12/13 Pi 5 SYSTEM squashfs **전체**를 rootfs로 쓰고 bashio/s6만 얹는 방식. Debian 베이스에 라이브러리를 섞지 않는다 | Pi 5 HEVC/HDR/CEC 검증된 조합 | LE init/systemd 대체 entrypoint, 비표준 HA 베이스, GPL 소스 공개, 업데이트 추적 부담 |
| B. Debian trixie + 직접 빌드 | rpi-ffmpeg(V4L2 Request 패치)와 필요 시 Kodi를 멀티스테이지 CI에서 빌드 | 버전을 완전히 통제 | 패치 유지보수·빌드 시간 부담이 가장 큼. 후보 0이 있으면 이점이 작음 |
| C. 커뮤니티 Docker Kodi 이미지 | `nordewal/docker-kodi-gbm`, `p-boon/docker-kodi-rpi` 등 | entrypoint/장치 설정 패턴 참고 | 의존하지 않고 패턴만 참고 |

결정 기준: 4K HEVC 10-bit 재생 시 `/dev/video19` 사용·CPU 사용률·드롭프레임, CEC/오디오
동작, 빌드 재현성, 이미지 크기, 업데이트 용이성. **후보 0을 Phase 0에서 검증하고, 실패한
항목에 따라 A 또는 B로 폴백**한다.

## 4. 단계별 계획

### Phase 0 — 런타임 + 하드웨어 프로브 (1–2일)

목표: 후보 0 런타임 테스트 컨테이너(`full_access`, `host_network`)로 HAOS Pi 5에서 DRM/
CEC/V4L2/ALSA를 실제로 쓸 수 있는지, 그리고 런타임이 HW 디코드를 하는지 한 번에 확인.

- [ ] 진단 절차: SSH 앱에서 `touch /share/kodi-hold` 후 앱을 시작하면 Kodi 없이 컨테이너만
  유지된다(SPEC §4.2). 호스트 SSH(22222) 또는 Protection mode off SSH 앱에서
  `docker exec`로 들어가 아래 명령을 실행하고, 끝나면 파일을 지운다.
- [ ] 빌드 시 `kodi-bin`이 `+rpt`가 아니면 실패한다(Dockerfile 가드). `apt-cache policy`로
  `libavcodec*`·`libcec7`도 `+rpt`인지 기록.
- [ ] `kodi/` 초안 이미지(후보 0)를 로컬 앱으로 설치, `modetest`(`libdrm-tests`)/Kodi GBM으로 화면 출력.
  HAOS 콘솔이 DRM master를 점유하는지, Kodi 종료 후 콘솔이 복구되는지 확인.
- [ ] `/dev/media*`와 `rpi-hevc-dec` 연결(`media-ctl -p`), `/dev/dma_heap/*` 필요 여부 확인.
- [ ] rpt Kodi로 4K HEVC 8/10-bit 샘플 재생, 디버그 OSD·`/dev/video19` 사용·CPU 측정.
- [ ] `cec-ctl`로 `/dev/cec0/1` 물리 포트 매핑, Kodi(libcec)로 TV 리모컨 수신.
- [ ] TV를 연결한 상태로 `ha audio info` 재확인 → HA audio 플러그인의 HDMI 점유 여부.
  `aplay -D hdmi:CARD=vc4hdmiN,DEV=0`과 Kodi 오디오 재생.
- [ ] USB 키보드로 Kodi에 입력할 때 HAOS tty1 `ha` CLI로 키가 전달되는지 확인
  (무해한 키만 사용, 예: 화살표/ESC).
- [ ] TV 전원 OFF 상태로 Kodi 시작 → 크래시/정지 여부, 이후 TV ON 시 출력 확인.
- [ ] 결과를 `poc/RESULTS.md`에 기록하고 런타임 확정(실패 시 A/B 폴백 결정).
- 주의: 이 단계는 HA Pi 5에서 Protection mode off 테스트 앱 실행이 필요하므로 진행 전 확인.

### Phase 1 — 최소 동작 앱

목표: SPEC §9 Phase 1 인수 기준 충족.

- [x] 옵션 소유 키를 매 시작 시 `guisettings.xml`에 적용(SPEC §6.3): `ALSA:` 오디오 장치,
  웹서버 활성/포트/사용자명 `kodi`/비밀번호, `services.esenabled`/`esallinterfaces=false` 강제.
  `kodi-apply-settings`(python3, Kodi 의존성으로 이미 설치됨). 2026-12-21 HA에서 ES/9090 미기동 확인.
- [x] 웹서버 보안 계약 검증(기본 off, 빈 비밀번호 시 시작 실패, 인증 401/200). 2026-12-21
- [ ] HDMI 영상/오디오, CEC, 인증된 JSON-RPC, 9090/9777 닫힘, HA Kodi 통합 수동 등록.
- [ ] `/config` 설정과 `/data` 영속화, `timeout: 30` 내 정지(S6 gracetime 20초), 종료 코드 정책(SPEC §4.2).
- [ ] `backup_exclude` 패턴 검증(백업 tar 목록), 복원 테스트, `backup: cold`/hot/`backup_pre` 결정.
- [ ] TV 꺼진 상태 재부팅, Assist Satellite 공존(R9).
- [ ] 이미지 정리: `dbus`/`udev`/`jq` 패키지 필요 여부 확인 후 불필요하면 제거.
- [ ] HA Network Storage(`/share/<name>`, `/media/<name>`) 파일 재생.

### Phase 2 — 하드웨어 디코딩/미디어 품질

- [ ] HEVC 8/10-bit 4K, HDR 출력(가능 범위), H.264 1080p 소프트웨어 디코딩.
- [ ] 오디오 포맷(AAC/AC3/DTS 디코드·패스스루), AV sync.
- [ ] 주사율 전환(23.976/24/25/50/60), 디인터레이스, 한글 자막(CJK 폰트 패키지 추가).
- [ ] 패스스루: AC-3 확인(poc/RESULTS.md). E-AC-3/DTS/TrueHD는 지원 리시버 연결 후 확인.
- 성공 기준: SPEC §9 Phase 2.

### Phase 3 — 제품화

- [ ] DOCS/아이콘/번역 정리, 보안 등급 문서화.
- [ ] CEC TV 전원 연동, standby 정책, HDMI 핫플러그 처리.
- [ ] 보안 최소화(`video` + 개별 경로 `devices`/`udev`/capability 목록/AppArmor/비루트 실행,
  `full_access` 제거 검토). 성공 기준: SPEC §9 Phase 3.
- [ ] (선택) `host_dbus` + 호스트 Avahi로 HA Kodi 통합 zeroconf 자동 발견.
- [ ] CI 빌드/릴리스(`ghcr.io/saya6k/app-kodi`), `ha-apps` 카탈로그 메타데이터, 릴리스 노트.
- [ ] 업그레이드/롤백, 이미지 크기 최적화, Network Storage 소스 자동 시드(선택).

### Phase 4 — 확장 (선택)

- [ ] generic-aarch64/amd64 빌드(VAAPI/NVDEC 등) 지원 검토.
- [ ] 다른 보드/커널에서 DRM/CEC/디코더 매트릭스 정리.
- [ ] Assist Satellite 앱과 같은 HDMI 출력 공유 옵션.

## 5. 리스크와 완화

| 리스크 | 영향 | 완화 |
| --- | --- | --- |
| 후보 0 rpt 빌드가 컨테이너에서 HW 디코드 미동작 | R4 미충족 | Phase 0에서 먼저 확인, A/B 폴백 |
| LAN/로컬에서 JSON-RPC로 애드온 설치 → 호스트 장악 | 보안 사고 | 웹서버 기본 off·비밀번호 필수, `services.esenabled` 강제 off로 무인증 9090 차단, DOCS 경고(SPEC §8.1) |
| TV 꺼진 상태로 부팅(HDMI 미연결) | Kodi GBM 실패 → 앱 정지 | Phase 0 확인, 실패 시 Phase 1에서 대기/재시도 처리 |
| 4K HEVC 재생 시 메모리/CMA 부족 | 재생 실패·OOM | HAOS CMA 64 MB 확인. 디코더 버퍼는 `LD_PRELOAD` shim으로 system heap 사용(poc/RESULTS.md). GBM 스캔아웃 CMA 사용량은 TV 연결 후 측정 |
| USB 키보드 입력의 HAOS tty1 `ha` CLI 누출 | 의도치 않은 호스트 명령 | Phase 0 확인, 누출 시 USB 키보드 미지원 또는 grab/VT 방안 |
| HA audio 플러그인이 vc4 HDMI 점유 | Kodi 무음/오디오 초기화 실패 | Phase 0에서 TV 연결 상태로 확인, PulseAudio 경유 등 대안 |
| HAOS 콘솔/fbcon의 DRM master 점유 | Kodi GBM 시작 실패 | Phase 0 확인 |
| HA `hdmi_cec` 통합과 CEC 어댑터 충돌 | 리모컨 미동작 | DOCS에 둘 중 하나만 사용하도록 명시 |
| 두 HDMI 포트 동시 연결 | 엉뚱한 포트로 출력 | 한 포트만 연결을 지원 구성으로 문서화 |
| `full_access` + Protection mode | 보안 경고/설치 장벽 | 프로토타입 한정, Phase 3 최소 권한 전환 |
| HAOS 업데이트로 커널/ABI 변경 | 런타임 호환성 | Pi 5 HAOS 버전별 스모크 테스트 |
| RPi 저장소 패키지 변경/중단 | 빌드 실패·회귀 | 릴리스 시 패키지 버전 고정 검토, A/B 폴백 경로 유지 |
| 백업 비대/핫 백업 DB 정합성 | 백업 실패·손상 | `backup_exclude`, `backup: cold` 결정 |
| Pi 5 성능/포맷 한계 | H.264 4K/DV 등 미지원 | 지원 매트릭스 문서화 |

## 6. 열린 질문

- TV가 Pi 5의 어느 HDMI 포트(HDMI0/HDMI1)에 연결될 예정인가? (한 포트만 연결)
- USB 마이크/스피커(LVA Assist Satellite 앱용)와 Kodi HDMI 출력을 분리할 계획인가?
- Kodi 목표 버전: 후보 0이면 21.3. 22.x가 필요한가? 한국어 자막/폰트 요구사항은?
- HA Core `hdmi_cec` 통합을 현재 쓰고 있는가?
- Phase 0 테스트 앱 실행(Protection mode off) 진행 시점.
