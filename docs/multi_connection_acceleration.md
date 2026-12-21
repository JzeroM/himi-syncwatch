# 多线程加速方案（824）：理论与实施

> 状态：**已实施（828 修真机闪退/卡住 + 免拷贝缓冲 + 背压）**（核心代理已就绪，TV 同步 / 403 回退 / 调试面板待补）
> 最后更新：2026-12-21

---

## 一、问题：网盘服单连接限速

### 现象

部分网盘服（天翼云盘 / 青海 CDN 等）对**单条 TCP 连接**限速。表现为：

- 同一片源，单连接实测 **3.7~4.4 MB/s**
- 40 Mbps 片源（≈4.9 MB/s）长期在「刚要追上又掉队」的边缘
- 结果：周期性缓冲、点「继续播放」偶尔失败

### 实测数据（2026-12-19，天翼云盘 / 移动云 EOS 直链）

| 连接数 | 合计速率 | 相对单连接 |
|---|---|---|
| 1 | 3.75~4.36 MB/s | — |
| 2 | 4.89 MB/s | +12% |
| 4 | 6.2 MB/s | +65% |
| 8 | 6.03 MB/s | 不再增长 |

**结论**：该服是**单用户总带宽封顶**（约 6 MB/s），不是单连接限速。多连接能提升到总带宽上限，但连接数超过 4 后不再增长。

### 对播放的影响

- 40 Mbps 片源需要 **4.9 MB/s**
- 单连接 3.7~4.4 MB/s < 4.9 MB/s → 周期性缓冲
- 多连接 4.9~6 MB/s ≥ 4.9 MB/s → **刚好够用**，消除缓冲

---

## 二、方案设计

### 2.1 连接编排：固定 2 + 1（全部热连接）

```
长连接 A ──▶ 块（当前播放位置起，连续读）
长连接 B ──▶ 块（下一块预取）
备用 C   ──▶ 热连接保活，接：seek 新块 / 起播预取 / 小请求 / 切集
```

**为什么 2+1 而不是更多**：

1. 实测 4 连接与 8 连接速率基本持平（总带宽封顶），2+1 已足够
2. 连接数恒定 = 不产生连接建立/关闭的波动 → 不触发风控
3. 2 条长连接负责主流量，1 条备用处理瞬态请求

**为什么备用 C 必须保热**：

青海 CDN 对**短命连接**敏感——大量快速建立又关闭的 Range 会触发风控（403）。保持一条长期存活的热连接、让所有一次性请求复用它，连接数恒定不波动。

### 2.2 块大小：256MB

**为什么大块**：

该 CDN 的多线程特征是**越下越快**（连接稳定后逐步爬升）。小块意味着：
- 频繁重新协商、频繁起停
- 拿不到爬升段的速度
- 更容易被判定为异常流量

### 2.3 切片：16MB

**为什么又必须切片**：

块全部下完才给播放器 → 起播要等几十秒。因此在块内部按 16MB 切片、**按序就绪即可消费**：

- 起播只等第一片（约 3~4 秒 @5MB/s）
- 同时保留大 Range 的爬速优势
- 播放器的 Range 请求（`bytes=X-Y`）被代理拆成切片并行拉取

### 2.4 存储模型：纯内存

就绪切片放在 `Map<int, Uint8List>`（每片 16MB），播放推进后淘汰旧片：

- **保留**：当前位置前 2 片 + 后 4 片（约 96MB 峰值）
- **淘汰**：远离当前位置的旧片（seek 回去时重新拉取）
- **不写磁盘**（后续如需可加 LRU 磁盘层）

### 2.5 风控防护

| 措施 | 说明 |
|---|---|
| 恒定连接数 | 2+1，不超发、不波动 |
| keep-alive 复用 | `HttpClient` 不主动断开，归还连接池 |
| 403 降级 | 遇到 403 立即整体降级，播放器下次请求拿到 502 → 回退直连 |
| 统一 UA/鉴权头 | 所有请求复用同一套，模拟单一播放器会话 |
| 块去重 | 同一块绝不重复请求 |

