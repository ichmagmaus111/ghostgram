load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "ImageCompression",
    module_name = "ImageCompression",
    srcs = glob([
        "Sources/**/*.swift",
    ]) + [
        # GHOST: outgoing photo size / quality / pixels (GGOutgoingImageHooks)
        "//Princegram/GGHooks:ImageCompressionHookSources",
    ],
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/MozjpegBinding:MozjpegBinding",
        # GHOST: hook points
        "//Princegram/GGCore:GGCore",
    ],
    visibility = [
        "//visibility:public",
    ],
)
