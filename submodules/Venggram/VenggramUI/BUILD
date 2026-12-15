load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Venggram: the "Венграм" settings screens.
swift_library(
    name = "VenggramUI",
    module_name = "VenggramUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [
        "//submodules/Venggram/VenggramCore",
        "//submodules/Display",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramUIPreferences",
        "//submodules/ItemListUI",
        "//submodules/PresentationDataUtils",
        "//submodules/AccountContext",
        "//submodules/PromptUI",
    ],
    visibility = [
        "//visibility:public",
    ],
)
