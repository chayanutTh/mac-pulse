// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

extension Strings {
    static let simplifiedChinese = Strings(
        processor: "中央处理器", graphics: "图形处理器", memory: "内存", fan: "风扇", disk: "磁盘", network: "网络", battery: "电池",
        fans: { "\($0) 个风扇" },
        cores: { kind, n in
            switch kind {
            case .fastest: "\(n) 个超级核心"
            case .performance: "\(n) 个性能核心"
            case .efficiency: "\(n) 个能效核心"
            case .plain: "\(n) 个核心"
            case .threads(let cores): "\(cores) 核 \(n) 线程"
            case .other(let name): "\(n) 个 \(name) 核心"
            }
        },
        average: { "平均 \($0)%" },
        starting: "正在读取数据", comfortable: "运行轻松", moderate: "负载适中",
        cpuBusy: "CPU 正在高负载运行", gpuBusy: "GPU 正在高负载运行",
        memoryTight: "内存开始吃紧", memoryFull: "内存即将用满，建议关闭不用的 App",
        uptime: { "已开机 \($0)" },
        duration: { d, h, m in d > 0 ? "\(d) 天 \(h) 小时" : h > 0 ? "\(h) 小时 \(m) 分钟" : "\(m) 分钟" },
        unavailable: "无法读取", temperatureUnavailable: "无法读取温度",
        fanStopped: "风扇已停转\n温度低时正常", fanStoppedShort: "已停转，正常", stopped: "已停转", fanMaxUnknown: "最高转速未知",
        rpm: "转/分", fanMax: { "最高 \($0)" },
        lastMinute: "最近 60 秒",
        gpuKey: "1 格 = 整个 GPU 的 1%", gpuCount: { "\($0) 个   1 格 = 1%" }, busiestGPU: "负载最高",
        memoryUsed: { "已用 \($0) / \($1) GB" },
        appMemory: "App", wiredMemory: "联动", compressedMemory: "被压缩",
        swap: { "交换 \($0) GB   压缩/交换 \($1)" },
        diskFree: { "可用 \($0) / \($1) GB" }, diskFreeShort: { "可用 \($0) GB" },
        read: "读取", write: "写入", download: "下载", upload: "上传",
        graphTop: { "图表上限 \($0)" },
        charging: "正在充电", full: "已充满，已接通电源", pluggedNotCharging: "已接通电源，未在充电", onBattery: "正在使用电池",
        chargingUntilFull: { "正在充电，\($0)后充满" }, timeLeft: { "剩余 \($0)" },
        cycles: { "循环 \($0) 次" },
        chargingShort: "正在充电", pluggedShort: "已接电源", onBatteryShort: "使用电池",
        spokenPercent: { "百分之\($0)" }, spokenRPM: { "每分钟 \($0) 转" }, spokenDiskUsed: { "磁盘已用\($0)" },
        spokenSpeed: { n, unit in "每秒 \(n) \(["KB/s": "千字节", "MB/s": "兆字节", "GB/s": "吉字节"][unit] ?? unit)" },
        menuBarHint: "CPU 使用率，点按查看详情",
        openWindow: "打开窗口", quit: "退出",
        about: "关于 Mac Pulse", settingsItem: "设置…", hide: "隐藏 Mac Pulse", quitApp: "退出 Mac Pulse",
        viewMenu: "显示", followSystem: "跟随系统", light: "浅色", dark: "深色",
        windowMenu: "窗口", openMainWindow: "打开主窗口", minimize: "最小化", closeWindow: "关闭窗口",
        settings: "设置", language: "语言", languageNote: "立即生效，适用于整个 App。",
        theme: "主题", celadon: "青瓷", asanoha: "麻叶纹",
        version: { "版本 \($0)" }, aboutLine: "实时查看 Mac 的运行状况",
        licenceLine: "自由软件，采用 GPL-3.0 许可证，不提供任何担保",
        editMenu: "编辑", undo: "撤销", redo: "重做", cut: "剪切", copy: "拷贝", paste: "粘贴", selectAll: "全选", helpMenu: "帮助",
        reportItem: "报告问题…", reportTitle: "报告问题",
        whatHappened: "发生了什么？", contact: "联系方式（可选）", contactHint: "电子邮件或其他回复方式",
        attach: "附上以下信息", appVersion: "Mac Pulse 版本", model: "Mac 型号", chip: "芯片", unavailableSensors: "无法读取的项目", none: "无",
        reportPrivacy: "你的描述和上方附加的信息将公开发布在 GitHub 上，任何人都能看到。请勿填写姓名、密码或其他隐私信息。",
        reportNoAddress: "此版本无法直接发送报告，请拷贝内容后自行转交。",
        send: "发送", sending: "正在发送…", tryAgain: "重试", copyReport: "拷贝报告", copied: "已拷贝", done: "完成",
        sent: "报告已收到，感谢反馈。",
        failOffline: "未发送：无法连接报告服务。你填写的内容仍保留在此。",
        failTimeout: "服务未及时响应，无法确定报告是否送达。重试不会产生重复报告。",
        failTooMany: "未发送：近期报告过多，请稍后再试。你填写的内容仍保留在此。",
        failRefused: "未发送：服务未接受这份报告。你填写的内容仍保留在此，可以拷贝。",
        failServer: "未能确认送达：报告服务出现问题。你填写的内容仍保留在此，重试不会产生重复报告。",
        tooLong: { "内容过长：\($0) / \($1) 个字符" }, contactTooLong: "联系方式过长",
        sensor: { s in
            switch s {
            case .cpu: "CPU"
            case .cpuTemperature: "CPU 温度"
            case .gpu: "GPU"
            case .gpuTemperature: "GPU 温度"
            case .memory: "内存"
            case .fan: "风扇"
            case .diskSpace: "磁盘空间"
            case .diskActivity: "磁盘读写"
            case .network: "网络"
            case .battery: "电池"
            }
        },
        contactPrivate: "仅开发者可见，不会公开，并会随已保存的报告一起删除。",
        sentNote: "报告经处理后会出现在 GitHub 上。部分报告需要先经人工查看，也可能不会发布。",
        support: "支持 Mac Pulse", supportNote: "将在浏览器中打开网页。"
    )
}
