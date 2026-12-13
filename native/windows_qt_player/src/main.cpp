#include <QCommandLineParser>
#include <QWinEventNotifier>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QQmlNetworkAccessManagerFactory>
#include <QStandardPaths>
#include <QAbstractEventDispatcher>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QGuiApplication>
#include <QAbstractNativeEventFilter>
#include <QJsonObject>
#include <QJsonValue>
#include <QKeyEvent>
#include <QObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QSGRendererInterface>
#include <QStringList>
#include <QTextStream>
#include <QTimer>
#include <QtGlobal>   // qRound（DPI 换算用）

#include <cstdio>     // stderr（控制台日志）

#include "mpv_window.h"
#include "danmaku_paint_item.h"
#include "key_router.h"
#include "pipe_server.h"
#include "player_state.h"

namespace {

/// 【673】封面网络磁盘缓存（对齐安卓 NativeLogoLoader 磁盘 LRU）：
/// Emby 海报响应落盘 64MB LRU——重开面板/重启应用秒开，不再每次
/// 全量重新下载（真机回归「选集面板封面加载太慢」）。
/// 699：所有 QML 网络请求（封面/Logo 图片）统一注入 User-Agent。
///
/// 【为什么】媒体中转/CDN 网关按 UA 关键词白名单拦截热链，Qt 默认
/// UA 会被回 520 → 封面全不显示。与主工程 kEmbyUserAgent 同值
///（test/services/emby_user_agent_test 固化）。
///
/// 700：并注入**图片鉴权头**——飞牛 `/v/api/v1/sys/img` 鉴权在请求头
/// （Authorization+Cookie，实测仅 Authorization 即可），裸请求只回 JSON
/// 信封 → 选集面板封面全不显示；Emby `/Items/.../Images/` 补
/// X-Emby-Token 兜底（URL 多带 api_key，缺失时救场）。
class UaNetworkAccessManager : public QNetworkAccessManager {
public:
    using QNetworkAccessManager::QNetworkAccessManager;

protected:
    QNetworkReply* createRequest(Operation op,
                                 const QNetworkRequest& req,
                                 QIODevice* outgoing) override {
        QNetworkRequest r(req);
        r.setRawHeader("User-Agent", "HIMI/1.0 (mpv)");
        const QString url = req.url().toString();
        const QByteArray token = QtImageAuth::token.toUtf8();
        if (!token.isEmpty()) {
            if (url.contains(QLatin1String("/v/api/v1/"))) {
                r.setRawHeader("Authorization", token);
                r.setRawHeader("Cookie", "mode=relay");
            } else if (url.contains(QLatin1String("/Items/")) &&
                       url.contains(QLatin1String("/Images/"))) {
                r.setRawHeader("X-Emby-Token", token);
            }
        }
        return QNetworkAccessManager::createRequest(op, r, outgoing);
    }
};

class DiskCacheNamFactory : public QQmlNetworkAccessManagerFactory {
public:
    QNetworkAccessManager* create(QObject* parent) override {
        auto* nam = new UaNetworkAccessManager(parent);
        auto* cache = new QNetworkDiskCache(nam);
        const QString dir = QStandardPaths::writableLocation(
                                QStandardPaths::CacheLocation) +
                            QStringLiteral("/netcache");
        QDir().mkpath(dir);
        cache->setCacheDirectory(dir);
        cache->setMaximumCacheSize(64 * 1024 * 1024);
        nam->setCache(cache);
        qInfo().noquote() << "[cache] 网络磁盘缓存:" << dir;
        return nam;
    }
};

/// 657.1：把 Qt 日志**同时**写到文件与控制台。
///
/// 【为什么需要文件】Flutter 侧用 `ProcessStartMode.detached` 启动本程序
/// （`detachedWithStdio` 的管道不读会阻塞子进程，656 真机踩过）。
/// 代价是 stdout/stderr 全丢——QML 加载失败、缺 DLL、mpv 初始化失败
/// 都**看不到任何错误**。
///
/// 【为什么还要控制台】658 首版只写文件，导致手动在 PowerShell 跑 exe
/// 时**一行输出都没有**（用户看到「立刻返回」以为没跑）。必须两者都写。
void installLogger() {
    static QFile* logFile = nullptr;
    logFile = new QFile(QCoreApplication::applicationDirPath() +
                        QStringLiteral("/himi_qt_player.log"));
    // 每次启动覆盖（不 append）：只关心本次运行，避免文件无限增长。
    const bool ok = logFile->open(QIODevice::WriteOnly | QIODevice::Truncate |
                                  QIODevice::Text);

    qInstallMessageHandler([](QtMsgType type, const QMessageLogContext&,
                              const QString& msg) {
        const char* level = "INFO";
        switch (type) {
            case QtDebugMsg: level = "DEBUG"; break;
            case QtInfoMsg: level = "INFO"; break;
            case QtWarningMsg: level = "WARN"; break;
            case QtCriticalMsg: level = "CRIT"; break;
            case QtFatalMsg: level = "FATAL"; break;
        }
        const QString line =
            QStringLiteral("%1 [%2] %3")
                .arg(QDateTime::currentDateTime().toString("HH:mm:ss.zzz"),
                     QString::fromLatin1(level), msg);

        // 控制台（手动跑 exe 时看得到）
        QTextStream(stderr) << line << "\n";

        // 文件（Flutter detached 启动时唯一能拿到的证据）
        if (logFile != nullptr && logFile->isOpen()) {
            QTextStream out(logFile);
            out << line << "\n";
            out.flush();   // 秒退也要留下（不依赖析构）
        }
    });

    if (ok) {
        qInfo().noquote() << "=== himi_qt_player 启动 ===";
        qInfo().noquote() << "exe:" << QCoreApplication::applicationDirPath();
    }
}

}  // namespace

/// 656：HIMI Windows 播放器窗口（Qt Quick + libmpv）
///
/// 【定位】Flutter 是唯一逻辑权威。本程序只做：
///   1. mpv 渲染（`wid` 直出，HDR）
///   2. QML 控件（顶栏/底栏/面板）
///   3. 通过 TCP localhost 接收状态、发送命令
///
/// 【启动方式】由 Flutter 的 `Process.start` 拉起，参数：
///   --port   <port>     Flutter 选好的空闲端口
///   --token  <token>    首帧认证用的一次性 token
///   --hdr    1|0
///   --hlg    1|0
///
/// 【不接收 URL 参数】播放地址由 Flutter 通过 IPC 下发（`playUrl` 字段），
/// 因为 Emby 的 URL 可能很长（含 token/MediaSourceId），命令行有长度限制，
/// 且 URL 出现在进程命令行里不安全（任务管理器可见）。
namespace {

/// 774：双窗联动——「两窗都选中」伪激活维持过滤器。
///
/// Windows 只有一个真前台窗：Flutter 主窗获焦时系统会自动给本窗发
/// `WM_NCACTIVATE(FALSE)`（DWM 标题栏闪灰）。联动态下把失活改判为
/// 激活放行 → 标题栏恒画「选中」观感（只改观感、不抢前台）。
class LinkedActiveFilter : public QAbstractNativeEventFilter {
 public:
  explicit LinkedActiveFilter(const MpvWindow* mpv) : mpv_(mpv) {}

