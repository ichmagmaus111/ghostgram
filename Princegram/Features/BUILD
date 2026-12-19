load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Aggregator of the feature modules: only `register()` calls. TelegramUI depends on it.
# Owner: W1-2; the twelve feature modules are listed once here so nobody edits it in waves 2–4.
swift_library(
    name = "GGFeatures",
    module_name = "GGFeatures",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//Princegram/GGSettingsUI:GGSettingsUI",
        "//Princegram/Features/Shared:GGFeaturesShared",
        "//Princegram/Features/GhostMode:GGGhostMode",
        "//Princegram/Features/AntiDelete:GGAntiDelete",
        "//Princegram/Features/Messages:GGMessages",
        "//Princegram/Features/Appearance:GGAppearance",
        "//Princegram/Features/Interface:GGInterface",
        "//Princegram/Features/Voice:GGVoice",
        "//Princegram/Features/CameraMasks:GGCameraMasks",
        "//Princegram/Features/CallsMedia:GGCallsMedia",
        "//Princegram/Features/Security:GGSecurity",
        "//Princegram/Features/NetworkSpoof:GGNetworkSpoof",
        "//Princegram/Features/Vless:GGVless",
        "//Princegram/Features/ProfileExport:GGProfileExport",
        # W5-SG: Swiftgram-parity features
        "//Princegram/Features/Extras:GGExtras",
        # W7-RD2: «Дата регистрации»
        "//Princegram/Features/RegDate:GGRegDate",
        # OWN1108-C: «Скачивание из TikTok»
        "//Princegram/Features/TikTok:GGTikTok",
    ],
    visibility = [
        "//visibility:public",
    ],
)
