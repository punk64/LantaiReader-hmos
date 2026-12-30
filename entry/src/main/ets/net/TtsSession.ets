import { avSession } from '@kit.AVSessionKit';
import { audio } from '@kit.AudioKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { image } from '@kit.ImageKit';
import { backgroundTask } from './BackgroundTask';
import { appStore } from '../model/AppStore';
import { CoverCache } from '../components/CoverCache';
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
  private coverId: string = '';
  private coverPix: image.PixelMap | null = null;

  private dropCover(): void {
    const old: image.PixelMap | null = this.coverPix;
    this.coverId = '';
    this.coverPix = null;
    if (old !== null) {
      old.release();
    }
  }

  private async coverOf(id: string): Promise<image.PixelMap | undefined> {
    if (id.length === 0) {
      return undefined;
    }
    if (this.coverId === id && this.coverPix !== null) {
      return this.coverPix;
    }
    try {
      const pix: image.PixelMap = await CoverCache.own(id, 240);
      this.dropCover();
      this.coverId = id;
      this.coverPix = pix;
      return pix;
    } catch (error) {
      hilog.warn(0x0000, TAG, 'av cover failed %{public}s', (error as Error).message);
      return undefined;
    }
  }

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

  private async launch(ctx: common.UIAbilityContext): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: ctx.abilityInfo.bundleName,
        abilityName: ctx.abilityInfo.name
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return await wantAgent.getWantAgent(info);
  }

  async begin(ctx: common.UIAbilityContext, title: string, sub: string, durationMs: number): Promise<void> {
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
    } catch (error) {
      hilog.error(0x0000, TAG, 'av create failed %{public}s', (error as Error).message);
    }
    const s: avSession.AVSession | null = this.ses;
    if (s !== null) {
      try {
        await s.setBackgroundPlayMode(avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY);
      } catch (error) {
        hilog.warn(0x0000, TAG, 'av bgmode failed %{public}s', (error as Error).message);
      }
      const cover: image.PixelMap | undefined = await this.coverOf(appStore.readerBookId);
      try {
        const meta: avSession.AVMetadata = {
          assetId: 'lantai-tts',
          title: this.title.length > 0 ? this.title : t('兰台阅读'),
          artist: sub.length > 0 ? sub : t('兰台阅读'),
          duration: durationMs
        };
        if (cover !== undefined) {
          meta.mediaImage = cover;
        }
        await s.setAVMetadata(meta);
      } catch (error) {
        hilog.error(0x0000, TAG, 'av meta failed %{public}s', (error as Error).message);
      }
      try {
        await s.setLaunchAbility(await this.launch(ctx));
      } catch (error) {
        hilog.error(0x0000, TAG, 'av launch failed %{public}s', (error as Error).message);
      }
      try {
        const pos: avSession.PlaybackPosition = {
          elapsedTime: 0,
          updateTime: Date.now()
        };
        await s.setAVPlaybackState({
          state: avSession.PlaybackState.PLAYBACK_STATE_PLAY,
          speed: 1,
          position: pos
        });
      } catch (error) {
        hilog.error(0x0000, TAG, 'av state failed %{public}s', (error as Error).message);
      }
      try {
        await s.activate();
      } catch (error) {
        hilog.error(0x0000, TAG, 'av activate failed %{public}s', (error as Error).message);
      }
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
      hilog.error(0x0000, TAG, 'av mark failed %{public}s', (error as Error).message);
    }
  }

  async end(ctx: common.UIAbilityContext): Promise<void> {
    this.ctx = null;
    await this.releaseFocus();
    if (this.held) {
      this.held = false;
      await backgroundTask.releaseAudio(ctx);
    }
    if (this.ses !== null) {
      const s: avSession.AVSession = this.ses;
      this.ses = null;
      try {
        await s.setAVPlaybackState({ state: avSession.PlaybackState.PLAYBACK_STATE_STOP });
        await s.deactivate();
        await s.destroy();
      } catch (error) {
        hilog.error(0x0000, TAG, 'av end failed %{public}s', (error as Error).message);
      }
    }
    this.dropCover();
  }
}

export const ttsSession: TtsSession = new TtsSession();
