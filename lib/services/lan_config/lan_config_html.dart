/// 局域网扫码配置的手机端单页（内嵌 HTML，无外部依赖）。
///
/// ## 805：一功能一页 + 视觉对齐手机端表单
///
/// 旧实现把 Emby / TMDB / 弹幕 / 备用线路四个区块塞进同一张页，靠
/// `?mode=` 高亮滚动——手机上每次都要先看一堆无关表单。现在：
///
/// - `GET /`          导航页：只列可用功能入口（无表单）
/// - `GET /emby`      资源服务器（Emby）
/// - `GET /fntv`      资源服务器（飞牛影视 FnNas）
/// - `GET /tmdb`      TMDB 配置
/// - `GET /danmaku`   弹幕源
/// - `GET /route`     备用线路
///
/// 样式按手机端表单（`ServerManagerScreen._AddServerForm`）逐项对齐：
/// 底色 `#0F1116`、输入框 `rgba(255,255,255,.08)` + 圆角 12、标签 13px
/// 54% 白、主按钮主题色 `#6366F1` 高 44、错误红 12px；资源页复刻「粘贴
/// 完整 URL 自动拆 host/port/path/HTTPS」与密码小眼睛。品牌徽章用内联
/// SVG（不依赖外部资源，离线可用）。
library;

/// 配置功能（一个功能 = 一个独立网页）。
enum LanConfigFeature {
  emby(
    path: 'emby',
    title: '配置资源',
    subtitle: 'Emby 媒体服务器',
    brand: 'Emby',
    brandColor: '#52D273',
  ),
  fntv(
    path: 'fntv',
    title: '配置资源',
    subtitle: '飞牛影视 FnNas',
    brand: '飞牛影视 FnNas',
    brandColor: '#4FC3F7',
  ),
  tmdb(
    path: 'tmdb',
    title: '配置 TMDB',
    subtitle: '影片元数据与评分',
    brand: 'TMDB',
    brandColor: '#01B4E4',
  ),
  danmaku(
    path: 'danmaku',
    title: '配置弹幕源',
    subtitle: '弹幕 API 地址',
    brand: '弹幕',
    brandColor: '#FF8A3D',
  ),
  route(
    path: 'route',
    title: '添加备用线路',
    subtitle: '服务器反代 / 备用入口',
    brand: '线路',
    brandColor: '#6366F1',
  );

  const LanConfigFeature({
    required this.path,
    required this.title,
    required this.subtitle,
    required this.brand,
    required this.brandColor,
  });

  /// URL 路径（`/emby` 等）。
  final String path;

  /// 页面主标题。
  final String title;

  /// 页面副标题（功能说明）。
  final String subtitle;

  /// 品牌徽章文字。
  final String brand;

  /// 品牌徽章色。
  final String brandColor;

  /// 提交接口。
  String get apiPath => '/api/$path';

  /// 按路径解析（未知返回 null）。
  static LanConfigFeature? fromPath(String path) {
    final clean = path.replaceAll('/', '').trim();
    for (final f in values) {
      if (f.path == clean) return f;
    }
    return null;
  }
}

/// 手机端设计 token（与 Flutter `HimiColors` 暗色系一致）。
const String _kBg = '#0F1116';
const String _kCard = 'rgba(255,255,255,0.06)';
const String _kCardBorder = 'rgba(255,255,255,0.10)';
const String _kInputFill = 'rgba(255,255,255,0.08)';
const String _kAccent = '#6366F1';
const String _kText = '#FFFFFF';
const String _kTextSecondary = 'rgba(255,255,255,0.70)';
const String _kLabel = 'rgba(255,255,255,0.54)';
const String _kHint = 'rgba(255,255,255,0.30)';
const String _kError = '#F87171';
const String _kOk = '#34D399';