  bool nativeEventFilter(const QByteArray& eventType, void* message,
                         qintptr* result) override {
    (void)eventType;
    (void)result;
    const MSG* msg = static_cast<MSG*>(message);
    if (msg != nullptr && msg->message == WM_NCACTIVATE && mpv_ != nullptr &&
        mpv_->isLinkedVisualActive()) {
      const_cast<MSG*>(msg)->wParam = TRUE;
    }
    return false;
  }

 private:
  const MpvWindow* mpv_;
};

}  // namespace

int main(int argc, char* argv[]) {
    // 【669：透明渲染保障】Windows 上逐像素透明的 QQuickWindow 只有
    // D3D11 / 软件 RHI 后端可靠（GL 后端的 alpha 合成时灵时不灵，
    // 真机现象：控件层整窗不可见 = 「没见到控件」）。
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);

    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName("HIMI Player");
    QGuiApplication::setOrganizationName("Himi");

    // 必须尽早装：后面任何 qWarning/qCritical 都要落盘。
    installLogger();

    QCommandLineParser parser;
    parser.setApplicationDescription("HIMI Windows 播放器窗口");
    parser.addHelpOption();
    parser.addOption({"port", "IPC 监听端口（Flutter 侧传入）", "port"});
    parser.addOption({"token", "IPC 首帧认证 token", "token"});
    parser.addOption({"hdr", "是否请求 HDR 直出（1/0）", "flag", "1"});
    parser.addOption({"hlg", "内容是否为 HLG（1/0）", "flag", "0"});
    // 【670】CI 冒烟自检：只加载 QML 验证类型/导入正确性即退出 0
    //（抓「ApplicationWindow 不是一种类型」这类运行时加载错误）。
    // 注意：纯开关（无 valueName）——照抄 --hdr 的三参会变成带值选项，
    // 裸 `--selftest` 会 "Missing value" 直接 exit(1)（670 CI 踩过）。
    parser.addOption({"selftest", "QML 加载冒烟自检后退出"});
    // 【670】预热模式：窗口隐藏待命，收到首条 load 命令才弹出；
    // 管道断开自动退出（防孤儿进程）。
    parser.addOption({"prewarm", "隐藏待命模式（启动预热）"});
    // 【676】父进程（Flutter）pid：父进程退出/崩溃/被杀 → 本进程跟随退出
    //（detached 启动不会被父进程带走，缺这个守卫会留孤儿播放窗）。
    parser.addOption({"parent-pid", "父进程 pid（生命周期守卫）", "pid"});
    parser.process(app);

    // ── 676：父进程存活守卫（Qt 进程由 Flutter detached 拉起）──
    // 用 SYNCHRONIZE 句柄 + QWinEventNotifier：父进程一退出立即触发
    //（不轮询、不占 CPU）。正常关闭路径另有一层 Dart 主动 kill。
    qint64 parentPidForFollow = 0;
    {
        bool pidOk = false;
        const qint64 parentPid = parser.value("parent-pid").toLongLong(&pidOk);
        if (pidOk && parentPid > 0) {
            // 677：同一个 pid 也是「房间并排跟随」定位 Flutter 主窗的依据。
            parentPidForFollow = parentPid;
            HANDLE parent = ::OpenProcess(
                SYNCHRONIZE, FALSE, static_cast<DWORD>(parentPid));
            if (parent != nullptr) {
                auto* watcher = new QWinEventNotifier(parent, &app);
                QObject::connect(watcher, &QWinEventNotifier::activated,
                                 &app, []() {
                                     qInfo() << "[lifecycle] 父进程已退出 →"
                                                " Qt 播放器跟随关闭";
                                     QCoreApplication::quit();
                                 });
                qInfo() << "[lifecycle] 父进程守卫已安装 pid=" << parentPid;
            } else {
                qWarning() << "[lifecycle] 父进程守卫安装失败 pid="
                           << parentPid;
            }
        }
    }

    const bool selftest = parser.isSet("selftest");
    const bool prewarm = parser.isSet("prewarm");
    const QString portText = parser.value("port");
    if (!selftest && portText.isEmpty()) {
        qCritical("缺少 --port 参数");
        return -1;
    }
    bool portOk = false;
    const quint16 port = portText.toUShort(&portOk);
    if (!selftest && (!portOk || port == 0)) {
        qCritical("--port 非法");
        return -1;
    }
    const QString token = parser.value("token");
    const bool hdr = parser.value("hdr") != QLatin1String("0");
    const bool hlg = parser.value("hlg") == QLatin1String("1");

    // ── 状态模型 ──
    PlayerState state;

    // ── IPC 服务端 ──
    PipeServer pipe;
    if (!selftest && !pipe.start(port, token)) {
        qCritical("IPC 监听失败");
        return -2;
    }

    // ── mpv 窗口（664：声明提前到 QML load 之前——mpvWindow 上下文
    // 属性必须在 engine.load 前注册，否则 QML 解析不到）──
    MpvWindow mpv;

    // 774：双窗联动——伪激活观感维持（「两窗都选中」）。
    LinkedActiveFilter linkedActiveFilter(&mpv);
    app.installNativeEventFilter(&linkedActiveFilter);
    // 677：房间并排跟随要定位 Flutter 主窗，pid 必须在 QML 注册前注入。
    if (parentPidForFollow > 0) mpv.setParentPid(parentPidForFollow);

    // ── QML ──
    QQmlApplicationEngine engine;
    // 【673】封面磁盘缓存必须在 load 前装上（Image 网络源走 NAM）
    static DiskCacheNamFactory namFactory;
    engine.setNetworkAccessManagerFactory(&namFactory);
    // 695：弹幕自绘渲染（QQuickPaintedItem 单画布，对齐安卓 Canvas 自绘——
    // 治 QML Text 场景图 N 节点/绑定风暴导致的掉帧）。
    qmlRegisterType<DanmakuPaintItem>("HimiPlayer", 1, 0, "DanmakuPaint");

    engine.rootContext()->setContextProperty("playerState", &state);
    // 694：构建指纹（弹窗角标，真机截图即诊断——终结「还是不行」的
    // 版本歧义）。
