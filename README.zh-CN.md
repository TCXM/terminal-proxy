<div align="center">
  <img src="docs/assets/proxybridge.png" width="156" alt="终端代理">
  <h1>终端代理</h1>
  <p><strong>让终端自动跟随 macOS 系统代理。</strong></p>
  <p><a href="README.md">English</a> · 简体中文 · <a href="LICENSE">MIT</a></p>
</div>

macOS 菜单栏与用户级终端代理。默认地址为 `http://127.0.0.1:3128`。
不写入系统网络配置，不安装证书，不解密 TLS。收起面板时代理继续工作；退出应用时停止代理，保留上次手动选择的开关状态。

## 安装与使用

界面根据 macOS 语言偏好自动选择英语、简体中文或繁体中文。可在“系统设置 → 通用 → 语言与地区”中为应用单独指定语言，更改后重新打开应用即可生效。

[下载最新版本](https://github.com/TCXM/terminal-proxy/releases/latest)（Apple Silicon，macOS 13 及以上）。打开 DMG，把终端代理拖入“应用程序”。发行包使用临时签名，未经 Apple 公证。首次从源码构建会下载并校验 Sparkle。

齿轮菜单可打开“关于”和“检查更新”。应用运行时，Sparkle 默认每天向 GitHub 检查一次版本，使用内置的 Ed25519 公钥验证更新包。在“关于”中可关闭检查或开启自动下载安装。

在装有 Xcode Command Line Tools 的 Mac 上运行 `make build`，将 `build/Terminal Proxy.app` 拖入“应用程序”后再打开。如系统提示，请在“系统设置 → 通用 → 登录项与扩展”中允许后台项目。默认构建使用临时签名，未经 Apple 公证。

当前源码版可在代理开启时试用以下配置，确认后只把条件判断部分放入 `~/.zshrc`。应用不会修改 shell 配置。最初发布的 v1.0.0 尚不支持标记文件，需要手动执行两行 `export`。

```sh
if [[ -f ~/.config/terminal-proxy/enabled ]]; then
  export http_proxy=http://127.0.0.1:3128
  export https_proxy="$http_proxy"
elif [[ $http_proxy == http://127.0.0.1:3128 ]]; then
  unset http_proxy https_proxy
fi
curl -I https://example.org
```

- 菜单栏面板显示系统代理模式和本地地址。点击地址即可复制。
- 右上角齿轮菜单提供系统网络设置和登录项管理。使用 PAC 时可选择“重新加载 PAC”清除缓存，下一次请求重新加载。动态网络变化由 SCDynamicStore 通知。
- 在当前终端执行 `unset http_proxy https_proxy` 即可取消上述设置。原先已配置其他代理时请恢复原值。只有读取这些变量的程序受影响。
- 主开关关闭后，监听端口释放，菜单栏图标变暗。再次打开运行中的应用会展开面板。“登录时启动”只决定是否启动应用。切换后请打开新终端，已运行的程序会保留原环境变量。菜单进程异常退出时，辅助进程通过管道检测断开并尝试注销后台服务。

## 实现和边界

`App.swift` 是 SwiftUI + AppKit 菜单栏。后台由 `SMAppService` 注册，`launchd` 保管监听套接字和 Mach 服务。`Agent.swift` 通过 `launch_activate_socket` 获取文件描述符，`Socket.c` 处理非阻塞 TCP 和背压。`Shared.swift` 定义同用户 XPC 的统计与刷新接口，无浏览历史。空闲时不主动退出，服务退出后由新的连接或状态查询拉起。

`Routing.swift` 逐请求询问 CFNetwork，支持直连、系统 HTTP/HTTPS 代理（常规 HTTP CONNECT）、无需认证的 SOCKS5 和 PAC。远程脚本在内存缓存五分钟，按请求刷新。下载失败可使用同一网络的旧缓存；无可用脚本时返回 502。按 PAC 顺序尝试路由，已建立的连接不迁移，已转发的请求不重放。

HTTPS CONNECT 只提供主机与端口，无法匹配加密路径。支持单次普通 HTTP/1.x 请求和 Content-Length 上传，暂不处理明文分块上传、UDP、上游凭据认证或 TLS 封装的代理服务器。WPAD 依赖系统是否提供可用脚本，未单独实现发现协议。端口仅限本机，本机其他进程也能使用。统计按后台进程重启重置。

## 构建与检查

`ProxyBridge.icon` 是已选定的四层 Icon Composer 工程。`swift PrepareLayers.swift` 会覆盖四个 SVG 源文件。`icons.sh` 调用 Icon Composer 27.3 的 `ictool` 导出深色前景，`InstallArtwork.swift` 以原始轮廓去除重复底板后生成静态 ICNS。系统负责底板外观，前景不动态变化。安装支持 `.icon` 的 Xcode 后，`bash compile-icon.sh` 可用 `actool` 在独立目录试编译，不修改已安装应用。

构建默认使用 `Resources` 中的现成图标。重新生成图标需要 Icon Composer。不要在运行中覆盖已注册的程序。

```sh
make test
"/Applications/Terminal Proxy.app/Contents/MacOS/terminal-proxy" --status
```

`--status` 会唤醒服务。

## 注销

先移除 shell 中添加的代理设置，再退出菜单栏，运行 `"/Applications/Terminal Proxy.app/Contents/MacOS/terminal-proxy" --remove` 注销服务和登录项，最后删除应用。如果安装在个人应用程序目录，请将 `"/Applications` 改为 `"$HOME/Applications`。
