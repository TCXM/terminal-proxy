<div align="center">
  <img src="docs/assets/proxybridge.png" width="156" alt="Terminal Proxy">
  <h1>Terminal Proxy</h1>
  <p><strong>Let your terminal follow macOS proxy settings.</strong></p>
  <p>One loopback address for curl, Git over HTTPS, and other proxy-aware clients.</p>
  <p>
    <a href="https://github.com/TCXM/terminal-proxy/actions/workflows/release.yml"><img src="https://github.com/TCXM/terminal-proxy/actions/workflows/release.yml/badge.svg" alt="Build"></a>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?style=flat-square" alt="macOS 13+">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg?style=flat-square" alt="MIT"></a>
  </p>
  <p>English · <a href="README.zh-CN.md">简体中文</a> · <a href="#quick-start">Quick start</a> · <a href="#how-it-works">How it works</a> · <a href="#uninstall">Uninstall</a></p>
</div>

If your browser uses a PAC file, copying a single upstream address into your shell loses the per-site routing rules. Terminal Proxy reads the active macOS proxy settings for each new request. Your shell can keep the same local address when you switch networks.

## Quick start

[Download the latest release](https://github.com/TCXM/terminal-proxy/releases/latest) for Apple Silicon (macOS 13+). Open the DMG and drag Terminal Proxy into Applications. Releases are ad-hoc signed and not notarized by Apple. If you prefer to build from source, follow step 1 below.

The gear menu includes **About** and **Check for Updates**. Sparkle checks GitHub daily while the menu app runs and verifies downloads with the embedded Ed25519 public key. Automatic installation is opt-in. To disable network checks, turn off the first checkbox in About. The first source build downloads a pinned Sparkle framework from GitHub.

1. Install Xcode Command Line Tools, clone this repository, and run `make build`.
2. Move `build/Terminal Proxy.app` into Applications **before** launching it. Allow the background item in System Settings → General → Login Items & Extensions if prompted. Local builds are ad-hoc signed and have no Apple notarization. The interface follows your macOS language preferences (English, Simplified Chinese or Traditional Chinese). Reopen the app after changing its language.
3. Try the following in one terminal with the service on. For the current source build, put only the conditional block in `~/.zshrc`. The original v1.0.0 release predates the marker file and requires manual exports.

```sh
if [[ -f ~/.config/terminal-proxy/enabled ]]; then
  export http_proxy=http://127.0.0.1:3128
  export https_proxy="$http_proxy"
elif [[ $http_proxy == http://127.0.0.1:3128 ]]; then
  unset http_proxy https_proxy
fi
curl -I https://example.org
```

Both variables point to an HTTP listener. HTTPS uses CONNECT; Terminal Proxy does not decrypt TLS. Use `unset http_proxy https_proxy` to stop using the bridge in that shell, or restore your previous values.

## How it works

`CLI → 127.0.0.1:3128 → CFNetwork routing decision → direct or upstream`

- The main switch stops the listener and dims the menu icon, or starts the service again. Reopening the app reveals the panel. Quit stops the service and preserves the switch preference. Launch at Login controls only the app. Open a new shell after changing the switch; existing processes retain their environment.
- A per-user agent registered through `SMAppService` receives its listening socket from `launchd`. Same-user XPC carries status and refresh requests. A helper watches the menu process via a pipe and attempts to unregister the service if the menu crashes.
- CFNetwork resolves manual proxies and bypass rules. PAC results are tried in order during connection setup, including `DIRECT` when specified. Remote scripts are cached in memory for five minutes and invalidated on network changes. A failed refresh can reuse the previous script for that network.
- No shell profile edits, system proxy changes, root helper, TUN interface, or certificates are required by the app. Other local processes can use the unauthenticated loopback listener. Only use trusted proxy settings and PAC files.

## Scope

Supports HTTP/1.x, HTTPS tunnels, ordinary HTTP proxies and unauthenticated SOCKS5 upstreams. HTTPS routing sees the destination host and port, not the encrypted URL path. Existing connections stay on their original route. Clients that ignore proxy variables, UDP, chunked plain HTTP uploads, authenticated upstreams, and TLS to the proxy itself are outside the current scope. WPAD depends on what macOS exposes.

## Development

For maintainers: increment both bundle versions, push the commit and matching `vX.Y.Z` tag, then run `bash release.sh /path/to/notes.md` on the signing Mac. Keep the `TCXM.terminal-proxy` Sparkle signing key in Keychain and back it up securely. CI builds test artifacts only. Publish the DMG and matching `appcast.xml`. Keep the SHA-256 checksum for local verification.

| Command | Result |
| --- | --- |
| `make test` | Local routing tests with synthetic settings and a temporary PAC |
| `make build` | Signed app for the current architecture, using bundled artwork |
| `make dmg` | Disk image and SHA-256 checksum in `dist/` |
| `"/Applications/Terminal Proxy.app/Contents/MacOS/terminal-proxy" --status` | Agent status and connection counters |

The four-layer `ProxyBridge.icon` source is included. `bash icons.sh` regenerates the static icon in the build folder with Apple Icon Composer 27.3. Normal builds use the checked-in resources.

## Uninstall

Remove the proxy exports and restart the shell. Quit the menu, then unregister the agent and login item before moving the app to Trash:

```sh
"/Applications/Terminal Proxy.app/Contents/MacOS/terminal-proxy" --remove
```

Adjust the path if you installed in `~/Applications`. Leaving shell variables enabled after removing the agent will break those clients’ connections.
