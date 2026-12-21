import SwiftUI

struct StartPage: View {
    @ObservedObject var browser: Browser
    @ObservedObject var live: LiveSession
    @Binding var panel: Panel?
    @Environment(\.colorScheme) private var scheme
    private var headerInk: Color { scheme == .dark ? .white : .ink }
    private var sky: Color {
        scheme == .dark ? Color(red: 11/255, green: 32/255, blue: 54/255)
            : Color(red: 244/255, green: 249/255, blue: 249/255)
    }
    private let links: [(String, String, String, Color)] = [
        ("YouTube", "https://m.youtube.com/live", "play.rectangle.fill", Color(red: 0.89, green: 0.14, blue: 0.20)),
        ("Twitch", "https://m.twitch.tv/", "gamecontroller.fill", Color(red: 0.48, green: 0.28, blue: 0.81)),
        ("哔哩哔哩", "https://live.bilibili.com/", "tv.fill", Color(red: 0.90, green: 0.32, blue: 0.55)),
        ("Niconico", "https://live.nicovideo.jp/", "antenna.radiowaves.left.and.right", .lagoon)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                HStack(spacing: 0) {
                    ForEach(links, id: \.0) { link in
                        Button { browser.open(link.1) } label: {
                            VStack(spacing: 9) {
                                Image(systemName: link.2).font(.system(size: 23, weight: .medium))
                                    .foregroundStyle(link.3)
                                    .frame(width: 53, height: 53)
                                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 17))
                                Text(link.0).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                            }.frame(maxWidth: .infinity)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 11).padding(.top, 30)
                options
                if let url = browser.url {
                    Button { browser.resume() } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "safari").font(.title2).foregroundStyle(Color.sea)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("继续浏览").font(.caption).foregroundStyle(.secondary)
                                Text(browser.title ?? url.host ?? "网页").lineLimit(1).font(.subheadline.weight(.medium))
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                        }.padding(16).tile()
                    }.buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 16)
                }
                if !browser.bookmarks.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("收藏").font(.headline)
                        VStack(spacing: 0) {
                            ForEach(browser.bookmarks) { item in
                                Button { browser.open(item.address) } label: {
                                    HStack {
                                        Image(systemName: "bookmark.fill").foregroundStyle(Color.sea)
                                        Text(item.title).font(.subheadline).lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                                    }.padding(16).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                 .contextMenu { Button("取消收藏", systemImage: "trash", role: .destructive) { browser.remove(item.id) } }
                                if item.id != browser.bookmarks.last?.id { Divider().padding(.leading, 44) }
                            }
                        }.tile()
                    }.padding(.horizontal, 20).padding(.top, 27)
                }
            }.padding(.bottom, 28).frame(maxWidth: 660).frame(maxWidth: .infinity)
        }
        .background {
            VStack(spacing: 0) {
                sky.frame(height: 110)
                Spacer(minLength: 0)
            }.ignoresSafeArea(edges: .top)
        }
    }

    private var header: some View {
        VStack(spacing: -28) {
            Image("Coast").resizable().scaledToFit()
                .overlay(alignment: .top) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform").font(.system(size: 15, weight: .bold))
                            Text("本机翻译").font(.caption.weight(.semibold))
                        }
                        Spacer()
                        Button { panel = .history } label: {
                            Image(systemName: "clock.arrow.circlepath").frame(width: 40, height: 42)
                        }.accessibilityLabel("字幕记录")
                        Button { panel = .settings } label: {
                            Image(systemName: "gearshape").frame(width: 34, height: 42)
                        }.accessibilityLabel("设置")
                    }
                    .foregroundStyle(headerInk).padding(.horizontal, 23).padding(.top, 2)
                }
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("听澜").font(.system(size: 41, weight: .heavy, design: .rounded)).tracking(3)
                        Text("直播翻译浏览器").font(.subheadline.weight(.medium)).tracking(1.3)
                    }.foregroundStyle(headerInk).padding(.leading, 26).padding(.bottom, 5)
                }
            Button { panel = .address } label: {
                HStack(spacing: 11) {
                    Image(systemName: "magnifyingglass").fontWeight(.medium).foregroundStyle(Color.sea)
                    Text("搜索或输入直播网址").foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white).frame(width: 34, height: 34).background(Color.lagoon, in: Circle())
                }.padding(.leading, 18).padding(.trailing, 11).frame(height: 56).tile(28)
                .shadow(color: .ink.opacity(0.11), radius: 12, y: 5)
            }.buttonStyle(.plain).padding(.horizontal, 20)
        }
    }

    private var options: some View {
        VStack(spacing: 13) {
            HStack {
                Text("直播翻译").font(.headline)
                Spacer()
                Button { panel = .sample } label: {
                    HStack(spacing: 4) { Text("本机试译"); Image(systemName: "chevron.right").font(.caption2) }
                        .font(.subheadline.weight(.medium))
                }
            }
            VStack(spacing: 0) {
                Menu {
                    ForEach(SourceLanguage.allCases) { value in
                        Button {
                            live.language = value
                        } label: {
                            if live.language == value { Label(value.title, systemImage: "checkmark") }
                            else { Text(value.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "character.bubble").foregroundStyle(Color.sea).frame(width: 21)
                        Text(live.language.title)
                        Image(systemName: "arrow.right").font(.subheadline).foregroundStyle(.secondary)
                        Text("简体中文")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary).font(.caption)
                    }.font(.body.weight(.medium)).padding(17).contentShape(Rectangle())
                }.foregroundStyle(.primary)
                Divider().padding(.leading, 50)
                Button { panel = .sources } label: {
                    HStack(spacing: 12) {
                        Image(systemName: live.mode.symbol).foregroundStyle(Color.sea).frame(width: 21)
                        Text("翻译来源").font(.body.weight(.medium))
                        Spacer()
                        Text(live.mode.title).font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }.padding(17).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.tile()
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "info.circle")
                Text("打开网页播放直播，再点底部的「实时翻译」。")
                Spacer(minLength: 0)
            }.font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 3)
        }.padding(.horizontal, 20).padding(.top, 32)
    }
}

private extension View {
    func tile(_ radius: CGFloat = 19) -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct AddressSheet: View {
    @ObservedObject var browser: Browser
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("输入网址或关键词", text: $text)
                            .keyboardType(.webSearch).autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focused).submitLabel(.go)
                            .onSubmit { open(text) }
                        if !text.isEmpty {
                            Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("清空")
                        }
                    }
                } footer: { Text("输入的关键词将通过必应搜索。直播链接可以直接粘贴。") }
                if !browser.bookmarks.isEmpty {
                    Section("收藏") {
                        ForEach(browser.bookmarks) { item in
                            Button { open(item.address) } label: {
                                Label(item.title, systemImage: "bookmark").lineLimit(1)
                            }
                            .swipeActions { Button("删除", role: .destructive) { browser.remove(item.id) } }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("打开网页").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("前往") { open(text) }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if !browser.home { text = browser.url?.absoluteString ?? "" }
                focused = true
            }
        }
    }

    private func open(_ input: String) {
        dismiss()
        browser.open(input)
    }
}
