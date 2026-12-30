import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Prefs, PrefKeys } from './Prefs';

export const PAGE_TURN_MODE_RIGHT: string = 'right';
export const PAGE_TURN_MODE_LEFT: string = 'left';
export const PAGE_TURN_MODE_AUTO: string = 'auto';
export const PAGE_TURN_MODE_OFF: string = 'off';
export const PAGE_TURN_SIDE_RIGHT: string = 'right';
export const PAGE_TURN_SIDE_LEFT: string = 'left';

export const HANDEDNESS_ISSUE_NONE: string = 'none';
export const HANDEDNESS_ISSUE_PERMISSION: string = 'permission';
export const HANDEDNESS_ISSUE_UNSUPPORTED: string = 'unsupported';
export const HANDEDNESS_ISSUE_SERVICE: string = 'service';

const MOTION_PERMISSION: Permissions = 'ohos.permission.ACTIVITY_MOTION';
const MOTION_CAPABILITY: string = 'SystemCapability.MultimodalAwareness.Motion';
const HOLDING_API_VERSION: number = 20;
const OPERATING_API_VERSION: number = 15;
const HOLDING_EVENT: 'holdingHandChanged' = 'holdingHandChanged';
const OPERATING_EVENT: 'operatingHandChanged' = 'operatingHandChanged';
const ERROR_UNSUPPORTED: number = 801;
const ERROR_PERMISSION: number = 201;
const DOMAIN = 0x0000;
const TAG = 'LantaiHandedness';

export function normalizePageTurnMode(value: string): string {
  if (value === PAGE_TURN_MODE_LEFT || value === PAGE_TURN_MODE_AUTO || value === PAGE_TURN_MODE_OFF) return value;
  return PAGE_TURN_MODE_RIGHT;
}

export function pageTurnSideFor(mode: string): string {
  return mode === PAGE_TURN_MODE_LEFT ? PAGE_TURN_SIDE_LEFT : PAGE_TURN_SIDE_RIGHT;
}

class HandednessService {
  private mode: string = PAGE_TURN_MODE_RIGHT;
  private context?: common.UIAbilityContext;
  private subscribedEvent: string = '';
  private issue: string = HANDEDNESS_ISSUE_NONE;
  private promptAllowed: boolean = false;
  private holdingCallback: Callback<motion.HoldingHandStatus> = (status: motion.HoldingHandStatus): void => {
    if (status === motion.HoldingHandStatus.LEFT_HAND_HELD) this.setSide(PAGE_TURN_SIDE_LEFT);
    else if (status === motion.HoldingHandStatus.RIGHT_HAND_HELD) this.setSide(PAGE_TURN_SIDE_RIGHT);
  };
  private operatingCallback: Callback<motion.OperatingHandStatus> = (status: motion.OperatingHandStatus): void => {
    if (status === motion.OperatingHandStatus.LEFT_HAND_OPERATED) this.setSide(PAGE_TURN_SIDE_LEFT);
    else if (status === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) this.setSide(PAGE_TURN_SIDE_RIGHT);
  };

  async initialize(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    this.mode = normalizePageTurnMode(Prefs.read(PrefKeys.pageTurnMode));
    AppStorage.setOrCreate('pageTurnMode', this.mode);
    AppStorage.setOrCreate('pageTurnSide', pageTurnSideFor(this.mode));
    if (this.mode === PAGE_TURN_MODE_AUTO) await this.startWatching(false);
  }

  async setMode(mode: string): Promise<boolean> {
    this.mode = normalizePageTurnMode(mode);
    await Prefs.write(PrefKeys.pageTurnMode, this.mode);
    AppStorage.setOrCreate('pageTurnMode', this.mode);
    if (this.mode !== PAGE_TURN_MODE_AUTO) {
      this.stopWatching();
      this.issue = HANDEDNESS_ISSUE_NONE;
      AppStorage.setOrCreate('pageTurnSide', pageTurnSideFor(this.mode));
      return true;
    }
    return await this.startWatching(true);
  }

  currentIssue(): string {
    return this.issue;
  }

  private setSide(side: string): void {
    if (this.mode !== PAGE_TURN_MODE_AUTO) return;
    if (AppStorage.get<string>('pageTurnSide') === side) return;
    AppStorage.setOrCreate('pageTurnSide', side);
  }

  private classify(code: number): string {
    if (code === ERROR_UNSUPPORTED) return HANDEDNESS_ISSUE_UNSUPPORTED;
    if (code === ERROR_PERMISSION) return HANDEDNESS_ISSUE_PERMISSION;
    return HANDEDNESS_ISSUE_SERVICE;
  }

