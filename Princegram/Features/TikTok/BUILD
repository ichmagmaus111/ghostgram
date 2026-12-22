load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Feature module GGTikTok: a TikTok post downloaded by its link, without the watermark (OWN1108-C).
# May depend on everything below TelegramUI; never on TelegramUI or another GG<Feature> module
# (FOUNDATION_SPEC §1.1). GGExtrasHooks is a points library (the link menu), not the GGExtras module.
swift_library(
    name = "GGTikTok",
    module_name = "GGTikTok",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//Princegram/GGCore:GGCore",
        "//Princegram/GGHooks:GGHooks",
        "//Princegram/GGSettingsUI:GGSettingsUI",
        # «Скачать без водяного знака» in a link's long-press menu (GGExtrasUIHooks.linkActions).
        "//Princegram/Features/Extras:GGExtrasHooks",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/Display:Display",
        "//submodules/Postbox:Postbox",
        "//submodules/TelegramCore:TelegramCore",
        "//submodules/AccountContext:AccountContext",
        "//submodules/TelegramPresentationData:TelegramPresentationData",
        # The strip goes under the chat's header panels (pinned message), found by their view type.
        "//submodules/TelegramUI/Components/HeaderPanelContainerComponent:HeaderPanelContainerComponent",
        # The status panel in Telegram's look: a glass capsule and Telegram's round download status (2026-11-09).
        "//submodules/ComponentFlow:ComponentFlow",
        "//submodules/TelegramUI/Components/GlassBackgroundComponent:GlassBackgroundComponent",
        "//submodules/RadialStatusNode:RadialStatusNode",
    ],
    visibility = [
        "//visibility:public",
    ],
)
