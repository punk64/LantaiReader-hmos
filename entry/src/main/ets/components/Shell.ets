import { C, FT, R, S } from '../common/Theme';
import { GlyphIcon } from './Icon';

import { t } from '../common/I18n';
function isGlyphIcon(glyph: string): boolean {
  return glyph.length > 0 && glyph.charCodeAt(0) < 128;
}

export interface TabItem {
  label: string;
  glyph: string;
  icon: string;
}

export function tabs(): TabItem[] {
  return [
    { label: t('首页'), glyph: t('首'), icon: 'home' },
    { label: t('书库'), glyph: t('库'), icon: 'library' },
    { label: t('统计'), glyph: t('计'), icon: 'chart' },
    { label: t('我的'), glyph: t('我'), icon: 'user' }
  ];
}

@Component
export struct ScreenHead {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop back: string = '';
  @Prop action: string = '';
  @Prop actionIcon: string = '';
  @Prop actionOn: boolean = false;
  @Prop actionIcon2: string = '';
  @Prop actionOn2: boolean = false;
  @Prop actionIcon3: string = '';
  @Prop actionOn3: boolean = false;
  @Prop brand: boolean = false;
  @Prop titleSize: number = 18;
  onBack: () => void = () => {};
  onAction: () => void = () => {};
  onAction2: () => void = () => {};
  onAction3: () => void = () => {};

