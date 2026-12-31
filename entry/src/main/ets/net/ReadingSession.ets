import { deviceInfo } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { LantaiSession, SessionResponse } from './LantaiSession';
import { offlineDb, ReadingRow } from '../data/OfflineDb';
import { Prefs } from '../model/Prefs';
import { J } from '../common/Json';

const KEY_DEVICE: string = 'deviceId';
const CLIENT: string = 'lantai-harmony/0.1.0';
const HEARTBEAT_MS: number = 20000;
const FLUSH_BATCH: number = 100;
const FLUSH_ROUNDS: number = 10;
const SEAL_GAP_MS: number = 300000;
const STALE_MS: number = 1800000;
const MODE_READ: string = 'read';
const MODE_LISTEN: string = 'listen';

interface HeartbeatBody {
  bookId: string;
  page: number;
  deviceId: string;
  deviceName: string;
  client: string;
  mode: string;
  elapsedMs: number;
  startedAt: string;
}

interface StopBody {
  bookId: string;
  deviceId: string;
  mode: string;
  endedAt: string;
}

interface SyncDevice {
  id: string;
  name: string;
}

interface SyncSession {
  clientSessionId: string;
  bookId: string;
  startedAt: string;
  endedAt: string;
  durationMs: number;
  startPage: number;
  lastPage: number;
  pagesRead: number;
  client: string;
  mode: string;
  incognito: boolean;
}

interface SyncBody {
  device: SyncDevice;
  sessions: SyncSession[];
}

interface FlushOutcome {
  confirmed: number;
  dropped: number;
  moved: boolean;
}

export interface SessionFlushReport {
  sent: number;
  dropped: number;
  failed: number;
  remaining: number;
}

class Slot {
  mode: string;
  clientId: string = '';
  bookId: string = '';
  startedAt: string = '';
  startPage: number = 0;
  lastPage: number = 0;
  activeMs: number = 0;
  segmentAt: number = 0;
  hiddenAt: number = 0;
  timer: number = -1;
  online: boolean = true;
  incognito: boolean = false;

  constructor(mode: string) {
    this.mode = mode;
  }
}

function missingBook(status: number): boolean {
  return status === 404 || status === 410;
}

export class ReadingSession {
  private session: LantaiSession | null = null;
  private deviceId: string = '';
  private deviceName: string = '';
  private flushing: boolean = false;
  private readSlot: Slot = new Slot(MODE_READ);
  private listenSlot: Slot = new Slot(MODE_LISTEN);

  attach(session: LantaiSession): void {
    this.session = session;
  }

  async init(): Promise<void> {
    let id: string = Prefs.read(KEY_DEVICE);
    if (id.length === 0) {
      id = util.generateRandomUUID(false);
      await Prefs.write(KEY_DEVICE, id);
    }
    this.deviceId = id;
    const model: string = deviceInfo.productModel;
    this.deviceName = model.length > 0 ? model : 'HarmonyOS';
  }

  active(): boolean {
    return this.readSlot.clientId.length > 0 || this.listenSlot.clientId.length > 0;
  }

  private slotOf(mode: string): Slot {
    return mode === MODE_LISTEN ? this.listenSlot : this.readSlot;
  }

  async start(bookId: string, page: number, incognito: boolean): Promise<void> {
    await this.startMode(this.readSlot, bookId, page, incognito);
  }

  async listenStart(bookId: string, incognito: boolean): Promise<void> {
    await this.startMode(this.listenSlot, bookId, 0, incognito);
  }

  private async startMode(slot: Slot, bookId: string, page: number, incognito: boolean): Promise<void> {
    if (bookId.length === 0 || this.deviceId.length === 0) {
      return;
    }
    await this.stopMode(slot);
    slot.incognito = incognito;
    const previous: ReadingRow | null = await this.recover(bookId, slot.mode);
    const now: number = Date.now();
    if (previous !== null) {
      slot.clientId = previous.clientId;
      slot.startedAt = previous.startedAt;
      slot.startPage = previous.startPage;
      slot.activeMs = previous.durationMs;
      slot.lastPage = previous.lastPage > page ? previous.lastPage : page;
      slot.incognito = previous.incognito;
    } else {
      slot.clientId = util.generateRandomUUID(false);
      slot.startedAt = new Date(now).toISOString();
      slot.startPage = slot.mode === MODE_LISTEN ? 0 : page;
      slot.lastPage = slot.mode === MODE_LISTEN ? 0 : page;
      slot.activeMs = 0;
    }
    slot.bookId = bookId;
    slot.segmentAt = slot.mode === MODE_LISTEN ? 0 : now;
    slot.hiddenAt = 0;
    slot.online = true;
    await this.persist(slot, 'open');
    this.beat(slot);
    this.armTimer(slot);
  }

