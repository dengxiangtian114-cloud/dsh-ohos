/**
 * DshWeb.ets — MatePad 上的 dsh 外壳
 *
 * 只做三件事：
 *   1) 全屏放 dsh-ohos 的 webui（地址可长按左侧图标改）
 *   2) 全屏放 Agents Anywhere，并注入自动登录 / 强制浅色
 *   3) 左侧白色竖栏三个选项：dsh-ohos / Agents Anywhere / 核心开关
 *
 * 没有地址栏、没有前进后退、没有刷新键、没有菜单。
 */
import { webview } from '@kit.ArkWeb';
import { preferences } from '@kit.ArkData';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'DshShell';
const PREF: string = 'dsh-shell';
const AA_URL: string = 'https://web.agents-anywhere.com/';
const CORE_BASE: string = 'http://10.180.244.241:3082';
const DEFAULT_DSH: string = CORE_BASE + '/';


/** 在页面脚本之前跑：把 prefers-color-scheme 钉死成 light */
const AA_BOOT_JS: string = `
(function () {
  function stub(matches, media) {
    return { matches: matches, media: media, onchange: null,
      addListener: function () {}, removeListener: function () {},
      addEventListener: function () {}, removeEventListener: function () {},
      dispatchEvent: function () { return false; } };
  }
  var dark = stub(false, '(prefers-color-scheme: dark)');
  var light = stub(true, '(prefers-color-scheme: light)');
  var orig = window.matchMedia ? window.matchMedia.bind(window) : null;
  window.matchMedia = function (q) {
    var s = String(q || '');
    if (s.indexOf('prefers-color-scheme') >= 0) {
      if (s.indexOf('dark') >= 0 && s.indexOf('not') < 0) { return dark; }
      if (s.indexOf('light') >= 0) { return light; }
    }
    return orig ? orig(q) : dark;
  };
  try {
    localStorage.setItem('theme', 'light');
    localStorage.setItem('color-theme', 'light');
  } catch (e) {}
  try {
    document.documentElement.style.colorScheme = 'light';
    document.addEventListener('DOMContentLoaded', function () {
      document.documentElement.style.colorScheme = 'light';
      document.documentElement.style.backgroundColor = '#ffffff';
    });
  } catch (e) {}
})();
`;

const AA_LOGIN_JS: string = ''; // 2026-12-18: 已移除旧账号自动登录（AA 网页会话在 localStorage['aa.session.v1']）

@Entry
@Component
struct DshWeb {
  @State pane: number = 0;            // 0=dsh  1=agents
  @State coreOn: boolean = true;      // 第三个按键的状态
  @State coreAlive: boolean = false;  // 核心健康探测
  @State dshUrl: string = DEFAULT_DSH;
  @State showUrlEditor: boolean = false;
  @State urlDraft: string = DEFAULT_DSH;

  private dshCtl: webview.WebviewController = new webview.WebviewController();
  private aaCtl: webview.WebviewController = new webview.WebviewController();
  private prefs: preferences.Preferences | null = null;
  private probeTimer: number = -1;

  aboutToAppear(): void {
    try {
      this.prefs = preferences.getPreferencesSync(getContext(this), { name: PREF });
      const saved = this.prefs.getSync('dshUrl', DEFAULT_DSH) as string;
      if (saved !== undefined && saved !== null && saved.length > 0) {
        this.dshUrl = saved;
        this.urlDraft = saved;
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'pref load failed');
    }
    this.coreCall('start', true);
    this.probeTimer = setInterval(() => this.probe(), 6000);
  }

  aboutToDisappear(): void {
    if (this.probeTimer >= 0) {
      clearInterval(this.probeTimer);
    }
  }

  /** 核心探测：能不能连上 webui */
  private probe(): void {
    if (!this.coreOn) {
      this.coreAlive = false;
      return;
    }
    const req = http.createHttp();
    const base = this.dshUrl.split('?')[0];
    req.request(base, { method: http.RequestMethod.GET, connectTimeout: 2500, readTimeout: 2500 })
      .then((resp: http.HttpResponse) => {
        this.coreAlive = resp.responseCode > 0 && resp.responseCode < 500;
        req.destroy();
      })
      .catch(() => {
        this.coreAlive = false;
        req.destroy();
      });
  }