/// 导航页：只列可用功能入口（**不含任何表单**）。
String buildLanConfigIndex({
  required List<String> ips,
  required int port,
  required String token,
  required Set<LanConfigFeature> available,
}) {
  final cards = [
    for (final f in LanConfigFeature.values)
      if (available.contains(f))
        '''
        <a class="entry" href="/${f.path}?t=$token">
          <span class="dot" style="background:${f.brandColor}1F;color:${f.brandColor}">${_escape(f.brand)}</span>
          <span class="entry-body">
            <span class="entry-title">${_escape(f.title)}</span>
            <span class="entry-sub">${_escape(f.subtitle)}</span>
          </span>
          <span class="chev">›</span>
        </a>''',
  ].join('\n');

  return _shell(
    title: 'HIMI 手机配置',
    subtitle: '请确保手机与电视/电脑连接同一 WiFi',
    body: '''
<h2 class="section-title">选择要配置的功能</h2>
<div class="entries">
$cards
</div>''',
    script: '',
    ips: ips,
    port: port,
    token: token,
    pagePath: '/',
  );
}

/// 单个功能的独立配置页（只含该功能的表单与提交函数）。
String buildLanConfigPage(
  LanConfigFeature feature, {
  required List<String> ips,
  required int port,
  required String token,
}) {
  final body = switch (feature) {
    LanConfigFeature.emby => _serverForm(
        prefix: 'emby',
        portDefault: '8096',
        pathHint: 'Path（如 emby）',
        submitLabel: '连接并登录',
      ),
    LanConfigFeature.fntv => _serverForm(
        prefix: 'fntv',
        portDefault: '8005',
        // U3：飞牛表单不出现 Emby 字眼。
        pathHint: 'Path（如有反代子路径）',
        submitLabel: '连接并登录',
      ),
    LanConfigFeature.tmdb => _tmdbForm(),
    LanConfigFeature.danmaku => _danmakuForm(),
    LanConfigFeature.route => _routeForm(),
  };

  return _shell(
    title: feature.title,
    subtitle: feature.subtitle,
    brand: feature.brand,
    brandColor: feature.brandColor,
    body: body,
    script: switch (feature) {
      LanConfigFeature.emby => _serverScript('emby'),
      LanConfigFeature.fntv => _serverScript('fntv'),
      LanConfigFeature.tmdb => _tmdbScript,
      LanConfigFeature.danmaku => _danmakuScript,
      LanConfigFeature.route => _routeScript,
    },
    ips: ips,
    port: port,
    token: token,
    pagePath: '/${feature.path}',
  );
}

/// 资源服务器表单（Emby / 飞牛共用；字段与顺序对齐手机端 `_AddServerForm`）。
String _serverForm({
  required String prefix,
  required String portDefault,
  required String pathHint,
  required String submitLabel,
}) {
  return '''
<form class="card" autocomplete="on" onsubmit="return false">
  <label for="${prefix}_name">资源名称</label>
  <input id="${prefix}_name" type="text" placeholder="请输入资源名称（可选）">

  <label for="${prefix}_host">服务器地址</label>
  <input id="${prefix}_host" type="text" inputmode="url"
         placeholder="域名 / IPv4 / [IPv6]，支持粘贴完整 URL">
  <p class="hint">支持粘贴完整 URL（如 https://example.com:8005/path），会自动拆分路径、端口与 HTTPS。</p>

  <div class="row">
    <div class="wide">
      <label for="${prefix}_path">路径（可选）</label>
      <input id="${prefix}_path" type="text" placeholder="$pathHint">
    </div>
    <div>
      <label for="${prefix}_port">端口</label>
      <input id="${prefix}_port" type="text" inputmode="numeric" value="$portDefault">
    </div>
  </div>

  <div class="switch-row">
    <span>使用 HTTPS</span>
    <label class="switch"><input id="${prefix}_https" type="checkbox"><i></i></label>
  </div>

  <label for="${prefix}_user">用户名</label>
  <input id="${prefix}_user" type="text" autocomplete="username" placeholder="输入用户名">

  <label for="${prefix}_pass">密码（可选）</label>
  <div class="pw">
    <input id="${prefix}_pass" type="password" autocomplete="current-password" placeholder="输入密码（可选）">
    <button type="button" class="eye" aria-label="显示/隐藏密码" onclick="togglePw('${prefix}_pass', this)">
      <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8">
        <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/>
        <circle cx="12" cy="12" r="3"/>
      </svg>
    </button>
  </div>

  <label for="${prefix}_remark">备注</label>
  <input id="${prefix}_remark" type="text" placeholder="输入备注信息（可选）">

  <label for="${prefix}_ua">自定义 User-Agent（可选）</label>
  <input id="${prefix}_ua" type="text" placeholder="留空默认 HIMI/1.0 (mpv)">

  <button class="primary" id="${prefix}_btn" onclick="submitServer('$prefix')">$submitLabel</button>
  <div class="msg" id="${prefix}_msg"></div>
</form>''';
}