---

## 三、实施

### 3.1 文件结构

| 文件 | 职责 | 状态 |
|---|---|---|
| `lib/services/player/multi_connection_stream.dart` | 多段拉流核心（`MultiConnectionStream` + `MultiConnectionStreamProxy`） | ✅ 已完成 |
| `lib/services/local_media_proxy.dart` | `/stream` 路由（播放器 Range 请求 → 多段拉取） | ✅ 已完成 |
| `lib/screens/player/player_screen.dart` | `localPlayUrl` 按开关改写为本地代理 URL | ✅ 已完成 |
| `lib/models/emby_server_config.dart` | `multiConnEnabled` / `multiConnBlockMb` 配置字段 | ✅ 已完成 |
| `lib/services/server_route_service.dart` | `setMultiConnection()` 设置落盘 | ✅ 已完成 |
| `lib/widgets/server_service_settings_sheet.dart` | 服务设置面板（开关 + 块大小选择） | ✅ 已完成 |
| `lib/services/tv_sync/tv_config_syncer.dart` | TV 配置同步两个新字段 | ⏸ 待补 |
| `lib/screens/player/player_screen.dart` | 403 自动回退直连 | ⏸ 待补 |
| 调试面板（四端） | 显示多线程加速状态 | ⏸ 待补 |
| 测试 | 分段计算 / 顺序回填 / Range 换算 / 403 降级 | ⏸ 待补 |

### 3.2 关键类

#### `MultiConnectionStream`

一次播放会话的多段拉流状态。生命周期：构造 → `readRange()` / `streamRange()` → `dispose()`。

```dart
class MultiConnectionStream {
  // 配置
  final String url;            // 原始媒体地址（可能 302 到云盘直链）
  final Map<String, String> headers; // 鉴权 + UA（全部子请求复用）
  final int blockBytes;        // 块大小（默认 256MB）
  final int segmentBytes;      // 切片大小（默认 16MB）

  // 状态
  final Map<int, Uint8List> _ready;      // 已就绪切片
  final Map<int, Future<Uint8List?>> _inflight; // 正在拉取的切片
  final Set<HttpClient> _clients;       // 进行中的连接（keep-alive）

  // 核心方法
  Future<Uint8List?> readRange(int start, int length);  // 精确区间
  Stream<Uint8List> streamRange(int start, int length); // 流式（逐片吐出）
  Future<int?> probeTotalBytes();                        // 探测总长
  void dispose();                                        // 释放全部

  // 风控
  int forbiddenCount;          // 403 次数
  bool get degradedByRatelimit; // 是否已降级
}
```

#### `MultiConnectionStreamProxy`

按 key 管理多个 `MultiConnectionStream`（每个播放会话一个）。

```dart
class MultiConnectionStreamProxy {
  MultiConnectionStream streamFor(String key, {required String url, ...});
  void release(String key);   // 切集/播放结束
  void releaseAll();          // 服务器关闭开关/应用退出
  String statusSummary();     // 调试面板状态
}
```

### 3.3 数据流

```
播放器 ──GET /stream?u=<URL>&t=<token>&blockMb=256──▶ LocalMediaProxy
                                                        │
                    ┌───────────────────────────────────┼───────────────────────────┐
                    │                                   │                           │
              Range A (256MB)                     Range B (256MB)            备用 C (热连接)
              长连接，不主动断                     长连接，不主动断            保活，按需接任务
                    │                                   │                           │
                    └───────────▶ Map<int, Uint8List> ◀──┘                           │
                                 （16MB 切片，按序）                                  │
                                        │                                            │
                                   播放器读到的连续字节流 ◀─────────────────────────────┘
```

### 3.4 开关关闭时的行为

**完全走原直连路径**：

- 不创建 `MultiConnectionStream`
- 不产生任何额外连接
- 不经过本地代理
- 与当前行为完全一致

