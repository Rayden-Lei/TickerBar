import QuoteCore
import QuoteData
import SwiftUI

struct SearchPage: View {
    @Bindable var model: AppModel
    let actions: PanelActions

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "添加", back: { model.route = .list }) { EmptyView() }
            Field(title: "", text: $model.search.text, prompt: "代码、名称或拼音").padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
            // 输入停 0.25 秒再搜；继续输入会取消上一次
            .task(id: model.search.text) {
                let word = model.search.text.trimmingCharacters(in: .whitespaces)
                guard !word.isEmpty else { model.search.hits = []; model.search.message = ""; return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let result = await actions.search(word)
                guard !Task.isCancelled else { return }
                switch result {
                case .success(let hits):
                    // 顶上那几个指数搜索接口常常搜不出来，自己先对一遍名字；当前这一页的排前面
                    let fixed = (Symbol.indices + Symbol.worldIndices).filter { $0.fixedName!.contains(word) }.map { SearchHit(symbol: $0, name: $0.fixedName!) }
                    let rest = hits.filter { hit in !fixed.contains { $0.symbol == hit.symbol } }, isHere = { (hit: SearchHit) in (hit.symbol.market == .mainland) == (model.scope == .mainland) }
                    model.search.hits = Array((fixed + rest.filter(isHere) + rest.filter { !isHere($0) }).prefix(8))
                    model.search.message = model.search.hits.isEmpty ? "没找到" : ""
                case .failure: model.search.message = "搜不了，网络不通"
                }
            }
            if !model.search.message.isEmpty { Text(model.search.message).text(12, .regular, Theme.ink3).padding(.vertical, 12) }
            ForEach(model.search.hits) { hit in
                let isFixed = hit.symbol.isFixedIndex, added = !isFixed && model.item(hit.symbol) != nil
                // 顶上的指数本来就有，直接点进去看
                Button { isFixed ? open(hit.symbol) : model.add(hit); actions.refresh() } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(hit.name).text(13.5, .medium).lineLimit(1)
                            Text(hit.symbol.market == .mainland ? hit.symbol.code : "\(hit.symbol.code)　\(hit.symbol.market.name)").text(12, .regular, Theme.ink3)
                        }
                        Spacer()
                        Image(systemName: isFixed ? "chevron.right" : added ? "checkmark" : "plus").font(.system(size: 12)).foregroundStyle(added ? Theme.ink3 : Theme.ink2)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(HoverFill(radius: 10)).padding(.horizontal, 6).disabled(added)
            }
            Color.clear.frame(height: 10)
        }
    }

    private func open(_ symbol: Symbol) {
        model.scope = symbol.market == .mainland ? .mainland : .global
        model.indexShown = symbol
        model.route = .stock(symbol)
    }
}
