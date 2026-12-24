import AppKit
import QuoteData
import QuoteUI

let app = NSApplication.shared
// 调试时可以用环境变量换一个数据目录，不碰正式数据
let folder = ProcessInfo.processInfo.environment["TICKERBAR_DATA"].map { URL(filePath: $0) }
let delegate = AppDelegate(store: StateStore(folder: folder))
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