  private fail(issue: string): boolean {
    this.issue = issue;
    AppStorage.setOrCreate('pageTurnSide', PAGE_TURN_SIDE_RIGHT);
    hilog.warn(DOMAIN, TAG, `handedness unavailable: ${issue}`);
    return false;
  }

  private async startWatching(requestPermission: boolean): Promise<boolean> {
    if (this.subscribedEvent.length > 0) return true;
    if (!canIUse(MOTION_CAPABILITY)) {
      return this.fail(HANDEDNESS_ISSUE_UNSUPPORTED);
    }
    this.promptAllowed = requestPermission;
    if (requestPermission && !await this.hasPermission()) {
      if (!await this.ensurePermission()) {
        return this.fail(HANDEDNESS_ISSUE_PERMISSION);
      }
    }
    if (await this.tryHolding()) {
      return true;
    }
    if (this.issue === HANDEDNESS_ISSUE_UNSUPPORTED || this.issue === HANDEDNESS_ISSUE_PERMISSION) {
      return this.fail(this.issue);
    }
    if (await this.tryOperating()) {
      return true;
    }
    return this.fail(this.issue);
  }

  private async tryHolding(): Promise<boolean> {
    if (deviceInfo.sdkApiVersion < HOLDING_API_VERSION) return false;
    try {
      motion.on(HOLDING_EVENT, this.holdingCallback);
      this.subscribedEvent = HOLDING_EVENT;
      return true;
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `holdingHandChanged failed: ${failure.code} ${failure.message}`);
      this.issue = this.classify(failure.code);
      return false;
    }
  }

  private async tryOperating(): Promise<boolean> {
    if (deviceInfo.sdkApiVersion < OPERATING_API_VERSION) {
      this.issue = HANDEDNESS_ISSUE_UNSUPPORTED;
      return false;
    }
    if (!await this.hasPermission()) {
      if (!this.promptAllowed || !await this.ensurePermission()) {
        this.issue = HANDEDNESS_ISSUE_PERMISSION;
        return false;
      }
    }
    try {
      motion.on(OPERATING_EVENT, this.operatingCallback);
      this.subscribedEvent = OPERATING_EVENT;
      this.applyRecentOperatingHand();
      return true;
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `operatingHandChanged failed: ${failure.code} ${failure.message}`);
      this.issue = this.classify(failure.code);
      return false;
    }
  }

  private applyRecentOperatingHand(): void {
    try {
      const recent: motion.OperatingHandStatus = motion.getRecentOperatingHandStatus();
      if (recent === motion.OperatingHandStatus.LEFT_HAND_OPERATED) this.setSide(PAGE_TURN_SIDE_LEFT);
      else if (recent === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) this.setSide(PAGE_TURN_SIDE_RIGHT);
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `getRecentOperatingHandStatus failed: ${failure.code} ${failure.message}`);
    }
  }

  private stopWatching(): void {
    if (this.subscribedEvent.length === 0) return;
    try {
      if (this.subscribedEvent === HOLDING_EVENT) {
        motion.off(HOLDING_EVENT, this.holdingCallback);
      } else {
        motion.off(OPERATING_EVENT, this.operatingCallback);
      }
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `Failed to unsubscribe handedness: ${failure.code} ${failure.message}`);
    }
    this.subscribedEvent = '';
  }

  private async hasPermission(): Promise<boolean> {
    try {
      const info: bundleManager.BundleInfo =
        await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const status: abilityAccessCtrl.GrantStatus =
        await abilityAccessCtrl.createAtManager().checkAccessToken(info.appInfo.accessTokenId, MOTION_PERMISSION);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `Failed to check motion permission: ${failure.code} ${failure.message}`);
      return false;
    }
  }

  private async ensurePermission(): Promise<boolean> {
    if (this.context === undefined) return false;
    try {
      const manager = abilityAccessCtrl.createAtManager();
      const result = await manager.requestPermissionsFromUser(this.context, [MOTION_PERMISSION]);
      const status: number = result.authResults.length > 0 ? result.authResults[0] : -1;
      if (status === 0) return true;
      const shown: boolean =
        result.dialogShownResults !== undefined && result.dialogShownResults.length > 0 && result.dialogShownResults[0];
      if (shown) return false;
      const grants: Array<abilityAccessCtrl.GrantStatus> =
        await manager.requestPermissionOnSetting(this.context, [MOTION_PERMISSION]);
      return grants.length > 0 && grants[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (error) {
      const failure = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `Failed to request motion permission: ${failure.code} ${failure.message}`);
      return false;
    }
  }
}

export const handednessService = new HandednessService();
