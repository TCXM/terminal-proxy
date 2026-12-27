# Changelog

## 1.1.0

- Start and stop the proxy from the main panel. The menu icon dims when off.
- Quit now stops the listener. Relaunch restores the last switch setting. A helper also attempts cleanup if the menu crashes.
- Use the optional `~/.config/terminal-proxy/enabled` marker in shell profiles so new terminals follow the switch. Replace unconditional exports and reopen existing terminals after switching.
- Follow macOS language preferences for English, Simplified Chinese and Traditional Chinese.
- Use a compact native menu panel and remove periodic background status polling while closed.

## 1.0.0

- Show the detected PAC URL or manual proxy endpoints alongside the local address.
- Add About, daily update checks and optional automatic installation through Sparkle.

- Route proxy-aware terminal traffic through macOS proxy settings and PAC.
- Keep the loopback listener available independently of the SwiftUI menu.
- Include local routing tests, layered artwork and a disk image build.