  /** 调 Mac 侧的 __core/start|stop，start 成功后带着 token 入口重新加载 */
  private coreCall(action: string, thenLoad: boolean): void {
    const req = http.createHttp();
    req.request(CORE_BASE + '/__core/' + action,
      { method: http.RequestMethod.GET, connectTimeout: 4000, readTimeout: 20000 })
      .then((resp: http.HttpResponse) => {
        const body = resp.result as string;
        const m = /"running":(true|false)/.exec(body);
        this.coreAlive = m !== null && m[1] === 'true';
        const e = /"entry":"([^"]*)"/.exec(body);
        if (thenLoad && e !== null && e[1].length > 1) {
          try {
            this.dshCtl.loadUrl(CORE_BASE + e[1]);
          } catch (err) {
            hilog.warn(0x0000, TAG, 'load entry failed');
          }
        }
        req.destroy();
      })
      .catch(() => {
        this.coreAlive = false;
        req.destroy();
      });
  }

  private applyCore(on: boolean): void {
    this.coreOn = on;
    if (on) {
      // 先确保核心起来，等它把 token 打进日志后再拿入口 URL 加载
      this.coreCall('start', false);
      setTimeout(() => {
        this.coreCall('start', true);
      }, 7000);
    } else {
      this.coreCall('stop', false);
    }
  }

  private saveUrl(): void {
    let s = this.urlDraft.trim();
    if (s.length === 0) {
      s = DEFAULT_DSH;
    }
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'http://' + s;
    }
    this.dshUrl = s;
    this.urlDraft = s;
    this.showUrlEditor = false;
    try {
      if (this.prefs !== null) {
        this.prefs.putSync('dshUrl', s);
        this.prefs.flush();
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'pref save failed');
    }
    try {
      this.dshCtl.loadUrl(s);
    } catch (e) {
      hilog.error(0x0000, TAG, 'loadUrl failed');
    }
  }

  /** 自动登录后，把 AA 里能改的都改成浅色（页面若跟随系统就已被 darkMode=Off 兜住） */
  private injectAA(): void {
    try {
      this.aaCtl.runJavaScript(AA_LOGIN_JS);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'inject failed');
    }
  }

  @Builder
  railItem(index: number, glyph: string, label: string, onLong: () => void) {
    Column({ space: 6 }) {
      Text(glyph)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pane === index ? '#0A59F7' : '#3C3C43')
        .textAlign(TextAlign.Center)
        .width(44)
        .height(44)
        .borderRadius(14)
        .backgroundColor(this.pane === index ? '#E9F1FF' : '#F4F5F7')
      Text(label)
        .fontSize(11)
        .fontColor(this.pane === index ? '#0A59F7' : '#6B6B70')
        .maxLines(1)
    }
    .width('100%')
    .height(84)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.pane = index;
    })
    .gesture(LongPressGesture().onAction(() => {
      onLong();
    }))
  }

  @Builder
  rail() {
    Column() {
      this.railItem(0, 'D', 'dsh-ohos', () => {
        this.urlDraft = this.dshUrl;
        this.showUrlEditor = true;
      })
      this.railItem(1, 'A', 'Agents', () => {})

      Blank()

      // 第三个选项：核心开关
      Column({ space: 6 }) {
        Stack() {
          Column()
            .width(44)
            .height(44)
            .borderRadius(22)
            .backgroundColor(this.coreOn ? '#E8F7EC' : '#F0F0F2')
          Text('⏻')
            .fontSize(19)
            .fontColor(this.coreOn ? '#1F9D3A' : '#8A8A8E')
        }
        Text(this.coreOn ? '核心 开' : '核心 关')
          .fontSize(11)
          .fontColor(this.coreOn ? '#1F9D3A' : '#8A8A8E')
        Column()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.coreOn && this.coreAlive ? '#34C759' : '#C7C7CC')
      }
      .width('100%')
      .height(96)
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.applyCore(!this.coreOn))
    }
    .width(104)
    .height('100%')
    .padding({ top: 8, bottom: 8 })
    .backgroundColor(Color.White)
  }

  @Builder
  urlPanel() {
    Column({ space: 14 }) {
      Text('dsh-ohos 核心地址')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
      TextInput({ text: this.urlDraft, placeholder: DEFAULT_DSH })
        .type(InputType.URL)
        .height(46)
        .fontSize(14)
        .borderRadius(12)
        .backgroundColor('#F2F3F5')
        .onChange((v: string) => {
          this.urlDraft = v;
        })
      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .borderRadius(21)
          .backgroundColor('#F0F0F2')
          .fontColor('#1A1A1A')
          .onClick(() => {
            this.showUrlEditor = false;
          })
        Button('保存并加载')
          .layoutWeight(1)
          .height(42)
          .borderRadius(21)
          .onClick(() => this.saveUrl())
      }
      .width('100%')
    }
    .padding(22)
    .width('78%')
    .backgroundColor(Color.White)
    .borderRadius(20)
    .shadow({ radius: 30, color: '#22000000', offsetY: 8 })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
      // 顶部：给系统状态栏让出的浅色空间
      Row()
        .width('100%')
        .height(38)
        .backgroundColor('#F7F7F9')

      Row() {
        this.rail()

        Stack({ alignContent: Alignment.Center }) {
          // dsh-ohos webui
          Web({ src: this.dshUrl, controller: this.dshCtl })
            .width('100%')
            .height('100%')
            .darkMode(WebDarkMode.Auto)
            .domStorageAccess(true)
            .javaScriptAccess(true)
            .fileAccess(false)
            .visibility(this.pane === 0 && this.coreOn ? Visibility.Visible : Visibility.None)

          // Agents Anywhere（强制浅色 + 自动登录）
          Web({ src: AA_URL, controller: this.aaCtl })
            .width('100%')
            .height('100%')
            .darkMode(WebDarkMode.Off)
            .domStorageAccess(true)
            .javaScriptAccess(true)
            .fileAccess(false)
            .javaScriptOnDocumentStart([{ script: AA_BOOT_JS, scriptRules: ['*'] }])
            .onPageEnd(() => this.injectAA())
            .visibility(this.pane === 1 && this.coreOn ? Visibility.Visible : Visibility.None)

          // 核心关掉时的占位
          if (!this.coreOn) {
            Column({ space: 10 }) {
              Text('核心已关闭')
                .fontSize(17)
                .fontColor('#6B6B70')
              Text('点左下角的开关重新开启')
                .fontSize(13)
                .fontColor('#9A9AA0')
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .backgroundColor('#FAFAFB')
          }
        }
        .layoutWeight(1)
        .height('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
      .width('100%')
      .height('100%')
      .backgroundColor('#F7F7F9')

      if (this.showUrlEditor) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#55000000')
          .onClick(() => {
            this.showUrlEditor = false;
          })
        this.urlPanel()
      }
    }
    .width('100%')
    .height('100%')
  }
}
