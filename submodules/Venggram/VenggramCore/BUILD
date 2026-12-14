load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Venggram: settings storage shared by the app and TelegramCore. Foundation only, so any module can depend on it.
swift_library(
    name = "VenggramCore",
    module_name = "VenggramCore",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [],
    visibility = [
        "//visibility:public",
    ],
)