  track(page: number): void {
    const slot: Slot = this.readSlot;
    if (slot.clientId.length === 0 || page <= 0) {
      return;
    }
    if (page <= slot.lastPage) {
      return;
    }
    slot.lastPage = page;
    this.persist(slot, 'open');
  }

  listenAccrue(deltaMs: number): void {
    const slot: Slot = this.listenSlot;
    if (slot.clientId.length === 0 || deltaMs <= 0) {
      return;
    }
    slot.activeMs += deltaMs;
    slot.segmentAt = 0;
    this.persist(slot, 'open');
  }

  async pause(): Promise<void> {
    await this.pauseMode(this.readSlot);
  }

  private async pauseMode(slot: Slot): Promise<void> {
    if (slot.clientId.length === 0) {
      return;
    }
    this.accrue(slot);
    slot.segmentAt = 0;
    this.disarmTimer(slot);
    slot.hiddenAt = Date.now();
    await this.persist(slot, 'open');
    this.beat(slot);
  }

  async resume(): Promise<void> {
    await this.resumeMode(this.readSlot);
  }

  private async resumeMode(slot: Slot): Promise<void> {
    if (slot.clientId.length === 0) {
      slot.hiddenAt = 0;
      return;
    }
    const now: number = Date.now();
    const away: number = slot.hiddenAt > 0 ? now - slot.hiddenAt : 0;
    if (away > SEAL_GAP_MS) {
      const bookId: string = slot.bookId;
      const page: number = slot.lastPage;
      slot.hiddenAt = 0;
      await this.stopMode(slot);
      await this.startMode(slot, bookId, page, slot.incognito);
      return;
    }
    slot.hiddenAt = 0;
    slot.segmentAt = now;
    this.armTimer(slot);
    this.beat(slot);
  }

  setForeground(value: boolean): void {
    if (value) {
      this.resumeMode(this.readSlot);
      return;
    }
    this.pauseMode(this.readSlot);
  }

  async stop(): Promise<void> {
    await this.stopMode(this.readSlot);
  }

  async listenStop(): Promise<void> {
    await this.stopMode(this.listenSlot);
  }

  private async stopMode(slot: Slot): Promise<void> {
    if (slot.clientId.length === 0) {
      return;
    }
    this.accrue(slot);
    slot.segmentAt = 0;
    this.disarmTimer(slot);
    const id: string = slot.clientId;
    const bookId: string = slot.bookId;
    const session: LantaiSession | null = this.session;
    let settled: boolean = false;
    if (slot.online && session !== null && session.ready()) {
      const beatBody: HeartbeatBody = this.heartbeatOf(slot);
      try {
        const beatStatus: number = await session.sendJson('POST', '/api/lantai/v1/reading/heartbeat',
          JSON.stringify(beatBody), slot.incognito);
        if (missingBook(beatStatus)) {
          settled = true;
        }
      } catch (error) {
      }
      if (!settled) {
        const body: StopBody = {
          bookId: bookId,
          deviceId: this.deviceId,
          mode: slot.mode,
          endedAt: new Date().toISOString()
        };
        try {
          const status: number = await session.sendJson('POST', '/api/lantai/v1/reading/stop',
            JSON.stringify(body), slot.incognito);
          settled = (status >= 200 && status < 300) || missingBook(status);
        } catch (error) {
          settled = false;
        }
      }
    }
    if (settled) {
      try {
        await offlineDb.dropReading(id);
      } catch (error) {
      }
    } else {
      await this.persist(slot, 'pending');
    }
    this.clearSlot(slot);
    if (session !== null && session.ready()) {
      this.flush(session);
    }
  }

  private clearSlot(slot: Slot): void {
    slot.clientId = '';
    slot.bookId = '';
    slot.startedAt = '';
    slot.startPage = 0;
    slot.lastPage = 0;
    slot.activeMs = 0;
    slot.segmentAt = 0;
    slot.hiddenAt = 0;
    slot.online = true;
  }

  async pendingCount(): Promise<number> {
    if (!offlineDb.ready()) {
      return 0;
    }
    try {
      return await offlineDb.pendingReadingCount();
    } catch (error) {
      return 0;
    }
  }

