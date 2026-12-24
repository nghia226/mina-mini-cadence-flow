# Mini-InceptionTime 1D-CNN Accelerator — Hierarchical RTL-to-GDSII Flow (Cadence GPDK045)

3-tier **Hierarchical Bottom-Up RTL-to-GDSII** physical design implementation of the **Mini-InceptionTime 1D-CNN Accelerator (`myip_v1_0`)** using **Cadence RTL Compiler (v12.10)** and **Cadence Encounter Digital Implementation (EDI v13.10)** targeting **GPDK045 (45 nm, 9 metal layers)** at **50 MHz (20 ns)**.

## Architecture & Hierarchical Partitioning

| Tier | Module / Macro | Contents | Metal Stack (Power / Route / Pins) | Status |
| :--- | :--- | :--- | :--- | :---: |
| **Stage 0** | Verilog-2001 RTL & Sim | Packed-port Verilog-2001 conversion + GPDK045 SRAM integration (`iverilog` smoke & loader tests) | — | ✅ Done |
| **Tier 1** | `ALU` | Single MAC + ReLU + Quantization PE (`86.97 × 83.90 µm`) | M3–M4 / M1–M4 / M2 | ✅ Done |
| **Tier 1** | `LUTRAM64_2R1W` | 64×16-bit 2R1W async-read bank, 2,668 cells (`150.34 × 148.88 µm`) | M3–M4 / M1–M4 / M2 | ✅ Done |
| **Tier 2** | `ALU_Array_v3` | 20 × `ALU` (5×4 grid) + metadata pipeline (`610.00 × 530.01 µm`) | M5–M6 / M1–M6 / M4 | ✅ Done |
| **Tier 2** | `LDM_Group_v3` | 20 × `LUTRAM64_2R1W` (5×4 grid, `950.00 × 770.01 µm`) | M5–M6 / M1–M6 / M4 | ✅ Done |
| **Tier 3** | `myip_v1_0` (Synthesis) | Top AXI4-Lite + CNN Core + 5 Hard Macros (2× `LDM_Group_v3`, 1× `ALU_Array_v3`, 1× `MEM1_4096X32`, 1× `MEM2_128X16`) | — | ✅ Done |
| **Tier 3** | `myip_v1_0` (PnR & GDSII) | Perimeter macro floorplan (`2250 × 2150 µm` die), CTS, M1–M8 routing, post-route opt, final merged GDSII | M7–M8 / M1–M8 / M6 | ✅ Done |

## Verified Signoff Metrics (All Tiers — Final Post-Route)

### 1. Timing, CTS Clock Skew & Physical Verification

| Block | Frequency | Setup WNS (Slow 125 °C) | Hold WNS (Fast 0 °C) | Violating Paths | CTS Skew | Signal DRC |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `ALU` (Tier 1) | 50 MHz | `+11.180 ns` | `+0.062 ns` | `0` | `9.1 ps` | `0` |
| `LUTRAM64_2R1W` (Tier 1) | 50 MHz | `+11.572 ns` | `+0.093 ns` | `0 / 3,104` | `10.5 ps` | `0` |
| `ALU_Array_v3` (Tier 2) | 50 MHz | `+11.263 ns` | `+0.064 ns` | `0 / 1,465` | `14.0 ps` | `0` |
| `LDM_Group_v3` (Tier 2) | 50 MHz | `+7.345 ns` | `+1.800 ns` | `0 / 1,220` | `21.7 ps` | `0` (5 M1 rail minhole) |
| **`myip_v1_0` (Tier 3 Top)** | **50 MHz** | **`+0.174 ns`** | **`+0.018 ns`** | **`0 / 7,748`** | **`62.0 ps`** | **`0`** (4 M1 SRAM edge) |

### 2. Cells, Area & Power Breakdown

| Block | Logic Cells (Block / Equiv. Flat) | Hard Macros | Die Dimensions | Die Area | Power (Internal / Switching / Leakage / Total) |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `ALU` (Tier 1) | `1,049` / `1,049` | `0` | `86.97 × 83.90 µm` | `7,297 µm²` | `0.199` / `0.089` / `0.0001` / **`0.289 mW`** |
| `LUTRAM64_2R1W` (Tier 1) | `2,668` / `2,668` | `0` | `150.34 × 148.88 µm` | `22,382 µm²` | `0.488` / `0.101` / `0.0004` / **`0.589 mW`** |
| `ALU_Array_v3` (Tier 2) | `38` / `21,018` | `20 × ALU` | `610.00 × 530.01 µm` | `0.323 mm²` | `0.047` / `0.150` / `0.00002` / **`0.197 mW`** *(top-level)* |
| `LDM_Group_v3` (Tier 2) | `640` / `54,000` | `20 × LUTRAM64` | `950.00 × 770.01 µm` | `0.732 mm²` | `0.052` / `0.394` / `0.00007` / **`0.446 mW`** *(top-level)* |
| **`myip_v1_0` (Tier 3 Top)** | **`14,451`** / **`143,469`** | **5** (`2× LDM_Group`, `1× ALU_Array`, `1× MEM1_4096X32`, `1× MEM2_128X16`) | **`2250 × 2150 µm`** | **`4.838 mm²`** | `16.64` / `2.80` / `200.00`\* / **`219.44 mW`** (`19.44 mW` dynamic) |

