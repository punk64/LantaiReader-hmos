import { C, R, S } from '../common/Theme';
import { F } from '../common/Format';
import { ActionBtn, GroupHead, NoteCard, Pill, ScreenHead, ToggleRow } from '../components/Shell';
import { EmptyView, ErrorView, LoadingView, ProgressBar } from '../components/StateViews';
import { appStore } from '../model/AppStore';
import { Prefs, PrefKeys } from '../model/Prefs';
import { BookItem, BookStat, DayStat, HourStat, ReadingStats } from '../model/LantaiModels';
import { progressOutbox, FlushReport } from '../net/ProgressOutbox';
import { readingTracker, SessionFlushReport } from '../net/ReadingSession';
import { orphanSweep, SweepReport } from '../net/OrphanSweep';

import { t } from '../common/I18n';
interface Metric {
  value: string;
  unit: string;
  label: string;
}

interface BarItem {
  date: string;
  label: string;
  ratio: number;
  readRatio: number;
  listenRatio: number;
  today: boolean;
}

interface HourItem {
  hour: number;
  ratio: number;
  readRatio: number;
  listenRatio: number;
  durationMs: number;
  readMs: number;
  listenMs: number;
  days: number;
  avgMs: number;
}

interface HourDetail {
  title: string;
  hasData: boolean;
  total: string;
  avg: string;
  days: string;
  split: string;
}

interface WeekItem {
  label: string;
  ratio: number;
  durationMs: number;
}

interface RankRow {
  bookId: string;
  title: string;
  meta: string;
  percent: number;
}

interface RankGroup {
  key: string;
  title: string;
  rows: RankRow[];
}

function emptyMetrics(): Metric[] {
  return [
    { value: '—', unit: '', label: t('区间时长') },
    { value: '—', unit: '', label: t('读书时长') },
    { value: '—', unit: '', label: t('听书时长') },
    { value: '—', unit: '', label: t('今日') },
    { value: '—', unit: '', label: t('日均') },
    { value: '—', unit: '', label: t('翻页数') },
    { value: '—', unit: '', label: t('读过的书') },
    { value: '—', unit: '', label: t('连续天数') }
  ];
}

const WEEK_LABEL: string[] = ['日', '一', '二', '三', '四', '五', '六'];

const GRAINS: string[] = ['week', 'month', 'year', 'custom'];

@Component
export struct StatsPage {
  @StorageLink('uiTick') uiTick: number = 0;
  @Consume('nav') nav: NavPathStack;
  @State incognito: boolean = false;
  @State loading: boolean = true;
  @State error: string = '';
  @State metrics: Metric[] = emptyMetrics();
  @State rangeText: string = '';
  @State bars: BarItem[] = [];
  @State peakText: string = '';
  @State rankGroups: RankGroup[] = [];
  @State sessions: number = 0;
  @State progress: number = 0;
  @State lastSyncAt: number = 0;
  @State syncPhase: string = 'idle';
  @State syncDone: number = 0;
  @State syncTotal: number = 0;
  @State syncSent: number = 0;
  @State syncDropped: number = 0;
  @State syncFailed: number = 0;
  @State syncRemain: number = 0;
  @State sweepNote: string = '';
  @State grain: string = 'month';
  @State fromDate: string = '';
  @State toDate: string = '';
  @State recent: boolean = true;
  @State hours: HourItem[] = [];
  @State selectedHour: number = -1;
  @State weekItems: WeekItem[] = [];

  aboutToAppear(): void {
    const stamp: string = Prefs.read(PrefKeys.syncAt);
    this.lastSyncAt = stamp.length > 0 ? parseInt(stamp, 10) : 0;
    this.toDate = this.todayText();
    this.fromDate = this.daysAgoText(29);
    this.reload();
  }

  private dateText(stamp: Date): string {
    return `${stamp.getFullYear()}-${F.pad(stamp.getMonth() + 1)}-${F.pad(stamp.getDate())}`;
  }

  private todayText(): string {
    return this.dateText(new Date());
  }

  private daysAgoText(days: number): string {
    const now: Date = new Date();
    return this.dateText(new Date(now.getFullYear(), now.getMonth(), now.getDate() - days));
  }

  private parseDate(text: string): Date {
    const parts: string[] = text.split('-');
    if (parts.length !== 3) {
      return new Date();
    }
    return new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
  }

  private grainLabel(g: string): string {
    if (g === 'week') {
      return t('周');
    }
    if (g === 'month') {
      return t('月');
    }
    if (g === 'year') {
      return t('年');
    }
    return t('自定义');
  }

  private rangeLabel(): string {
    if (this.recent) {
      if (this.grain === 'week') {
        return t('最近 7 天');
      }
      if (this.grain === 'month') {
        return t('最近 30 天');
      }
      if (this.grain === 'year') {
        return t('最近 365 天');
      }
    }
    return `${this.fromDate} ~ ${this.toDate}`;
  }

  private pickGrain(g: string): void {
    if (g === 'custom') {
      this.pickCustom();
      return;
    }
    this.grain = g;
    this.recent = true;
    const span: number = g === 'week' ? 6 : (g === 'month' ? 29 : 364);
    this.toDate = this.todayText();
    this.fromDate = this.daysAgoText(span);
    this.loadRange();
  }