String _serverScript(String prefix) => '''
document.getElementById('${prefix}_host').addEventListener('input', function () {
  // 仅粘贴（一次插入多字符）才自动拆分；逐字输入不打扰。
  const prev = this.dataset.last || '';
  this.dataset.last = this.value;
  if (this.value.length - prev.length <= 1) return;
  const v = this.value.trim();
  const m = v.match(/^(https?:\\/\\/)?([^\\/\\s:]+|\\[[^\\]]+\\])(?::(\\d+))?(\\/[^\\s]*)?\$/i);
  if (!m) return;
  // 仅在粘贴完整 URL（含协议或路径或显式端口）时拆分，避免干扰逐字输入。
  const hasScheme = !!m[1];
  const hasPort = !!m[3];
  const hasPath = !!m[4] && m[4] !== '/';
  if (!hasScheme && !hasPort && !hasPath) return;
  document.getElementById('${prefix}_host').value = m[2];
  if (hasPort) document.getElementById('${prefix}_port').value = m[3];
  if (hasPath) document.getElementById('${prefix}_path').value = m[4].replace(/^\\//, '');
  if (hasScheme) document.getElementById('${prefix}_https').checked = /^https/i.test(m[1]);
});

function submitServer(prefix) {
  const host = document.getElementById(prefix + '_host').value.trim();
  const port = document.getElementById(prefix + '_port').value.trim();
  const path = document.getElementById(prefix + '_path').value.trim();
  const https = document.getElementById(prefix + '_https').checked;
  if (!host) { setMsg(prefix + '_msg', '请输入服务器地址', false); return; }
  // 与手机端 buildServerUrl 同规则拼 URL。
  let hostPart = host;
  let scheme = https ? 'https' : 'http';
  let portPart = port;
  let pathPart = path;
  const m = host.match(/^(https?:\\/\\/)?([^\\/\\s:]+|\\[[^\\]]+\\])(?::(\\d+))?(\\/[^\\s]*)?\$/i);
  if (m) {
    if (m[1]) scheme = /^https/i.test(m[1]) ? 'https' : 'http';
    hostPart = m[2];
    if (m[3]) portPart = m[3];
    if (m[4]) pathPart = m[4].replace(/^\\//, '');
  }
  let url = scheme + '://' + hostPart;
  if (portPart) url += ':' + portPart;
  if (pathPart) url += '/' + pathPart.replace(/^\\/+|\\/+\$/g, '');
  post('/api/' + prefix, {
    url: url,
    name: document.getElementById(prefix + '_name').value.trim(),
    username: document.getElementById(prefix + '_user').value.trim(),
    password: document.getElementById(prefix + '_pass').value,
    userAgent: document.getElementById(prefix + '_ua').value.trim(),
    remark: document.getElementById(prefix + '_remark').value.trim()
  }, prefix + '_btn', prefix + '_msg');
}
''';