  build() {
    Column() {
      if (this.back.length > 0) {
        Row() {
          Row({ space: 6 }) {
            GlyphIcon({ glyphName: 'back', glyphSize: 16, glyphColor: C.tx2 })
            Text(this.back)
              .fontSize(12.5)
              .fontColor(C.tx2)
          }
          .height(26)
          .padding({ left: 4, right: 6 })
          .borderRadius(8)
          .onClick(() => {
            this.onBack();
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
        .margin({ bottom: 4 })
      }

      Row({ space: 10 }) {
        if (this.brand) {
          Row({ space: 9 }) {
            Image($r('app.media.logo_lantai'))
              .width(31)
              .height(31)
              .borderRadius(9)
              .clip(true)
              .border({ width: 1, color: C.accLine })

            Column() {
              Text(t('兰台阅读'))
                .fontSize(17)
                .fontFamily(FT.disp)
                .letterSpacing(3)
                .fontColor(C.acc2)
              Text('LANTAI READER')
                .fontSize(8)
                .fontFamily(FT.mono)
                .letterSpacing(2)
                .fontColor(C.tx4)
                .margin({ top: 1 })
            }
            .alignItems(HorizontalAlign.Start)
          }
        } else {
          Text(this.title)
            .fontSize(this.titleSize)
            .fontFamily(FT.disp)
            .letterSpacing(1)
            .fontColor(C.tx)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }

        Blank()

        if (this.actionIcon3.length > 0) {
          Stack() {
            GlyphIcon({
              glyphName: this.actionIcon3,
              glyphSize: 17,
              glyphColor: this.actionOn3 ? C.acc2 : C.tx2
            })
          }
          .width(33)
          .height(33)
          .borderRadius(10)
          .backgroundColor(this.actionOn3 ? C.accBg : '#00000000')
          .onClick(() => {
            this.onAction3();
          })
        }

        if (this.actionIcon2.length > 0) {
          Stack() {
            GlyphIcon({
              glyphName: this.actionIcon2,
              glyphSize: 17,
              glyphColor: this.actionOn2 ? C.acc2 : C.tx2
            })
          }
          .width(33)
          .height(33)
          .borderRadius(10)
          .backgroundColor(this.actionOn2 ? C.accBg : '#00000000')
          .onClick(() => {
            this.onAction2();
          })
        }

        if (this.actionIcon.length > 0) {
          Stack() {
            GlyphIcon({ glyphName: this.actionIcon, glyphSize: 17, glyphColor: this.actionOn ? C.acc2 : C.tx2 })
          }
          .width(33)
          .height(33)
          .borderRadius(10)
          .backgroundColor(this.actionOn ? C.accBg : '#00000000')
          .border({ width: 1, color: this.actionOn ? C.accLine : '#00000000' })
          .onClick(() => {
            this.onAction();
          })
        }

        if (this.action.length > 0) {
          Text(this.action)
            .fontSize(11.5)
            .fontColor(C.acc)
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .backgroundColor(C.accBg)
            .borderRadius(R.s)
            .onClick(() => {
              this.onAction();
            })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 33 })
      .alignItems(VerticalAlign.Center)

      if (this.brand && this.title.length > 0) {
        Text(this.title)
          .fontSize(21)
          .fontFamily(FT.disp)
          .letterSpacing(1.2)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.tx)
          .width('100%')
          .margin({ top: 8 })
      }

      if (this.sub.length > 0) {
        Text(this.sub)
          .fontSize(11.5)
          .fontColor(C.tx3)
          .width('100%')
          .margin({ top: 3 })
      }
    }
    .width('100%')
    .padding({ left: S.page, right: S.page, top: 12, bottom: 11 })
    .backgroundColor(C.glass)
    .border({ width: { bottom: 1 }, color: C.line })
  }
}

const TAB_PADDING: number = 6;
const TAB_HEIGHT: number = 64;
const TAB_RADIUS: number = 30;
const TAB_GLOW_SIZE: number = 148;
const TAB_GLOW_HALF: number = 74;
const TAB_DRAG_THRESHOLD: number = 4;
const TAB_SETTLE_STIFFNESS: number = 0.2;
const TAB_SETTLE_DAMPING: number = 0.68;
const TAB_SETTLE_FRAME: number = 16;
const TAB_FLING_THRESHOLD: number = 14;
const TAB_FLING_BIAS: number = 0.4;
const TAB_FLING_QUIET: number = 120;
const TAB_ELASTIC_STRETCH: number = 0.06;
const TAB_ELASTIC_SQUASH: number = 0.04;
const TAB_GLOW_STRETCH: number = 0.4;

@Component
export struct BottomTabs {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop current: number = 0;
  onPick: (index: number) => void = () => {};
  @State barWidth: number = 0;
  @State dragIndex: number = -1;
  @State glowX: number = 0;
  @State glowY: number = 32;
  @State glowOpacity: number = 0;
  @State glowStretch: number = 0;
  @State barScaleX: number = 1;
  @State barScaleY: number = 1;
  private dragPos: number = -1;
  private startX: number = 0;
  private startY: number = 0;
  private lastX: number = 0;
  private velocity: number = 0;
  private lastMoveAt: number = 0;
  private dragging: boolean = false;
  private settleTimer: number = -1;
  private settleToken: number = 0;
  private pendingTarget: number = 0;

  aboutToDisappear(): void {
    this.stopSettle();
  }

  private glowColor(alpha: string): string {
    return `#${alpha}${C.acc.substring(1)}`;
  }

  private glowAlpha(stage: number): string {
    const light = C.mode === 'light';
    if (stage === 0) {
      return light ? '85' : '8A';
    }
    if (stage === 1) {
      return light ? '55' : '5C';
    }
    if (stage === 2) {
      return light ? '22' : '26';
    }
    return '00';
  }

  private navShadow(): string {
    return `${C.mode === 'light' ? '#26' : '#99'}${C.shadow.substring(1)}`;
  }

  private glassBrightness(): number {
    return C.mode === 'light' ? 1.0 : 0.88;
  }

  private navGlass(): string {
    return C.navGlass;
  }

  private tabWidth(): number {
    const inner = this.barWidth - TAB_PADDING * 2;
    return inner > 0 ? inner / 4 : 0;
  }

  private contentWidth(): number {
    return this.tabWidth() * 4;
  }

  private tabCenterX(index: number): number {
    const width = this.tabWidth();
    if (width <= 0) {
      return 0;
    }
    return width * (index + 0.5);
  }

  private clampX(value: number): number {
    const wide = this.contentWidth();
    if (wide <= 0) {
      return 0;
    }
    return Math.min(Math.max(value, 0), wide);
  }

  private clampY(value: number): number {
    return Math.min(Math.max(value, 0), TAB_HEIGHT);
  }

  private restY(): number {
    return TAB_HEIGHT / 2;
  }

  private hitIndex(x: number): number {
    const width = this.tabWidth();
    if (width <= 0) {
      return 0;
    }
    return Math.min(Math.max(Math.floor(x / width), 0), 3);
  }

  private clampPosition(value: number): number {
    return Math.min(Math.max(value, 0), 3);
  }

  private activeIndex(): number {
    if (this.dragIndex >= 0) {
      return this.dragIndex;
    }
    return this.current < 0 ? 0 : this.current;
  }

  private applyElastic(position: number): void {
    const ratio = Math.min(1, Math.abs(position - Math.round(position)) * 2);
    this.glowStretch = ratio * TAB_GLOW_STRETCH;
    this.barScaleX = 1 + TAB_ELASTIC_STRETCH * ratio;
    this.barScaleY = 1 - TAB_ELASTIC_SQUASH * ratio;
  }

  private writeDrag(value: number): void {
    this.dragPos = value;
    const rounded = Math.round(value);
    if (this.dragIndex !== rounded) {
      this.dragIndex = rounded;
    }
    this.applyElastic(value);
  }

  private fadeGlow(target: number): void {
    animateTo({ duration: target > 0 ? 120 : 200, curve: Curve.EaseOut }, () => {
      this.glowOpacity = target;
    });
  }

  private stopSettle(): void {
    if (this.settleTimer >= 0) {
      clearInterval(this.settleTimer);
      this.settleTimer = -1;
    }
    this.settleToken = this.settleToken + 1;
  }

  private finishTouch(): void {
    this.dragging = false;
    this.fadeGlow(0);
    this.dragPos = -1;
    this.dragIndex = -1;
    this.glowStretch = 0;
    this.barScaleX = 1;
    this.barScaleY = 1;
  }

  private settleTo(target: number): void {
    this.stopSettle();
    const token = this.settleToken;
    const goalX = this.tabCenterX(target);
    let position = this.dragPos < 0 ? target : this.dragPos;
    let speed = 0;
    this.pendingTarget = target;
    this.settleTimer = setInterval(() => {
      if (token !== this.settleToken) {
        this.stopSettle();
        return;
      }
      const gap = target - position;
      speed = speed * TAB_SETTLE_DAMPING + gap * TAB_SETTLE_STIFFNESS;
      position = position + speed;
      if (Math.abs(target - position) < 0.004 && Math.abs(speed) < 0.004) {
        this.stopSettle();
        this.writeDrag(target);
        this.glowX = goalX;
        this.glowY = this.restY();
        const pick = this.pendingTarget;
        this.onPick(pick);
        this.finishTouch();
        return;
      }
      this.writeDrag(this.clampPosition(position));
      this.glowX = this.glowX + (goalX - this.glowX) * 0.3;
      this.glowY = this.glowY + (this.restY() - this.glowY) * 0.3;
    }, TAB_SETTLE_FRAME);
  }

  private positionAt(x: number): number {
    const width = this.tabWidth();
    if (width <= 0) {
      return 0;
    }
    return this.clampPosition(this.clampX(x) / width - 0.5);
  }

  private beginTouch(x: number, y: number): void {
    this.stopSettle();
    this.dragging = false;
    this.dragPos = -1;
    this.dragIndex = -1;
    this.startX = x;
    this.startY = y;
    this.lastX = x;
    this.velocity = 0;
    this.lastMoveAt = Date.now();
    this.glowX = this.clampX(x);
    this.glowY = this.clampY(y);
    this.fadeGlow(1);
  }

  private moveTouch(x: number, y: number): void {
    const width = this.tabWidth();
    if (width <= 0) {
      return;
    }
    const step = x - this.lastX;
    this.lastX = x;
    this.lastMoveAt = Date.now();
    this.velocity = this.velocity * 0.6 + step * 0.4;
    this.glowX = this.clampX(x);
    this.glowY = this.clampY(y);
    if (!this.dragging) {
      if (Math.abs(x - this.startX) < TAB_DRAG_THRESHOLD) {
        return;
      }
      this.dragging = true;
      this.writeDrag(this.positionAt(x));
      return;
    }
    this.writeDrag(this.positionAt(x));
  }

  private endTouch(x: number, y: number): void {
    if (!this.dragging) {
      if (Math.abs(y - this.startY) >= TAB_DRAG_THRESHOLD) {
        this.settleTo(this.clampPosition(this.current < 0 ? 0 : this.current));
        return;
      }
      this.settleTo(this.hitIndex(x));
      return;
    }
    const current = this.positionAt(x);
    const quiet = Date.now() - this.lastMoveAt > TAB_FLING_QUIET;
    const fling = !quiet && Math.abs(this.velocity) >= TAB_FLING_THRESHOLD ?
      (this.velocity > 0 ? TAB_FLING_BIAS : -TAB_FLING_BIAS) : 0;
    this.settleTo(this.clampPosition(Math.round(current + fling)));
  }

  private cancelTouch(): void {
    this.stopSettle();
    this.finishTouch();
  }

  private handleTouch(event: TouchEvent): void {
    const list = event.changedTouches.length > 0 ? event.changedTouches : event.touches;
    if (list.length === 0) {
      return;
    }
    const x = list[0].x - TAB_PADDING;
    const y = list[0].y;
    if (event.type === TouchType.Down) {
      this.beginTouch(x, y);
    } else if (event.type === TouchType.Move) {
      this.moveTouch(x, y);
    } else if (event.type === TouchType.Up) {
      this.endTouch(x, y);
    } else {
      this.cancelTouch();
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.barWidth > 0) {
        Row()
          .width(TAB_GLOW_SIZE)
          .height(TAB_GLOW_SIZE)
          .borderRadius(TAB_GLOW_HALF)
          .position({ x: this.glowX - TAB_GLOW_HALF, y: this.glowY - TAB_GLOW_HALF })
          .opacity(this.glowOpacity)
          .scale({
            x: 1 + this.glowStretch,
            y: 1 - this.glowStretch * 0.5,
            centerX: TAB_GLOW_HALF,
            centerY: TAB_GLOW_HALF
          })
          .radialGradient({
            center: ['50%', '50%'],
            radius: TAB_GLOW_HALF,
            colors: [[this.glowColor(this.glowAlpha(0)), 0], [this.glowColor(this.glowAlpha(1)), 0.3],
              [this.glowColor(this.glowAlpha(2)), 0.62], [this.glowColor(this.glowAlpha(3)), 1]]
          })
      }

      Row() {
        ForEach(tabs(), (item: TabItem, index: number) => {
          Column({ space: 3 }) {
            Row()
              .width(18)
              .height(2)
              .borderRadius(1)
              .backgroundColor(index === this.activeIndex() ? C.acc2 : '#00000000')
            GlyphIcon({
              glyphName: item.icon,
              glyphSize: 21,
              glyphColor: index === this.activeIndex() ? C.acc2 : C.tx
            })
            Text(item.label)
              .fontSize(10)
              .letterSpacing(0.5)
              .fontColor(index === this.activeIndex() ? C.acc2 : C.tx)
              .maxLines(1)
          }
          .layoutWeight(1)
          .height(TAB_HEIGHT - 4)
          .justifyContent(FlexAlign.Center)
        }, (item: TabItem, index: number) => `${index}-${item.label}-${index === this.activeIndex() ? 1 : 0}`)
      }
      .width('100%')
      .height('100%')
      .padding({ left: TAB_PADDING, right: TAB_PADDING })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(TAB_HEIGHT)
    .borderRadius(TAB_RADIUS)
    .clip(true)
    .scale({ x: this.barScaleX, y: this.barScaleY, centerX: '50%', centerY: '50%' })
    .backgroundEffect({
      radius: 24,
      color: this.navGlass(),
      saturation: 1.3,
      brightness: this.glassBrightness()
    })
    .border({ width: 1, color: C.navEdge })
    .shadow({ radius: 24, color: this.navShadow(), offsetX: 0, offsetY: 8 })
    .onAreaChange((_old, area) => {
      const width = Number(area.width);
      if (width <= 0 || width === this.barWidth) {
        return;
      }
      this.barWidth = width;
      if (this.dragPos < 0) {
        this.glowX = this.tabCenterX(this.activeIndex());
      }
    })
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
  }
}

@Component
export struct NavRow {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop glyph: string = '';
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop right: string = '';
  @Prop danger: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row({ space: 11 }) {
      if (this.glyph.length > 0) {
        Stack() {
          if (isGlyphIcon(this.glyph)) {
            GlyphIcon({ glyphName: this.glyph, glyphSize: 15, glyphColor: this.danger ? C.bad : C.tx2 })
          } else {
            Text(this.glyph)
              .fontSize(10.5)
              .fontColor(this.danger ? C.bad : C.tx2)
          }
        }
        .width(30)
        .height(30)
        .backgroundColor(C.bg3)
        .borderRadius(8)
      }

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(12.5)
          .fontColor(this.danger ? C.bad : C.tx)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.sub.length > 0) {
          Text(this.sub)
            .fontSize(10)
            .fontColor(C.tx4)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.right.length > 0) {
        Text(this.right)
          .fontSize(10)
          .fontColor(C.tx4)
      }
      Text('›')
        .fontSize(14)
        .fontColor(C.tx4)
    }
    .width('100%')
    .padding({ top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct ToggleRow {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop glyph: string = '';
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop isOn: boolean = false;
  onSwitch: (value: boolean) => void = () => {};

  build() {
    Row({ space: 11 }) {
      if (this.glyph.length > 0) {
        Stack() {
          if (isGlyphIcon(this.glyph)) {
            GlyphIcon({ glyphName: this.glyph, glyphSize: 15, glyphColor: C.tx2 })
          } else {
            Text(this.glyph)
              .fontSize(10.5)
              .fontColor(C.tx2)
          }
        }
        .width(30)
        .height(30)
        .backgroundColor(C.bg3)
        .borderRadius(8)
      }

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(12.5)
          .fontColor(C.tx)
          .width('100%')
        if (this.sub.length > 0) {
          Text(this.sub)
            .fontSize(10)
            .fontColor(C.tx4)
            .maxLines(2)
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(C.acc)
        .switchPointColor(C.bg)
        .width(38)
        .height(22)
        .onChange((value: boolean) => {
          this.onSwitch(value);
        })
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct Pill {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop label: string = '';
  @Prop tone: string = 'mute';

  private tint(): string {
    if (this.tone === 'done') {
      return C.ok;
    }
    if (this.tone === 'acc') {
      return C.acc2;
    }
    if (this.tone === 'warn') {
      return C.warn;
    }
    if (this.tone === 'bad') {
      return C.bad;
    }
    if (this.tone === 'info') {
      return C.info;
    }
    return C.tx3;
  }

  build() {
    Text(this.label)
      .fontSize(8.5)
      .fontColor(this.tint())
      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
      .borderRadius(3)
      .border({ width: 1, color: this.tint() })
  }
}

@Component
export struct SegBar {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop options: string[] = [];
  @Prop current: number = 0;
  onPick: (index: number) => void = () => {};

  build() {
    Row() {
      ForEach(this.options, (label: string, index: number) => {
        Text(label)
          .fontSize(11)
          .fontColor(index === this.current ? C.acc2 : C.tx3)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(27)
          .backgroundColor(index === this.current ? C.accBg : Color.Transparent)
          .borderRadius(7)
          .onClick(() => {
            this.onPick(index);
          })
      }, (label: string, index: number) => `${index}-${label}`)
    }
    .width('100%')
    .padding(3)
    .backgroundColor(C.bg2)
    .borderRadius(9)
    .border({ width: 1, color: C.line })
  }
}

@Component
export struct ActionBtn {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop label: string = '';
  @Prop primary: boolean = false;
  @Prop danger: boolean = false;
  @Prop glyph: string = '';
  onTap: () => void = () => {};

  private fg(): string {
    if (this.primary) {
      return C.onAcc;
    }
    return this.danger ? C.bad : C.tx2;
  }

  build() {
    Row({ space: 5 }) {
      if (this.glyph.length > 0) {
        if (isGlyphIcon(this.glyph)) {
          GlyphIcon({ glyphName: this.glyph, glyphSize: 14, glyphColor: this.fg() })
        } else {
          Text(this.glyph)
            .fontSize(10.5)
            .fontColor(this.fg())
        }
      }
      Text(this.label)
        .fontSize(12)
        .fontColor(this.fg())
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(36)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.primary ? C.acc : C.bg2)
    .borderRadius(10)
    .border({ width: 1, color: this.primary ? C.acc : (this.danger ? C.bad : C.line2) })
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct CardBox {
  @StorageLink('uiTick') uiTick: number = 0;
  @BuilderParam content: () => void;
  @Prop padH: number = 13;
  @Prop padV: number = 2;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding({ left: this.padH, right: this.padH, top: this.padV, bottom: this.padV })
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }
}

@Component
export struct GroupHead {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop title: string = '';
  @Prop meta: string = '';
  @Prop action: string = '';
  onAction: () => void = () => {};

  build() {
    Row() {
      Text(this.title)
        .fontSize(14.5)
        .fontColor(C.tx)
        .fontWeight(FontWeight.Medium)
        .letterSpacing(0.8)
      if (this.meta.length > 0) {
        Text(this.meta)
          .fontSize(9.5)
          .fontColor(C.tx4)
          .margin({ left: 7 })
      }
      Blank()
      if (this.action.length > 0) {
        Text(`${this.action} ›`)
          .fontSize(10.5)
          .fontColor(C.tx3)
          .onClick(() => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ top: 20, bottom: 9 })
  }
}

@Component
export struct NoteCard {
  @StorageLink('uiTick') uiTick: number = 0;
  @Prop text: string = '';

  build() {
    Row({ space: 8 }) {
      Text('i')
        .fontSize(9)
        .fontColor(C.tx4)
        .textAlign(TextAlign.Center)
        .width(15)
        .height(15)
        .borderRadius(8)
        .border({ width: 1, color: C.line2 })
        .margin({ top: 1 })
      Text(this.text)
        .fontSize(10)
        .fontColor(C.tx4)
        .lineHeight(17)
        .layoutWeight(1)
    }
    .width('100%')
    .padding(11)
    .alignItems(VerticalAlign.Top)
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }
}