  private pickCustom(): void {
    this.pickDate(this.fromDate, (start: string) => {
      this.pickDate(this.toDate, (end: string) => {
        this.grain = 'custom';
        this.recent = false;
        this.fromDate = start <= end ? start : end;
        this.toDate = start <= end ? end : start;
        this.loadRange();
      });
    });
  }

  private pickDate(current: string, onPick: (value: string) => void): void {
    const selected: Date = current.length === 10 ? this.parseDate(current) : new Date();
    DatePickerDialog.show({
      start: new Date(2000, 0, 1),
      end: new Date(2100, 11, 31),
      selected: selected,
      onDateAccept: (value: Date) => {
        onPick(this.dateText(value));
      }
    });
  }

  private shiftPeriod(dir: number): void {
    if (this.grain === 'custom') {
      return;
    }
    const anchor: Date = this.parseDate(this.toDate);
    let from: Date;
    let to: Date;
    if (this.grain === 'week') {
      const offset: number = (anchor.getDay() + 6) % 7;
      const monday: Date = new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate() - offset + dir * 7);
      from = monday;
      to = new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + 6);
    } else if (this.grain === 'month') {
      const first: Date = new Date(anchor.getFullYear(), anchor.getMonth() + dir, 1);
      from = first;
      to = new Date(first.getFullYear(), first.getMonth() + 1, 0);
    } else {
      const first: Date = new Date(anchor.getFullYear() + dir, 0, 1);
      from = first;
      to = new Date(first.getFullYear(), 11, 31);
    }
    this.recent = false;
    this.fromDate = this.dateText(from);
    this.toDate = this.dateText(to);
    this.loadRange();
  }

  private weekOf(date: string): string {
    const parts: string[] = date.split('-');
    if (parts.length !== 3) {
      return '';
    }
    const stamp: Date = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
    return t(WEEK_LABEL[stamp.getDay()]);
  }

  private thousands(value: number): string {
    const text: string = `${Math.floor(value)}`;
    let out: string = '';
    for (let index = 0; index < text.length; index++) {
      const rest: number = text.length - index;
      out += text.charAt(index);
      if (rest > 1 && rest % 3 === 1) {
        out += ',';
      }
    }
    return out;
  }

  private durationValue(ms: number): string {
    const hours: number = Math.floor(ms / 3600000);
    return hours > 0 ? `${hours}` : `${Math.floor(ms / 60000)}`;
  }

  private durationUnit(ms: number): string {
    const hours: number = Math.floor(ms / 3600000);
    const minutes: number = Math.floor(ms / 60000) % 60;
    return hours > 0 ? `h ${minutes}m` : 'm';
  }

  private spanDays(from: string, to: string): number {
    const start: Date = this.parseDate(from.substring(0, 10));
    const end: Date = this.parseDate(to.substring(0, 10));
    const days: number = Math.round((end.getTime() - start.getTime()) / 86400000) + 1;
    return days > 0 ? days : 1;
  }

  private fillDays(raw: DayStat[], from: string, to: string): DayStat[] {
    const fromKey: string = from.length >= 10 ? from.substring(0, 10) : '';
    const toKey: string = to.length >= 10 ? to.substring(0, 10) : '';
    if (fromKey === '' || toKey === '' || fromKey > toKey) {
      return raw.slice();
    }
    const map: Map<string, DayStat> = new Map<string, DayStat>();
    for (let index = 0; index < raw.length; index++) {
      map.set(raw[index].date.substring(0, 10), raw[index]);
    }
    const out: DayStat[] = [];
    let cursor: Date = this.parseDate(fromKey);
    while (this.dateText(cursor) <= toKey) {
      const key: string = this.dateText(cursor);
      const hit: DayStat | undefined = map.get(key);
      if (hit !== undefined) {
        out.push(hit);
      } else {
        out.push({
          date: key,
          durationMs: 0,
          readDurationMs: 0,
          listenDurationMs: 0,
          pagesRead: 0,
          readPagesRead: 0,
          listenPagesRead: 0,
          sessionCount: 0,
          readSessionCount: 0,
          listenSessionCount: 0
        });
      }
      cursor = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate() + 1);
    }
    return out;
  }

  private todayMs(days: DayStat[]): number {
    const key: string = this.todayText();
    let total: number = 0;
    for (let index = 0; index < days.length; index++) {
      if (days[index].date.substring(0, 10) === key) {
        total += days[index].durationMs;
      }
    }
    return total;
  }

  private streakDays(days: DayStat[]): number {
    const keys: Set<string> = new Set<string>();
    for (let index = 0; index < days.length; index++) {
      if (days[index].durationMs > 0 || days[index].pagesRead > 0) {
        keys.add(days[index].date.substring(0, 10));
      }
    }
    let count: number = 0;
    const now: Date = new Date();
    for (let offset = 0; offset < 400; offset++) {
      const day: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() - offset);
      if (keys.has(this.dateText(day))) {
        count += 1;
      } else if (offset > 0) {
        break;
      }
    }
    return count;
  }

  private weekItemsOf(days: DayStat[]): WeekItem[] {
    const sums: number[] = [0, 0, 0, 0, 0, 0, 0];
    for (let index = 0; index < days.length; index++) {
      const day: Date = this.parseDate(days[index].date.substring(0, 10));
      sums[day.getDay()] += days[index].durationMs;
    }
    let peak: number = 0;
    for (let index = 0; index < 7; index++) {
      peak = Math.max(peak, sums[index]);
    }
    const labels: string[] = [t('周日'), t('周一'), t('周二'), t('周三'), t('周四'), t('周五'), t('周六')];
    const items: WeekItem[] = [];
    for (let index = 0; index < 7; index++) {
      items.push({
        label: labels[index],
        durationMs: sums[index],
        ratio: peak > 0 ? sums[index] / peak : 0
      });
    }
    return items;
  }

  private hourRange(hour: number): string {
    return `${F.pad(hour)}:00–${F.pad((hour + 1) % 24)}:00`;
  }

  private peakHour(): number {
    let best: number = -1;
    let top: number = 0;
    for (let index = 0; index < this.hours.length; index++) {
      if (this.hours[index].durationMs > top) {
        top = this.hours[index].durationMs;
        best = this.hours[index].hour;
      }
    }
    return best;
  }

  private hourDetail(): HourDetail {
    if (this.selectedHour < 0) {
      return { title: '', hasData: false, total: '', avg: '', days: '', split: '' };
    }
    const range: string = this.hourRange(this.selectedHour);
    for (let index = 0; index < this.hours.length; index++) {
      const item: HourItem = this.hours[index];
      if (item.hour !== this.selectedHour) {
        continue;
      }
      if (item.durationMs <= 0) {
        break;
      }
      return {
        title: `${t(item.hour === this.peakHour() ? '峰值' : '时段')} ${range}`,
        hasData: true,
        total: `${t('累计')} ${F.shortDuration(item.durationMs)}`,
        avg: `${t('日均')} ${F.shortDuration(item.avgMs)}`,
        days: `${t('天数')} ${item.days} ${t('天')}`,
        split: item.listenMs > 0 ? `${t('读书')} ${F.shortDuration(item.readMs)} · ${t('听书')} ${F.shortDuration(item.listenMs)}` : ''
      };
    }
    return { title: `${t('时段')} ${range}`, hasData: false, total: '', avg: '', days: '', split: '' };
  }

  private applyStats(stats: ReadingStats): void {
    const days: DayStat[] = this.fillDays(stats.days, stats.from, stats.to);
    const total: number = stats.totalDurationMs;
    const today: number = this.todayMs(days);
    const average: number = Math.floor(total / this.spanDays(stats.from, stats.to));
    this.metrics = [
      {
        value: this.durationValue(total),
        unit: this.durationUnit(total),
        label: t('区间时长')
      },
      {
        value: this.durationValue(stats.totalReadDurationMs),
        unit: this.durationUnit(stats.totalReadDurationMs),
        label: t('读书时长')
      },
      {
        value: this.durationValue(stats.totalListenDurationMs),
        unit: this.durationUnit(stats.totalListenDurationMs),
        label: t('听书时长')
      },
      {
        value: this.durationValue(today),
        unit: this.durationUnit(today),
        label: t('今日')
      },
      {
        value: this.durationValue(average),
        unit: this.durationUnit(average),
        label: t('日均')
      },
      { value: this.thousands(stats.totalPagesRead), unit: '', label: t('翻页数') },
      { value: `${stats.bookCount}`, unit: '', label: t('读过的书') },
      { value: `${this.streakDays(days)}`, unit: t('天'), label: t('连续天数') }
    ];
    this.rangeText = stats.from.length > 0 && stats.to.length > 0
      ? t(`${stats.sessionCount} 次会话 · ${stats.from.substring(0, 10)} ~ ${stats.to.substring(0, 10)}`)
      : t(`${stats.sessionCount} 次会话`);

    let peak: number = 0;
    let sum: number = 0;
    for (let index = 0; index < days.length; index++) {
      peak = Math.max(peak, days[index].durationMs);
      sum += days[index].durationMs;
    }
    const items: BarItem[] = [];
    const todayKey: string = this.todayText();
    for (let index = 0; index < days.length; index++) {
      const date: string = days[index].date.substring(0, 10);
      items.push({
        date: date,
        label: this.weekOf(date),
        ratio: peak > 0 ? days[index].durationMs / peak : 0,
        readRatio: peak > 0 ? days[index].readDurationMs / peak : 0,
        listenRatio: peak > 0 ? days[index].listenDurationMs / peak : 0,
        today: date === todayKey
      });
    }
    this.bars = items;
    this.peakText = days.length > 0
      ? t(`最高 ${Math.round(peak / 60000)} 分钟 · 日均 ${Math.round(sum / days.length / 60000)} 分钟`)
      : t('该区间没有阅读记录');

    const hours: HourStat[] = stats.hours;
    let hourPeak: number = 0;
    for (let index = 0; index < hours.length; index++) {
      hourPeak = Math.max(hourPeak, hours[index].durationMs);
    }
    const hourItems: HourItem[] = [];
    for (let index = 0; index < hours.length; index++) {
      hourItems.push({
        hour: hours[index].hour,
        ratio: hourPeak > 0 ? hours[index].durationMs / hourPeak : 0,
        readRatio: hourPeak > 0 ? hours[index].readDurationMs / hourPeak : 0,
        listenRatio: hourPeak > 0 ? hours[index].listenDurationMs / hourPeak : 0,
        durationMs: hours[index].durationMs,
        readMs: hours[index].readDurationMs,
        listenMs: hours[index].listenDurationMs,
        days: hours[index].days,
        avgMs: hours[index].avgDurationMs
      });
    }
    this.hours = hourItems;
    const peakAt: number = this.peakHour();
    this.selectedHour = peakAt >= 0 ? peakAt : (hourItems.length > 0 ? hourItems[0].hour : -1);
    this.weekItems = this.weekItemsOf(days);
  }

  private rankRows(list: BookStat[], valueOf: (item: BookStat) => number, metaOf: (item: BookStat) => string): RankRow[] {
    const head: BookStat[] = list.slice(0, 10);
    const peak: number = head.length > 0 ? valueOf(head[0]) : 0;
    const rows: RankRow[] = [];
    for (let index = 0; index < head.length; index++) {
      rows.push({
        bookId: head[index].bookId,
        title: head[index].bookName,
        meta: metaOf(head[index]),
        percent: peak > 0 ? Math.round(valueOf(head[index]) / peak * 100) : 0
      });
    }
    return rows;
  }

  private loadRank(stats: ReadingStats): void {
    const readList: BookStat[] = stats.books.filter((item: BookStat) => item.readDurationMs > 0)
      .sort((left: BookStat, right: BookStat) => right.readDurationMs - left.readDurationMs);
    const listenList: BookStat[] = stats.books.filter((item: BookStat) => item.listenDurationMs > 0)
      .sort((left: BookStat, right: BookStat) => right.listenDurationMs - left.listenDurationMs);
    const totalList: BookStat[] = stats.books.slice()
      .sort((left: BookStat, right: BookStat) => right.durationMs - left.durationMs);
    this.rankGroups = [
      {
        key: 'read',
        title: t('读书排行'),
        rows: this.rankRows(readList, (item: BookStat) => item.readDurationMs,
          (item: BookStat) => `${t('读书')} ${F.shortDuration(item.readDurationMs)} · ${t(`${item.readPagesRead} 页`)}`)
      },
      {
        key: 'listen',
        title: t('听书排行'),
        rows: this.rankRows(listenList, (item: BookStat) => item.listenDurationMs,
          (item: BookStat) => `${t('听书')} ${F.shortDuration(item.listenDurationMs)}`)
      },
      {
        key: 'total',
        title: t('汇总排行'),
        rows: this.rankRows(totalList, (item: BookStat) => item.durationMs,
          (item: BookStat) => `${t('读书')} ${F.shortDuration(item.readDurationMs)} · ${t('听书')} ${F.shortDuration(item.listenDurationMs)} · ${t(`${item.pagesRead} 页`)}`)
      }
    ];
  }

  private async reload(): Promise<void> {
    this.loading = true;
    this.error = '';
    try {
      const stats: ReadingStats = await appStore.api.readingStats(this.fromDate, this.toDate);
      this.applyStats(stats);
      await this.refreshCounts();
      this.loading = false;
      this.loadRank(stats);
    } catch (error) {
      this.error = (error as Error).message;
      this.metrics = emptyMetrics();
      this.bars = [];
      this.hours = [];
      this.rankGroups = [];
      this.loading = false;
    }
  }

  private async loadRange(): Promise<void> {
    await this.reload();
  }

  private async refreshStats(): Promise<void> {
    try {
      const stats: ReadingStats = await appStore.api.readingStats(this.fromDate, this.toDate);
      this.applyStats(stats);
      this.loadRank(stats);
    } catch (error) {
    }
  }

  private async refreshCounts(): Promise<void> {
    this.sessions = await readingTracker.pendingCount();
    this.progress = await progressOutbox.count();
  }

  private busy(): boolean {
    return this.syncPhase === 'detect' || this.syncPhase === 'upload';
  }

  private syncLabel(): string {
    if (this.syncPhase === 'detect') {
      return t('检测中…');
    }
    if (this.syncPhase === 'upload') {
      return t('上报中…');
    }
    if (this.syncPhase === 'done') {
      return t('已同步');
    }
    if (this.syncPhase === 'fail') {
      return t('重试同步');
    }
    return t('立即同步');
  }

  private syncPercent(): number {
    if (this.syncPhase === 'done') {
      return 100;
    }
    if (this.syncTotal <= 0) {
      return this.syncPhase === 'upload' ? 40 : 0;
    }
    return Math.min(100, Math.round(this.syncDone / this.syncTotal * 100));
  }

  private syncText(): string {
    if (this.syncPhase === 'detect') {
      return t('核对书架中已移除的书籍…');
    }
    if (this.syncPhase === 'upload') {
      return this.syncTotal > 0 ? t(`上报 ${this.syncDone} / ${this.syncTotal} 条`) : t('正在上报…');
    }
    if (this.syncPhase === 'done') {
      let text: string = t(`成功 ${this.syncSent} 条`);
      if (this.syncDropped > 0) {
        text += t(` · 丢弃 ${this.syncDropped} 条`);
      }
      return text;
    }
    if (this.syncPhase === 'fail') {
      return t(`未完成 · 仍积压 ${this.syncRemain} 条`);
    }
    return '';
  }

  private lastSyncText(): string {
    if (this.lastSyncAt <= 0) {
      return t('尚未同步');
    }
    return `${t('上次同步')} · ${F.ago(new Date(this.lastSyncAt).toISOString())}`;
  }

  private async syncNow(): Promise<void> {
    if (this.busy()) {
      return;
    }
    await this.refreshCounts();
    this.syncTotal = this.sessions + this.progress;
    this.syncDone = 0;
    this.syncSent = 0;
    this.syncDropped = 0;
    this.syncFailed = 0;
    this.syncRemain = this.syncTotal;
    this.sweepNote = '';
    const session = appStore.session;
    if (!session.ready()) {
      this.syncPhase = 'fail';
      return;
    }
    this.syncPhase = 'detect';
    const sweep: SweepReport = await orphanSweep.run(session, appStore.api);
    if (sweep.failed) {
      this.sweepNote = t('失效检测未完成，本轮只上报未失效的数据');
    } else if (sweep.books > 0) {
      this.sweepNote = t(`${sweep.books} 本书已从兰台移除：丢弃会话 ${sweep.sessions} 条、进度 ${sweep.progress} 条、离线副本 ${sweep.offline} 本待清理`);
      this.syncDropped += sweep.sessions + sweep.progress;
    }
    await this.refreshCounts();
    this.syncTotal = this.sessions + this.progress;
    this.syncPhase = 'upload';
    const sessionReport: SessionFlushReport = await readingTracker.flush(session, (done: number) => {
      this.syncDone = done;
    });
    this.syncSent += sessionReport.sent;
    this.syncDropped += sessionReport.dropped;
    this.syncFailed += sessionReport.failed;
    const base: number = sessionReport.sent + sessionReport.dropped;
    const progressReport: FlushReport = await progressOutbox.flush(session, (done: number) => {
      this.syncDone = base + done;
    });
    this.syncSent += progressReport.sent;
    this.syncDropped += progressReport.dropped;
    this.syncFailed += progressReport.failed;
    await this.refreshCounts();
    this.syncRemain = this.sessions + this.progress;
    this.syncDone = this.syncSent + this.syncDropped;
    if (this.syncRemain > 0) {
      this.syncPhase = 'fail';
      return;
    }
    this.syncPhase = 'done';
    this.lastSyncAt = Date.now();
    await Prefs.write(PrefKeys.syncAt, `${this.lastSyncAt}`);
    await this.refreshStats();
    setTimeout(() => {
      if (this.syncPhase === 'done') {
        this.syncPhase = 'idle';
      }
    }, 4000);
  }

  private async detectNow(): Promise<void> {
    if (this.busy()) {
      return;
    }
    this.syncPhase = 'detect';
    this.syncSent = 0;
    this.syncDropped = 0;
    this.syncDone = 0;
    this.syncTotal = 0;
    this.sweepNote = '';
    const sweep: SweepReport = await orphanSweep.run(appStore.session, appStore.api);
    await this.refreshCounts();
    this.syncRemain = this.sessions + this.progress;
    if (sweep.failed) {
      this.syncPhase = 'fail';
      this.sweepNote = t('检测失败，请检查网络后重试');
      return;
    }
    if (sweep.books > 0) {
      this.syncDropped = sweep.sessions + sweep.progress;
      this.sweepNote = t(`${sweep.books} 本书已从兰台移除：丢弃会话 ${sweep.sessions} 条、进度 ${sweep.progress} 条、离线副本 ${sweep.offline} 本待清理`);
    } else {
      this.sweepNote = t('没有发现失效书籍');
    }
    this.syncPhase = 'done';
    await this.refreshStats();
    setTimeout(() => {
      if (this.syncPhase === 'done') {
        this.syncPhase = 'idle';
      }
    }, 4000);
  }

  private openBook(row: RankRow): void {
    appStore.api.book(row.bookId).then((detail: BookItem) => {
      appStore.selected = detail;
      this.nav.pushPathByName('book', null);
    }).catch((error: Error) => {
    });
  }

  @Builder
  metricsCard() {
    Column() {
      Row() {
        ForEach(this.metrics.slice(0, 4), (item: Metric, index: number) => {
          Column({ space: 3 }) {
            Row() {
              Text(item.value)
                .fontSize(19)
                .fontColor(C.acc2)
              if (item.unit.length > 0) {
                Text(item.unit)
                  .fontSize(10)
                  .fontColor(C.acc2)
                  .margin({ left: 2 })
              }
            }
            .alignItems(VerticalAlign.Bottom)

            Text(item.label)
              .fontSize(10)
              .fontColor(C.tx4)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .border({ width: { right: index === 3 ? 0 : 1 }, color: C.line })
        }, (item: Metric) => `${item.label}-${item.value}-${item.unit}`)
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })

      Row()
        .width('100%')
        .height(1)
        .backgroundColor(C.line)

      Row() {
        ForEach(this.metrics.slice(4, 8), (item: Metric, index: number) => {
          Column({ space: 3 }) {
            Row() {
              Text(item.value)
                .fontSize(19)
                .fontColor(C.acc2)
              if (item.unit.length > 0) {
                Text(item.unit)
                  .fontSize(10)
                  .fontColor(C.acc2)
                  .margin({ left: 2 })
              }
            }
            .alignItems(VerticalAlign.Bottom)

            Text(item.label)
              .fontSize(10)
              .fontColor(C.tx4)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .border({ width: { right: index === 3 ? 0 : 1 }, color: C.line })
        }, (item: Metric) => `${item.label}-${item.value}-${item.unit}`)
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })
    }
    .width('100%')
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }

  @Builder
  barsCard() {
    Column() {
      Row({ space: 7 }) {
        ForEach(this.bars, (item: BarItem, index: number) => {
          Column() {
            Blank()
            Column() {
              if (item.listenRatio > 0) {
                Column()
                  .width('100%')
                  .height(Math.max(1, item.listenRatio * 84))
                  .backgroundColor(C.info)
              }
              if (item.readRatio > 0) {
                Column()
                  .width('100%')
                  .height(Math.max(1, item.readRatio * 84))
                  .backgroundColor(C.acc)
              }
            }
            .width('100%')
            .height(Math.max(4, item.ratio * 84))
            .backgroundColor(C.bg4)
            .borderRadius(3)
            .clip(true)
            .justifyContent(FlexAlign.End)
            Text(item.label)
              .fontSize(9)
              .fontColor(item.today ? C.acc2 : C.tx4)
              .margin({ top: 6 })
          }
          .layoutWeight(1)
          .height(106)
        }, (item: BarItem) => `${item.date}-${Math.round(item.ratio * 1000)}-${Math.round(item.listenRatio * 1000)}`)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Text(this.peakText)
        .fontSize(9.5)
        .fontColor(C.tx4)
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: 8 })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 16, bottom: 12 })
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }

  @Builder
  hoursCard() {
    Column() {
      Row({ space: 2 }) {
        ForEach(this.hours, (item: HourItem) => {
          Column() {
            Blank()
            Column() {
              if (item.listenRatio > 0) {
                Column()
                  .width('100%')
                  .height(Math.max(1, item.listenRatio * 56))
                  .backgroundColor(C.info)
              }
              if (item.readRatio > 0) {
                Column()
                  .width('100%')
                  .height(Math.max(1, item.readRatio * 56))
                  .backgroundColor(C.acc)
              }
            }
            .width('100%')
            .height(Math.max(2, item.ratio * 56))
            .backgroundColor(C.bg4)
            .borderRadius(1)
            .clip(true)
            .justifyContent(FlexAlign.End)
          }
          .layoutWeight(1)
          .height(60)
          .onClick(() => {
            this.selectedHour = item.hour;
          })
        }, (item: HourItem) => `${item.hour}-${Math.round(item.ratio * 1000)}-${Math.round(item.listenRatio * 1000)}`)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Row() {
        Text('0').fontSize(9).fontColor(C.tx4)
        Blank()
        Text('6').fontSize(9).fontColor(C.tx4)
        Blank()
        Text('12').fontSize(9).fontColor(C.tx4)
        Blank()
        Text('18').fontSize(9).fontColor(C.tx4)
        Blank()
        Text('23').fontSize(9).fontColor(C.tx4)
      }
      .width('100%')
      .margin({ top: 4 })

      Row() {
        Text(`${t('凌晨')} 00–06`)
          .fontSize(9)
          .fontColor(C.tx4)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text(`${t('上午')} 06–12`)
          .fontSize(9)
          .fontColor(C.tx4)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text(`${t('下午')} 12–18`)
          .fontSize(9)
          .fontColor(C.tx4)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text(`${t('晚间')} 18–24`)
          .fontSize(9)
          .fontColor(C.tx4)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .margin({ top: 6 })

      Column({ space: 4 }) {
        Text(this.hourDetail().title)
          .fontSize(11)
          .fontColor(C.tx)
          .width('100%')

        if (this.hourDetail().hasData) {
          Row({ space: 12 }) {
            Text(this.hourDetail().total)
              .fontSize(10)
              .fontColor(C.tx3)
            Text(this.hourDetail().avg)
              .fontSize(10)
              .fontColor(C.tx3)
            Text(this.hourDetail().days)
              .fontSize(10)
              .fontColor(C.tx3)
          }
          .width('100%')

          if (this.hourDetail().split.length > 0) {
            Text(this.hourDetail().split)
              .fontSize(10)
              .fontColor(C.tx3)
              .width('100%')
          }
        } else {
          Text(t('无'))
            .fontSize(10)
            .fontColor(C.tx4)
            .width('100%')
        }
      }
      .width('100%')
      .padding({ top: 10 })
      .margin({ top: 8 })
      .alignItems(HorizontalAlign.Start)
      .border({ width: { top: 1 }, color: C.line })

      Text(t('按星期'))
        .fontSize(10)
        .fontColor(C.tx3)
        .width('100%')
        .margin({ top: 12 })

      Column({ space: 6 }) {
        ForEach(this.weekItems, (item: WeekItem) => {
          Row({ space: 8 }) {
            Text(item.label)
              .fontSize(9.5)
              .fontColor(C.tx3)
              .width(28)
            Row() {
              Row()
                .width(`${Math.round(item.ratio * 100)}%`)
                .height(4)
                .backgroundColor(C.acc)
                .borderRadius(2)
            }
            .layoutWeight(1)
            .height(4)
            .backgroundColor(C.bg4)
            .borderRadius(2)
            Text(F.shortDuration(item.durationMs))
              .fontSize(9.5)
              .fontColor(C.tx4)
              .width(48)
              .textAlign(TextAlign.End)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }, (item: WeekItem) => `${item.label}-${Math.round(item.ratio * 1000)}-${item.durationMs}`)
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 10 })
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }

  @Builder
  rangeBar() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        ForEach(GRAINS, (item: string) => {
          Text(this.grainLabel(item))
            .fontSize(11)
            .fontColor(this.grain === item ? C.acc2 : C.tx3)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .backgroundColor(this.grain === item ? C.bg3 : C.bg)
            .borderRadius(9)
            .border({ width: 1, color: this.grain === item ? C.acc : C.line })
            .onClick(() => {
              this.pickGrain(item);
            })
        }, (item: string) => item)
      }
      .width('100%')

      Row({ space: 8 }) {
        if (this.grain !== 'custom') {
          Text('‹')
            .fontSize(18)
            .fontColor(C.tx2)
            .width(32)
            .height(28)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.shiftPeriod(-1);
            })
        }
        Text(this.rangeLabel())
          .fontSize(12)
          .fontColor(C.tx)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .maxLines(1)
        if (this.grain !== 'custom') {
          Text('›')
            .fontSize(18)
            .fontColor(C.tx2)
            .width(32)
            .height(28)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.shiftPeriod(1);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  @Builder
  syncCard() {
    Column() {
      Row({ space: 11 }) {
        Text(t('会'))
          .fontSize(10.5)
          .fontColor(C.tx2)
          .textAlign(TextAlign.Center)
          .width(30)
          .height(30)
          .backgroundColor(C.bg3)
          .borderRadius(8)
        Column({ space: 2 }) {
          Text(t('离线会话待补报')).fontSize(12.5).fontColor(C.tx).width('100%')
          Text(this.sessions > 0 ? t(`${this.sessions} 条 · 联网后自动上报`) : t('无积压'))
            .fontSize(10).fontColor(C.tx4).width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Pill({ label: this.sessions > 0 ? t('待同步') : t('已同步'), tone: this.sessions > 0 ? 'warn' : 'done' })
      }
      .width('100%')
      .padding({ top: 11, bottom: 11 })
      .alignItems(VerticalAlign.Center)

      Row({ space: 11 }) {
        Text(t('进'))
          .fontSize(10.5)
          .fontColor(C.tx2)
          .textAlign(TextAlign.Center)
          .width(30)
          .height(30)
          .backgroundColor(C.bg3)
          .borderRadius(8)
        Column({ space: 2 }) {
          Text(t('进度补报')).fontSize(12.5).fontColor(C.tx).width('100%')
          Text(this.progress > 0 ? t(`${this.progress} 条 · 断网时暂存本机`) : t('无积压'))
            .fontSize(10).fontColor(C.tx4).width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Pill({ label: this.progress > 0 ? t('待同步') : t('已同步'), tone: this.progress > 0 ? 'warn' : 'done' })
      }
      .width('100%')
      .padding({ top: 11, bottom: 11 })
      .alignItems(VerticalAlign.Center)

      Row({ space: 11 }) {
        Text(t('幂'))
          .fontSize(10.5)
          .fontColor(C.tx2)
          .textAlign(TextAlign.Center)
          .width(30)
          .height(30)
          .backgroundColor(C.bg3)
          .borderRadius(8)
        Column({ space: 2 }) {
          Text(t('幂等去重')).fontSize(12.5).fontColor(C.tx).width('100%')
          Text(t('同一会话重发不会重复计时')).fontSize(10).fontColor(C.tx4).maxLines(1).width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Pill({ label: t('已启用'), tone: 'done' })
      }
      .width('100%')
      .padding({ top: 11, bottom: 11 })
      .alignItems(VerticalAlign.Center)

      Text(this.lastSyncText())
        .fontSize(9.5)
        .fontColor(C.tx4)
        .width('100%')
        .padding({ bottom: 9 })

      ToggleRow({
        glyph: 'eyeOff',
        title: t('隐身阅读'),
        sub: t('该时段不写进度、不计时长'),
        isOn: this.incognito,
        onSwitch: (value: boolean) => {
          this.incognito = value;
        }
      })
    }
    .width('100%')
    .padding({ left: 13, right: 13 })
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: C.line })
  }

  @Builder
  syncPanel() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.syncLabel())
          .fontSize(10.5)
          .fontColor(this.syncPhase === 'fail' ? C.bad : (this.syncPhase === 'done' ? C.ok : C.acc2))
          .layoutWeight(1)
        if (this.syncPhase === 'upload') {
          Text(`${this.syncPercent()}%`)
            .fontSize(10)
            .fontColor(C.acc2)
        }
      }
      .width('100%')

      if (this.syncPhase === 'upload' || this.syncPhase === 'done') {
        ProgressBar({ percent: this.syncPercent(), barHeight: 3 })
      }

      Text(this.syncText())
        .fontSize(10)
        .fontColor(C.tx3)
        .width('100%')
        .maxLines(2)

      if (this.syncPhase === 'fail') {
        Text(t('检查网络或登录状态后重试'))
          .fontSize(9.5)
          .fontColor(C.bad)
          .width('100%')
      }

      if (this.sweepNote.length > 0) {
        Text(this.sweepNote)
          .fontSize(9.5)
          .fontColor(C.tx4)
          .width('100%')
          .maxLines(3)
      }
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 11, bottom: 11 })
    .backgroundColor(C.bg1)
    .borderRadius(R.m)
    .border({ width: 1, color: this.syncPhase === 'fail' ? C.bad : C.line })
    .margin({ top: 10 })
  }

  build() {
    Column() {
      ScreenHead({ title: t('阅读统计'), sub: t('客户端如实上报 · 读书/听书分开统计'), titleSize: 18 })

      Scroll() {
        Column() {
          if (this.loading) {
            Column() {
              LoadingView({ label: t('汇总阅读统计') })
            }
            .width('100%')
            .height(300)
          } else if (this.error.length > 0) {
            Column() {
              ErrorView({ message: this.error, onRetry: () => {
                this.reload();
              } })
            }
            .width('100%')
            .height(300)
          } else {
            this.rangeBar()

            Text(this.rangeText)
              .fontSize(10)
              .fontColor(C.tx4)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 8 })

            Column() {
              this.metricsCard()
            }
            .margin({ top: 12 })

            GroupHead({ title: t('每日时长'), meta: t('分钟') })
            if (this.bars.length > 0) {
              this.barsCard()
            } else {
              Column() {
                EmptyView({ title: t('该区间没有阅读记录'), hint: t('读几页书，这里会出现每日时长'), glyph: 'clock' })
              }
              .width('100%')
              .height(180)
            }

            GroupHead({ title: t('时段偏好'), meta: t('按会话开始时刻') })
            if (this.hours.length > 0) {
              this.hoursCard()
            } else {
              Column() {
                EmptyView({ title: t('暂无时段数据'), hint: t('读几页书，这里会出现时段分布'), glyph: 'clock' })
              }
              .width('100%')
              .height(140)
            }

            ForEach(this.rankGroups, (group: RankGroup) => {
              Column() {
                GroupHead({ title: group.title, meta: '' })
                if (group.rows.length > 0) {
                  Column() {
                    ForEach(group.rows, (item: RankRow, index: number) => {
                      Row({ space: 11 }) {
                        Text(`${index + 1}`)
                          .fontSize(11)
                          .fontColor(C.acc2)
                          .width(14)
                        Column({ space: 2 }) {
                          Text(item.title.length > 0 ? item.title : t('读取中…'))
                            .fontSize(12.5)
                            .fontColor(item.title.length > 0 ? C.tx : C.tx4)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                          Text(item.meta)
                            .fontSize(10)
                            .fontColor(C.tx4)
                            .maxLines(1)
                            .width('100%')
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Column() {
                          Row()
                            .width(`${item.percent}%`)
                            .height(3)
                            .backgroundColor(C.acc)
                            .borderRadius(2)
                        }
                        .width(58)
                        .height(3)
                        .backgroundColor(C.bg4)
                        .borderRadius(2)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .padding({ top: 10, bottom: 10 })
                      .onClick(() => {
                        this.openBook(item);
                      })
                    }, (item: RankRow) => `${item.bookId}-${item.title}`)
                  }
                  .width('100%')
                  .padding({ left: 13, right: 13 })
                  .backgroundColor(C.bg1)
                  .borderRadius(R.m)
                  .border({ width: 1, color: C.line })
                } else {
                  Column() {
                    EmptyView({ title: t('近 30 天没有相关记录'), hint: t('翻页与时长都记在服务端'), glyph: 'book' })
                  }
                  .width('100%')
                  .height(120)
                }
              }
            }, (group: RankGroup) => `${group.key}-${group.rows.map((row: RankRow) => `${row.bookId}:${row.title}`).join('|')}`)

            GroupHead({ title: t('同步与离线') })
            this.syncCard()

            Row({ space: 10 }) {
              ActionBtn({
                label: this.syncLabel(),
                glyph: 'sync',
                onTap: () => {
                  this.syncNow();
                }
              })
              ActionBtn({
                label: t('检测失效'),
                glyph: 'search',
                onTap: () => {
                  this.detectNow();
                }
              })
            }
            .width('100%')
            .margin({ top: 12 })

            if (this.syncPhase !== 'idle') {
              this.syncPanel()
            }

            NoteCard({ text: t('统计只认服务端 reading/stats 的聚合结果，读书与听书分开统计；区间可选周/月/年与自定义，进入页面、切换区间或同步完成后刷新。读书时长含前台浏览文字与图片，听书时长为 TTS 朗读发声时长；时段偏好按会话开始时刻统计，隐身阅读不计入全局统计。离线产生的会话先落本机队列，联网后按幂等键补报，不会重复计时。同步前会先核对书籍是否仍在兰台，已移除书籍的会话、进度与离线副本直接丢弃。') })

            Blank().height(28)
          }
        }
        .width('100%')
        .padding({ left: S.page, right: S.page, bottom: 100 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.bg)
  }
}
