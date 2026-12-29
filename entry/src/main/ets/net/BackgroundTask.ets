import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'LantaiBg';

export class BackgroundTask {
  private dataHolds: number = 0;
  private audioHolds: number = 0;
  private cur: number = 0;
  private busy: boolean = false;
  private dirty: boolean = false;
  private tryAt: number = 0;

  private wanted(): number {
    if (this.audioHolds > 0) {
      return 2;
    }
    if (this.dataHolds > 0) {
      return 1;
    }
    return 0;
  }

  private async agent(ctx: common.UIAbilityContext): Promise<object> {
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

  private async apply(ctx: common.UIAbilityContext): Promise<void> {
    if (this.busy) {
      this.dirty = true;
      return;
    }
    this.busy = true;
    do {
      this.dirty = false;
      const next: number = this.wanted();
      if (next !== this.cur) {
        if (this.cur !== 0) {
          try {
            await backgroundTaskManager.stopBackgroundRunning(ctx);
          } catch (error) {
            hilog.warn(0x0000, TAG, 'stop failed %{public}s', (error as Error).message);
          }
          this.cur = 0;
        }
        if (next !== 0) {
          const mode: backgroundTaskManager.BackgroundMode = next === 2 ?
            backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK :
            backgroundTaskManager.BackgroundMode.DATA_TRANSFER;
          try {
            await backgroundTaskManager.startBackgroundRunning(ctx, mode, await this.agent(ctx));
            this.cur = next;
            hilog.info(0x0000, TAG, 'mode %{public}d active', next);
          } catch (error) {
            this.tryAt = Date.now();
            hilog.error(0x0000, TAG, 'start mode %{public}d failed %{public}s', next, (error as Error).message);
          }
        }
      }
    } while (this.dirty);
    this.busy = false;
  }

  async acquire(ctx: common.UIAbilityContext): Promise<void> {
    this.dataHolds += 1;
    await this.apply(ctx);
  }

  async release(ctx: common.UIAbilityContext): Promise<void> {
    this.dataHolds = Math.max(0, this.dataHolds - 1);
    await this.apply(ctx);
  }

  async acquireAudio(ctx: common.UIAbilityContext): Promise<void> {
    this.audioHolds += 1;
    await this.apply(ctx);
  }

  async releaseAudio(ctx: common.UIAbilityContext): Promise<void> {
    this.audioHolds = Math.max(0, this.audioHolds - 1);
    await this.apply(ctx);
  }

  async ensureAudio(ctx: common.UIAbilityContext): Promise<void> {
    if (this.audioHolds <= 0 || this.cur === 2) {
      return;
    }
    if (this.busy) {
      this.dirty = true;
      return;
    }
    if (Date.now() - this.tryAt < 3000) {
      return;
    }
    await this.apply(ctx);
  }

  audioActive(): boolean {
    return this.cur === 2;
  }

  active(): boolean {
    return this.cur !== 0;
  }
}

export const backgroundTask: BackgroundTask = new BackgroundTask();
