# README 소개 툰 — 이미지 생성 프롬프트 (2편 × 4컷)

GPT Image / Grok 등 생성형 이미지 모델용 프롬프트. 각 컷을 **개별 이미지**로
생성하는 것을 기준으로 하며(모델마다 한 장에 4컷 그리드를 뽑는 것보다 개별
생성이 품질·일관성 모두 유리), README에는 아래 스니펫(docs/toon-prompts.md
하단)으로 이어 붙인다.

## 0. 공통 스타일(모든 컷 프롬프트 앞에 붙인다)

```
A clean, minimal flat-illustration comic panel in a modern web-toon style.
Soft rounded shapes, thin dark outlines, generous white space.
Main character: a Korean office worker in their early 30s, short black hair,
round glasses, wearing a light gray hoodie. Same character in every panel.
Setting: a tidy home-office desk with a laptop and a secondary monitor on a
monitor arm. Cool color palette with an indigo-blue (#0061A4) accent —
screens and UI elements glow in this blue. No photo-realism, no 3D render.
Aspect ratio 1:1, composition focused on the character and the screens.
```

한국어 요약: 부드러운 라운드 플랫 일러스트 웹툰 스타일 / 30대 초반 한국인
직장인(검은 단발 + 라운드 안경 + 연회색 후디, 모든 컷 동일 인물) / 노트북 +
보조 모니터 책상 / 인디고 블루(#0061A4) 포인트 / 1:1 비율.

**텍스트 주의**: 이미지 모델의 한국어 렌더링은 불안정하다. 말풍선·UI 문구는
비워두고(“no text, empty speech bubble”), 실제 문구는 README 캡션으로
처리한다. 영문 최소 텍스트만 필요하면 프롬프트에 정확한 문자열을 지정한다.

**일관성 팁**: 같은 모델·같은 시드로 연속 생성, 또는 첫 컷 결과를 참조
이미지로 함께 입력(GPT Image의 경우 “keep the same character and room as
the reference image”)한다. 캐릭터 묘사 문장은 매 프롬프트에 그대로 복붙.

---

## 1편 — 페인 포인트: “매번 다시 맞추는 정렬”

### 컷 1-1. PC 전원 켬

```
[공통 스타일 프롬프트] +
The character presses the power button on a desktop PC under the desk.
Morning light through a window, the character looks a little sleepy but
fresh. Both monitors on the desk are still dark. No text.
```

한국어: 책상 아래 PC 본체의 전원 버튼을 누른다. 아침 햇살, 졸린-but-개운한
표정. 두 모니터 화면은 아직 꺼져 있음.

### 컷 1-2. 보조 모니터 연결

```
[공통 스타일 프롬프트] +
The character plugs a USB-C cable into the side of the portable secondary
monitor, satisfied smile. The portable monitor lights up showing a simple
blue desktop wallpaper. The main laptop screen is already on. No text.
```

한국어: 휴대용 보조 모니터에 USB-C 케이블을 꽂는다. 만족스러운 미소, 보조
모니터가 파란 바탕화면으로 켜진다.

### 컷 1-3. 커서가 화면에 걸린다 (핵심 컷)

```
[공통 스타일 프롬프트] +
Close-up of the two screens with a visual metaphor: the two monitors are
misaligned in the virtual desktop — one screen noticeably higher than the
other. A large mouse cursor moves toward the right edge of the left screen
and bumps into an invisible wall, stopped dead, with a comic-style impact
star burst at the edge. The character behind the desk stares in confusion,
sweat drop on the temple. No text.
```

한국어: 두 모니터가 어긋나게 배치된 상태(가상 데스크톱 개념 시각화). 커서가
왼쪽 화면 가장자리에서 보이지 않는 벽에 **쿵** 하고 막힌다(만화식 임팩트
효과). 인물은 당황, 관자놀이에 땀 한 방울.

### 컷 1-4. 제어판에서 다시 정렬

```
[공통 스타일 프롬프트] +
The character, tired and slouched, drags a small monitor rectangle inside a
“display settings” window on the main screen. The settings window shows two
rectangle screens being re-arranged by dragging (simple indigo-blue UI
shapes, no readable text). A wall clock shows time has passed; the character
lets out a long sigh. No readable text.
```

한국어: 지친 표정으로 설정 창에서 모니터 사각형을 드래그해 다시 맞춘다.
벽시계로 시간이 흘렀음을 표시, 길게 한숨. (설정 창은 읽을 수 없는 단순 UI
블록으로)

### 1편 캡션(README용)

> **매번 반복되는 5분** — PC를 켜고 모니터를 연결했더니 배치가 어긋나 있어서
> 커서는 화면에 걸리고, 결국 제어판에서 정렬을 다시 맞춘다.

---

## 2편 — 문제 해결: “Display Align이 알아서”

### 컷 2-1. PC 전원 켬

```
[공통 스타일 프롬프트] +
Same character and same desk as before, pressing the PC power button with a
relaxed smile. Morning light, both monitors still dark. Same composition as
episode 1 panel 1. No text.
```

한국어: 1편 컷 1과 같은 구도·같은 인물. 여유로운 미소로 전원 버튼.

### 컷 2-2. 보조 모니터 연결

```
[공통 스타일 프롬프트] +
Same as before: the character plugs the USB-C cable into the portable
monitor. The monitor lights up. In the system tray at the corner of the main
screen, a tiny blue monitor icon is quietly visible. No text.
```

한국어: 1편 컷 2와 동일한 행동. 메인 화면 구석 트레이에 작은 파란 아이콘이
조용히 떠 있음(앱이 상주 중임을 암시).

### 컷 2-3. 자동 복원 알림 (핵심 컷)

```
[공통 스타일 프롬프트] +
A Windows-style toast notification pops up at the bottom-right corner of the
main screen: a small rounded rectangle card with the blue two-monitor app
icon on the left, a bold title line, a short body line, and a wide preview
strip showing three small monitor rectangles neatly aligned. The preview
rectangles snap into perfect alignment with a subtle sparkle/flash effect.
The character points at it with a pleasantly surprised smile. All text lines
are rendered as simple unreadable line placeholders. No readable text.
```

한국어: 우하단에 Windows 토스트가 떠 있다 — 파란 모니터 2개 앱 아이콘 +
제목/본문(읽을 수 없는 라인으로) + 모니터 3개가 가지런히 정렬되는 미리보기
스트립(반짝임 효과). 인물은 놀라면서 반가운 표정.

### 컷 2-4. 이전처럼 사용

```
[공통 스타일 프롬프트] +
The character leans back relaxed, one hand on the mouse. On the screens, a
mouse cursor with a smooth dotted motion trail crosses freely from the left
screen to the right screen through the seamlessly aligned edges. The
character smiles, coffee mug on the desk. No text.
```

한국어: 몸을 기대고 여유롭게 작업. 커서가(점선 궤적으로) 왼쪽 화면에서
오른쪽 화면으로 **막힘 없이** 자연스럽게 넘어간다. 캔커피, 미소.

### 2편 캡션(README용)

> **Display Align을 켜두면** — 모니터를 연결하는 순간 저장된 배치로 자동
> 복원하고 알림으로 알려준다. 이전처럼 바로 작업을 계속.

---

## README 삽입 스니펫

생성한 이미지를 `docs/images/toon-ep1-1.png` … `toon-ep2-4.png`로 저장한 뒤:

```markdown
## 왜 필요한가요?

**[1편] 매번 다시 맞추는 정렬** — PC를 켜고 모니터를 연결했더니 배치가
어긋나 커서가 화면에 걸리고, 결국 제어판에서 정렬을 다시 맞추게 된다.

| 컷 1 | 컷 2 | 컷 3 | 컷 4 |
|---|---|---|---|
| ![PC 전원](docs/images/toon-ep1-1.png) | ![모니터 연결](docs/images/toon-ep1-2.png) | ![커서가 걸림](docs/images/toon-ep1-3.png) | ![수동 재정렬](docs/images/toon-ep1-4.png) |

**[2편] Display Align이 알아서** — 모니터를 연결하는 순간 저장된 배치로
자동 복원하고, 알림으로 알려준다. 이전처럼 바로 작업을 계속.

| 컷 1 | 컷 2 | 컷 3 | 컷 4 |
|---|---|---|---|
| ![PC 전원](docs/images/toon-ep2-1.png) | ![모니터 연결](docs/images/toon-ep2-2.png) | ![자동 복원 알림](docs/images/toon-ep2-3.png) | ![이어서 작업](docs/images/toon-ep2-4.png) |
```

이미지가 준비되기 전까지 README에는 위 섹션을 주석 형태로 넣어 둔다.
