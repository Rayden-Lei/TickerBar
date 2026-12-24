# TickerBar

![macOS](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![第三方依赖](https://img.shields.io/badge/第三方依赖-0-2ea44f)
![License](https://img.shields.io/badge/License-MIT-yellow)

住在 Mac 菜单栏里的行情工具，看 A 股、港股、美股和全球指数。抬眼看到价格，悬浮看分时，点开看全局，到价弹通知。Swift 原生写成，不用注册账号，数据只存在自己的电脑上。

*A native macOS menu bar app for China A-shares, Hong Kong and US stocks: live quotes, intraday and daily charts, position tracking and price alerts. The interface is in Chinese.*

![TickerBar](docs/images/banner.jpg)

**官网：<https://tickerbar.qsworker.top>**，页面里的面板可以直接点着玩。

## 功能

| | |
|---|---|
| **菜单栏** | 名字、迷你走势、涨跌幅和现价挤在一小格里，自动轮播，也能用快捷键切换 |
| **悬浮气泡** | 分时、均价线、成交量，和昨天、前几天同一时间比是放量还是缩量 |
| **A 股** | 三大指数、涨跌家数、涨停跌停、两市成交额；股票和场内基金都能加自选 |
| **全球** | 恒指、恒生科技、纳指、标普、道指走势，日经、德国、黄金、原油、汇率等报价；港美股自选 |
| **图表** | 分时和日 K，能拉长缩短、前后翻看；均线天数自己定，副图可切换成交量和 MACD |
| **持仓** | 每笔买卖记一条，自动算摊薄成本、今日盈亏、今天可卖股数；金额默认打码 |
| **提醒** | 涨到、跌到、收盘低于、当天涨跌幅、5 分钟急涨急跌，走系统通知 |
| **不打扰** | 灰色隐蔽样式、一键隐藏、截屏拍不到面板，都能在设置里关 |

## 界面

菜单栏有两种样式，鼠标停上去弹出气泡：

![菜单栏和气泡](docs/images/menubar.png)

<table>
  <tr>
    <td><img src="docs/images/watchlist.png" alt="自选" /></td>
    <td><img src="docs/images/minute.png" alt="分时" /></td>
    <td><img src="docs/images/daily.png" alt="日 K" /></td>
  </tr>
  <tr>
    <td align="center">自选和大盘</td>
    <td align="center">分时</td>
    <td align="center">日 K</td>
  </tr>
  <tr>
    <td><img src="docs/images/global.png" alt="全球" /></td>
    <td><img src="docs/images/holdings.png" alt="持仓" /></td>
    <td><img src="docs/images/alerts.png" alt="提醒" /></td>
  </tr>
  <tr>
    <td align="center">全球指数和港美股</td>
    <td align="center">持仓和买卖记录</td>
    <td align="center">提醒</td>
  </tr>
</table>

图里的持仓和自选是示例，不构成任何推荐。

## 安装

需要 macOS 26 或更新。装好后没有 Dock 图标，在菜单栏里找。

### 直接下载

1. 到 [Releases](https://github.com/Rayden-Lei/TickerBar/releases/latest) 下载 `TickerBar-版本号.zip`，解压后把 `TickerBar.app` 拖进"应用程序"。
2. 第一次打开会被系统拦下，因为没有做苹果的付费签名和公证。去"系统设置 → 隐私与安全性"，拉到最下面点"仍要打开"。

不想点的话，也可以在终端里去掉下载标记再打开：

```sh
xattr -dr com.apple.quarantine /Applications/TickerBar.app
```

### 自己编译

需要 Swift 6。没装 Xcode 也行，有命令行工具就能编译（`xcode-select --install`）。自己编译的不会被系统拦。

```sh
git clone https://github.com/Rayden-Lei/TickerBar.git
cd TickerBar
sh scripts/build-app.sh --install    # 装到 ~/Applications 并打开
sh scripts/build-app.sh --zip        # 或者只打一个发布用的压缩包
```

## 怎么用

| 操作 | 作用 |
|---|---|
| 点菜单栏图标 | 打开面板；鼠标离开约 1 秒自动收起，可以钉住 |
| 右键菜单栏图标 | 隐藏、切换样式、设置、退出 |
| 按住 `⌘` 拖菜单栏图标 | 换位置 |
| `⌃⌥←` / `⌃⌥→` | 菜单栏换上一只、下一只 |
| `⌃⌥H` | 一键隐藏，再按一次恢复 |
| 右键自选里的股票 | 放进菜单栏、改代号、排序、删除 |
| 图上滚轮或双指捏合 | 拉长缩短；左右滑看前后，双击还原 |

三个快捷键都能在设置里改。**第一次用先去设置里填自己的佣金费率**，盈亏按它来算。

## 数据来源

行情来自腾讯财经和东方财富的公开网页接口，交易时段约 3 秒刷新一次。它们没有对外承诺，随时可能变或者失效；取数代码都在 [`MarketFeed.swift`](Sources/QuoteData/MarketFeed.swift)，换数据源只改这一处。

## 隐私

- 没有账号、没有统计、没有自己的服务器。
- 自选、买卖记录、提醒和设置只存在 `~/Library/Application Support/TickerBar/`，不会上传。
- 联网只为取行情：发给腾讯和东财的只有股票代码和搜索框里打的字，不含持仓和买卖。

## 已知限制

- 界面只有中文；A 股红涨绿跌，港美股也按这个颜色。
- 不支持北交所。港美股只看行情，不能记买卖。
- 只有程序开着、Mac 没睡眠时才会提醒，**不能代替券商的条件单**。
- 截图里看不到面板是正常的，在设置里关掉"截屏拍不到"即可。

## 开发

```
Sources/
├── QuoteCore/    纯逻辑：解析、盈亏、交易时段、提醒、MACD
├── QuoteData/    取行情、本地存取
├── QuoteUI/      菜单栏、气泡、面板、刷新节奏
├── TickerBar/    程序入口
└── DevTool/      开发用：真实接口自检、把每个页面渲染成图片
```

依赖只有一个方向：界面 → 数据 → 核心。

```sh
sh scripts/test.sh                                  # 单元测试
swift run DevTool live sz000001 sh510300            # 用真实接口跑一遍取数
swift run DevTool shots 数据目录 输出目录             # 把每个页面渲染成图片
TICKERBAR_DATA=/tmp/tb swift run TickerBar          # 换一个数据目录调试，不碰正式数据
```

## 免责声明

本项目仅供个人学习和自用，与腾讯、东方财富及任何券商无关。行情可能延迟或出错，不构成投资建议，据此操作的盈亏自负。

## 许可证

[MIT](LICENSE)