---

## 四、对现有功能的影响

| 功能 | 影响 | 处理 |
|---|---|---|
| **房间广播** | ⚠️ 若房主本地改成 `127.0.0.1` 代理地址，观众拿到后无法访问 | 广播**始终用真实 URL**（`_currentPlayUrl`），只在本地播放时改写 |
| **进度上报** | ✅ 不受影响（走 `/Sessions/Playing/*`） | 无需改动 |
| **字幕** | ✅ 独立 URL（`/Subtitles/{i}/Stream.srt`） | 无需改动 |
| **弹幕** | ✅ 走弹弹 Play API | 无需改动 |
| **投屏/AirPlay** | ✅ 项目无 AirPlay 实现 | 无需改动 |
| **播放自愈/换链** | ⚠️ 飞牛直链过期自愈需代理同步释放 | `proxy.release(key)` 由换链路径调用 |
| **起播超时看门狗** | ⚠️ 比对 `_currentPlayUrl`（真实 URL） | 代理 URL 与真实 URL 分开保存，看门狗用真实 URL |
| **iOS ATS** | ✅ `NSAllowsArbitraryLoads = true` 已全局允许 | 无需改动 |
| **网速显示** | ✅ `DarwinRxCounter` 已排除 `lo` 接口 | 无需改动 |
| **TV 配置同步** | ⚠️ 两个新字段需同步 | 待补 |
| **内存** | ⚠️ 峰值约 96MB（6 片 × 16MB） | 可接受（iOS 播放常驻 300-500MB） |

---

## 五、调试面板

在播放器调试面板新增一行：

```
多线程加速   开 · 2+1 · 256MB · 已请求数 42
```

或

```
多线程加速   关
```

或（触发风控时）

```
多线程加速   降级（403 风控）
```

数据来自 `LocalMediaProxy.instance.multiConnStatus`。

---

## 六、测试计划

| 测试 | 覆盖 |
|---|---|
| 分段计算 | `readRange(0, 16MB)` → 1 片；`readRange(8MB, 16MB)` → 2 片 |
| 顺序回填 | 切片乱序到达 → 输出字节序仍正确 |
| Range 换算 | `bytes=12345-67890` → start=12345, length=55546 |
| 尾部不足一片 | 文件 10MB，segmentBytes=16MB → 1 片 |
| 403 降级 | 上游 403 → `degradedByRatelimit=true`，后续请求返回 null |
| 内存淘汰 | 超过 6 片时淘汰远离当前位置的旧片 |
| 开关关闭 | 不创建 `MultiConnectionStream`，零额外连接 |
| 房间广播 | `_currentPlayUrl` 始终为真实 URL |

---

## 七、后续方向

| 方向 | 说明 |
|---|---|
| 磁盘 LRU 层 | seek 回已播区域时若内存切片已淘汰，从磁盘读取（不重新下载） |
| 自适应段数 | 根据实测速率动态调整连接数（1~4） |
| 跨服务器聚合 | 同一片源在多台服务器都有副本时，跨服务器并行拉取 |
| 播放器内置多连接 | 引擎侧支持（Erika/mpv 都不支持，需上游改） |

---

## 八、826 重写：为什么之前播不了

首版（824/825）有一个**根本性偏差**：`blockBytes = 256MB` 定义了却**从未使用**，
实际每个 16MB 切片都单独发一次 HTTP Range 请求。

1.8GB 文件 = **114 次短命 Range**，后果：

1. **吃不到爬速**——CDN 的「越下越快」特性需要连接长时间稳定；
2. **踩中风控**——短命 range 正是青海类 CDN 判定异常流量的特征（403）；
3. **起播慢/挂死**——每片 5~10 秒，且开放式请求会一路拉到文件末尾；
4. **连接爆炸**——`Future.wait` 无上限并发。

### 826 的正确实现

