import { AbilityConstant, UIAbility, Want, common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { readingTracker } from '../net/ReadingSession';
import { WindowFx } from '../common/WindowFx';
import { AppCtx } from '../common/AppCtx';
import { backgroundTask } from '../net/BackgroundTask';

const TAG: string = 'LantaiReader';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppCtx.set(this.context);
    hilog.info(0x0000, TAG, 'onCreate');
  }

  onForeground(): void {
    readingTracker.setForeground(true);
    const ctx: common.UIAbilityContext | null = AppCtx.get();
    if (ctx !== null) {
      backgroundTask.ensureAudio(ctx);
    }
  }

  onBackground(): void {
    readingTracker.setForeground(false);
    const ctx: common.UIAbilityContext | null = AppCtx.get();
    if (ctx !== null) {
      backgroundTask.ensureAudio(ctx);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0000, TAG, 'loadContent failed %{public}s', JSON.stringify(err));
        return;
      }
      try {
        WindowFx.applyBars(windowStage.getMainWindowSync());
      } catch (error) {
        hilog.warn(0x0000, TAG, 'apply bars failed');
      }
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(0x0000, TAG, 'onWindowStageDestroy');
  }
}
