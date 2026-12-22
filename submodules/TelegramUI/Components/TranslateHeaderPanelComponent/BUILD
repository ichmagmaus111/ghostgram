load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "TranslateHeaderPanelComponent",
    module_name = "TranslateHeaderPanelComponent",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        # GHOST: Princegram (W2-3)
        "//Princegram/Features/Shared:GGFeaturesShared",
        "//submodules/Display",
        "//submodules/AsyncDisplayKit",
        "//submodules/TelegramPresentationData",
        "//submodules/AccountContext",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TelegramCore",
        "//submodules/LocalizedPeerData",
        "//submodules/TelegramStringFormatting",
        "//submodules/TextFormat",
        "//submodules/Markdown",
        "//submodules/MoreButtonNode",
        "//submodules/ContextUI",
        "//submodules/TranslateUI",
        "//submodules/TelegramUIPreferences",
        "//submodules/TelegramNotices",
        "//submodules/PremiumUI",
        "//submodules/TelegramUI/Components/TranslationLanguagesContextMenuContent",
    ],
    visibility = [
        "//visibility:public",
    ],
)