#ifndef HIMI_GIT_SHORT
#define HIMI_GIT_SHORT "dev"
#endif
    engine.rootContext()->setContextProperty(
        "buildTag", QStringLiteral(HIMI_GIT_SHORT));
    engine.rootContext()->setContextProperty("pipeServer", &pipe);
    // 664：QML 直驱本地 mpv（控件本地化 + 视频挖孔）。
    engine.rootContext()->setContextProperty("mpvWindow", &mpv);

    const QUrl qmlUrl(QStringLiteral("qrc:/qt/qml/HimiPlayer/Main.qml"));
    qInfo().noquote() << "[qml] 加载" << qmlUrl.toString();
    // 启动时把 qrc 里实际存在的 QML 列出来：万一别名失效，
    // 一眼就能看出「注册的路径」与「加载的路径」差在哪。
    // 诊断：把 qrc 里实际存在的 QML 列出来。
    //
    // 【为什么探测两个前缀】`RESOURCE_PREFIX` 默认是 `/`，若忘记显式设置
    // 会变成 `qrc:/HimiPlayer/...`，与代码里的 `qrc:/qt/qml/HimiPlayer/...`
    // 不一致（658 真机退出码 -3 就是这么来的）。同时列出两边，一眼能看出
    // 实际用的是哪个。
    {
        for (const char* prefix : {":/qt/qml/HimiPlayer", ":/HimiPlayer"}) {
            QDirIterator it(QString::fromLatin1(prefix),
                            QStringList{QStringLiteral("*.qml")}, QDir::Files,
                            QDirIterator::Subdirectories);
            QStringList found;
            while (it.hasNext()) found << it.next();
            qInfo().noquote()
                << QStringLiteral("[qml] %1 → %2 个文件%3")
                       .arg(QString::fromLatin1(prefix))
                       .arg(found.size())
                       .arg(found.isEmpty()
                                ? QString()
                                : QStringLiteral(": ") +
                                      found.join(QLatin1String(", ")));
        }
    }

    QObject::connect(
        &engine, &QQmlApplicationEngine::objectCreated, &app,
        [qmlUrl](QObject* obj, const QUrl& objUrl) {
            if (!obj && qmlUrl == objUrl) {
                qCritical().noquote()
                    << "[qml] Main.qml 加载失败:" << objUrl.toString()
                    << "—— 检查 CMakeLists 的 QT_RESOURCE_ALIAS 是否生效";
                QCoreApplication::exit(-3);
            }
        },
        Qt::QueuedConnection);
    engine.load(qmlUrl);

    if (engine.rootObjects().isEmpty()) {
        qCritical("[qml] rootObjects 为空，退出");
        return -3;
    }

    auto* host = qobject_cast<QQuickWindow*>(engine.rootObjects().constFirst());
    if (host == nullptr) {
        qCritical("QML 根对象不是 Window");
        return -3;
    }

    // ── mpv ──
    // （MpvWindow 已提前声明在 QML 段之前：mpvWindow 上下文属性需要）
    // 当前已加载的 URL（去重：同一 URL 不重复 loadfile）。
    // 用局部变量而不是 host->property("loadedUrl")——后者会往 QQuickWindow
    // 上挂动态属性，语义不清且 QML 侧也能改到。
    QString loadedUrl;
    QTimer::singleShot(0, &app, [&]() {
        if (!mpv.attach(host, hdr, hlg)) {
            qCritical("mpv 初始化失败");
            QCoreApplication::exit(-4);
            return;
        }
        // 668：视频满铺宿主客户区；控件层在**逐像素透明悬浮窗**
        // （Overlay.qml）——顶层窗口永远盖住子窗口 = 真合成，
        // 玻璃任意半透明、零黑底，HDR 直出路径不变。
        mpv.setOverlayInsets(0, 0);
    });

    // ── 控件悬浮层（668：液态玻璃控件层）──
    //
    // 透明顶层工具窗盖在视频宿主客户区之上；QQuickWindow 默认
    // alphaBuffer 才能得到逐像素透明（Windows 分层窗口合成）。
    QQuickWindow::setDefaultAlphaBuffer(true);
    engine.load(QUrl(QStringLiteral("qrc:/qt/qml/HimiPlayer/Overlay.qml")));
    if (engine.rootObjects().size() < 2) {
        qCritical("[qml] Overlay.qml 加载失败");
        return -5;
    }
    auto* overlay =
        qobject_cast<QQuickWindow*>(engine.rootObjects().constLast());
    if (overlay == nullptr) {
        qCritical("[qml] Overlay 根对象不是 Window");
        return -5;
    }

    // 【669 A1：owned 窗根治 z-order】Win32 规则：owned 窗永远盖在
    // owner 之上、随 owner 一起抬升——控件层结构性压住视频子窗口，
    // 不再赌 50ms 轮询 raise 的时序（真机现象：控件被视频盖住
    // = 「没见到控件 + 点击没反应」）。双保险：
    //   ① setTransientParent（Qt 原生 = 设 owner）
    //   ② GWLP_HWNDPARENT（Win32 直设 owner，幂等）
    overlay->setTransientParent(host);
    overlay->setFlags(Qt::Tool | Qt::FramelessWindowHint);
    overlay->setColor(Qt::transparent);
    ::SetWindowLongPtrW(reinterpret_cast<HWND>(overlay->winId()),
                        GWLP_HWNDPARENT,
                        reinterpret_cast<LONG_PTR>(
                            reinterpret_cast<HWND>(host->winId())));

    // 695：窗口级键盘路由（Space=暂停/播放、Esc=阶梯返回）。装在两窗上：
    // 焦点在哪个窗口，按键就在哪个窗口生效（「锁定的窗口」语义）。
    // QML Shortcut 对 Space 无效（真机回归），统一走事件过滤器。
    auto* keyRouter = new KeyRouter(&state, &pipe, &mpv, &app);
    host->installEventFilter(keyRouter);
    overlay->installEventFilter(keyRouter);

    // 位置同步：悬浮层恒贴住宿主客户区（拖动/缩放/最小化/全屏）。
    // 50ms 轮询 + 变化才动（无抖动），宿主活跃时 raise 双保险。
    const auto syncOverlayGeometry = [host, overlay]() {
        HWND h = reinterpret_cast<HWND>(host->winId());
        RECT rc = {};
        ::GetClientRect(h, &rc);
        ::MapWindowPoints(h, nullptr, reinterpret_cast<POINT*>(&rc), 2);
        // 【694 DPI 审计】MapWindowPoints 产出**物理像素**，而
        // QWindow::setGeometry 吃**逻辑像素**（Qt 6 高 DPI 缩放恒开）。
        // 100% 缩放两者相等（Win10 侥幸正确），125%/150% 不换算 → 控件层
        // 整体放大偏移、飘出宿主（Win11 真机回归「控件层和窗口都是乱的」）。
        // 换算模式与 mpv_window.cpp `followParentOnce` 一致（物理 ÷ dpr）。
        const qreal dpr = (host->screen() != nullptr)
                ? host->screen()->devicePixelRatio()
                : 1.0;
        if (dpr <= 0) return;
        const QRect g(qRound(rc.left / dpr), qRound(rc.top / dpr),
                      qRound((rc.right - rc.left) / dpr),
                      qRound((rc.bottom - rc.top) / dpr));
        if (overlay->geometry() != g) overlay->setGeometry(g);
    };
    syncOverlayGeometry();

    // 【669 A4 / 670：自检日志 + 自动降级】窗口/几何/alpha 落日志文件；
    // alphaBuffer 未生效 = 透明合成必失败（控件不可见）→ 自动切
    // SAFE 深底模式（保证控件可见）+ 标题栏诊断码（截图即诊断）。
    const int alphaBits = overlay->format().alphaBufferSize();
    const qreal overlayDpr = (host->screen() != nullptr)
            ? host->screen()->devicePixelRatio()
            : 0.0;
    qInfo().noquote() << "[overlay] 创建完成"
                      << "winId=" << Qt::hex << overlay->winId() << Qt::dec
                      << "geometry=" << overlay->geometry()
                      << "dpr=" << overlayDpr
                      << "alphaBuffer=" << alphaBits
                      << "rhi=" << QSGRendererInterface::Direct3D11;
    if (alphaBits <= 0) {
        qWarning("[overlay] alphaBuffer 未生效 → SAFE 深底降级（保证控件可见）");
        overlay->setProperty("safeMode", true);
        state.setWindowDiag(QStringLiteral("SAFE:alpha0"));
    } else {
        state.setWindowDiag(QStringLiteral("GLASS"));
    }

    // 【670：--selftest】Main + Overlay 两棵 QML 树都创建成功即通过。
    if (selftest) {
        qInfo("[selftest] QML 加载通过（Main + Overlay）");
        return 0;
    }

    // 配置全部就绪后再显示（隐藏创建→配置→显示：防 flags 重建丢 alpha）。
    // 【670】预热模式窗口隐藏待命，收到首条 load 命令再弹出（秒出窗）。
    bool windowsShown = false;
    const auto forceForeground = [host]() {
        // 【671 A2】Windows 前台规则会把新弹出的窗放在 Flutter 窗口
        // 后面（真机回归：「Qt 窗口出现在详情页后面」）——
        // AttachThreadInput 组合拳 + HWND_TOP 强制到最前。
        //
        // 683：**只用 HWND_TOP，绝不 HWND_TOPMOST**。用户明确要求房间
        // 两窗「同一层但不要固定最上层」——置顶会把别的软件永久盖住。
        HWND h = reinterpret_cast<HWND>(host->winId());
        ::SetWindowPos(h, HWND_TOP, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        const DWORD fgThread =
            ::GetWindowThreadProcessId(::GetForegroundWindow(), nullptr);
        const DWORD myThread = ::GetCurrentThreadId();
        const BOOL attached = (fgThread != myThread)
                && ::AttachThreadInput(fgThread, myThread, TRUE);
        ::SetForegroundWindow(h);
        ::BringWindowToTop(h);
        if (attached) ::AttachThreadInput(fgThread, myThread, FALSE);
        host->requestActivate();
    };
    // 【680：两个窗口都要在任务栏】Qt 播放窗是 `WS_POPUP`（无边框），
    // Win32 默认不给它任务栏图标。三步强制：
    //   ① 清 owner —— 有 owner 的窗口任务栏不显示
    //   ② 加 WS_EX_APPWINDOW —— 让 WS_POPUP 也能进任务栏
    //   ③ SWP_FRAMECHANGED —— 改 exstyle 后必须发这个，任务栏才会立即重算
    //      （不发的话要等下次显隐才更新）
    //
    // 【为什么只对 host 做】控件层 overlay 是 `Qt::Tool`，Win32 本就不给
    // Tool 窗口任务栏图标（它应随宿主走）。Flutter 面板窗是标准 runner
    // 窗口（WS_OVERLAPPEDWINDOW），本来就有图标。
    const auto ensureTaskbarEntry = [host]() {
        if (host == nullptr) return;
        HWND h = reinterpret_cast<HWND>(host->winId());
        if (h == nullptr) return;
        ::SetWindowLongPtrW(h, GWLP_HWNDPARENT, 0);
        const LONG_PTR ex = ::GetWindowLongPtrW(h, GWL_EXSTYLE);
        const LONG_PTR wanted =
            ex | static_cast<LONG_PTR>(WS_EX_APPWINDOW);
        if (wanted != ex) {
            ::SetWindowLongPtrW(h, GWL_EXSTYLE, wanted);
        }
        ::SetWindowPos(h, nullptr, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                           SWP_NOACTIVATE | SWP_FRAMECHANGED);
        qInfo().noquote() << "[taskbar] Qt 播放窗已加入任务栏 ex="
                          << Qt::hex << wanted << Qt::dec;
    };

    const auto showWindows = [host, overlay, &windowsShown, forceForeground,
                              ensureTaskbarEntry]() {
        if (windowsShown) return;
        windowsShown = true;
        host->show();
        overlay->show();
        // 680：必须在 show() **之后**——窗口创建后 exstyle 才稳定，
        // Qt 在 show 期间可能重置过一次。
        ensureTaskbarEntry();
        overlay->requestActivate();
        forceForeground();
        overlay->raise();
    };
    if (!prewarm) showWindows();

    auto* syncTimer = new QTimer(&app);
    ULONGLONG lastOverlayDiag = 0;  // 诊断日志节流（每 2s 一条）
    QObject::connect(syncTimer, &QTimer::timeout, &app,
                     [host, overlay, syncOverlayGeometry, &lastOverlayDiag,
                      &mpv]() {
        if (host == nullptr || overlay == nullptr) return;
        // QQuickWindow（QWindow）没有 isMinimized()，用 visibility 判定。
        // 698 N81：激活态改用系统真值 GetForegroundWindow()（不依赖 Qt
        // isActive 跨进程回落是否可靠）。Flutter 主窗前台时把 Qt 视频窗 +
        // 控件层压到底（HWND_BOTTOM），确保「选哪个窗口鼠标就到哪个窗口」
        // ——主窗可点、无 beep；点视频窗（任务栏）再抬回来。
        const HWND hostHwnd = reinterpret_cast<HWND>(host->winId());
        const HWND overlayHwnd = reinterpret_cast<HWND>(overlay->winId());
        const HWND fg = ::GetForegroundWindow();
        const bool qtForeground = (fg == hostHwnd) || (fg == overlayHwnd);
        const bool hostVisible = host->isVisible()
                && host->visibility() != QWindow::Minimized;
        const bool show = hostVisible && qtForeground;
        if (overlay->isVisible() != show) {
            overlay->setVisible(show);
        }
        // 698：**房间模式不压底**——房间两窗要「同一层、始终相邻」，点
        // 面板窗时把 Qt 视频窗压到 z-order 最底会拆散两窗（真机回归）。
        // 房间的「一起抬升」由 raisedToFront / raiseTogether 联动处理。
        if (!qtForeground && !mpv.isRoomLinkageMode()) {
            // Flutter 主窗前台：把 Qt 窗组压到底，绝不盖住主窗。
            if (hostHwnd != nullptr) {
                ::SetWindowPos(hostHwnd, HWND_BOTTOM, 0, 0, 0, 0,
                               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            }
            if (overlayHwnd != nullptr) {
                ::SetWindowPos(overlayHwnd, HWND_BOTTOM, 0, 0, 0, 0,
                               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            }
        }
        // 698 N78：点击穿透兜底——失活时给透明控件层加 WS_EX_TRANSPARENT，
        // 让点击**物理上**穿过透明层落到下层 Flutter 主窗（恢复「选哪个
        // 窗口鼠标就到哪个窗口」），不再依赖 isActive 判断是否可靠。
        const HWND oh = reinterpret_cast<HWND>(overlay->winId());
        if (oh != nullptr) {
            const LONG_PTR ex = ::GetWindowLongPtrW(oh, GWL_EXSTYLE);
            const LONG_PTR wanted = show
                ? (ex & ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT))
                : (ex | static_cast<LONG_PTR>(WS_EX_TRANSPARENT));
            if (wanted != ex) {
                ::SetWindowLongPtrW(oh, GWL_EXSTYLE, wanted);
            }
        }
        // 诊断（每 2s）：定位「主窗在前但控件层仍挡」时用。
        const ULONGLONG now = ::GetTickCount64();
        if (now - lastOverlayDiag >= 2000) {
            lastOverlayDiag = now;
            qInfo().noquote() << "[overlay-diag] show=" << show
                              << "hostVisible=" << hostVisible
                              << "qtForeground=" << qtForeground
                              << "overlayVisible=" << overlay->isVisible()
                              << "exStyle=" << Qt::hex
                              << ::GetWindowLongPtrW(oh, GWL_EXSTYLE)
                              << Qt::dec;
        }
        if (!show) return;
        syncOverlayGeometry();
        // 694：**不再每 50ms 无条件 raise**——持续 z 序扰动会加剧 DWM
        // 合成开销（DV P5 等 GPU 满载场景弹幕一卡一卡）。改为宿主激活
        // 事件时兜底 raise（见下方 activeChanged 接线）。
    });
    syncTimer->start(50);

    // 694：z 序兜底事件化——宿主激活（点回播放窗）时把控件层提到宿主
    // 之上一次，替代旧「50ms 轮询无条件 raise」。
    QObject::connect(host, &QWindow::activeChanged, &app,
                     [host, overlay]() {
                         if (host != nullptr && overlay != nullptr &&
                             host->isActive()) {
                             overlay->raise();
                         }
                     });

    // ── 677：Escape 统一拦截（两窗共用一份三层语义）──
    //
    // 【686】Esc **完全禁用**（用户明确要求「Esc 不做任何动作」）。
    //
    // 【历史】677 曾用 EscapeFilter 吞掉 Esc 并转发 QML 三层语义
    //（收面板 → 退全屏 → requestExit + Qt.quit()）。但真机反馈：
    //   - 房间模式按 Esc 会弹「解散/离开房间」确认，与用户预期不符
    //   - 单人模式 `if (!playerState.isRoom) Qt.quit()` 会本地立即关窗，
    //     与同时发出的 `requestExit` 竞争（Dart 侧单人分支也没有处理）
    //
    // 现在**移除整个过滤器**：Esc 不再被拦截、不再转发、不再退出。
    // 需要退出请点关闭按钮（单人）或面板窗 X（房间）。

    // ── 状态：Flutter → mpv + QML ──
    QObject::connect(&pipe, &PipeServer::stateReceived, &state,
                     [&](const QJsonObject& json) {
                         // 【671 A4】播放镜像字段以本进程 mpv 事件为准：
                         // Flutter 快照（200ms 节流/切集模板）里的
                         // paused/position/duration 是过期值，直接覆盖
                         // 本地补丁会让播放/暂停图标与真实状态失配
                         //（真机回归）。弹幕/轨道/面板数据照常应用。
                         QJsonObject filtered = json;
                         filtered.remove(QStringLiteral("paused"));
                         filtered.remove(QStringLiteral("positionMs"));
                         filtered.remove(QStringLiteral("durationMs"));
                         // remote=true：本地置顶字段（patchValue 写过）
                         // 不被过期快照覆盖（675 A）
                         state.applyJson(filtered, true);
                         // 【不做 loadfile】播放地址只由 `command` 帧的
                         // `load` 指令驱动（单一入口）。
                         //
                         // 曾经这里也读 `playUrl` 直接 load，但那样有两个
                         // 入口：state 推送（20Hz）与 load 命令会竞争，虽然
                         // 有 loadedUrl 去重，但两者时序不共享——state 先到
                         // 时 loadedUrl 已置位，随后 load 命令的 seek(startMs)
                         // 会被当成「同一个 URL」跳过，导致续播位置丢失。
                     });

    // 【670】预热模式：管道断开（Flutter 退出/崩溃）→ 宽限 2 秒未
    // 恢复即退出，防孤儿进程驻留。
    QObject::connect(&pipe, &PipeServer::clientChanged, &app,
                     [&pipe, &app, prewarm](bool connected) {
        if (connected || !prewarm) return;
        QTimer::singleShot(2000, &app, [&pipe, &app]() {
            if (!pipe.hasClient()) {
                qInfo("[prewarm] 管道断开且未恢复，退出");
                QCoreApplication::exit(0);
            }
        });
    });

    // ── 控制指令：Flutter → mpv ──
    QObject::connect(&pipe, &PipeServer::commandReceived, &mpv,
                     [&](const QJsonObject& cmd) {
                         const QString type =
                             cmd.value(QLatin1String("type")).toString();
                         if (type == QLatin1String("load")) {
                             // 【670】首条 load = 媒体就绪 → 预热窗口
                             // 结束待命、弹出（起播窗口秒出的落点）。
                             // 【671】每次 load 都拉前台（换资源/切集后
                             // 窗口不再被 Flutter 盖住）。
                             showWindows();
                             forceForeground();
                             const QString url =
                                 cmd.value(QLatin1String("url")).toString();
                             const qint64 startMs = static_cast<qint64>(
                                 cmd.value(QLatin1String("startMs"))
                                     .toDouble(0));
                             // 【664 真机回归：播不了/黑屏】headers 此前被
                             // 整个丢弃——Emby 流 URL 不带 api_key，鉴权全靠
                             // X-Emby-Token 头（getStreamUrl 实证），mpv 裸
                             // 请求 401 → 永远黑屏 00:00。
                             QMap<QString, QString> headers;
                             const QJsonObject hobj =
                                 cmd.value(QLatin1String("headers"))
                                     .toObject();
                             for (auto it = hobj.constBegin();
                                  it != hobj.constEnd(); ++it) {
                                 headers.insert(it.key(),
                                                it.value().toString());
                             }
                             if (!url.isEmpty()) {
                                 // 同一 URL 不重复 load（切集/续播才换）。
                                 // 但 startMs 仍需应用——续播位置可能变。
                                 if (url != loadedUrl) {
                                     loadedUrl = url;
                                     // 690：起点交给 `loadfile` 的 start
                                     // 选项（load 后立刻 seek 会因媒体未就绪
                                     // 被丢弃 → 续播从头播）。
                                     mpv.load(url, headers,
                                              static_cast<int>(startMs));
                                 } else if (startMs > 0) {
                                     // 同一 URL：媒体已在，直接 seek 安全
                                     //（仅位置变化，无需重新 load）。
                                     mpv.seekTo(startMs);
                                 }
                             }
                             // 672：mpv 自选默认轨 → 回填面板默认勾
                             //（延迟等 track-list 就绪）
                             QTimer::singleShot(800, &app,
                                                [&mpv, &state]() {
                                 QJsonObject patch;
                                 patch.insert(
                                     QStringLiteral("selectedAudioId"),
                                     mpv.activeTrackIndex(
                                         QStringLiteral("audio")) + 1);
                                 patch.insert(
                                     QStringLiteral("selectedSubtitleId"),
                                     mpv.activeTrackIndex(
                                         QStringLiteral("subtitle")) + 1);
                                 state.applyJson(patch);
                             });
                         } else if (type == QLatin1String("statePatch")) {
                            // 695：轻量增量状态（网速文本等）——直接并入
                            // PlayerState，不触发全量解析（全量推送上千弹幕
                            // 每秒重建 = 「跑一秒停顿一下」根因）。
                            state.applyJson(
                                cmd.value(QLatin1String("patch")).toObject());
                        } else if (type == QLatin1String("setPaused")) {
                             mpv.setPaused(
                                 cmd.value(QLatin1String("paused")).toBool());
                         } else if (type == QLatin1String("seekTo")) {
                             mpv.seekTo(static_cast<qint64>(
                                 cmd.value(QLatin1String("positionMs"))
                                     .toDouble(0)));
                         } else if (type == QLatin1String("setVolume")) {
                             mpv.setVolume(
                                 cmd.value(QLatin1String("volume")).toDouble(1.0));
                         } else if (type == QLatin1String("setSpeed")) {
                             mpv.setSpeed(
                                 cmd.value(QLatin1String("speed")).toDouble(1.0));
                         } else if (type == QLatin1String("setProperty")) {
                             // 通用属性透传（HDR 切换等场景）
                             const QString name =
                                 cmd.value(QLatin1String("name")).toString();
                             const QString value =
                                 cmd.value(QLatin1String("value")).toString();
                             if (!name.isEmpty()) {
                                 mpv.setProperty(name, value);
                             }
                         } else if (type == QLatin1String("getProperty")) {
                             // 694：回读校验（Anime4K glsl-shaders 是否真
                             // 挂载）——setProperty 只证明写入，回读才证明
                             // mpv 接受并挂载。用 sendCommand 回发 propertyValue。
                             const QString name =
                                 cmd.value(QLatin1String("name")).toString();
                             const QString requestId =
                                 cmd.value(QLatin1String("requestId"))
                                     .toString();
                             if (!name.isEmpty()) {
                                 QJsonObject resp;
                                 resp.insert(QStringLiteral("type"),
                                             QStringLiteral("propertyValue"));
                                 resp.insert(QStringLiteral("requestId"),
                                             requestId);
                                 resp.insert(QStringLiteral("name"), name);
                                 resp.insert(QStringLiteral("value"),
                                             mpv.readMpvString(
 name.toUtf8().constData()));
                                 pipe.sendCommand(resp);
                             }
                         } else if (type == QLatin1String("setHdrMode")) {
                             // 669：HDR 晚绑定——进程提前拉起（起播直接
                             // 弹窗），媒体信息解析完先切 HDR 档再 load。
                             mpv.setHdrMode(
                                 cmd.value(QLatin1String("hdr")).toBool(),
                                 cmd.value(QLatin1String("hlg")).toBool(),
                                 cmd.value(QLatin1String("dv")).toBool());
                         } else if (type == QLatin1String("selectAudio")) {
                             // 664：切轨命令此前无人处理（两头都断）。
                             // id = Emby 索引 + 1（与 SelectAudio 约定一致），
                             // <=0 关闭。
                             const int id = static_cast<int>(
                                 cmd.value(QLatin1String("id")).toInt(-1));
                             mpv.selectTrack(QStringLiteral("audio"),
                                             id > 0 ? id - 1 : -1);
                             // 672：回填选中真相（面板勾选即时正确）
                             QJsonObject patch;
                             patch.insert(QStringLiteral("selectedAudioId"),
                                          id > 0 ? id : 0);
                             state.applyJson(patch);
                         } else if (type == QLatin1String("selectSubtitle")) {
                             const int id = static_cast<int>(
                                 cmd.value(QLatin1String("id")).toInt(-1));
                             mpv.selectTrack(QStringLiteral("subtitle"),
                                             id > 0 ? id - 1 : -1);
                             // 672：回填选中真相（0 = 关闭字幕）
                             QJsonObject patch;
                             patch.insert(QStringLiteral("selectedSubtitleId"),
                                          id > 0 ? id : 0);
                             state.applyJson(patch);
                         } else if (type ==
                                    QLatin1String("setWindowRect")) {
                             // 677：房间并排摆位（Dart 算矩形、Qt 应用）。
                             // 全屏中收到**不同**矩形 → 自动退全屏；
                             // 相同则忽略（防面板刷新重发误退）。
                             mpv.setWindowRect(
                                 static_cast<int>(cmd.value(QLatin1String("x"))
                                                      .toInt(0)),
                                 static_cast<int>(cmd.value(QLatin1String("y"))
                                                      .toInt(0)),
                                 static_cast<int>(cmd.value(QLatin1String("w"))
                                                      .toInt(0)),
                                 static_cast<int>(cmd.value(QLatin1String("h"))
                                                      .toInt(0)));
                         } else if (type ==
                                    QLatin1String("setFollowParent")) {
                             // 677：房间并排跟随（Qt 自己读 Flutter 主窗
                             // 矩形，拖动/缩放/移动/跨屏/DPI 全自动）。
                             mpv.setFollowParent(
                                 cmd.value(QLatin1String("enabled"))
                                     .toBool(false));
                         } else if (type ==
                                    QLatin1String("requestSplitLayout")) {
                             // 677：房间并排——Qt 用 QScreen 算矩形回传
                             //（多屏/DPI 权威），Dart 应用面板侧。
                             mpv.requestSplitLayout(
                                 static_cast<int>(
                                     cmd.value(QLatin1String("panelWidth"))
                                         .toInt(380)),
                                 static_cast<int>(
                                     cmd.value(QLatin1String("minVideoWidth"))
                                         .toInt(480)));
                         } else if (type == QLatin1String("focus")) {
                             // 677：把播放窗拉回最前（Dart 取消退房时用）。
                             mpv.raiseToFront();
                         } else if (type ==
                                    QLatin1String("setWindowState")) {
                             // 774：双窗联动——Flutter 窗口按钮按下 →
                             // 本窗跟随 min/max/normal（防环由
                             // MpvWindow 的 applyingLinkedState_ 承担）。
                             const QString s =
                                 cmd.value(QLatin1String("state"))
                                     .toString(QStringLiteral("normal"));
                             mpv.applyLinkedWindowState(s);
                         } else if (type == QLatin1String("setFocused")) {
                             // 774：双窗联动——「两窗都选中」伪激活观感
                             //（WM_NCACTIVATE，不抢前台）。
                             const bool active =
                                 cmd.value(QLatin1String("active"))
                                     .toBool(true);
                             mpv.setLinkedVisualActive(active);
                         } else if (type ==
                                    QLatin1String("setWindowVisible")) {
                             // 678：房间弹窗期间让位（分享/搜索/确认框
                             // 会被顶层 Qt 窗盖住）。
                             const bool visible =
                                 cmd.value(QLatin1String("visible"))
                                     .toBool(true);
                             mpv.setWindowVisible(visible);
                             // 766：预热窗口（670 隐藏待命）的**首次显示**
                             // 走 showWindows 全套（show + 680 任务栏条目 +
                             // overlay）——空房进房永远没有 load，不补就
                             // 「只剩面板窗」（真机回归 hostVisible 恒
                             // false）。后续 678 让位恢复只 setVisible，
                             // 不抢焦点（windowsShown 已置位）。
                             if (visible && !windowsShown) {
                                 showWindows();
                             }
                         } else if (type == QLatin1String("stop")) {
                             // 680：删除「正在播放的资源」→ 卸载媒体
                             //（只 pause 会让画面停在最后一帧）
                             mpv.stopPlayback();
                             loadedUrl.clear();
                         } else if (type == QLatin1String("startSystemMove")) {
                             // 679：无边框窗口拖动（顶栏拖拽区）
                             mpv.startSystemMove();
                         } else if (type ==
                                    QLatin1String("startSystemResize")) {
                             // 679：无边框窗口边缘拉伸（1=左 2=上 4=右 8=下）
                             mpv.startSystemResize(
                                 static_cast<int>(
                                     cmd.value(QLatin1String("edges"))
                                         .toInt(0)));
                         } else if (type ==
                                    QLatin1String("setHostFullscreen")) {
                             // 677：全屏态可由 Dart 显式驱动（房间并排
                             // 与全屏互斥，摆位时先退全屏）。
                             mpv.setHostFullscreen(
                                 cmd.value(QLatin1String("fullscreen"))
                                     .toBool(false));
                         } else if (type == QLatin1String("setTopmost")) {
                             // 682：房间并排两窗同层（永不「一半被盖」）。
                             mpv.setTopmost(
                                 cmd.value(QLatin1String("topmost"))
                                     .toBool(false));
                         } else if (type == QLatin1String("setRoomChrome")) {
                             // 687：按房间态切换窗口边框
                             //（单人带三钮 / 房间无边框）。
                             mpv.setRoomChrome(
                                 cmd.value(QLatin1String("room"))
                                     .toBool(false));
                         }
                     });

    // ── 状态：mpv → QML ──
    QObject::connect(&mpv, &MpvWindow::positionChanged, &state,
                     [&](qint64 pos, qint64 dur) {
                         QJsonObject patch;
                         patch.insert(QStringLiteral("positionMs"), pos);
                         patch.insert(QStringLiteral("durationMs"), dur);
                         state.applyJson(patch);
                     });
    // 695：首帧即就绪（占位「请从资源面板选择要播放的内容」常驻根治）——
    // playerReady 不再等 Dart 推送节奏，Qt 侧 mpv 首帧信号权威置位。
    QObject::connect(&mpv, &MpvWindow::firstFrameRendered, &state,
                     [&state]() {
                         QJsonObject patch;
                         patch.insert(QStringLiteral("playerReady"), true);
                         state.applyJson(patch);
                     });

    QObject::connect(&mpv, &MpvWindow::pausedChanged, &state,
                     [&](bool paused) {
                         QJsonObject patch;
                         patch.insert(QStringLiteral("paused"), paused);
                         state.applyJson(patch);
                     });

    // ── 677：播放态回传 Flutter（`playback` 帧）──
    //
    // 【为什么必须有】Qt 接管后 mpv 在**本进程**，Flutter 侧的 `_player`
    // 是一台从未起播的空闲引擎 → 房间心跳读到 position=0/playing=false，
    // 房主广播全是假值（观众永远停在开头）。这里把真实播放态回传。
    //
    // 节流 200ms + 边沿立即 flush：位置是高频量（20Hz 事件），全量转发
    // 会白烧带宽；但播放/暂停/seek/倍速这类**边沿**必须立刻发，否则
    // 观众要等最多 200ms 才知道房主暂停了。
    auto* playbackTimer = new QTimer(&app);
    playbackTimer->setSingleShot(true);
    playbackTimer->setInterval(200);
    QObject::connect(playbackTimer, &QTimer::timeout, &app, [&]() {
        QJsonObject pb;
        pb.insert(QStringLiteral("positionMs"), state.positionMs());
        pb.insert(QStringLiteral("durationMs"), state.durationMs());
        pb.insert(QStringLiteral("paused"), state.paused());
        pb.insert(QStringLiteral("rate"), state.speed());
        pb.insert(QStringLiteral("buffering"), state.buffering());
        // 699：eof 活跃位（Dart 防抖后复核「eof 仍成立」）。
        pb.insert(QStringLiteral("eof"), mpv.eofReached());
        pipe.sendPlayback(pb);
    });
    const auto flushPlaybackSoon = [playbackTimer]() {
        if (!playbackTimer->isActive()) playbackTimer->start();
    };
    QObject::connect(&mpv, &MpvWindow::positionChanged, &app,
                     [flushPlaybackSoon](qint64, qint64) {
                         flushPlaybackSoon();
                     });

    // 边沿（暂停/播放）立即发，不等节流。
    QObject::connect(&mpv, &MpvWindow::pausedChanged, &app,
                     [&mpv, &pipe, &state](bool paused) {
                         QJsonObject pb;
                         pb.insert(QStringLiteral("positionMs"),
                                   state.positionMs());
                         pb.insert(QStringLiteral("durationMs"),
                                   state.durationMs());
                         pb.insert(QStringLiteral("paused"), paused);
                         pb.insert(QStringLiteral("rate"), state.speed());
                         pb.insert(QStringLiteral("buffering"),
                                   state.buffering());
                         // 699：eof 活跃位（防抖后复核用）。
                         pb.insert(QStringLiteral("eof"), mpv.eofReached());
                         pipe.sendPlayback(pb);
                     });

    // ── 697：调试文本（Qt 侧自己读 mpv）──
    //
    // 【为什么在 Qt 侧读】Qt 模式下 mpv 在**本进程**，Flutter 侧的
    // `_player` 是空闲引擎 → 从 Dart 读属性恒为空（真机截图：色彩/位深/
    // gpu-api 全空，面板显示「非 DV 内容」）。
    //
    // 【为什么是 2s】14 次 mpv_get_property 是本地调用（无 IPC），但
    // 面板关着时没必要跑；2s 足够看参数变化，且不会因高频重绘引起闪烁。
    //
    // 【为什么是纯文字】697 真机回归：浮层高度绑内容行数 → 指标刷新
    // 导致行数变化 → 窗口几何跳变 → 透明叠加窗每秒重绘 → 与 D3D11
    // 交换链合成冲突 → 视频画面每秒闪一下。文字叠加不参与几何计算。
    auto* debugTimer = new QTimer(&app);
    debugTimer->setInterval(2000);
    QObject::connect(debugTimer, &QTimer::timeout, &app, [&mpv, &state]() {
        if (!state.showDebug()) return;
        QString text = mpv.debugText();
        // P4：弹幕实时统计（Dart 侧算好后下发；0 表示当前无弹幕）
        if (state.danmakuTotal() > 0) {
            // 699：附上**Qt 侧弹幕时钟**的实际值——区分「位置错」与
            // 「渲染错」的唯一手段（Dart 侧 position 与 Qt 侧时钟是两套）。
            text += QStringLiteral("\n弹幕  总 %1 · 在屏 %2 · 时钟 %3ms")
                        .arg(state.danmakuTotal())
                        .arg(state.danmakuOnscreen())
                        .arg(state.danmakuPositionMs());
        }
        state.setDebugText(text);
    });
    debugTimer->start();

    // ── 677：全屏态回传（房间并排与全屏互斥，Dart 需要知道）──
    QObject::connect(&mpv, &MpvWindow::hostFullscreenChanged, &app, [&]() {
        QJsonObject ws;
        ws.insert(QStringLiteral("fullscreen"), mpv.isHostFullscreen());
        pipe.sendWindowState(ws);
        // 全屏切换后**立即**重贴悬浮层 + 抬到最前：50ms 轮询只在本窗
        // 活跃时才 raise，全屏瞬间可能还没激活 → 控件层被视频盖住
        //（真机观感「全屏后控件消失」）。
        QTimer::singleShot(0, &app, [host, overlay, syncOverlayGeometry]() {
            if (host == nullptr || overlay == nullptr) return;
            syncOverlayGeometry();
            overlay->raise();
        });
        state.setControlsVisible(true);
    });

    // ── 774：双窗联动——min/max 与激活观感回报（windowState / 帧）──
    QObject::connect(&mpv, &MpvWindow::windowStateChanged, &app,
                     [&pipe](bool minimized, bool maximized) {
                         QJsonObject ws;
                         ws.insert(QStringLiteral("minimized"), minimized);
                         ws.insert(QStringLiteral("maximized"), maximized);
                         pipe.sendWindowState(ws);
                     });
    QObject::connect(&mpv, &MpvWindow::activationChanged, &app,
                     [&pipe](bool active) {
                         QJsonObject data;
                         data.insert(QStringLiteral("active"), active);
                         pipe.sendActivationChanged(data);
                     });

    // ── 681：**删除** 50ms 跟随轮询 ──
    //
    // 【真机回归：拖 Qt 窗后面板不跟随 / 调高度面板不跟】旧实现在这里每
    // 50ms 调 `followParentOnce()`，而它写死 `left = work.left()` ——
    // 用户把 Qt 窗拖到 x=500 后，400ms 挂起一结束就被拽回 x=0，
    // 面板也跟着弹回去（观感「拖了没用」）。
    //
    // 现在改为**纯事件驱动**：
    //   - 拖/缩 Qt 窗 → `userWindowMoved` → Dart 把面板平移过去（见下）
    //   - 拖/缩面板   → Dart 的 WindowListener → `setWindowRect` 驱动 Qt
    // 谁被拖动，谁就是锚点，另一方跟随。

    // ── 679：用户拖动/缩放 Qt 窗 → 回传新矩形（`windowMoved` 帧）──
    //
    // 【双向跟随】Flutter 面板窗要跟着 Qt 窗走（用户要求「拖任意一个
    // 另一个都跟随」）。程序性 setGeometry（跟随时）已在 MpvWindow 里
    // 用 applyingProgrammaticGeometry_ 屏蔽 → 不发 userWindowMoved →
    // 无死循环。
    //
    // 节流 80ms：拖动中每像素发一帧太密（Dart 侧要 setBounds，代价高）。
    auto* movedTimer = new QTimer(&app);
    movedTimer->setSingleShot(true);
    movedTimer->setInterval(80);
    QObject::connect(movedTimer, &QTimer::timeout, &app, [&mpv, &pipe, host]() {
        if (host == nullptr) return;
        const QRect g = host->geometry();
        QJsonObject data;
        data.insert(QStringLiteral("x"), g.x());
        data.insert(QStringLiteral("y"), g.y());
        data.insert(QStringLiteral("w"), g.width());
        data.insert(QStringLiteral("h"), g.height());
        pipe.sendWindowMoved(data);
        qInfo().noquote() << "[window] 用户移动/缩放 →" << g;
    });
    QObject::connect(&mpv, &MpvWindow::userWindowMoved, &app,
                     [movedTimer](int, int, int, int) {
                         if (!movedTimer->isActive()) movedTimer->start();
                     });

    // ── 683：Qt 窗被抬到前面 → 通知 Dart 抬面板（两窗同层）──
    //
    // 【为什么不在这里直接置顶】用户明确要求「同一层但不要固定最上层」：
    // 切到别的软件时两窗要能一起被盖住。这里只发一个「一起抬」的信号，
    // Dart 侧把面板窗 `show()`/`focus()` 一下即可。
    QObject::connect(&mpv, &MpvWindow::raisedToFront, &app,
                     [&pipe]() { pipe.sendRaised(); });

    // ── 691：自然播完 → 通知 Dart 自动切下一集 ──
    //
    // 【为什么必须有】`playbackEnded` 此前**无人连接**——Qt 播完一集后
    // Dart 完全不知道，Windows 的「自动下一集」从未生效（安卓靠
    // `AdapterMediaStatus.end` 事件驱动）。
    QObject::connect(&mpv, &MpvWindow::playbackEnded, &app, [&pipe]() {
        qInfo() << "[mpv] 播放结束 → 通知 Dart 自动下一集";
        pipe.sendEnded();
    });

    // ── 677：并排布局回传（Qt 算 → Dart 应用面板侧）──
    QObject::connect(
        &mpv, &MpvWindow::splitLayoutReady, &app,
        [&pipe](int px, int py, int pw, int ph, int vx, int vy, int vw,
                int vh, int maxW, int maxH, bool ok) {
            QJsonObject panel;
            panel.insert(QStringLiteral("x"), px);
            panel.insert(QStringLiteral("y"), py);
            panel.insert(QStringLiteral("w"), pw);
            panel.insert(QStringLiteral("h"), ph);
            QJsonObject video;
            video.insert(QStringLiteral("x"), vx);
            video.insert(QStringLiteral("y"), vy);
            video.insert(QStringLiteral("w"), vw);
            video.insert(QStringLiteral("h"), vh);
            QJsonObject data;
            data.insert(QStringLiteral("ok"), ok);
            data.insert(QStringLiteral("panel"), panel);
            data.insert(QStringLiteral("video"), video);
            data.insert(QStringLiteral("maxPanelW"), maxW);
            data.insert(QStringLiteral("maxPanelH"), maxH);
            pipe.sendSplitLayout(data);
        });

    return app.exec();
}