- **Top-Level Physical Summary** ([`tier3/top/reports/design_summary.rpt`](tier3/top/reports/design_summary.rpt)):
  - **Core Area**: `4.620 mm²` (`2200 × 2100 µm`) | **Total Macro Area**: `2.179 mm²` (`47.16%` of core) | **Top Logic StdCell Area**: `0.052 mm²` (`14,451` post-opt logic cells + `130,317` filler cells)
  - **Total Equivalent Chip Complexity**: **`143,469` standard logic cells** + **`128 Kb` WeightRAM (`MEM1_4096X32`)** + **`2 Kb` BiasRAM (`MEM2_128X16`)**
  - **Top-Level Routed Wirelength**: **`2.668 m`** (`2,667,780 µm`) across `Metal1–Metal8`
  - **\*Note on Leakage Power**: The `200 mW` leakage figure comes from the placeholder `cell_leakage_power : 100.000` (mW) attribute inside each of the two GPDK045 prototype SRAM `.lib` files (`MEM1_4096X32` & `MEM2_128X16`); actual standard-cell leakage at Top is `0.0027 mW` (`2.7 µW`) and dynamic power is `19.44 mW`.

## Layout Gallery (Cadence Encounter EDI v13.10)

### Tier 1 — Leaf Macros (`Metal1–Metal4`)

| `ALU` (`86.97 × 83.90 µm`) | `LUTRAM64_2R1W` (`150.34 × 148.88 µm`, 2,668 cells) |
| :---: | :---: |
| ![Tier 1 ALU Layout](images/tier1_ALU_layout.png) | ![Tier 1 LUTRAM64_2R1W Layout](images/tier1_LUTRAM64_layout.png) |

### Tier 2 — Sub-System Macros (`Metal1–Metal6`, 5×4 Macro Grids)

| `ALU_Array_v3` Floorplan (20 × `ALU`) | `ALU_Array_v3` Routed Layout (`610 × 530 µm`) |
| :---: | :---: |
| ![Tier 2 ALU_Array_v3 Floorplan](images/tier2_ALU_Array_floorplan.png) | ![Tier 2 ALU_Array_v3 Layout](images/tier2_ALU_Array_layout.png) |

| `LDM_Group_v3` Floorplan (20 × `LUTRAM64_2R1W`) | `LDM_Group_v3` Routed Layout (`950 × 770 µm`) |
| :---: | :---: |
| ![Tier 2 LDM_Group_v3 Floorplan](images/tier2_LDM_Group_floorplan.png) | ![Tier 2 LDM_Group_v3 Layout](images/tier2_LDM_Group_layout.png) |

### Tier 3 — Full-Chip Top-Level `myip_v1_0` (`Metal1–Metal8`, `2250 × 2150 µm` Die, 50 MHz Clean)

| Perimeter Macro Floorplan (5 Macros + Open Central Core) | Full-Chip Routed Layout (M1–M8 + Power Grid) |
| :---: | :---: |
| ![Tier 3 Top Floorplan](images/tier3_top_floorplan.png) | ![Tier 3 Top Layout](images/tier3_top_layout.png) |

| Central Standard-Cell Region Zoom | Placement View (Macros + Standard Cells) |
| :---: | :---: |
| ![Tier 3 Top Center Zoom](images/tier3_top_zoom_center.png) | ![Tier 3 Top Placement](images/tier3_top_placement.png) |

| Signal Routing (M1–M8 Signal Buses Only) | Clock Tree Synthesis (`s00_axi_aclk` CTS) |
| :---: | :---: |
| ![Tier 3 Top Routing](images/tier3_top_routing.png) | ![Tier 3 Top Clock Tree](images/tier3_top_clock_tree.png) |

| Congestion Overlay (0% Overcon) |
| :---: |
| ![Tier 3 Top Congestion](images/tier3_top_congestion.png) |

## Repository Structure

```text
├── docs/          # Full hierarchical RTL-to-GDSII technical report (Markdown & PDF)
├── rtl/           # Verilog-2001 synthesizable RTL (with USE_GPDK_SRAM support)
├── tb/            # Verification testbenches (smoke & parameter loader)
├── macros/        # Exported LEF, GDSII, and Liberty (.lib) views for Tier-1/Tier-2/SRAM macros
├── tier1/         # Leaf macro SDC, MMMC, synthesized netlists, and signoff reports
├── tier2/         # Sub-system macro SDC, MMMC, synthesized netlists, and signoff reports
└── tier3/top/     # Top-level myip_v1_0 SDC, MMMC, synthesized netlist, and synthesis reports
```

> **Note:** `macros/LDM_Group_v3_slow.lib` and `macros/LDM_Group_v3_fast.lib` (~85 MB each) are excluded from Git tracking and can be regenerated directly from the Tier-2 Encounter session via `do_extract_model`.

## Documentation

- Full step-by-step report & floorplan diagrams: [`docs/MINA_MINI_Hierarchical_RTL_to_GDSII_Report.md`](docs/MINA_MINI_Hierarchical_RTL_to_GDSII_Report.md) / [`PDF`](docs/MINA_MINI_Hierarchical_RTL_to_GDSII_Report.pdf)