String _tmdbForm() => '''
<form class="card" onsubmit="return false">
  <label for="tmdb_key">API Key / Read Access Token（必填）</label>
  <input id="tmdb_key" type="password" autocomplete="off" placeholder="v3 key 或以 eyJ 开头的 v4 token">

  <label for="tmdb_api_base">API 代理地址（可选，留空保持当前）</label>
  <input id="tmdb_api_base" type="url" placeholder="https://api.tmdb.org">

  <label for="tmdb_image_base">图片代理地址（可选，留空保持当前）</label>
  <input id="tmdb_image_base" type="url" placeholder="https://wsrv.nl/?url=https://image.tmdb.org">

  <label for="omdb_key">多平台评分 OMDb Key（可选，留空使用内置 key）</label>
  <input id="omdb_key" type="password" autocomplete="off" placeholder="留空使用内置 key">

  <label for="tmdb_region">流媒体平台区域</label>
  <select id="tmdb_region">
    <option value="">保持当前</option>
    <option value="US">美国 (US)</option>
    <option value="GB">英国 (GB)</option>
    <option value="CA">加拿大 (CA)</option>
    <option value="AU">澳大利亚 (AU)</option>
    <option value="JP">日本 (JP)</option>
    <option value="KR">韩国 (KR)</option>
    <option value="HK">香港 (HK)</option>
    <option value="TW">台湾 (TW)</option>
    <option value="SG">新加坡 (SG)</option>
  </select>

  <button class="primary" id="tmdb_btn" onclick="submitTmdb()">保存到电视</button>
  <div class="msg" id="tmdb_msg"></div>
</form>''';

String _danmakuForm() => '''
<form class="card" onsubmit="return false">
  <label for="danmaku_url">弹幕源地址</label>
  <input id="danmaku_url" type="url" placeholder="http://192.168.1.10:9321/<token>">
  <p class="hint">保存后会在电视/电脑上生效；再次扫码可修改第一条弹幕源。</p>
  <button class="primary" id="danmaku_btn" onclick="submitDanmaku()">保存到电视</button>
  <div class="msg" id="danmaku_msg"></div>
</form>''';

String _routeForm() => '''
<form class="card" onsubmit="return false">
  <label for="route_name">线路名称（可选）</label>
  <input id="route_name" type="text" placeholder="如：备用入口">

  <label for="route_host">服务器地址</label>
  <input id="route_host" type="text" inputmode="url" placeholder="IP / 域名 / [IPv6]，可粘贴完整 URL">
  <p class="hint">支持粘贴完整 URL（如 https://example.com:8096/path），会自动拆分路径、端口与 HTTPS。</p>

  <div class="row">
    <div class="wide">
      <label for="route_path">路径（可选）</label>
      <input id="route_path" type="text" placeholder="Path">
    </div>
    <div>
      <label for="route_port">端口</label>
      <input id="route_port" type="text" inputmode="numeric" value="8096">
    </div>
  </div>

  <div class="switch-row">
    <span>使用 HTTPS</span>
    <label class="switch"><input id="route_https" type="checkbox"><i></i></label>
  </div>
  <div class="switch-row">
    <span>作为反代使用（API 走此线路，媒体直连主线路）</span>
    <label class="switch"><input id="route_proxy" type="checkbox"><i></i></label>
  </div>

  <button class="primary" id="route_btn" onclick="submitRoute()">保存到电视</button>
  <div class="msg" id="route_msg"></div>
</form>''';

const String _tmdbScript = '''
function submitTmdb() {
  post('/api/tmdb', {
    apiKey: document.getElementById('tmdb_key').value.trim(),
    apiBase: document.getElementById('tmdb_api_base').value.trim(),
    imageBase: document.getElementById('tmdb_image_base').value.trim(),
    region: document.getElementById('tmdb_region').value,
    omdbKey: document.getElementById('omdb_key').value.trim()
  }, 'tmdb_btn', 'tmdb_msg');
}
''';

const String _danmakuScript = '''
function submitDanmaku() {
  const url = document.getElementById('danmaku_url').value.trim();
  if (!url) { setMsg('danmaku_msg', '请输入弹幕源地址', false); return; }
  post('/api/danmaku', { url: url }, 'danmaku_btn', 'danmaku_msg');
}
''';