```
_BlockLoader（一条 256MB 长连接）
  GET bytes=<blockStart>-<blockEnd>
      ↓ 持续读，不结束
  读到即按 16MB 切片入内存池 _pool
      ↓
  播放器从池里取（首片只截 4MB，秒播）
```

| 要求 | 实现位置 |
|---|---|
| 256MB 长 Range | `_BlockLoader.start()` 用 `blockEnd` 组 Range |
| 3 条连接恒定 | `_a/_b/_c` 三个字段，seek 时 suspend 而非 dispose |
| 16MB 本地切片 | `_onChunk()` 按 16MB 边界拼装进 `_pool` |
| 读满不断开 | `isExhausted` 标记 + `idleTimeout=300s`，`dispose()` 才关 |

另外三项必需修复：

- **开放式请求限长 32MB**（`_proxyStream`）——否则一个 `bytes=0-` 会拉完整个文件；
- **probe 单飞**（`_probeFuture ??=`）——避免并发探测；
- **断开检测用 Future 竞速**——播放器关连接后能立刻停止拉取。

---

## 九、827：为什么 826 仍然转圈

826 虽然按你的 4 条做成了 256MB 长连接，但**等待粒度仍是「凑满 16MB 切片」**：

```
播放器要首 4MB → 等 offset 0 的 16MB 切片凑满 → 实测 5~10 秒 → 播放器已超时
```

而且 16MB 切片在其他位置同样要等，seek 也会卡。

### 827 的改法：连续缓冲区

把「切片池」换成**每条长连接一个连续缓冲区**：

```
_BlockLoader
  ├ readOffset      已读到的绝对偏移
  ├ BytesBuilder    从 blockStart 起连续累积
  └ waitUntil(t)    等到 readOffset >= t（不是等到整片）

播放器要 [0, 4MB)
  → A.read(0, 4MB) → 一旦读到 4MB 立刻返回 → 起播 1.4~2.5 秒
```

要点：

- **等待粒度 = 字节偏移**，不是 16MB 边界；
- 分块给播放器的粒度仍是 4MB（首）/16MB（后续）——「不能把 256MB 整块丢给播放器」这条没变；
- 缓冲区上限 224MB（保留当前位置前 32MB），超出裁剪，避免内存失控；
- 客户端断开立即 `pauseFetching()` 暂停上游（避免「播放器已断仍在拉」被 CDN 判异常）。

### 三引擎 HTTP 语义验证（`tool/verify_engines.dart`）

本地无 macOS / 无安卓设备，改用脚本模拟三种引擎的真实请求序列，实跑结果：

| 引擎 | 请求 | 结果 |
|---|---|---|
| Erika / iOS | `bytes=0-`（读 4MB） | ✅ 206 · 4.0MB · 2486ms |
| Erika / iOS | seek `bytes=600000000-` | ✅ 206 · 2.0MB · 1309ms |
| MPV / libcurl | 首探 `bytes=0-1` | ✅ 206 · 2B · 405ms |
| MPV / libcurl | `bytes=0-`（读 4MB） | ✅ 206 · 4.0MB · 1382ms |
| MPV / libcurl | 并发 4×32KB Range | ✅ 全部 32768B · 573ms |
| MDK / TV | `bytes=0-1048575` | ✅ 206 · 1.0MB · 1265ms |
| MDK / TV | seek 有界 Range | ✅ 206 · 977KB · 1107ms |

## 十、828：真机「有网速播不了 / 一直转圈 / 闪退」的根因与修法

真机日志（`himi_logs_30.log`）铁证：

```
[FATAL] Zone error: HttpException: No content even though contentLength
        was specified to be greater than 0: 33554432   × 101 次
mpv[curl] transfer failed: Server returned nothing (no headers, no data)
mpv[mkv]  Expected element / Corrupt file detected / Invalid EBML length
转圈看门狗触发
…（12:34:03 出现 [Boot] 基础初始化 = app 冷启动 → 闪退）
```

三条根因，逐条对应「闪退」与「卡住」：

