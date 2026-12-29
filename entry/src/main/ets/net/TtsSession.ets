import { avSession } from '@kit.AVSessionKit';
import { audio } from '@kit.AudioKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { backgroundTask } from './BackgroundTask';
import { t } from '../common/I18n';

const TAG: string = 'LantaiTts';

export interface TtsHooks {
  play: () => void;
  pause: () => void;
  stop: () => void;
  next: () => void;
  prev: () => void;
  seek: (ms: number) => void;
}

export class TtsSession {
  private ses: avSession.AVSession | null = null;
  private hooks: TtsHooks | null = null;
  private title: string = '';
  private held: boolean = false;
  private ctx: common.UIAbilityContext | null = null;
  private focusOn: boolean = false;

  setHooks(hooks: TtsHooks): void {
    this.hooks = hooks;
  }

  private bind(s: avSession.AVSession): void {
    s.on('play', () => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.play();
      }
    });
    s.on('pause', () => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.pause();
      }
    });
    s.on('stop', () => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.stop();
      }
    });
    s.on('playNext', () => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.next();
      }
    });
    s.on('playPrevious', () => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.prev();
      }
    });
    s.on('seek', (time: number) => {
      const h: TtsHooks | null = this.hooks;
      if (h !== null) {
        h.seek(time);
      }
    });
  }

  async begin(ctx: common.UIAbilityContext, title: string, sub: string): Promise<void> {
    this.ctx = ctx;
    if (title.length > 0) {
      this.title = title;
    }
    try {
      if (this.ses === null) {
        const s: avSession.AVSession = await avSession.createAVSession(ctx, 'LantaiTts', 'audio');
        this.bind(s);
        this.ses = s;
      }
      const meta: avSession.AVMetadata = {
        assetId: 'lantai-tts',
        title: this.title.length > 0 ? this.title : t('兰台阅读'),
        artist: sub
      };
      await this.ses.setAVMetadata(meta);
      await this.ses.activate();
    } catch (error) {
      hilog.warn(0x0000, TAG, 'av session failed %{public}s', (error as Error).message);
    }
    if (!this.held) {
      this.held = true;
      await backgroundTask.acquireAudio(ctx);
    } else {
      await backgroundTask.ensureAudio(ctx);
    }
    await this.acquireFocus();
  }

  private async acquireFocus(): Promise<void> {
    if (this.focusOn) {
      return;
    }
    try {
      const mgr: audio.AudioSessionManager = audio.getAudioManager().getSessionManager();
      if (!mgr.isAudioSessionActivated()) {
        const strategy: audio.AudioSessionStrategy = {
          concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_DUCK_OTHERS
        };
        await mgr.activateAudioSession(strategy);
      }
      mgr.on('audioSessionDeactivated', () => {
        const h: TtsHooks | null = this.hooks;
        if (h !== null) {
          h.pause();
        }
      });
      this.focusOn = true;
    } catch (error) {
      hilog.warn(0x0000, TAG, 'audio focus failed %{public}s', (error as Error).message);
    }
  }

  private async releaseFocus(): Promise<void> {
    if (!this.focusOn) {
      return;
    }
    this.focusOn = false;
    try {
      const mgr: audio.AudioSessionManager = audio.getAudioManager().getSessionManager();
      mgr.off('audioSessionDeactivated');
      if (mgr.isAudioSessionActivated()) {
        await mgr.deactivateAudioSession();
      }
    } catch (error) {
      hilog.warn(0x0000, TAG, 'audio focus release failed %{public}s', (error as Error).message);
    }
  }

  async mark(playing: boolean, elapsedMs: number): Promise<void> {
    const ctx: common.UIAbilityContext | null = this.ctx;
    if (playing && ctx !== null) {
      await backgroundTask.ensureAudio(ctx);
    }
    if (this.ses === null) {
      return;
    }
    try {
      const pos: avSession.PlaybackPosition = {
        elapsedTime: Math.max(0, elapsedMs),
        updateTime: Date.now()
      };
      await this.ses.setAVPlaybackState({
        state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY :
          avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        speed: 1,
        position: pos
      });
    } catch (error) {
    }
  }

  async end(ctx: common.UIAbilityContext): Promise<void> {
    this.ctx = null;
    await this.releaseFocus();
    if (this.held) {
      this.held = false;
      await backgroundTask.releaseAudio(ctx);
    }
    if (this.ses === null) {
      return;
    }
    const s: avSession.AVSession = this.ses;
    this.ses = null;
    try {
      await s.setAVPlaybackState({ state: avSession.PlaybackState.PLAYBACK_STATE_STOP });
      await s.deactivate();
      await s.destroy();
    } catch (error) {
    }
  }
}

export const ttsSession: TtsSession = new TtsSession();