const String _routeScript = '''
document.getElementById('route_host').addEventListener('input', function () {
  const prev = this.dataset.last || '';
  this.dataset.last = this.value;
  if (this.value.length - prev.length <= 1) return;
  const v = this.value.trim();
  const m = v.match(/^(https?:\\/\\/)?([^\\/\\s:]+|\\[[^\\]]+\\])(?::(\\d+))?(\\/[^\\s]*)?\$/i);
  if (!m) return;
  const hasScheme = !!m[1];
  const hasPort = !!m[3];
  const hasPath = !!m[4] && m[4] !== '/';
  if (!hasScheme && !hasPort && !hasPath) return;
  document.getElementById('route_host').value = m[2];
  if (hasPort) document.getElementById('route_port').value = m[3];
  if (hasPath) document.getElementById('route_path').value = m[4].replace(/^\\//, '');
  if (hasScheme) document.getElementById('route_https').checked = /^https/i.test(m[1]);
});

function submitRoute() {
  const host = document.getElementById('route_host').value.trim();
  if (!host) { setMsg('route_msg', '请输入服务器地址', false); return; }
  post('/api/route', {
    name: document.getElementById('route_name').value.trim(),
    host: host,
    path: document.getElementById('route_path').value.trim(),
    port: document.getElementById('route_port').value.trim(),
    https: document.getElementById('route_https').checked,
    reverseProxy: document.getElementById('route_proxy').checked
  }, 'route_btn', 'route_msg');
}
''';

