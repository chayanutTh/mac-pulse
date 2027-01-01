// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

extension Strings {
    static let thai = Strings(
        processor: "หน่วยประมวลผล", graphics: "กราฟิก", memory: "หน่วยความจำ", fan: "พัดลม", disk: "ดิสก์", network: "เครือข่าย", battery: "แบตเตอรี่",
        fans: { "พัดลม \($0) ตัว" },
        cores: { kind, n in
            switch kind {
            case .fastest: "\(n) คอร์แรงสุด"
            case .performance: "\(n) คอร์แรง"
            case .efficiency: "\(n) คอร์ประหยัดไฟ"
            case .plain: "\(n) คอร์"
            case .threads(let cores): "\(n) เธรดจาก \(cores) คอร์"
            case .other(let name): "\(n) คอร์ \(name)"
            }
        },
        average: { "เฉลี่ย \($0)%" },
        starting: "กำลังเริ่มอ่านค่า", comfortable: "เครื่องทำงานสบาย ๆ", moderate: "เครื่องกำลังทำงานพอประมาณ",
        cpuBusy: "CPU กำลังทำงานหนัก", gpuBusy: "GPU กำลังทำงานหนัก",
        memoryTight: "หน่วยความจำเริ่มตึง", memoryFull: "หน่วยความจำใกล้เต็ม ลองปิดแอปที่ไม่ใช้",
        uptime: { "เปิดเครื่องมา \($0)" },
        duration: { d, h, m in d > 0 ? "\(d) วัน \(h) ชม." : h > 0 ? "\(h) ชม. \(m) นาที" : "\(m) นาที" },
        unavailable: "อ่านค่าไม่ได้", temperatureUnavailable: "อ่านอุณหภูมิไม่ได้",
        fanStopped: "พัดลมหยุดอยู่\nปกติเมื่อเครื่องเย็น", fanStoppedShort: "หยุดอยู่ ปกติ", stopped: "หยุดอยู่", fanMaxUnknown: "ไม่ทราบรอบสูงสุด",
        rpm: "rpm", fanMax: { "สูงสุด \($0) rpm" },
        lastMinute: "60 วินาทีล่าสุด",
        gpuKey: "1 ช่อง = 1% ของ GPU ทั้งตัว", gpuCount: { "\($0) ตัว   1 ช่อง = 1%" }, busiestGPU: "ตัวที่ใช้มากสุด",
        memoryUsed: { "ใช้ \($0) จาก \($1) GB" },
        appMemory: "แอป", wiredMemory: "ระบบ", compressedMemory: "บีบอัด",
        swap: { "swap \($0) GB   กำลังบีบอัด/สลับ \($1)" },
        diskFree: { "ว่าง \($0) จาก \($1) GB" }, diskFreeShort: { "ว่าง \($0) GB" },
        read: "อ่าน", write: "เขียน", download: "รับ", upload: "ส่ง",
        graphTop: { "เต็มกราฟ \($0)" },
        charging: "กำลังชาร์จ", full: "เต็มแล้ว เสียบปลั๊กอยู่", pluggedNotCharging: "เสียบปลั๊กอยู่ ไม่ได้ชาร์จ", onBattery: "ใช้ไฟจากแบตเตอรี่",
        chargingUntilFull: { "กำลังชาร์จ อีก \($0) เต็ม" }, timeLeft: { "ใช้ได้อีก \($0)" },
        cycles: { "ชาร์จแล้ว \($0) รอบ" },
        chargingShort: "กำลังชาร์จ", pluggedShort: "เสียบปลั๊ก", onBatteryShort: "ใช้แบต",
        spokenPercent: { "\($0) เปอร์เซ็นต์" }, spokenRPM: { "\($0) รอบต่อนาที" }, spokenDiskUsed: { "ดิสก์ใช้ไป \($0)" },
        spokenSpeed: { n, unit in "\(n) \(["KB/s": "กิโลไบต์", "MB/s": "เมกะไบต์", "GB/s": "กิกะไบต์"][unit] ?? unit)ต่อวินาที" },
        menuBarHint: "การใช้ CPU คลิกเพื่อดูรายละเอียด",
        openWindow: "เปิดหน้าต่าง", quit: "ออกจากแอป",
        about: "เกี่ยวกับ Mac Pulse", settingsItem: "การตั้งค่า…", hide: "ซ่อน Mac Pulse", quitApp: "ออกจาก Mac Pulse",
        viewMenu: "มุมมอง", followSystem: "ตามระบบ", light: "สว่าง", dark: "มืด",
        windowMenu: "หน้าต่าง", openMainWindow: "เปิดหน้าต่างหลัก", minimize: "ย่อหน้าต่าง", closeWindow: "ปิดหน้าต่าง",
        settings: "การตั้งค่า", language: "ภาษา", languageNote: "เปลี่ยนทันทีทั้งแอป",
        theme: "ธีม", celadon: "ศิลาดล", asanoha: "อาซาโนฮะ",
        version: { "เวอร์ชัน \($0)" }, aboutLine: "ดูการทำงานของเครื่อง Mac แบบสด",
        licenceLine: "ซอฟต์แวร์เสรี สัญญาอนุญาต GPL-3.0 ไม่มีการรับประกัน",
        editMenu: "แก้ไข", undo: "เลิกทำ", redo: "ทำซ้ำ", cut: "ตัด", copy: "คัดลอก", paste: "วาง", selectAll: "เลือกทั้งหมด", helpMenu: "วิธีใช้",
        reportItem: "แจ้งปัญหา…", reportTitle: "แจ้งปัญหา",
        whatHappened: "เกิดอะไรขึ้น", contact: "ช่องทางติดต่อกลับ (ไม่บังคับ)", contactHint: "อีเมลหรือช่องทางอื่น",
        attach: "แนบข้อมูลเหล่านี้ไปด้วย", appVersion: "เวอร์ชัน Mac Pulse", model: "รุ่นเครื่อง Mac", chip: "ชิป", unavailableSensors: "ค่าที่อ่านไม่ได้", none: "ไม่มี",
        reportPrivacy: "ข้อความและข้อมูลที่แนบด้านบนจะเผยแพร่เป็นสาธารณะบน GitHub ใครก็อ่านได้ โปรดอย่าใส่ชื่อ รหัสผ่าน หรือข้อมูลส่วนตัว",
        reportNoAddress: "แอปชุดนี้ยังส่งรายงานเองไม่ได้ คัดลอกข้อความไปส่งต่อได้",
        send: "ส่ง", sending: "กำลังส่ง…", tryAgain: "ลองอีกครั้ง", copyReport: "คัดลอกรายงาน", copied: "คัดลอกแล้ว", done: "เสร็จสิ้น",
        sent: "ได้รับรายงานแล้ว ขอบคุณที่แจ้ง",
        failOffline: "ยังไม่ได้ส่ง เชื่อมต่อระบบรับรายงานไม่ได้ ข้อความยังอยู่ครบ",
        failTimeout: "ระบบไม่ตอบในเวลาที่กำหนด จึงไม่แน่ใจว่าส่งถึงหรือไม่ ลองส่งอีกครั้งได้ รายงานจะไม่ซ้ำ",
        failTooMany: "ยังไม่ได้ส่ง ช่วงนี้ส่งรายงานบ่อยเกินไป โปรดลองใหม่ภายหลัง ข้อความยังอยู่ครบ",
        failRefused: "ยังไม่ได้ส่ง ระบบไม่รับรายงานนี้ ข้อความยังอยู่ครบและคัดลอกได้",
        failServer: "ยังยืนยันไม่ได้ว่าส่งถึง เพราะระบบรับรายงานมีปัญหา ข้อความยังอยู่ครบ ลองส่งอีกครั้งได้ รายงานจะไม่ซ้ำ",
        tooLong: { "ยาวเกินไป: \($0) จาก \($1) ตัวอักษร" }, contactTooLong: "ช่องทางติดต่อยาวเกินไป",
        sensor: { s in
            switch s {
            case .cpu: "CPU"
            case .cpuTemperature: "อุณหภูมิ CPU"
            case .gpu: "GPU"
            case .gpuTemperature: "อุณหภูมิ GPU"
            case .memory: "หน่วยความจำ"
            case .fan: "พัดลม"
            case .diskSpace: "พื้นที่ดิสก์"
            case .diskActivity: "การอ่าน/เขียนดิสก์"
            case .network: "เครือข่าย"
            case .battery: "แบตเตอรี่"
            }
        },
        contactPrivate: "มีแต่ผู้พัฒนาที่เห็น ไม่นำไปเผยแพร่ และจะลบไปพร้อมกับรายงานที่เก็บไว้",
        sentNote: "รายงานจะขึ้นบน GitHub หลังผ่านขั้นตอนของระบบ บางรายงานอาจต้องรอตรวจก่อน และอาจไม่ได้เผยแพร่",
        support: "สนับสนุน Mac Pulse", supportNote: "เปิดหน้าเว็บในเบราว์เซอร์"
    )
}