  async flush(session: LantaiSession,
    onTick: ((done: number, total: number) => void) | null = null): Promise<SessionFlushReport> {
    const report: SessionFlushReport = { sent: 0, dropped: 0, failed: 0, remaining: 0 };
    if (this.flushing || !offlineDb.ready() || !session.ready() || this.deviceId.length === 0) {
      report.remaining = await this.pendingCount();
      return report;
    }
    this.flushing = true;
    try {
      await this.sealStale();
      const total: number = await this.pendingCount();
      let done: number = 0;
      let rounds: number = 0;
      while (rounds < FLUSH_ROUNDS) {
        rounds += 1;
        const rows: ReadingRow[] = await offlineDb.pendingReadings(FLUSH_BATCH);
        if (rows.length === 0) {
          break;
        }
        const outcome: FlushOutcome = await this.push(session, rows);
        report.sent += outcome.confirmed;
        report.dropped += outcome.dropped;
        done += outcome.confirmed + outcome.dropped;
        if (onTick !== null) {
          onTick(done, total);
        }
        if (!outcome.moved) {
          report.failed += 1;
          break;
        }
      }
    } catch (error) {
      report.failed += 1;
    } finally {
      this.flushing = false;
      report.remaining = await this.pendingCount();
    }
    return report;
  }

  private async push(session: LantaiSession, rows: ReadingRow[]): Promise<FlushOutcome> {
    const sessions: SyncSession[] = [];
    for (let index = 0; index < rows.length; index++) {
      const row: ReadingRow = rows[index];
      sessions.push({
        clientSessionId: row.clientId,
        bookId: row.bookId,
        startedAt: row.startedAt,
        endedAt: row.endedAt,
        durationMs: row.durationMs,
        startPage: row.startPage,
        lastPage: row.lastPage,
        pagesRead: row.pagesRead,
        client: CLIENT,
        mode: row.mode.length > 0 ? row.mode : MODE_READ,
        incognito: row.incognito
      });
    }
    const device: SyncDevice = { id: this.deviceId, name: this.deviceName };
    const body: SyncBody = { device: device, sessions: sessions };
    let response: SessionResponse | null = null;
    try {
      response = await session.request(http.RequestMethod.POST, '/api/lantai/v1/reading/sync',
        JSON.stringify(body));
    } catch (error) {
      return { confirmed: 0, dropped: 0, moved: false };
    }
    if (response.status < 200 || response.status >= 300) {
      return { confirmed: 0, dropped: 0, moved: false };
    }
    const map: Record<string, Object> = J.parse(session.decodeText(response.bytes));
    const confirmed: string[] = J.strList(map, 'confirmed');
    let count: number = 0;
    for (let index = 0; index < confirmed.length; index++) {
      try {
        await offlineDb.dropReading(confirmed[index]);
        count += 1;
      } catch (error) {
      }
    }
    const rejected: Object[] = J.list(map, 'rejected');
    let dropped: number = 0;
    for (let index = 0; index < rejected.length; index++) {
      const item: Record<string, Object> = rejected[index] as Record<string, Object>;
      if (await this.reject(J.str(item, 'clientSessionId'), J.str(item, 'reason'))) {
        dropped += 1;
      }
    }
    return { confirmed: count, dropped: dropped, moved: true };
  }

  private async reject(clientId: string, reason: string): Promise<boolean> {
    if (clientId.length === 0) {
      return false;
    }
    try {
      if (reason === 'future_timestamp') {
        return false;
      }
      if (reason === 'duration_mismatch') {
        const rows: ReadingRow[] = await offlineDb.pendingReadings(FLUSH_BATCH);
        for (let index = 0; index < rows.length; index++) {
          if (rows[index].clientId !== clientId) {
            continue;
          }
          if (rows[index].retry < 1) {
            await offlineDb.bumpReading(clientId);
            return false;
          }
          break;
        }
      }
      await offlineDb.dropReading(clientId);
      return true;
    } catch (error) {
      return false;
    }
  }

  private async sealStale(): Promise<void> {
    const modes: string[] = [MODE_READ, MODE_LISTEN];
    for (let index = 0; index < modes.length; index++) {
      const mode: string = modes[index];
      const slot: Slot = this.slotOf(mode);
      let row: ReadingRow | null = null;
      try {
        row = await offlineDb.openReading(mode);
      } catch (error) {
        continue;
      }
      if (row === null || (slot.clientId.length > 0 && row.clientId === slot.clientId)) {
        continue;
      }
      if (Date.now() - row.at < STALE_MS) {
        continue;
      }
      await this.sealRow(row, row.at);
    }
  }

