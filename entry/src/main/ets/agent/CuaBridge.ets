/**
 * CuaBridge.ets — HarmonyOS 设备内的原生 computer-use 执行层。
 *
 * 走 8787 JSON-RPC 的 `cua` op（cmd=动作名，data=JSON 参数）从 Node 侧插件驱动。
 * 优先使用系统 UiTest Driver（与 `uitest` 同源），避免 App 沙箱无法 exec hdc 的限制；
 * 截图优先用 Driver.screenCapture，失败时退回 screenshot.capture + ImagePacker。
 *
 * 该文件所有方法都只读写 App 沙箱（filesDir/tmp/cua），与 8787 的调用方属于同一 App。
 */
import { Driver, WindowFilter, UiWindow, Point } from '@kit.TestKit';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { screenshot } from '@kit.ArkUI';
import { inputEventClient } from '@kit.InputKit';

export interface CuaResult {
  ok: boolean;
  kind: string;
  json: string;
  msg: string;
}

interface CuaReq {
  x: number;
  y: number;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
  speed: number;
  text: string;
  key: string;
  bundleName: string;
  abilityName: string;
}

interface WindowInfo {
  bundleName: string;
  title: string;
  x: number;
  y: number;
  width: number;
  height: number;
}

interface WindowResp {
  bundleName: string;
  title: string;
  x: number;
  y: number;
  width: number;
  height: number;
  layoutPath: string;
}

interface ProbeResp {
  platform: string;
  window: WindowInfo;
  api: string;
  ms: number;
}

interface LayoutResp {
  layoutPath: string;
}

interface ShotResp {
  path: string;
  size: number;
  how: string;
}

class CuaBridgeImpl {
  private drv: Driver | null = null;
  private ctx: common.UIAbilityContext | null = null;
  private filesDir: string = '';
  private seq: number = 0;
  private cuaDir: string = '';

  init(ctx: common.UIAbilityContext): void {
    this.ctx = ctx;
    this.filesDir = ctx.filesDir;
    this.cuaDir = ctx.filesDir + '/tmp/cua';
    try {
      if (!fs.accessSync(this.cuaDir)) {
        fs.mkdirSync(this.cuaDir, true);
      }
    } catch (e) {
      try {
        fs.mkdirSync(this.cuaDir, true);
      } catch (e2) {
      }
    }
  }

  private driver(): Driver {
    if (this.drv === null) {
      this.drv = Driver.create();
    }
    return this.drv;
  }

  private result(ok: boolean, kind: string, obj: object | null, msg: string): CuaResult {
    let js: string = '';
    if (obj !== null) {
      try {
        js = JSON.stringify(obj);
      } catch (e) {
        js = '';
      }
    }
    return { ok, kind, json: js, msg } as CuaResult;
  }

  private errMsg(e: Object): string {
    try {
      const be = e as Record<string, Object>;
      if (be['message'] !== undefined) {
        const code = be['code'] !== undefined ? String(be['code']) + ' ' : '';
        return code + String(be['message']);
      }
      return String(e);
    } catch (e2) {
      return String(e);
    }
  }

  private async activeWindow(): Promise<UiWindow> {
    const filter: WindowFilter = { active: true };
    return await this.driver().findWindow(filter);
  }

  private async fillWindow(w: UiWindow): Promise<WindowInfo> {
    const bundle: string = await w.getBundleName();
    let title: string = '';
    try {
      title = await w.getTitle();
    } catch (e) {
      title = '';
    }
    let x: number = 0;
    let y: number = 0;
    let width: number = 0;
    let height: number = 0;
    try {
      const b = await w.getBounds();
      x = b.left;
      y = b.top;
      width = b.right - b.left;
      height = b.bottom - b.top;
    } catch (e) {
      const e2: Object = e as Object;
      const s = this.errMsg(e2);
      if (s.length === 0) {
      }
    }
    return { bundleName: bundle, title, x, y, width, height } as WindowInfo;
  }

  private nextPath(prefix: string, ext: string): string {
    this.seq++;
    return this.cuaDir + '/' + prefix + '-' + Date.now() + '-' + this.seq + ext;
  }

  private async doWindow(withLayout: boolean): Promise<CuaResult> {
    const w: UiWindow = await this.activeWindow();
    const info: WindowInfo = await this.fillWindow(w);
    let layoutPath: string = '';
    if (withLayout) {
      layoutPath = this.nextPath('layout', '.json');
      const ok = await this.driver().dumpLayout(layoutPath);
      if (!ok) {
        return this.result(false, 'window', null, 'dumpLayout returned false');
      }
    }
    const obj: WindowResp = {
      bundleName: info.bundleName,
      title: info.title,
      x: info.x,
      y: info.y,
      width: info.width,
      height: info.height,
      layoutPath
    };
    return this.result(true, 'window', obj, '');
  }

