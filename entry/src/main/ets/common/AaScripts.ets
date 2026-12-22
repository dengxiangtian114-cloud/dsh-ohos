/**
 * AA（Agents Anywhere）页面脚本，其他设备通用版：
 * - 不内置任何账号/密码，不自动登录、不自动填充；账号密码由用户在 AA 页面自行填入。
 * - AA_BOOT_JS：钉死 prefers-color-scheme = light（浅色）。
 */

export const AA_URL: string = 'https://web.agents-anywhere.com/';

/** 在页面脚本之前跑：把 prefers-color-scheme 钉死成 light */
export const AA_BOOT_JS: string = `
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