### Bug A（闪退）：固定 `Content-Length` + 流式吐不出对应字节

`_proxyStream` 给响应设了 `contentLength = respLength`（如 32MB），但 `streamRange`
常吐不出这么多字节（尤其 0 字节）。`close()` 时 Dart 抛 `HttpException: No content
even though contentLength was specified to be greater than 0`。这个异常在响应收尾
阶段抛出，handler 的 try/catch 抓不到 → 进 zone 成 **FATAL** → app 崩（101 次）。

**修法**：删掉 `contentLength`，改 **chunked** 传输；206 **永远**带 `Content-Range`
（total 未知用 `*`）。chunked 下提前收尾是干净关闭，播放器最多重试该 Range。

### Bug A 加固：`await subscription` 冒泡 `response.done` 的错误

`req.response.done` 在播放器 **seek 中断请求**时会带 error（连接重置/长度不符），
`whenComplete` 原样冒泡到 `await subscription`（无 try/catch）→ 同样 zone FATAL。
**修法**：`req.response.done.then((_) {}, onError: (_) {})` 吞掉。

### Bug B（卡住）：读到被 suspend 的块立即失败 + 跨块永久等待

- mkv 解封装会**探测文件尾部 Cues 索引** → `_blockFor` 为拉尾块 **suspend 了 A（block 0）**
  → 回头读 22~34MB（仍在 block 0）时 `waitUntil` 遇 `isSuspended` **`return false` 秒失败**
  → 0 字节 → 触发 Bug A；mkv 在坏流里 resync → corrupt。
- 给播放器的 `want` 没钳到块尾，跨块时 `waitUntil(块尾之后)` 永久等待 → 45s 超时。

**修法**：`waitUntil`/`readChunks` 遇 suspend 先 `resume()` 继续等；`readChunks` 有界重试
（复位重拉 + 指数退避）；`want` 钳到 `blockEnd+1-cursor` 绝不跨块。

### 配套优化（全上）

| 项 | 做法 |
|---|---|
| **免拷贝缓冲**（治卡顿） | `BytesBuilder`（每次 `toBytes()` 整搬 224MB）→ `_ChunkBuffer` 块链表，`slice` 零拷贝 `sublistView`，只切需要的区间 |
| **loader 复用**（少 403） | `_blockFor`/`_prepareNext` 用 `retarget()` 重定向复用 C/B，不 `dispose` 重建连接 |
| **背压内存上限**（要求 7） | 阅读点前缓存 > 192MB 暂停拉取，回落恢复 → 「前 32MB + 后 192MB = 224MB/块」真达标 |
| **suspend 真省双流** | `suspend()` 现在 `pause()` 底层订阅（挂起块不再后台拉满 256MB），连接不断开 |
| **403 智能降级** | 容忍一次瞬态 403（`>=2` 才判风控），避免误杀 |

### 回归测试（`test/player_core/multi_connection_stream_828_test.dart`）

- 源码守卫：不设 `contentLength = respLength`、206 必带 `Content-Range`、
  `response.done` 吞错、suspend 唤醒、有界重试、跨块钳制、retarget 复用、背压 192MB；
- 行为（假上游端到端）：mpv/Erika/MDK 请求序列 → **206 + Content-Range + 无
  Content-Length + 数据逐字节正确**；上游 500 → 干净 502 不挂不崩；
- 跨块（小 `blockBytes` 强制边界）：整读 10MB 跨两块逐字节正确、seek 到块起点续读正确。

## 十一、方案流程图（828 实现）

### 总览：播放器 ↔ 本地代理 ↔ 3 条长连接 ↔ 上游

