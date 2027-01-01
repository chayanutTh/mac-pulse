// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

// Checks for hardware this Mac cannot exercise: SMC number formats and core grouping.
import Foundation
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { bad += 1 } }
check("fpe2 fan 2000 rpm", SMC.decode(type: "fpe2", [0x1F, 0x40]) == 2000)
check("fpe2 fan 5616.25 rpm", SMC.decode(type: "fpe2", [0x57, 0xC1]) == 5616.25)
check("sp78 58.5 °C", SMC.decode(type: "sp78", [0x3A, 0x80]) == 58.5)
check("sp78 negative", SMC.decode(type: "sp78", [0xFF, 0x00]) == -1)
check("flt little-endian", SMC.decode(type: "flt ", [0x00, 0x40, 0x1C, 0x45]) == 2500)
check("ui8 count", SMC.decode(type: "ui8 ", [2]) == 2)
check("unknown type is refused", SMC.decode(type: "ch8*", [1, 2]) == nil)
check("implausible temperatures refused", ![0, -4.3, 128, 129].contains(where: SMC.plausible))
func types(_ s: String) -> [Int: Character] { Dictionary(uniqueKeysWithValues: s.enumerated().map { ($0.offset, $0.element) }) }
check("M5: 6E then 4P", Machine.assign(types: types("EEEEEEPPPP"), levels: [4, 6], logical: 10) == [1, 1, 1, 1, 1, 1, 0, 0, 0, 0])
check("M2: 4+4", Machine.assign(types: types("EEEEPPPP"), levels: [4, 4], logical: 8) == [1, 1, 1, 1, 0, 0, 0, 0])
check("Ultra: interleaved dies", Machine.assign(types: types("EEEEPPPPPPPPPPPPEEEEPPPPPPPPPPPP"), levels: [24, 8], logical: 32)?.filter { $0 == 0 }.count == 24)
check("disagreeing counts give no split", Machine.assign(types: types("EEPPPPPP"), levels: [4, 4], logical: 8) == nil)
check("unknown cluster letter gives no split", Machine.assign(types: types("XXXXPPPP"), levels: [4, 4], logical: 8) == nil)
check("Intel gives no split", Machine.assign(types: [:], levels: [], logical: 16) == nil)
check("Intel chip name", Machine.tidy("Intel(R) Core(TM) i9-9980HK CPU @ 2.40GHz") == "Intel Core i9-9980HK")
exit(bad == 0 ? 0 : 1)
