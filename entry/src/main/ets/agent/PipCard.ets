/**
 * PipCard.ets — 画中画浮窗的卡片画面（白色填满整张，最左四瓣菱形图标 + 提示文字 + 末尾小点）。
 *
 * 宽 1088×150 vp（小窗显示约 480×66 设备像素）：文字与系统桌面应用名称同大小、常规粗细（不加粗）。
 * 最左图标与文字等大：倾斜 45° 的正方形（菱形，半径 46vp），被白色十字切成四块等腰直角三角形；
 *   spinning（有 agent 运行）→ 每秒把下一块顺时针点亮成较深的灰（其余浅灰）；
 *   否则 → 四瓣全浅灰。
 * 末尾小点（dot）：黄色=待审批、绿色=有新完成、浅灰=无。
 * 画面在 ArkTS 用 OffscreenCanvas 2D 画成 RGBA，再交给 libpipdraw.so 的 blit()
 * 写进 PiP 的 XComponent surface（ArkUI XComponent 表面只能用 NDK 的 OHNativeWindow 访问）。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import pipdraw from 'libpipdraw.so';

const DOMAIN = 0x0000;

/** 画面尺寸（vp）。用创建时的 contentWidth 控制小窗宽度（小窗显示 = 0.375 倍） */
export const PIP_W: number = 1088;
export const PIP_H: number = 150;

/** 左侧内边距 48vp（18px）；图标圆心 = 48 + 46 = 94 */
const STATUS_CX: number = 94;
const STATUS_CY: number = 75;
/** spinning 状态的四瓣菱形（中心到顶点半径 r，白色十字线宽 gap）；2r 与系统字号等高（约 34px） */
const STATUS_R: number = 46;
const STATUS_CROSS_GAP: number = 10;
const STATUS_TRI_LIGHT: string = '#D4D4D9';
const STATUS_TRI_DARK: string = '#808086';
/** 末尾小点：半径 28vp（直径约 21px，为原值的 2 倍），垂直居中，右侧内边距 48vp */
const DOT_R: number = 28;
const DOT_CX: number = PIP_W - 48 - DOT_R;
const DOT_CY: number = 75;
const DOT_YELLOW: string = '#F7B500';
const DOT_GREEN: string = '#34C759';
const DOT_GRAY: string = '#C7C7CC';
/** 文字左边 176vp（图标右缘 140 + 间距 36）；右端到小点左侧留 12vp（点半径加倍后保持文字可用宽度 796 不截断） */
const TEXT_X: number = 176;
const TEXT_Y: number = 75;
const TEXT_MAX_W: number = DOT_CX - DOT_R - 12 - TEXT_X;
// 注：Canvas 2D 的 font 里 "px" 是画布设备像素（本机 ×2.375），不是 vp；
// 小窗（显示 0.375 倍）下 228px 画布字体 ≈ 窗口里 34px 字高，与桌面应用名称同大小；不加粗。
const TEXT_FONT: string = '228px sans-serif';

export class PipCard {
  private lastLog: string = '';

  /** 超宽文字先等比缩小字号保持全文，仍放不下才截断加省略号 */
  private fitText(c: OffscreenCanvasRenderingContext2D, text: string): string {
    try {
      c.font = TEXT_FONT;
      const full: number = c.measureText(text).width;
      if (full <= TEXT_MAX_W) {
        return text;
      }
      // 任务/核心状态最长约 3 个拉丁字母 + 6 个汉字；缩小字号让完整状态可见。
      let size: number = Math.max(96, Math.floor(228 * TEXT_MAX_W / full * 0.97));
      c.font = `${size}px sans-serif`;
      while (size > 96 && c.measureText(text).width > TEXT_MAX_W) {
        size -= 2;
        c.font = `${size}px sans-serif`;
      }
      if (c.measureText(text).width <= TEXT_MAX_W) {
        return text;
      }
      let out: string = text;
      while (out.length > 1 && c.measureText(out + '…').width > TEXT_MAX_W) {
        out = out.substring(0, out.length - 1);
      }
      return out + '…';
    } catch (e) {
      return text;
    }
  }

