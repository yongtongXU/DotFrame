import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    init(rgb: Int) { self.init(cgColor:.rgb(rgb)) }
    static let dfBase = Color(rgb:0x121417)
    static let dfPanel = Color(rgb:0x1D2025)
    static let dfKey = Color(rgb:0x2C3036)
    static let dfLine = Color.white.opacity(0.095)
    static let dfText = Color(rgb:0xEEF1F4)
    static let dfDim = Color(rgb:0xA3AAB5)
    static let dfAccent = Color(rgb:0x89EAC4)
}

struct DotLogo: View {
    var body: some View {
        Canvas { ctx, size in
            let rows = ["11110","10001","10101","10101","10001","11110"]
            let cell = min(size.width/5,size.height/6)
            for (r,row) in rows.enumerated() {
                for (c,v) in row.enumerated() where v == "1" {
                    let rect = CGRect(x:CGFloat(c)*cell,y:CGFloat(r)*cell,width:cell*0.76,height:cell*0.76)
                    ctx.fill(Path(ellipseIn:rect),with:.color(c==2 && (r==2 || r==3) ? .white:.dfAccent))
                }
            }
        }.frame(width:22,height:26)
    }
}

struct ToolButton: ButtonStyle {
    var primary = false
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size:13,weight:.medium))
            .foregroundStyle(primary ? Color.dfBase : .dfText)
            .padding(.horizontal,quiet ? 5:13)
            .frame(height:32)
            .background(primary ? Color.dfAccent : (quiet ? .clear:.dfKey),in:RoundedRectangle(cornerRadius:8))
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.64:1):0.42)
    }
}

struct Scrubber: View {
    @Binding var value: Double
    let limits: ClosedRange<Double>
    var transport = false
    var title: String
    @State private var hover = false
    @State private var dragging = false
    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width-12,1)
            let span = limits.upperBound - limits.lowerBound
            let fraction = span > 0 ? min(1,max(0,(value-limits.lowerBound)/span)) : 0
            ZStack(alignment:.leading) {
                Capsule().fill(Color(rgb:0x40454D)).frame(height:4)
                Capsule().fill(Color.dfAccent).frame(width:width*fraction+6,height:4)
                Circle().fill(transport ? Color.dfAccent:Color.dfText)
                    .frame(width:12,height:12)
                    .shadow(color:.black.opacity(0.28),radius:2,y:1)
                    .scaleEffect(hover || dragging ? 1.2:1)
                    .offset(x:width*fraction)
            }.frame(height:proxy.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { e in
                dragging = true
                let pos = min(1,max(0,(e.location.x-6)/width))
                value = limits.lowerBound+pos*(limits.upperBound-limits.lowerBound)
            }.onEnded { _ in dragging = false })
            .onHover { hover = $0 }
        }
        .frame(height:22)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(String(format:"%.2f",value))
        .accessibilityAdjustableAction { direction in
            let delta = limits.upperBound > 4 ? 1.0:0.05
            value = min(limits.upperBound,max(limits.lowerBound,value+(direction == .increment ? delta:-delta)))
        }
    }
}

private struct TextInputSheet: View {
    @ObservedObject var model: Studio
    @State var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label(model.isText ? "编辑文本" : "输入文本", systemImage:"square.and.pencil")
                .font(.system(size:17,weight:.semibold)).foregroundStyle(Color.dfText)
            TextEditor(text:$text)
                .focused($focused)
                .font(.system(size:18))
                .scrollContentBackground(.hidden)
                .padding(12).frame(height:158)
                .background(Color.dfBase,in:RoundedRectangle(cornerRadius:10))
                .overlay(alignment:.topLeading) {
                    if text.isEmpty {
                        Text("输入文字，例如「你好，DotFrame」")
                            .font(.system(size:18)).foregroundStyle(Color.dfDim)
                            .padding(.horizontal,17).padding(.vertical,12)
                            .allowsHitTesting(false)
                    }
                }
                .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(focused ? Color.dfAccent : Color.dfLine) }
                .accessibilityLabel("要转换的文本")
                .onChange(of:text) { model.textError = nil }
            if let error = model.textError {
                Text(error).font(.callout).foregroundStyle(.orange)
            }
            HStack(spacing:12) {
                Text("回车换行，⌘↩ 生成").font(.callout).foregroundStyle(Color.dfDim)
                Spacer()
                Button("取消") { model.editingText = false }
                    .buttonStyle(ToolButton(quiet:true)).keyboardShortcut(.cancelAction)
                Button(model.loading ? "生成中…" : "生成字符画") { model.openText(text) }
                    .buttonStyle(ToolButton(primary:true))
                    .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return,modifiers:.command)
            }
        }
        .padding(24).frame(width:490)
        .background(Color.dfPanel)
        .disabled(model.loading)
        .interactiveDismissDisabled(model.loading)
        .onAppear { focused = true }
        .onDisappear { model.textError = nil }
    }
}