  private parseData(data: string): CuaReq {
    let req: CuaReq = {
      x: 0, y: 0, x1: 0, y1: 0, x2: 0, y2: 0, speed: 0, text: '', key: '',
      bundleName: '', abilityName: ''
    };
    if (data.length === 0) {
      return req;
    }
    try {
      const p = JSON.parse(data) as CuaReq;
      req.x = p.x ?? 0;
      req.y = p.y ?? 0;
      req.x1 = p.x1 ?? 0;
      req.y1 = p.y1 ?? 0;
      req.x2 = p.x2 ?? 0;
      req.y2 = p.y2 ?? 0;
      req.speed = p.speed ?? 0;
      req.text = p.text ?? '';
      req.key = p.key ?? '';
      req.bundleName = p.bundleName ?? '';
      req.abilityName = p.abilityName ?? '';
    } catch (e) {
    }
    return req;
  }

  async handle(cmd: string, data: string): Promise<CuaResult> {
    try {
      if (cmd === 'inputProbe') {
        await inputEventClient.createTouchController();
        return this.result(true, cmd, null, 'touch controller ok');
      }
      if (cmd === 'touch') {
        const r = this.parseData(data);
        const ctl = await inputEventClient.createTouchController();
        const pt: inputEventClient.TouchPoint = { id: 0, displayId: 0, displayX: r.x, displayY: r.y };
        await ctl.touchDown(pt);
        await new Promise<void>((resolve) => setTimeout(() => resolve(), 60));
        await ctl.touchUp(pt);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'probe' || cmd === 'capabilities') {
        const t0 = Date.now();
        const w = await this.activeWindow();
        const info = await this.fillWindow(w);
        const obj: ProbeResp = {
          platform: 'harmonyos',
          window: info,
          api: 'UiTest Driver',
          ms: Date.now() - t0
        };
        return this.result(true, cmd, obj, '');
      }
      if (cmd === 'window') {
        return await this.doWindow(true);
      }
      if (cmd === 'layout') {
        const p = this.nextPath('layout', '.json');
        const ok = await this.driver().dumpLayout(p);
        if (!ok) {
          return this.result(false, cmd, null, 'dumpLayout returned false');
        }
        const lr: LayoutResp = { layoutPath: p };
        return this.result(true, cmd, lr, '');
      }
      if (cmd === 'screenshot') {
        const p = this.nextPath('shot', '.png');
        let ok = false;
        let how = 'uitest';
        try {
          ok = await this.driver().screenCapture(p);
        } catch (e) {
          ok = false;
        }
        if (!ok) {
          how = 'screenshot';
          const pm: image.PixelMap = await screenshot.capture();
          const packer: image.ImagePacker = image.createImagePacker();
          const f: fs.File = fs.openSync(p, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          try {
            const opt: image.PackingOption = { format: 'image/png', quality: 100 };
            await packer.packToFile(pm, f.fd, opt);
            ok = true;
          } finally {
            fs.closeSync(f);
            try {
              pm.release();
            } catch (e2) {
            }
            try {
              packer.release();
            } catch (e3) {
            }
          }
        }
        if (!ok) {
          return this.result(false, cmd, null, 'both screenCapture and screenshot.capture failed');
        }
        const st = fs.statSync(p);
        const sr: ShotResp = { path: p, size: st.size, how };
        return this.result(true, cmd, sr, '');
      }
      if (cmd === 'click') {
        const r = this.parseData(data);
        await this.driver().click(r.x, r.y);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'doubleClick') {
        const r = this.parseData(data);
        await this.driver().doubleClick(r.x, r.y);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'longClick') {
        const r = this.parseData(data);
        await this.driver().longClick(r.x, r.y);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'swipe') {
        const r = this.parseData(data);
        await this.driver().swipe(r.x1, r.y1, r.x2, r.y2, r.speed > 0 ? r.speed : 600);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'drag') {
        const r = this.parseData(data);
        await this.driver().drag(r.x1, r.y1, r.x2, r.y2, r.speed > 0 ? r.speed : 600);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'inputText') {
        const r = this.parseData(data);
        const pt: Point = { x: r.x, y: r.y } as Point;
        await this.driver().inputText(pt, r.text);
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'back') {
        await this.driver().pressBack();
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'key') {
        const r = this.parseData(data);
        if (r.key === 'back') {
          await this.driver().pressBack();
        } else if (r.key.length > 0) {
          const code = parseInt(r.key, 10);
          if (!Number.isNaN(code)) {
            await this.driver().triggerKey(code);
          } else {
            return this.result(false, cmd, null, 'unknown key ' + r.key);
          }
        }
        return this.result(true, cmd, null, '');
      }
      if (cmd === 'start') {
        if (this.ctx === null) {
          return this.result(false, cmd, null, 'bridge not initialized');
        }
        const r = this.parseData(data);
        if (r.bundleName.length === 0) {
          return this.result(false, cmd, null, 'bundleName required');
        }
        const want: Want = { bundleName: r.bundleName };
        if (r.abilityName.length > 0) {
          want.abilityName = r.abilityName;
        }
        await this.ctx.startAbility(want);
        return this.result(true, cmd, null, '');
      }
      return this.result(false, cmd, null, 'unknown cua cmd ' + cmd);
    } catch (e) {
      const e2: Object = e as Object;
      return this.result(false, cmd, null, this.errMsg(e2));
    }
  }
}

export const CuaBridge: CuaBridgeImpl = new CuaBridgeImpl();