  /**
   * 画一张贴片并写进 surface。返回是否成功（blit 返回 OK 开头）。
   * @param surfaceId XComponent surface id（十进制字符串）
   * @param text 提示文字（由 agent 状态推导）
   * @param dot 末尾小点：yellow | green | gray
   * @param spinning 四瓣菱形是否 1Hz 轮转
   * @param showDot false 时隐藏小点（状态变化后闪烁用）
   * @param canvasH 画布高度；正常 PIP_H（150），系统窗口比例被改坏时传窗口实际比例对应的高度，避免拉伸
   */
  async draw(surfaceId: string, text: string, dot: string, spinning: boolean,
    showDot: boolean = true, canvasH: number = PIP_H): Promise<boolean> {
    if (surfaceId.length === 0 || surfaceId === '0') {
      return false;
    }
    try {
      const h: number = canvasH > 0 ? canvasH : PIP_H;
      const oc: OffscreenCanvas = new OffscreenCanvas(PIP_W, h);
      const c: OffscreenCanvasRenderingContext2D = oc.getContext('2d');
      const cy: number = Math.round(h / 2);

      // 白色填满整张背景
      c.fillStyle = '#FFFFFF';
      c.fillRect(0, 0, PIP_W, h);

      // 最左侧四瓣菱形：spinning 时每秒顺时针点亮一块深灰；否则四瓣全浅灰
      const cx: number = STATUS_CX;
      const r: number = STATUS_R;
      const step: number = spinning ? Math.floor(Date.now() / 1000) % 4 : -1;
      const tx: number = cx;
      const ty: number = cy - r;
      const rx: number = cx + r;
      const ry: number = cy;
      const bx: number = cx;
      const by: number = cy + r;
      const lx: number = cx - r;
      const ly: number = cy;
      // 顺时针：0 左上 → 1 右上 → 2 右下 → 3 左下
      const quads: number[][] = [
        [cx, cy, tx, ty, lx, ly],
        [cx, cy, tx, ty, rx, ry],
        [cx, cy, rx, ry, bx, by],
        [cx, cy, bx, by, lx, ly]
      ];
      for (let i = 0; i < 4; i++) {
        const q: number[] = quads[i];
        c.beginPath();
        c.moveTo(q[0], q[1]);
        c.lineTo(q[2], q[3]);
        c.lineTo(q[4], q[5]);
        c.closePath();
        c.fillStyle = i === step ? STATUS_TRI_DARK : STATUS_TRI_LIGHT;
        c.fill();
      }
      // 白色十字（水平 + 竖直）把菱形切成四块（r 外不描边，避免露出线帽）
      c.strokeStyle = '#FFFFFF';
      c.lineWidth = STATUS_CROSS_GAP;
      c.lineCap = 'butt';
      c.beginPath();
      c.moveTo(lx, ly);
      c.lineTo(rx, ry);
      c.moveTo(tx, ty);
      c.lineTo(bx, by);
      c.stroke();

      // 末尾小点：黄 > 绿 > 浅灰（闪烁时隐藏）
      if (showDot) {
        c.beginPath();
        c.arc(DOT_CX, cy, DOT_R, 0, Math.PI * 2);
        c.fillStyle = dot === 'yellow' ? DOT_YELLOW : (dot === 'green' ? DOT_GREEN : DOT_GRAY);
        c.fill();
      }

      // 提示文字（过长截断加省略号）
      c.fillStyle = '#111111';
      c.font = TEXT_FONT;
      c.textAlign = 'left';
      c.textBaseline = 'middle';
      const shown: string = this.fitText(c, text);
      c.fillText(shown, TEXT_X, cy, TEXT_MAX_W);

      // 注意：OffscreenCanvas 绘制坐标按 vp，getImageData 回读的是设备像素（本机 vp→px ×2.375），
      // 所以必须用 img.width/img.height 作为真实像素尺寸交给 blit，不能当成 PIP_W×PIP_H。
      const img: ImageData = c.getImageData(0, 0, PIP_W, h);
      const r0: string = pipdraw.blit(surfaceId, img.width, img.height, img.data);
      // 轮转动画每秒重绘：同样的文字/点/旋转帧只记一次日志，别刷满 hilog
      const key: string = dot + '|' + (spinning ? '1' : '0') + '|' + step + '|' + shown + '|' + showDot + '|' + h + '|' + r0;
      if (key !== this.lastLog) {
        this.lastLog = key;
        hilog.info(DOMAIN, 'pipCard', 'blit sid=%{public}s dot=%{public}s spin=%{public}s text=%{public}s src=%{public}dx%{public}d -> %{public}s',
          surfaceId, dot, String(spinning), shown, img.width, img.height, r0);
      }
      return r0.startsWith('OK');
    } catch (e) {
      hilog.error(DOMAIN, 'pipCard', 'draw failed: %{public}s', JSON.stringify(e));
      return false;
    }
  }
}
