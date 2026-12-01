import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';

// 699：带 User-Agent 的网络图片组件。
//
// 【为什么】媒体中转/CDN 网关按 UA 关键词白名单拦截热链，ArkTS `Image`
// 组件**无法自定义请求头**（默认 UA 会被回 520 → 封面全不显示）→ 改
// http 下载（带 UA）→ ImageSource → PixelMap 渲染。
// 与主工程 kEmbyUserAgent 同值（test/services/emby_user_agent_test 固化）。
const UA_IMAGE_USER_AGENT = 'HIMI/1.0 (mpv)';

// 进程内 PixelMap 缓存（面板按 epoch 重建，不缓存会反复下载/闪烁）。
const uaPixelMapCache: Map<string, PixelMap> = new Map();

@Component
export struct UaImage {
  /** 图片 URL（空 = 空白占位）。
   *  @Watch：Logo 等稳定实例的 url 晚到/变化时重新加载。 */
  @Prop @Watch('onUrlChanged') url: string = '';
  /** 解码目标尺寸（防整图解码；不填 = 原尺寸）。
   *  普通变量：构造期确定，不参与重建。 */
  desiredWidth: number = 0;
  desiredHeight: number = 0;
  /** 图片填充方式（默认 Cover；Logo 用 Contain）。 */
  fit: ImageFit = ImageFit.Cover;
  /** 圆角（容器 + 图片同裁）。 */
  radius: number = 0;
  /** 图片对齐（默认居中；logo 场景用 TopStart 对齐安卓 FIT_START）。
   *  仅 fill=false 时生效（ArkTS Image 无 alignment 属性，对齐走 Stack）。
   *  【命名】不得叫 `align`——撞 CustomComponent 基类保留属性（编译错
   *  not assignable to the same property in base type 'CustomComponent'）。 */
  imageAlign: Alignment = Alignment.Center;
  /** true: 撑满容器（封面，objectFit 决定映射）；
   *  false: 内容等比自适应 + align 对齐（logo，对齐安卓 FIT_START 语义）。 */
  fill: boolean = true;

  @State pixelMap: PixelMap | undefined = undefined;
  private loadedUrl: string = '';

  aboutToAppear(): void {
    this.load();
  }

  onUrlChanged(): void {
    this.load();
  }

  private load(): void {
    const url = this.url;
    this.loadedUrl = url;
    if (url.length === 0) {
      this.pixelMap = undefined;
      return;
    }
    const cached = uaPixelMapCache.get(url);
    if (cached !== undefined) {
      this.pixelMap = cached;
      return;
    }
    // 异步下载；返回时 URL 已变则丢弃（防切集串图）。
    this.fetchPixelMap(url).then((pm: PixelMap | undefined): void => {
      if (pm !== undefined && this.loadedUrl === url) {
        this.pixelMap = pm;
      }
    });
  }

  private async fetchPixelMap(url: string): Promise<PixelMap | undefined> {
    try {
      const client = http.createHttp();
      const resp = await client.request(url, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': UA_IMAGE_USER_AGENT },
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 15000,
      });
      client.destroy();
      if (resp.responseCode !== 200) {
        return undefined;
      }
      const src = image.createImageSource(resp.result as ArrayBuffer);
      if (src === null || src === undefined) {
        return undefined;
      }
      let pm: PixelMap;
      if (this.desiredWidth > 0 && this.desiredHeight > 0) {
        // 699：desiredSize 传固定框会被部分解码器**强制拉伸**变形
        // （真机 logo 案例：非 16:9 图被拉成框比例 + 满框显大）——
        // 先取原尺寸换算「等比最大内接框」再解码。
        let dw = this.desiredWidth;
        let dh = this.desiredHeight;
        try {
          const info = await src.getImageInfo();
          // ImageInfo = { size: Size, density, stride }（SDK d.ts 实证）。
          const iw = info.size.width > 0 ? info.size.width : dw;
          const ih = info.size.height > 0 ? info.size.height : dh;
          const k = Math.min(dw / iw, dh / ih);
          dw = Math.max(1, Math.round(iw * k));
          dh = Math.max(1, Math.round(ih * k));
        } catch (_) {
          // getImageInfo 不可用 → 沿用框值（旧行为兜底）
        }
        pm = await src.createPixelMap({
          desiredSize: {
            width: dw,
            height: dh,
          },
        });
      } else {
        pm = await src.createPixelMap();
      }
      src.release();
      uaPixelMapCache.set(url, pm);
      return pm;
    } catch (_) {
      return undefined;
    }
  }

  build() {
    Stack({ alignContent: this.imageAlign }) {
      if (this.pixelMap !== undefined) {
        if (this.fill) {
          Image(this.pixelMap)
            .width('100%')
            .height('100%')
            .objectFit(this.fit)
            .borderRadius(this.radius);
        } else {
          // 内容等比自适应（constraintSize 限框）+ Stack 对齐——
          // 安卓 FIT_START（等比 + 左上）的 ArkTS 等价实现。
          Image(this.pixelMap)
            .constraintSize({ maxWidth: '100%', maxHeight: '100%' })
            .objectFit(this.fit)
            .borderRadius(this.radius);
        }
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.radius)
    .clip(true);
  }
}