```text
播放器 (mpv / Erika / MDK)
   │  HTTP Range: bytes=X-Y  或  bytes=X- (开放式)
   ▼
┌────────────────────────────────────────────────────────────┐
│ LocalMediaProxy._proxyStream   /stream?u=<上游>&t=<token>   │
└────────────────────────────────────────────────────────────┘
   ├─① 解析 Range ──► start / length
   ├─② probeTotalBytes() [单飞] ──bytes=0-0──► 上游 ──► total
   ├─③ respLength = length ?? min(32MB, total-start)   (开放式限 32MB)
   ├─④ 回 206 + Content-Range: bytes start-end/total    (chunked，不设 Content-Length)
   ├─⑤ unawaited(startAt(start)) ──► 启动 A + 预取 B + 保活 C
   └─⑥ streamRange(start, readLen) ──逐片──► resp.add(累计 512KB 才 flush)
          └─ 客户端断开(gone) ─► break ─► pauseFetching()
```

### 读取子流程 `streamRange`（数据一到就吐，零拷贝）

```text
streamRange(start, length):
   cursor = start ; first = true
   ┌──────── while cursor < end ────────┐
   │  block = _blockFor(cursor)          │  ◄─ A/B/C 命中或复用重定向
   │  want  = first ? 4MB : 16MB         │  ◄─ 软节奏上限（不是等待阈值）
   │          钳到 block.blockEnd+1-cursor│  ◄─ 绝不跨块等待(否则永久挂)
   │  内层 while cursor < segEnd:        │
   │    pieces = block.readAvailable(…)  │  ◄─ 只等 1 字节，数据一到就返回
   │      ├─ waitUntil(cursor+1)         │  ◄─ 遇 suspend→resume 继续等
   │      ├─ 返回已就绪零拷贝子片          │  ◄─ 不等整片凑满（起播/续播秒出）
   │      └─ 失败→复位重拉+指数退避(≤3次)  │  ◄─ 抗弱网
   │    yield each piece ───────────────┼──► 吐给代理
   │    _afterConsume(cursor)            │  ◄─ 裁剪 + 背压
   └─────────────────────────────────────┘
```

### 连接编排 `_blockFor`（固定 2+1，全热连接）

```text
_blockFor(offset):
   A 覆盖 offset? ──► 用 A
   B 覆盖 offset? ──► B 升 A，原 A 转 B 续预取
   C 覆盖 offset? ──► C 升 A
   都不覆盖 ──► C.retarget(新块)   ◄─ 复用连接，不 dispose 重建(少 403)
                └─► A/B 最远者 suspend()  ◄─ 暂停拉取但不断开

三条长连接（各发 1 次 256MB 长 Range，吃 CDN 爬速）：
   A ── bytes=blockStart-blockEnd  当前块连续读
   B ── bytes=nextStart-nextEnd    预取下一块（顺序播放零等待）
   C ── 保活 / seek 接管 / 断点续拉  空闲每 30s 发 1KB 小 Range
```

### 缓冲与内存（`_ChunkBuffer` 免拷贝 + 背压）

```text
_ChunkBuffer（免拷贝块链表，不变量 start+len == end）：
   [已消费]│[保留 32MB][ 前瞻 ≤ 192MB ]
   trimBefore : 裁掉阅读点前 32MB 之外
   背压       : 前瞻 > 192MB → pause 订阅；回落 → resume
   ──► 单块内存 ≤ 224MB (32+192)   〔用户要求 7〕
```

### 错误 / 降级分支

```text
上游 403 风控 ──► forbiddenCount≥2 才判降级(容忍 1 次瞬态) ──► 502 让播放器回退直连
上游 500/断流 ──► readChunks 有界重试(退避) ──仍失败──► streamRange 抛 ──► 干净 502
客户端 seek 中断 ──► gone ─► break ─► pauseFetching() ─► response.done 吞错(不 FATAL)
任何提前收尾 ──► chunked 干净关闭（绝不「No content…」FATAL）──► 播放器重试该 Range
```

> **一句话串起来**：播放器的 Range 进代理 → 单飞探测 total → **A/B/C 三条 256MB 长连接**
> 把上游大块拉进**免拷贝缓冲**（背压≤224MB）→ 按**已读偏移**切 4MB/16MB **零拷贝**吐回
> → **chunked 206** 给播放器；出错有界重试、断开即停、403 智能降级，全程**绝不设固定
> Content-Length**（治闪退）。