  private async recover(bookId: string, mode: string): Promise<ReadingRow | null> {
    let row: ReadingRow | null = null;
    try {
      row = await offlineDb.openReading(mode);
    } catch (error) {
      return null;
    }
    if (row === null) {
      return null;
    }
    if (row.bookId === bookId && row.clientId.length > 0) {
      return row;
    }
    await this.sealRow(row, Date.now());
    return null;
  }

  private async sealRow(row: ReadingRow, endMs: number): Promise<void> {
    const sealed: ReadingRow = {
      clientId: row.clientId,
      bookId: row.bookId,
      startedAt: row.startedAt,
      endedAt: new Date(endMs).toISOString(),
      durationMs: row.durationMs,
      startPage: row.startPage,
      lastPage: row.lastPage,
      pagesRead: row.lastPage > row.startPage ? row.lastPage - row.startPage : 0,
      mode: row.mode.length > 0 ? row.mode : MODE_READ,
      state: 'pending',
      retry: row.retry,
      incognito: row.incognito,
      at: Date.now()
    };
    try {
      await offlineDb.saveReading(sealed);
    } catch (error) {
    }
  }

  private accrue(slot: Slot): void {
    if (slot.segmentAt <= 0) {
      return;
    }
    const now: number = Date.now();
    const delta: number = now - slot.segmentAt;
    if (delta > 0) {
      slot.activeMs += delta;
    }
    slot.segmentAt = now;
  }

  private async persist(slot: Slot, state: string): Promise<void> {
    if (!offlineDb.ready() || slot.clientId.length === 0) {
      return;
    }
    const pages: number = slot.mode === MODE_LISTEN ? 0 : (slot.lastPage > slot.startPage ? slot.lastPage - slot.startPage : 0);
    const row: ReadingRow = {
      clientId: slot.clientId,
      bookId: slot.bookId,
      startedAt: slot.startedAt,
      endedAt: state === 'open' ? '' : new Date().toISOString(),
      durationMs: slot.activeMs,
      startPage: slot.mode === MODE_LISTEN ? 0 : slot.startPage,
      lastPage: slot.mode === MODE_LISTEN ? 0 : slot.lastPage,
      pagesRead: pages,
      mode: slot.mode,
      state: state,
      retry: 0,
      incognito: slot.incognito,
      at: Date.now()
    };
    try {
      await offlineDb.saveReading(row);
    } catch (error) {
    }
  }

  private heartbeatOf(slot: Slot): HeartbeatBody {
    return {
      bookId: slot.bookId,
      page: slot.mode === MODE_LISTEN ? 0 : slot.lastPage,
      deviceId: this.deviceId,
      deviceName: this.deviceName,
      client: CLIENT,
      mode: slot.mode,
      elapsedMs: slot.activeMs,
      startedAt: slot.startedAt
    };
  }

  private beat(slot: Slot): void {
    if (slot.clientId.length === 0) {
      return;
    }
    this.accrue(slot);
    this.persist(slot, 'open');
    const session: LantaiSession | null = this.session;
    if (!slot.online || session === null || !session.ready()) {
      slot.online = false;
      return;
    }
    const body: HeartbeatBody = this.heartbeatOf(slot);
    const id: string = slot.clientId;
    session.sendJson('POST', '/api/lantai/v1/reading/heartbeat', JSON.stringify(body), slot.incognito)
      .then((status: number) => {
        if (missingBook(status)) {
          this.discard(id, slot);
          return;
        }
        slot.online = status >= 200 && status < 300;
      })
      .catch((error: Error) => {
        slot.online = false;
      });
  }

  private async discard(id: string, slot: Slot): Promise<void> {
    if (id.length === 0 || slot.clientId !== id) {
      return;
    }
    this.accrue(slot);
    slot.segmentAt = 0;
    this.disarmTimer(slot);
    this.clearSlot(slot);
    try {
      await offlineDb.dropReading(id);
    } catch (error) {
    }
  }

  private armTimer(slot: Slot): void {
    if (slot.timer >= 0) {
      return;
    }
    slot.timer = setInterval(() => {
      this.beat(slot);
    }, HEARTBEAT_MS);
  }

  private disarmTimer(slot: Slot): void {
    if (slot.timer < 0) {
      return;
    }
    clearInterval(slot.timer);
    slot.timer = -1;
  }
}

export const readingTracker: ReadingSession = new ReadingSession();
