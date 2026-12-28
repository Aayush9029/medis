import ProjectDescription

let project = Project(
    name: "Medis",
    options: .options(defaultKnownRegions: ["en"], developmentRegion: "en"),
    packages: [.local(path: "MedisKit")],
    settings: .settings(
        base: [
            "SWIFT_VERSION": "6.0",
            "MARKETING_VERSION": "3.0.0",
            "CURRENT_PROJECT_VERSION": "1",
            "CODE_SIGN_STYLE": "Automatic",
            "DEVELOPMENT_TEAM": "6Q29HJZ4AG",
            "ARCHS": "arm64",
        ]
    ),
    targets: [
        .target(
            name: "Medis",
            destinations: .macOS,
            product: .app,
            bundleId: "art.aayush.medis",
            deploymentTargets: .macOS("26.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
                "LSApplicationCategoryType": "public.app-category.developer-tools",
                "NSHumanReadableCopyright": "Copyright © Zihua Li and Aayush Pokharel. MIT License.",
                "NSLocalNetworkUsageDescription": "Medis connects to Redis servers on your network.",
            ]),
            buildableFolders: ["Medis/Sources"],
            entitlements: .file(path: "Medis/Medis.entitlements"),
            dependencies: [.package(product: "MedisUI")],
            settings: .settings(
                base: [
                    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                    "ENABLE_HARDENED_RUNTIME": "YES",
                    "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
                ]
            )
        ),
        .target(
            name: "MedisUITests",
            destinations: .macOS,
            product: .uiTests,
            bundleId: "art.aayush.medis.uitests",
            deploymentTargets: .macOS("26.0"),
            buildableFolders: ["Medis/UITests"],
            dependencies: [.target(name: "Medis")]
        ),
    ],
    schemes: [
        .scheme(
            name: "Medis",
            buildAction: .buildAction(targets: ["Medis"]),
            testAction: .targets(["MedisUITests"], configuration: .release),
            runAction: .runAction(executable: "Medis"),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release, executable: "Medis")
        ),
    ]
)