struct Workspace: View {
    @ObservedObject var model: Studio
    @State private var targeted = false
    @FocusState private var editing: Bool
    private var bar: some View {
        HStack(spacing:10) {
            DotLogo()
            Text("DotFrame").font(.system(size:19,weight:.bold,design:.rounded))
            Rectangle().fill(Color.dfLine).frame(width:1,height:20).padding(.horizontal,6)
            Menu {
                Button("招手猫 · 示例视频") { model.open(Studio.sample(true)) }
                Button("哔哩哔哩 2233 · 参考图") { model.open(Studio.sample(false)) }
                Divider()
                Button("选择其他文件…") { model.choose() }
            } label: {
                HStack(spacing:7) {
                    Image(systemName:model.isText ? "text.alignleft" : (model.isMovie ? "film":"photo"))
                    Text(model.title).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.bold))
                }.foregroundStyle(Color.dfDim).font(.system(size:13,weight:.medium))
            }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize(horizontal:false,vertical:true)
             .frame(maxWidth:230,alignment:.leading).help("切换示例或选择本地文件")
            Spacer(minLength:8)
            Button { model.choose() } label: { Label("打开",systemImage:"folder") }
                .buttonStyle(ToolButton()).help("打开图片或视频  ⌘O")
            Button { model.editingText = true } label: {
                Label(model.isText ? "编辑文本" : "输入文本",systemImage:"square.and.pencil")
            }
            .buttonStyle(ToolButton()).help("将文字转换成字符画  ⌘T")
            Button { model.copy() } label: { Label("复制文字",systemImage:"doc.on.doc") }
                .buttonStyle(ToolButton()).disabled(model.preview == nil).help("复制当前帧的字符画  ⇧⌘C")
            Button { model.copy(markdown:true) } label: { Label("复制MD",systemImage:"chevron.left.forwardslash.chevron.right") }
                .buttonStyle(ToolButton()).disabled(model.preview == nil).help("复制为 Markdown 代码块  ⌥⌘C")
            Menu {
                ForEach(ExportKind.allCases) { kind in
                    if !kind.needsMotion || model.isMovie {
                        Button { model.save(kind) } label: { Label(kind.name,systemImage:kind.icon) }
                    }
                }
            } label: {
                HStack(spacing:7) {
                    Image(systemName:"square.and.arrow.up")
                    Text("导出")
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.bold))
                }.font(.system(size:13,weight:.semibold))
                    .foregroundStyle(Color.dfBase)
                    .padding(.horizontal,14).frame(height:32)
                    .background(Color.dfAccent,in:RoundedRectangle(cornerRadius:8))
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
            .disabled(model.preview == nil || model.progress != nil)
        }
        .labelStyle(.titleAndIcon)
        .padding(.leading,84).padding(.trailing,22)
        .frame(height:62)
        .background(Color(rgb:0x191C20))
        .overlay(alignment:.bottom) { Divider() }
    }

    private func previewPane(result: Bool) -> some View {
        let art = model.preview?.art
        let image = result ? model.preview?.output : model.preview?.original
        let badge = result ? "\(art?.cols ?? 0) × \(art?.rows ?? 0) 字符" : (model.info?.size ?? "")
        return VStack(spacing:10) {
            HStack(spacing:8) {
                Image(systemName:result ? "circle.grid.3x3.fill" : (model.isText ? "text.alignleft" : "photo.on.rectangle"))
                    .font(.system(size:14,weight:.medium)).foregroundStyle(result ? Color.dfAccent:.dfDim)
                Text(result ? "字符预览" : (model.isText ? "原始文本" : "原始素材")).font(.system(size:14,weight:.semibold))
                Spacer()
                Text(badge).font(.system(size:12,weight:.regular,design:.monospaced)).foregroundStyle(Color.dfDim)
                if result {
                    Button { model.expanded.toggle() } label: {
                        Image(systemName:model.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")
                            .frame(width:22,height:22)
                    }.buttonStyle(.plain).foregroundStyle(Color.dfDim).help(model.expanded ? "显示对照":"放大预览")
                }
            }.frame(height:24)
            ZStack {
                (result ? Color(rgb:Artwork.paper):Color.black)
                if let image {
                    Image(decorative:image,scale:1).resizable().interpolation(.high).scaledToFit()
                } else if !model.loading {
                    Button("选择图片或视频") { model.choose() }.buttonStyle(ToolButton())
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .clipShape(RoundedRectangle(cornerRadius:13))
            .overlay { RoundedRectangle(cornerRadius:13).strokeBorder(Color.dfLine) }
            .contentShape(Rectangle())
            .onTapGesture(count:2) { model.expanded.toggle() }
            .contextMenu {
                if result {
                    Button("复制文字") { model.copy() }
                    Button("复制MD") { model.copy(markdown:true) }
                    Button("保存为 PNG…") { model.save(.png) }
                } else {
                    if model.isText { Button("编辑文本…") { model.editingText = true } }
                    Button("打开其他素材…") { model.choose() }
                }
            }
        }.frame(maxWidth:.infinity)
    }

    private func time(_ t: Double) -> String {
        let centis = Int((t*100).rounded())
        return String(format:"%02d:%02d.%02d",centis/6000,(centis/100)%60,centis%100)
    }
    private func jump(_ n: Int) -> some View {
        Button { model.seek(model.frame+n) } label: {
            Image(systemName:n<0 ? "backward.frame.fill":"forward.frame.fill")
                .font(.system(size:15)).frame(width:26,height:30)
        }.buttonStyle(.plain).help(n<0 ? "上一帧  ←":"下一帧  →")
         .keyboardShortcut(editing ? nil : KeyboardShortcut(n<0 ? .leftArrow : .rightArrow,modifiers:[]))
    }
    private var timeline: some View {
        HStack(spacing:14) {
            if model.isMovie, let info = model.info {
                jump(-1)
                Button { model.togglePlayback() } label: {
                    Image(systemName:model.playing ? "pause.fill":"play.fill")
                        .font(.system(size:15,weight:.bold)).frame(width:34,height:34)
                        .foregroundStyle(Color.dfBase).background(Color.dfAccent,in:Circle())
                }.buttonStyle(.plain).help("播放或暂停  空格")
                .keyboardShortcut(editing ? nil : KeyboardShortcut(.space,modifiers:[]))
                jump(1)
                Text(time(Double(model.frame)/Double(info.fps))).monospacedDigit()
                    .font(.system(size:12,weight:.medium,design:.monospaced)).frame(width:66)
                Scrubber(value:Binding(get:{Double(model.frame)},set:{model.seek(Int($0.rounded()))}),
                         limits:0...Double(max(1,model.lastFrame)),transport:true,title:"播放进度")
                Text(time(info.duration)).font(.system(size:12,design:.monospaced)).foregroundStyle(Color.dfDim)
                Picker("播放速度",selection:$model.speed) {
                    ForEach([0.5,1.0,1.5,2.0],id:\.self) { speed in
                        Text(String(format:"%g×",speed)).tag(speed)
                    }
                }.labelsHidden().frame(width:66)
                Button { model.loop.toggle() } label: {
                    Image(systemName:"repeat").font(.system(size:15,weight:.medium))
                        .foregroundStyle(model.loop ? Color.dfAccent : .dfDim).frame(width:26,height:28)
                }.buttonStyle(.plain).help(model.loop ? "关闭循环":"开启循环")
            } else {
                Image(systemName:model.isText ? "text.alignleft" : "photo").foregroundStyle(Color.dfDim)
                Text(model.isText ? "文本素材" : "静态图片").foregroundStyle(Color.dfDim)
                Spacer()
                Text("双击画面可切换预览大小").foregroundStyle(Color.dfDim)
            }
        }.frame(height:58)
    }

    private func choice(_ s: String, symbol: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:6) {
                if symbol=="textformat" { Text("Aa").font(.system(size:12,weight:.medium,design:.serif)) }
                else if let symbol { Image(systemName:symbol).font(.system(size:12,weight:.medium)) }
                Text(s).font(.system(size:13,weight:.medium)).fixedSize()
            }.frame(height:29).padding(.horizontal,11)
                .foregroundStyle(selected ? Color.dfAccent:Color.dfDim)
                .background(selected ? Color.dfAccent.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:7))
                .overlay { RoundedRectangle(cornerRadius:7).strokeBorder(selected ? Color.dfAccent.opacity(0.25):.clear) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func numeric(_ label: String, _ display: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(spacing:8) {
            HStack {
                Text(label).font(.system(size:13,weight:.medium))
                Spacer()
                Text(display).font(.system(size:12,weight:.medium,design:.monospaced)).foregroundStyle(Color.dfAccent)
            }
            Scrubber(value:value,limits:range,title:label)
        }.frame(maxWidth:.infinity)
    }
    private func dimension(_ label: String, _ range: ClosedRange<Int>, _ value: Binding<Int>) -> some View {
        VStack(spacing:8) {
            HStack(spacing:4) {
                Text(label).font(.system(size:13,weight:.medium))
                Spacer(minLength:0)
                Text("\(value.wrappedValue)").font(.system(size:12,design:.monospaced))
                    .foregroundStyle(Color.dfAccent)
                Stepper(label,value:value,in:range)
                    .labelsHidden().controlSize(.mini).fixedSize()
            }
            Scrubber(value:Binding(get:{ Double(value.wrappedValue) },
                                   set:{ value.wrappedValue = Int($0.rounded()) }),
                     limits:Double(range.lowerBound)...Double(range.upperBound),title:label)
                .disabled(range.lowerBound == range.upperBound)
        }.frame(minWidth:104,maxWidth:.infinity)
    }
    @ViewBuilder private var gridControls: some View {
        let grid = model.settings.grid
        dimension("字符列数",grid.columnRange,Binding(get:{ model.settings.grid.columns },
                                                set:{ model.settings.grid.setColumns($0) }))
        Button { model.settings.grid.toggleLink() } label: {
            VStack(spacing:4) {
                Image(systemName:grid.linked ? "lock.fill":"lock.open")
                    .font(.system(size:13,weight:.medium))
                Text(grid.linked ? "联动" : "独立").font(.system(size:11))
            }
            .foregroundStyle(grid.linked ? Color.dfAccent : Color.dfDim)
            .frame(width:38,height:46)
            .background(grid.linked ? Color.dfAccent.opacity(0.12) : Color.dfKey,in:RoundedRectangle(cornerRadius:8))
        }
        .buttonStyle(.plain)
        .help(grid.linked ? "按素材比例联动，点击可独立设置行列" : "点击按当前列数恢复素材比例")
        .accessibilityLabel(grid.linked ? "解除行列联动" : "恢复行列联动")
        dimension("字符行数",grid.rowRange,Binding(get:{ model.settings.grid.rows },
                                             set:{ model.settings.grid.setRows($0) }))
    }
    private var controls: some View {
        VStack(spacing:17) {
            HStack(spacing:14) {
                Text("字符样式").font(.system(size:13,weight:.semibold))
                HStack(spacing:3) {
                    ForEach(GlyphStyle.allCases) { style in
                        let icons: [GlyphStyle:String] = [.braille:"circle.grid.3x3",.ascii:"textformat",
                                                          .blocks:"square.grid.2x2.fill",.custom:"pencil"]
                        choice(style.rawValue,symbol:icons[style],selected:model.settings.style==style) {
                            model.setStyle(style)
                        }
                    }
                }
                if model.settings.style == .custom {
                    TextField("由疏到密",text:$model.settings.ramp)
                        .font(.system(size:14,design:.monospaced))
                        .frame(minWidth:68,maxWidth:136).focused($editing)
                        .help("从浅到深排列，可将空格作为第一个字符")
                }
                Spacer(minLength:0)
                HStack(spacing:10) {
                    ForEach(Ink.allCases) { ink in
                        Button { model.settings.ink = ink } label: {
                            Circle().fill(Color(rgb:ink.rawValue)).frame(width:15,height:15)
                                .padding(3).overlay(Circle().stroke(model.settings.ink==ink ? Color(rgb:ink.rawValue):.clear,lineWidth:1.4))
                        }.buttonStyle(.plain).help(ink.label).accessibilityLabel(ink.label)
                    }
                }
                Rectangle().fill(Color.dfLine).frame(width:1,height:18)
                Button { model.reset() } label: {
                    Label("重置",systemImage:"arrow.counterclockwise").font(.system(size:13))
                }.buttonStyle(.plain).foregroundStyle(Color.dfDim)
            }
            Rectangle().fill(Color.dfLine).frame(height:1)
            HStack(alignment:.center,spacing:18) {
                VStack(alignment:.leading,spacing:7) {
                    Text("处理方式").font(.system(size:13,weight:.medium))
                    HStack(spacing:2) {
                        ForEach(Treatment.allCases) { mode in
                            choice(mode.rawValue,selected:model.settings.mode==mode) { model.settings.mode=mode }
                        }
                    }.padding(2).background(Color.dfBase,in:RoundedRectangle(cornerRadius:9))
                }
                gridControls
                numeric("亮度阈值","\(model.settings.threshold)",Binding(get:{Double(model.settings.threshold)},
                    set:{model.settings.threshold=Int($0.rounded())}),1...255)
                numeric("对比度",String(format:"%.2f×",model.settings.contrast),$model.settings.contrast,0.25...3)
                VStack(spacing:10) {
                    Text("反相").font(.system(size:13,weight:.medium))
                    Toggle("反相",isOn:$model.settings.inverse).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.frame(width:50)
            }
        }
        .padding(.horizontal,22).padding(.vertical,18)
        .background(Color.dfPanel,in:RoundedRectangle(cornerRadius:14))
        .overlay { RoundedRectangle(cornerRadius:14).strokeBorder(Color.dfLine) }
    }

    private var footer: some View {
        HStack(spacing:8) {
            if let progress = model.progress {
                ProgressView(value:progress).frame(width:170)
                Text("正在导出  \(Int(progress*100))%")
                Button("取消") { model.cancelExport() }
            } else if !model.toast.isEmpty {
                Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.dfAccent)
                Text(model.toast).lineLimit(1)
            } else {
                Image(systemName:"square.and.arrow.down").font(.system(size:12))
                Text("将图片或视频拖到窗口中打开")
            }
            Spacer()
            if let last = model.lastExport {
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([last]) }
                    .buttonStyle(.plain).foregroundStyle(Color.dfAccent)
            } else if model.isMovie {
                Text("\(model.info?.fps ?? 12) fps").monospacedDigit()
                Text("·")
                Text("第 \(model.frameNumber) 帧").monospacedDigit()
            } else if let art = model.preview?.art {
                Text("\(art.cols*art.rows) 个字符").monospacedDigit()
            }
        }.font(.system(size:12)).foregroundStyle(Color.dfDim).frame(height:38)
    }
    var body: some View {
        VStack(spacing:0) {
            bar
            VStack(spacing:0) {
                HStack(spacing:16) {
                    if !model.expanded { previewPane(result:false) }
                    previewPane(result:true)
                }.padding(.top,14)
                timeline
                controls
                footer
            }.padding(.horizontal,22)
        }
        .background(Color.dfBase)
        .foregroundStyle(Color.dfText)
        .tint(Color.dfAccent)
        .preferredColorScheme(.dark)
        .frame(minWidth:900,minHeight:604)
        .ignoresSafeArea(.container,edges:.top)
        .overlay {
            if targeted || model.loading {
                ZStack {
                    Color.dfBase.opacity(0.83)
                    if model.loading { ProgressView("正在读取素材…") }
                    else {
                        RoundedRectangle(cornerRadius:20).strokeBorder(Color.dfAccent,style:StrokeStyle(lineWidth:2,dash:[8]))
                            .padding(16)
                        Label("松开以转换", systemImage:"arrow.down.doc").font(.title2.bold()).foregroundStyle(Color.dfAccent)
                    }
                }.allowsHitTesting(false)
            }
        }
        .dropDestination(for:URL.self) { urls,_ in
            guard let file = urls.first(where: { $0.isFileURL }) else { return false }
            model.open(file)
            return true
        } isTargeted: { targeted=$0 }
        .task(id:"\(model.title) \(model.playing) \(model.speed) \(model.editingText)") { await model.playLoop() }
        .sheet(isPresented:$model.editingText) {
            TextInputSheet(model:model, text:model.info?.text ?? "")
        }
        .alert("DotFrame",isPresented:Binding(get:{model.failure != nil},set:{if !$0 { model.failure=nil }})) {
            Button("好") { model.failure=nil }
        } message: { Text(model.failure ?? "") }
    }
}