## 十二、829：起播/续播很慢——不等整片凑满，数据一到就吐

用户反馈「多线程起播和续播很慢」。根因是 828 的 `streamRange` **每片仍等整片凑满**：
`readChunks(cursor, cursor+want)` 里 `waitUntil(cursor+want)` 等 `readOffset` 达到
`cursor + want`（首片 4MB / 后续 16MB）才返回——**首字节要等 4MB 下载完**（CDN 爬速
0.55MB/s 时约 7 秒）。续播/seek 到未缓冲位置同理。这违背了「不等整片凑满」的初衷
（827 只把等待粒度从「16MB 切片池」改成「字节偏移」，但 `want` 阈值仍在等满）。

### 829 改法：真流式

| 项 | 做法 |
|---|---|
| **`readAvailable(start, cap)`** | 只等**最小进度**（≥1 字节）就返回已就绪区间 `[start, min(readOffset, start+cap))`，**不等 cap 凑满**；带出错有界重试 |
| **`streamRange` 内层循环** | 用 `readAvailable` 逐段吐，数据一到就 yield，首字节秒出 |
| **首片立即 flush** | 代理首片（容器头部）立即 flush 秒到播放器，之后 512KB 批量 |
| **探测并行** | `startAt`（启动下载）与 `probeTotalBytes`（取 total）并行，探测 RTT 移出关键路径 |

4MB/16MB 降级为**软节奏上限**（每步最多推进这么多），不再是等待阈值；「16MB 切片」
语义保留。回归测试 `multi_connection_stream_828_test.dart` 新增「首字节不等整片」：
用可控上游只喂 64KB（远 < 4MB），断言 `streamRange` **立刻吐出 64KB**（旧实现会等 4MB
→ 超时）。全量 6487+ 测试全绿。

## 十三、830：「还是慢」——续播按读点下载 + 起播免探测

829 流式修复后用户仍反馈「两种都慢」。两个残留根因：

### 续播/seek 到位置 X：块从 `blockStart` 下载的 O(X) 延迟

829 只治了「等整片」，但 `_BlockLoader.readOffset=0` → `start()` 从 `blockStart`
拉 `bytes=blockStart-blockEnd`。读点 X 在块中段时，要等 `blockStart→X` 全下完：

```
续播到 400MB（块 256~512MB）→ 从 256MB 开始下 → 等 256→400MB（144MB ≈ 48s）
```

**830 改法（O(X)→O(1)）**：按读点下载——`_BlockLoader` 加 `readFrom`，`readOffset`
= 读点，`start()` 从读点拉 `bytes=X-blockEnd`（续播/seek 立即出首字节）。回退读
（`< _buf.start` 的洞）由 `readAvailable` 检测后 `_refetchFrom` 从该点重拉兜底。
顺序播放（读点=块起点）不变。

### 起播（从 0）：头部等独立探测 RTT

`_proxyStream` 曾 `await probeTotalBytes()`（单独 `bytes=0-0`）才发头部。830 改为
`totalReady()`：**块响应的 Content-Range 本就带 total**，`onTotal` 回填后免单独探测；
兜底并发探测，谁先回填谁完成。并加**诊断打点**（`MultiConn` 日志：totalReady/首字节/
总写/总耗），真机定位是探测、块首字节还是 CDN 爬速慢。

> 起播从 0 的剩余 ~1-2s 主要是 CDN 连接+302 跳转+爬速到首帧（约 1MB），属固有；
> 打点日志可确认。续播/seek 的 O(X) 已根治（按读点下载）。

回归测试新增「续播/seek 按读点下载」：seek 到块中段，断言上游收到 `bytes=5242880-`
（读点）而非块起点 `bytes=4194304-`，且数据逐字节正确。

