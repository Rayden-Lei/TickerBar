import SwiftUI

/// 等价于 `@State`。新版 SDK 把 `@State` 做成了宏，没装 Xcode 时缺编译插件，
/// 所以直接包一层 `State` 结构体。装了 Xcode 之后可以整体换回 `@State`。
@propertyWrapper
struct Local<Value>: DynamicProperty {
    private var box: State<Value>
    init(wrappedValue: Value) { box = State(initialValue: wrappedValue) }
    var wrappedValue: Value {
        get { box.wrappedValue }
        nonmutating set { box.wrappedValue = newValue }
    }
    var projectedValue: Binding<Value> { box.projectedValue }
}
