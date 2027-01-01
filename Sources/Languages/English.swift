// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

extension Strings {
    static let english = Strings(
        processor: "Processor", graphics: "Graphics", memory: "Memory", fan: "Fan", disk: "Disk", network: "Network", battery: "Battery",
        fans: { "\($0) fans" },
        cores: { kind, n in
            switch kind {
            case .fastest: "\(n) super \(n == 1 ? "core" : "cores")"
            case .performance: "\(n) performance \(n == 1 ? "core" : "cores")"
            case .efficiency: "\(n) efficiency \(n == 1 ? "core" : "cores")"
            case .plain: "\(n) \(n == 1 ? "core" : "cores")"
            case .threads(let cores): "\(n) threads on \(cores) \(cores == 1 ? "core" : "cores")"
            case .other(let name): "\(n) \(name) \(n == 1 ? "core" : "cores")"
            }
        },
        average: { "avg \($0)%" },
        starting: "Taking the first readings", comfortable: "Running comfortably", moderate: "Moderately busy",
        cpuBusy: "CPU is working hard", gpuBusy: "GPU is working hard",
        memoryTight: "Memory is getting tight", memoryFull: "Memory is almost full. Try closing some apps",
        uptime: { "Up \($0)" },
        duration: { d, h, m in
            d > 0 ? "\(d) \(d == 1 ? "day" : "days") \(h) hr" : h > 0 ? "\(h) hr \(m) min" : "\(m) min"
        },
        unavailable: "Unavailable", temperatureUnavailable: "Temp unavailable",
        fanStopped: "Fan is stopped.\nNormal if cool", fanStoppedShort: "Stopped, normal", stopped: "Stopped", fanMaxUnknown: "Max speed unknown",
        rpm: "rpm", fanMax: { "Max \($0) rpm" },
        lastMinute: "Last 60 seconds",
        gpuKey: "1 tile = 1% of the whole GPU", gpuCount: { "\($0) GPUs   1 tile = 1%" }, busiestGPU: "Busiest",
        memoryUsed: { "\($0) of \($1) GB used" },
        appMemory: "App", wiredMemory: "Wired", compressedMemory: "Compressed",
        swap: { "Swap \($0) GB   Compress/swap \($1)" },
        diskFree: { "\($0) of \($1) GB free" }, diskFreeShort: { "\($0) GB free" },
        read: "Read", write: "Write", download: "Download", upload: "Upload",
        graphTop: { "Full scale \($0)" },
        charging: "Charging", full: "Full, plugged in", pluggedNotCharging: "Plugged in, not charging", onBattery: "On battery power",
        chargingUntilFull: { "Charging, full in \($0)" }, timeLeft: { "\($0) left" },
        cycles: { "\($0) \($0 == 1 ? "cycle" : "cycles")" },
        chargingShort: "Charging", pluggedShort: "Plugged in", onBatteryShort: "On battery",
        spokenPercent: { "\($0) percent" }, spokenRPM: { "\($0) revolutions per minute" }, spokenDiskUsed: { "Disk \($0) used" },
        spokenSpeed: { n, unit in "\(n) \(["KB/s": "kilobytes", "MB/s": "megabytes", "GB/s": "gigabytes"][unit] ?? unit) per second" },
        menuBarHint: "CPU use. Click for details",
        openWindow: "Open Window", quit: "Quit",
        about: "About Mac Pulse", settingsItem: "Settings…", hide: "Hide Mac Pulse", quitApp: "Quit Mac Pulse",
        viewMenu: "View", followSystem: "Match System", light: "Light", dark: "Dark",
        windowMenu: "Window", openMainWindow: "Open Main Window", minimize: "Minimize", closeWindow: "Close Window",
        settings: "Settings", language: "Language", languageNote: "Applies right away, everywhere in the app.",
        theme: "Theme", celadon: "Celadon", asanoha: "Asanoha",
        version: { "Version \($0)" }, aboutLine: "A live look at how your Mac is working",
        licenceLine: "Free software under GPL-3.0, with no warranty",
        editMenu: "Edit", undo: "Undo", redo: "Redo", cut: "Cut", copy: "Copy", paste: "Paste", selectAll: "Select All", helpMenu: "Help",
        reportItem: "Report a Problem…", reportTitle: "Report a Problem",
        whatHappened: "What happened?", contact: "How to reach you (optional)", contactHint: "Email or another way to reply",
        attach: "Attach these details", appVersion: "Mac Pulse version", model: "Mac model", chip: "Chip", unavailableSensors: "Unavailable readings", none: "None",
        reportPrivacy: "Your description and the details attached above will be posted publicly on GitHub, where anyone can read them. Leave out names, passwords and anything private.",
        reportNoAddress: "This copy can’t send reports. Copy the text and pass it on yourself.",
        send: "Send", sending: "Sending…", tryAgain: "Try Again", copyReport: "Copy Report", copied: "Copied", done: "Done",
        sent: "Your report was received. Thank you.",
        failOffline: "Not sent: no connection to the report service. Your text is still here.",
        failTimeout: "No answer came in time, so we can’t tell if it arrived. Trying again won’t create a duplicate.",
        failTooMany: "Not sent: too many reports for now. Please try again later. Your text is still here.",
        failRefused: "Not sent: the service didn’t accept this report. Your text is still here, and you can copy it.",
        failServer: "Not confirmed: the service has a problem. Your text is still here, and trying again won’t create a duplicate.",
        tooLong: { "Too long: \($0) of \($1) characters" }, contactTooLong: "The contact is too long",
        sensor: { s in
            switch s {
            case .cpu: "CPU"
            case .cpuTemperature: "CPU temperature"
            case .gpu: "GPU"
            case .gpuTemperature: "GPU temperature"
            case .memory: "memory"
            case .fan: "fan"
            case .diskSpace: "disk space"
            case .diskActivity: "disk activity"
            case .network: "network"
            case .battery: "battery"
            }
        },
        contactPrivate: "Only the developer sees this. It is never posted, and it is deleted along with the stored report.",
        sentNote: "It will appear on GitHub after processing. Some reports are reviewed first and may not be posted.",
        support: "Support Mac Pulse", supportNote: "Opens a web page in your browser."
    )
}