/// 页面外壳：设计 token 与手机端表单一致；页脚备选 IP 指向**当前页**。
String _shell({
  required String title,
  required String subtitle,
  required String body,
  required String script,
  required List<String> ips,
  required int port,
  required String token,
  required String pagePath,
  String? brand,
  String? brandColor,
}) {
  final alternates = ips.map((ip) {
    final href = 'http://$ip:$port$pagePath?t=$token';
    return '<a href="$href">$ip</a>';
  }).join(' · ');
  final brandRow = brand == null
      ? ''
      : '''
<div class="brand">
  <span class="brand-dot" style="background:${brandColor ?? _kAccent}1F;color:${brandColor ?? _kAccent}">${_escape(brand)}</span>
</div>''';

  return '''
<!doctype html>
<html lang="zh">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="$_kBg">
<title>HIMI 手机配置</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  body {
    margin: 0; padding: 20px 16px 32px;
    font-family: system-ui, -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
    background: $_kBg; color: $_kText;
    max-width: 560px; margin-left: auto; margin-right: auto;
  }
  h1 { font-size: 22px; font-weight: 700; margin: 6px 0 6px; letter-spacing: 0.5px; }
  .tip { color: $_kLabel; font-size: 13px; margin: 0 0 16px; line-height: 1.5; }
  .brand { margin: 0 0 14px; }
  .brand-dot {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 5px 10px; border-radius: 10px;
    font-size: 13px; font-weight: 600;
  }
  .section-title { font-size: 15px; font-weight: 600; color: $_kTextSecondary; margin: 4px 0 10px; }
  .card {
    background: $_kCard; border: 1px solid $_kCardBorder;
    border-radius: 14px; padding: 16px 14px;
  }
  label { display: block; font-size: 13px; color: $_kLabel; margin: 14px 0 6px; }
  label:first-child { margin-top: 0; }
  input, select {
    width: 100%; padding: 12px; border-radius: 12px; font-size: 15px;
    border: 1px solid transparent; background: $_kInputFill; color: $_kText;
    outline: none; appearance: none;
  }
  input::placeholder { color: $_kHint; }
  input:focus, select:focus { border-color: $_kAccent; }
  select { color: $_kText; }
  .hint { font-size: 12px; color: $_kHint; margin: 6px 0 0; line-height: 1.5; }
  .row { display: flex; gap: 10px; }
  .row > div { flex: 1; }
  .row > div.wide { flex: 2; }
  .pw { position: relative; }
  .pw input { padding-right: 44px; }
  .eye {
    position: absolute; right: 6px; top: 6px; width: 32px; height: 32px;
    background: transparent; border: 0; color: $_kLabel; display: flex;
    align-items: center; justify-content: center;
  }
  .switch-row {
    display: flex; align-items: center; justify-content: space-between;
    gap: 12px; margin-top: 14px; font-size: 15px; color: $_kText;
  }
  .switch { position: relative; width: 46px; height: 28px; flex: 0 0 auto; }
  .switch input { position: absolute; opacity: 0; width: 100%; height: 100%; margin: 0; }
  .switch i {
    position: absolute; inset: 0; border-radius: 999px;
    background: rgba(255,255,255,0.16); transition: background .18s;
  }
  .switch i:after {
    content: ""; position: absolute; top: 3px; left: 3px; width: 22px; height: 22px;
    border-radius: 50%; background: #fff; transition: transform .18s;
  }
  .switch input:checked + i { background: $_kAccent; }
  .switch input:checked + i:after { transform: translateX(18px); }
  button.primary {
    width: 100%; height: 44px; margin-top: 18px; border: 0; border-radius: 12px;
    background: $_kAccent; color: #fff; font-size: 15px; font-weight: 600;
  }
  button.primary:disabled { opacity: .55; }
  .msg { margin-top: 10px; font-size: 12px; min-height: 16px; line-height: 1.5; }
  .msg.ok { color: $_kOk; }
  .msg.err { color: $_kError; }
  .entries { display: flex; flex-direction: column; gap: 10px; }
  .entry {
    display: flex; align-items: center; gap: 12px; text-decoration: none;
    background: $_kCard; border: 1px solid $_kCardBorder; border-radius: 14px;
    padding: 14px; color: $_kText;
  }
  .entry:active { background: rgba(255,255,255,0.10); }
  .entry .dot {
    width: 40px; height: 40px; border-radius: 12px; flex: 0 0 auto;
    display: flex; align-items: center; justify-content: center;
    font-size: 10px; line-height: 1.15; font-weight: 700;
    text-align: center; padding: 0 4px; overflow: hidden;
  }
  .entry-body { flex: 1; min-width: 0; }
  .entry-title { display: block; font-size: 15px; font-weight: 600; }
  .entry-sub { display: block; font-size: 12px; color: $_kLabel; margin-top: 2px; }
  .chev { color: $_kHint; font-size: 22px; line-height: 1; }
  footer { color: $_kHint; font-size: 12px; text-align: center; margin-top: 18px; line-height: 1.8; }
  footer a { color: $_kLabel; }
</style>
</head>
<body>
<h1>${_escape(title)}</h1>
<p class="tip">${_escape(subtitle)}</p>
$brandRow
$body
<footer>备选地址：$alternates</footer>
<script>
function setMsg(id, text, ok) {
  const el = document.getElementById(id);
  if (!el) return;
  el.textContent = text;
  el.className = 'msg ' + (ok ? 'ok' : 'err');
}
async function post(path, data, btn, msgId) {
  const b = document.getElementById(btn);
  if (b) b.disabled = true;
  setMsg(msgId, '提交中…', true);
  try {
    const r = await fetch(path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(data),
      credentials: 'same-origin'
    });
    const j = await r.json().catch(() => ({ ok: false, error: '响应异常' }));
    setMsg(msgId, j.ok ? (j.message || '成功') : (j.error || '失败'), !!j.ok);
  } catch (e) {
    setMsg(msgId, '网络错误：' + e, false);
  } finally {
    if (b) b.disabled = false;
  }
}
function togglePw(id, btn) {
  const el = document.getElementById(id);
  if (!el) return;
  el.type = el.type === 'password' ? 'text' : 'password';
  btn.style.color = el.type === 'password' ? '$_kLabel' : '$_kAccent';
}
$script
</script>
</body>
</html>
''';
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
