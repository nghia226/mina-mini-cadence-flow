# Báo Cáo Quy Trình Thiết Kế Vật Lý Phân Cấp (Hierarchical RTL-to-GDSII)
## Bộ Tăng Tốc 1D-CNN Mini-InceptionTime (`myip_v1_0`) trên Cadence GPDK045

- **Thiết kế**: `myip_v1_0` (`CNN_Core_v3` — 20-lane Mini-InceptionTime 1D-CNN Accelerator + AXI4-Lite Slave)
- **Công cụ EDA**: Cadence Encounter RTL Compiler (RC) `v12.10` (32-bit) & Cadence Encounter Digital Implementation (EDI) `v13.10` (32-bit)
- **Thư viện công nghệ**: GPDK045 (`gsclib045.lef`, `slow.lib` 125 °C / `fast.lib` 0 °C, `capTable`, SRAM Hard Macros `MEM1_4096X32` & `MEM2_128X16`)
- **Mục tiêu**: Thực thi toàn bộ quy trình **RTL → GDSII (MMMC 2-corner)** trên máy ảo Cadence 32-bit thông qua phương pháp **Hierarchical Bottom-Up (3 tầng)**.

---

## 1. Tổng Quan Kiến Trúc & Lý Do Phân Cấp (Hierarchical Design)

### 1.1. Thông số kiến trúc bộ tăng tốc 1D-CNN Mini-InceptionTime (`myip_v1_0`)

| Thành phần | Thông số kiến trúc | Chiến lược triển khai vật lý (GPDK045) |
| :--- | :--- | :--- |
| **Giao tiếp hệ thống** | AXI4-Lite Slave 32-bit (`myip_v1_0_S00_AXI`) | Standard cells ở tầng Top-level |
| **Đầu vào / Số học** | Tín hiệu `320 × 1`, số dấu phẩy tĩnh **16-bit signed Q6** | 20 lane tính toán song song |
| **Khối tính toán (ALU Array)** | 20 × `ALU` (MAC, ReLU, COPY, MaxPool) + `FusedPool_v3` | Đóng gói `ALU` (Tầng 1) → ghép `ALU_Array_v3` (Tầng 2) |
| **Bộ nhớ dữ liệu cục bộ (LDM)** | 2 groups ping-pong (`LDM0`, `LDM1`) × 20 banks × 64×16-bit (40,960 bit) | Đóng gói `LUTRAM64_2R1W` (Tầng 1) → ghép `LDM_Group_v3` (Tầng 2) |
| **WeightRAM** | 4,096 × 16-bit (nạp 3,036 trọng số Conv1D) | **1 × `MEM1_4096X32`** (SRAM Hard Macro GPDK045) |
| **BiasRAM** | 128 × 16-bit (nạp 112 hệ số bias) | **1 × `MEM2_128X16`** (SRAM Hard Macro GPDK045) |
| **ContextRAM** | 32 × 32-bit (nạp 18 từ lệnh ngữ cảnh) | Standard cells ở tầng Top-level |
| **Đầu ra & Readback** | Tensor `40 × 32` (1,280 từ Q6) đọc từ `LDM1` | `LDM_Readback_v3` xuất qua AXI4-Lite |
| **Quy mô nếu chạy phẳng (Flat)** | ~220k–250k standard cells + 2 SRAM macros (~5–7 GB RAM) | Vượt trần 3 GB của máy ảo 32-bit → **áp dụng Hierarchical 3 tầng** |

### 1.2. Tại sao bắt buộc phải dùng Hierarchical Bottom-Up trên VM Cadence 32-bit?

* Hệ điều hành CentOS 6 (`i686`) cùng bộ tool `rc` và `encounter` trong máy ảo là bản **32-bit**, bị khóa trần bộ nhớ tối đa **~3.0 GB RAM / tiến trình**.
* Chạy phẳng (flat) toàn bộ ~220k cells sẽ gây lỗi **Out-of-Memory (OOM)** ngay tại bước Synthesis hoặc Place & Route.
* Bằng cách chia thành **3 tầng phân cấp** và tận dụng tính lặp lại cao của kiến trúc (`40 × LUTRAM64_2R1W`, `20 × ALU`), **không một bước nào vượt quá ~15,000 standard cells + 20 macros** (~0.8 – 1.6 GB RAM), hoàn toàn nằm gọn trong khả năng của máy ảo 32-bit (nâng lên 4 GB RAM).

---

## 2. Sơ Đồ Tổng Thể Phân Tầng & Luồng Dữ Liệu

### 2.1. Sơ đồ phân cấp 3 tầng (3-Tier Bottom-Up Hierarchy)

```mermaid
flowchart TB
    subgraph T1["TẦNG 1: LEAF HARD MACROS (Chạy PnR 1 lần, tái sử dụng nhiều lần)"]
        direction LR
        M_LUT["LUTRAM64_2R1W<br/>~2,500 stdcells<br/>Xuất: .lef / slow+fast.lib / .gds"]
        M_ALU["ALU (1 lane MAC+ReLU+MP)<br/>~2,000 stdcells<br/>Xuất: .lef / slow+fast.lib / .gds"]
        M_W["MEM1_4096X32<br/>SRAM GPDK045 có sẵn<br/>(WeightRAM: 388 × 911 µm)"]
        M_B["MEM2_128X16<br/>SRAM GPDK045 có sẵn<br/>(BiasRAM: 260 × 150 µm)"]
    end

    subgraph T2["TẦNG 2: SUB-SYSTEM MACROS (Gom 20 macro lá thành 1 khối lớn)"]
        direction LR
        M_LDMG["LDM_Group_v3<br/>20 × LUTRAM64_2R1W (lưới 4×5)<br/>Xuất: .lef / slow+fast.lib / .gds"]
        M_ALUA["ALU_Array_v3<br/>20 × ALU (lưới 4×5) + Metadata FFs<br/>Xuất: .lef / slow+fast.lib / .gds"]
    end

    subgraph T3["TẦNG 3: TOP-LEVEL FULL CHIP (myip_v1_0)"]
        TOP["myip_v1_0 (AXI4-Lite + CNN_Core_v3)<br/>• 2 × LDM_Group_v3 (LDM0, LDM1)<br/>• 1 × ALU_Array_v3 (20 lanes)<br/>• 1 × MEM1_4096X32 (WeightRAM)<br/>• 1 × MEM2_128X16 (BiasRAM)<br/>• ~8k–14k stdcells (Controller, AXI, FeatureReader, FusedPool, Loaders, ContextRAM)"]
    end

    M_LUT -- "× 20 instances" --> M_LDMG
    M_ALU -- "× 20 instances" --> M_ALUA
    M_LDMG -- "× 2 (LDM0, LDM1)" --> TOP
    M_ALUA -- "× 1" --> TOP
    M_W -- "× 1" --> TOP
    M_B -- "× 1" --> TOP
```

### 2.2. Sơ đồ luồng thực thi qua từng chặng (Chặng 0 → Chặng 4)

```mermaid
flowchart LR
    S0["Chặng 0 (ĐÃ XONG)<br/>SV → Verilog-2001<br/>Tách LDM_Group_v3<br/>Map SRAM GPDK045<br/>Verify Icarus Verilog"]
    S1["Chặng 1 — Tầng 1<br/>PnR ALU & LUTRAM64<br/>RC → EDI (MMMC)<br/>Xuất LEF / LIB / GDS"]
    S2["Chặng 2 — Tầng 2<br/>PnR ALU_Array_v3<br/>& LDM_Group_v3<br/>(Đặt lưới 4×5 macros)<br/>Xuất LEF / LIB / GDS"]
    S3["Chặng 3 — Tầng 3<br/>PnR Top myip_v1_0<br/>5 Hard Macros + ~10k cells<br/>Floorplan → CTS → Route"]
    S4["Chặng 4 — Signoff<br/>DRC / LVS / Antenna = 0<br/>STA Slow 125°C & Fast 0°C<br/>Power & Merge GDSII<br/>Dump GUI & GitHub"]

    S0 --> S1 --> S2 --> S3 --> S4
```

### 2.3. Quy hoạch Floorplan đề xuất cho Top-level (`myip_v1_0`)

Tuân thủ nguyên tắc **Perimeter Macro Placement** (đẩy toàn bộ Hard Macro ra sát ngoại vi core, hướng chân pin quay vào tâm, giữ **vùng trung tâm liền mạch** cho Standard Cells và tối ưu luồng dữ liệu `LDM ↔ FeatureReader/OperandAlign/FusedPool/WriteBack ↔ ALU_Array`):

```text
+-------------------------------------------------------------------+
|           VDD / VSS Core Power Ring (Metal7 / Metal8)             |
|  +------------------------+           +------------------------+  |
|  |   LDM_Group_v3 (LDM0)  |  Channel  |   LDM_Group_v3 (LDM1)  |  |
|  |  20× LUTRAM64 (pins ↓) |           |  20× LUTRAM64 (pins ↓) |  |
|  +------------------------+           +------------------------+  |
|                                                                   |
|  +-------------+   VÙNG TRUNG TÂM LIỀN MẠCH       +------------+  |
|  | MEM1_4096X32|   Standard Cells (~8k–14k cells) | MEM2_128X16|  |
|  | (WeightRAM) |  FeatureReader · OperandAlign    | (BiasRAM)  |  |
|  |  (pins →)   |  FusedPool · WriteBack           |  (← pins)  |  |
|  |             |  Controller · AXI4-Lite · Loaders|            |  |
|  +-------------+                                  +------------+  |
|                                                                   |
|        +-------------------------------------------------+        |
|        |    (pins ↑)  ALU_Array_v3 (20 × ALU Lanes)      |        |
|        +-------------------------------------------------+        |
+-------------------------------------------------------------------+
```

---

## 3. Chuẩn Bị Môi Trường Máy Ảo Cadence (Bắt Buộc)

Trước khi chạy bất kỳ chặng nào trong máy ảo VMware (`C:\Cadence\Cadence.vmx`):

1. **Nâng cấu hình VMware** (tắt VM → Edit Virtual Machine Settings):
   * Memory: **2048 MB → 4096 MB** (4 GB).
   * Processors: **2 → 4 cores** (nếu máy host hỗ trợ).
2. **Thiết lập biến môi trường trong Terminal Linux** (trỏ `TMPDIR` ra ổ shared vì ổ đĩa ảo `/` chỉ còn 26 MB trống):

```bash
export PROJ=/mnt/hgfs/exchange/mina_mini_cadence
export GPDK=/home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
export TECH=/home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/EDI/DESIGN/GPDK/TECH

mkdir -p $PROJ/{tmp,macros,tier1,tier2,top}
export TMPDIR=$PROJ/tmp
export TEMP=$TMPDIR
export TMP=$TMPDIR
export PATH="$HOME/cadence/EDI/bin:$HOME/cadence/IC615/tools/bin:$PATH"
export CDS_LIC_FILE="$HOME/cadence/IC615/ic6151license.dat"
```

---

## 4. Chi Tiết Quy Trình & Các Lệnh Từng Chặng

### Chặng 0: Chuyển SystemVerilog → Verilog-2001 & Kiểm Chứng Chức Năng *(Đã hoàn tất)*

* **Thư mục RTL đã chuyển đổi**: `C:\Cadence-exchange\mina_mini_cadence\rtl\` (tương ứng `/mnt/hgfs/exchange/mina_mini_cadence/rtl/` trong VM).
* **Các thay đổi đã thực hiện**:
  1. Chuyển toàn bộ cổng mảng rời (*unpacked array ports* `[0:19]`) sang **packed vector Verilog-2001** (`[`LDM_COUNT*`WORD_BITS-1:0]` và `[`LDM_COUNT*`LDM_ADDR_BITS-1:0]`) trên 9 module (`InputLoader`, `WriteBackEngine_v3`, `OperandAlign_v3`, `LDM_Readback_v3`, `ALU_Array_v3`, `FusedPool_v3`, `FeatureReadEngine_v3`, `LDM_System_v3`, `Datapath_v3`).
  2. Tách module **`LDM_Group_v3.v`** (1 group = 20 bank `LUTRAM64_2R1W`) để làm biên giới macro Tầng 2.
  3. Cập nhật **`WeightRAM.v`** → `MEM1_4096X32` và **`BiasRAM.v`** → `MEM2_128X16` dưới cờ biên dịch `` `ifdef USE_GPDK_SRAM `` (mô phỏng mặc định dùng behavioral RAM, tổng hợp Cadence truyền `-define USE_GPDK_SRAM`).
* **Lệnh kiểm chứng trên Windows (đã PASS 100%)**:

```powershell
# Kiểm tra biên dịch Verilog-2001 nghiêm ngặt
iverilog -g2001 -Wall -I C:\Cadence-exchange\mina_mini_cadence\rtl -s myip_v1_0 -tnull C:\Cadence-exchange\mina_mini_cadence\rtl\*.v

# Mô phỏng smoke test toàn bộ core (fused stage + readback 1280 từ từ LDM1)
iverilog -g2012 -I C:\Cadence-exchange\mina_mini_cadence\rtl -s tb_core_smoke -o tb_smoke.vvp C:\Cadence-exchange\mina_mini_cadence\rtl\*.v C:\Cadence-exchange\mina_mini_cadence\tb\tb_core_smoke.sv
vvp tb_smoke.vvp
# Kết quả: PASS tb_core_smoke: fused stage and 1280-word LDM1 readback
```

---

### Chặng 1: Đóng Gói Tầng 1 — Leaf Macros (`ALU` và `LUTRAM64_2R1W`)

Thực hiện tuần tự cho **`BLOCK = ALU`** (đọc `ALU.v`) và **`BLOCK = LUTRAM64_2R1W`** (đọc `LUTRAM64_2R1W.v`).

#### Bước 1.1 — Synthesis bằng Cadence RTL Compiler (`rc`)
Chạy: `rc -bg -nogui -files syn_tier1.tcl -logfile rc.log -overwrite < /dev/null`

```tcl
# syn_tier1.tcl (Ví dụ cho BLOCK = ALU; đổi thành LUTRAM64_2R1W cho khối thứ 2)
set PROJ  /mnt/hgfs/exchange/mina_mini_cadence
set GPDK  /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
set BLOCK ALU

set_attribute lib_search_path $GPDK/timing
set_attribute lef_library     $GPDK/gsclib045.lef
set_attribute hdl_search_path $PROJ/rtl
set_attribute library         {slow.lib fast.lib}
set_attribute hdl_error_on_blackbox true

read_hdl -v2001 ${BLOCK}.v
elaborate $BLOCK
read_sdc  $PROJ/tier1/${BLOCK}/${BLOCK}.sdc

check_design -unresolved
synthesize -to_mapped -effort medium

report area   > $PROJ/tier1/${BLOCK}/syn_area.rpt
report timing > $PROJ/tier1/${BLOCK}/syn_timing.rpt
report power  > $PROJ/tier1/${BLOCK}/syn_power.rpt

write_hdl -mapped > $PROJ/tier1/${BLOCK}/${BLOCK}_syn.v
write_sdc         > $PROJ/tier1/${BLOCK}/${BLOCK}_syn.sdc
exit
```

*(File SDC mẫu cho khối lá — ví dụ chu kỳ 20 ns = 50 MHz, input/output delay 2 ns):*
```tcl
create_clock -name core_clock -period 20.0 [get_ports CLK]
set_input_delay  2.0 -clock core_clock [remove_from_collection [all_inputs] [get_ports CLK]]
set_output_delay 2.0 -clock core_clock [all_outputs]
```

#### Bước 1.2 — PnR & Xuất Hard Macro Abstract (`.lef`, `.lib`, `.gds`) bằng Encounter (`encounter`)
Chạy: `encounter -nowin -init pnr_tier1.tcl -log enc.log -overwrite < /dev/null`

```tcl
# pnr_tier1.tcl (MMMC 2-corner + Xuất LEF Abstract, ETM LIB slow/fast, GDS)
set PROJ  /mnt/hgfs/exchange/mina_mini_cadence
set GPDK  /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
set BLOCK ALU

setMultiCpuUsage -localCpu 1
set init_mmmc_file $PROJ/tier1/${BLOCK}/mmmc.tcl
set init_top_cell  $BLOCK
set init_verilog   $PROJ/tier1/${BLOCK}/${BLOCK}_syn.v
set init_lef_file  [list $GPDK/gsclib045.lef]
set init_pwr_net   VDD
set init_gnd_net   VSS
init_design

setAnalysisMode -analysisType onChipVariation -cppr both
floorPlan -site CoreSite -r 1.0 0.65 5 5 5 5

# Power Plan (khối lá chỉ đi ring/stripe tới Metal4 để dành Metal5-9 cho tầng trên)
globalNetConnect VDD -type pgpin -pin VDD -all
globalNetConnect VSS -type pgpin -pin VSS -all
globalNetConnect VDD -type tiehi -all
globalNetConnect VSS -type tielo -all
applyGlobalNets
addRing -nets {VDD VSS} -type core_rings -follow core \
    -layer {top Metal3 bottom Metal3 left Metal4 right Metal4} \
    -width 1.0 -spacing 0.8 -offset 0.5 \
    -stacked_via_top_layer Metal4 -stacked_via_bottom_layer Metal1
sroute -connect {corePin} -layerChangeRange {Metal1 Metal4} -nets {VDD VSS}

# Place -> CTS -> Route -> Filler (khóa top layer = Metal4)
setPlaceMode -timingDriven true -congEffort auto
placeDesign
createClockTreeSpec -bufferList {CLKBUFX2 CLKBUFX4 CLKBUFX8 CLKBUFX12 CLKINVX1 CLKINVX2 CLKINVX4} -file clock.ctstch
clockDesign -specFile clock.ctstch -outDir ./reports/cts
optDesign -postCTS -drv
optDesign -postCTS -hold

setNanoRouteMode -routeWithTimingDriven true -routeWithSiDriven true \
    -drouteFixAntenna true -routeTopRoutingLayer 4 -routeBottomRoutingLayer 1
routeDesign
optDesign -postRoute -drv
optDesign -postRoute -hold
ecoRoute

set fillerCells {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64}
addFiller -cell $fillerCells -prefix ${BLOCK}_FILL -markFixed

# Verify vật lý & Timing
verify_drc -report ./reports/drc.rpt
verifyConnectivity -type all -report ./reports/conn.rpt
timeDesign -postRoute       -outDir ./reports -prefix setup
timeDesign -postRoute -hold -outDir ./reports -prefix hold

# === XUẤT 4 FILE GIAO TIẾP HARD MACRO CHO TẦNG 2 ===
write_lef_abstract $PROJ/macros/${BLOCK}.lef -stripePin -PGpinLayers {Metal3 Metal4} -5.7
do_extract_model   $PROJ/macros/${BLOCK}_slow.lib -view slow_view
do_extract_model   $PROJ/macros/${BLOCK}_fast.lib -view fast_view
streamOut          $PROJ/macros/${BLOCK}.gds -libName DesignLib -units 1000
saveDesign         $PROJ/tier1/${BLOCK}/${BLOCK}_final.enc
exit
```

---

### Chặng 2: Đóng Gói Tầng 2 — Sub-system Macros (`ALU_Array_v3` & `LDM_Group_v3`)

Ở chặng này, **tool sẽ nhận diện 20 khối con là Hard Macro** bằng cách:
1. **Không đọc** `ALU.v` (hay `LUTRAM64_2R1W.v`) trong `read_hdl`.
2. **Nạp** `.lib` và `.lef` đã xuất ở Chặng 1 vào cả `rc` và `encounter`.

#### Bước 2.1 — Synthesis Tầng 2 (`rc`)

```tcl
# syn_tier2.tcl (Ví dụ cho ALU_Array_v3 dùng 20 macro ALU)
set PROJ /mnt/hgfs/exchange/mina_mini_cadence
set GPDK /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045

set_attribute lib_search_path [list $GPDK/timing $PROJ/macros]
set_attribute lef_library     [list $GPDK/gsclib045.lef $PROJ/macros/ALU.lef]
set_attribute hdl_search_path $PROJ/rtl
set_attribute library         {slow.lib fast.lib ALU_slow.lib ALU_fast.lib}

# CHỈ đọc ALU_Array_v3.v (KHÔNG đọc ALU.v -> ALU tự trở thành Hard Macro!)
read_hdl -v2001 ALU_Array_v3.v
elaborate ALU_Array_v3
read_sdc  $PROJ/tier2/ALU_Array_v3/ALU_Array_v3.sdc
synthesize -to_mapped -effort medium
write_hdl -mapped > $PROJ/tier2/ALU_Array_v3/ALU_Array_v3_syn.v
write_sdc         > $PROJ/tier2/ALU_Array_v3/ALU_Array_v3_syn.sdc
exit
```

*(Tương tự cho `LDM_Group_v3`: chỉ đọc `LDM_Group_v3.v`, nạp `LUTRAM64_2R1W_slow.lib`, `LUTRAM64_2R1W_fast.lib`, `LUTRAM64_2R1W.lef`.)*

#### Bước 2.2 — PnR Tầng 2 (`encounter`) — Đặt 20 Macro lưới 4×5 & Xuất Macro Tầng 2

```tcl
# Điểm cốt lõi trong pnr_tier2.tcl:
# 1. Nạp LEF + LIB của macro Tầng 1
set init_lef_file [list $GPDK/gsclib045.lef $PROJ/macros/ALU.lef]
# (Trong mmmc.tcl: thêm $PROJ/macros/ALU_slow.lib vào slow_set, ALU_fast.lib vào fast_set)
init_design

# 2. Floorplan & Đặt 20 macro gọn thành lưới 4x5, chừa halo chống chồng cell
floorPlan -site CoreSite -r 1.0 0.60 15 15 15 15
# Tự động đặt macro hoặc dùng vòng lặp placeInstance theo tọa độ (x, y)
planDesign
addHaloToBlock 4 4 4 4 -allBlock

# 3. Power Plan (Tầng 2 dùng tới Metal6, nối nguồn tới cả blockPin của 20 macro)
addRing -nets {VDD VSS} -type core_rings -follow core \
    -layer {top Metal5 bottom Metal5 left Metal6 right Metal6} \
    -width 2.0 -spacing 1.5 -offset 1.0 \
    -stacked_via_top_layer Metal6 -stacked_via_bottom_layer Metal1
addStripe -nets {VDD VSS} -layer Metal6 -direction vertical \
    -width 1.25 -spacing 1.5 -set_to_set_distance 30 -start_from left -start_x 10 \
    -stacked_via_top_layer Metal6 -stacked_via_bottom_layer Metal1
sroute -connect {blockPin corePin} -layerChangeRange {Metal1 Metal6} -nets {VDD VSS}

# 4. Place -> CTS -> Route (khóa top layer = Metal6 để dành Metal7-9 cho Top) -> Filler
placeDesign
createClockTreeSpec -bufferList {CLKBUFX2 CLKBUFX4 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20} -file clock.ctstch
clockDesign -specFile clock.ctstch -outDir ./reports/cts
optDesign -postCTS -drv
optDesign -postCTS -hold

setNanoRouteMode -routeWithTimingDriven true -routeWithSiDriven true \
    -drouteFixAntenna true -routeTopRoutingLayer 6 -routeBottomRoutingLayer 1
routeDesign
optDesign -postRoute -drv
optDesign -postRoute -hold
ecoRoute
addFiller -cell {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64} -prefix ARR_FILL -markFixed

# 5. Xuất Hard Macro Tầng 2 (nhớ -merge GDS của Tầng 1!)
write_lef_abstract $PROJ/macros/ALU_Array_v3.lef -stripePin -PGpinLayers {Metal5 Metal6} -5.7
do_extract_model   $PROJ/macros/ALU_Array_v3_slow.lib -view slow_view
do_extract_model   $PROJ/macros/ALU_Array_v3_fast.lib -view fast_view
streamOut          $PROJ/macros/ALU_Array_v3.gds -libName DesignLib -units 1000 \
                   -merge [list $PROJ/macros/ALU.gds]
```

---

### Chặng 3: Ghép Tầng 3 — Top-Level Full Chip (`myip_v1_0`)

Tại Tầng 3, toàn bộ chip chỉ gồm **5 Hard Macro** (`2 × LDM_Group_v3`, `1 × ALU_Array_v3`, `1 × MEM1_4096X32`, `1 × MEM2_128X16`) và **~8k–14k standard cells**!

#### Bước 3.1 — Synthesis Top-level (`rc` với `-define USE_GPDK_SRAM`)

```tcl
# syn_top.tcl
set PROJ /mnt/hgfs/exchange/mina_mini_cadence
set GPDK /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045

set_attribute lib_search_path [list $GPDK/timing $PROJ/macros]
set_attribute lef_library [list \
    $GPDK/gsclib045.lef \
    $GPDK/lef/MEM1_4096X32.lef \
    $GPDK/lef/MEM2_128X16.lef \
    $PROJ/macros/LDM_Group_v3.lef \
    $PROJ/macros/ALU_Array_v3.lef \
]
set_attribute library [list \
    slow.lib fast.lib \
    MEM1_4096X32_slow.lib MEM2_128X16_slow.lib \
    LDM_Group_v3_slow.lib LDM_Group_v3_fast.lib \
    ALU_Array_v3_slow.lib ALU_Array_v3_fast.lib \
]
set_attribute hdl_search_path $PROJ/rtl

# Đọc RTL Top-level với -define USE_GPDK_SRAM
# KHÔNG đọc: ALU.v, ALU_Array_v3.v, LUTRAM64_2R1W.v, LDM_Group_v3.v
read_hdl -v2001 -define USE_GPDK_SRAM {
    myip_v1_0.v myip_v1_0_S00_AXI.v CNN_Core_v3.v Datapath_v3.v
    Controller_v3.v ContextDecoder.v ContextRAM.v ParameterLoader_v3.v
    InputLoader.v FeatureReadEngine_v3.v OperandAlign_v3.v
    FusedPool_v3.v WriteBackEngine_v3.v LDM_Readback_v3.v
    LDM_System_v3.v WeightRAM.v BiasRAM.v
}
elaborate myip_v1_0
read_sdc  $PROJ/top/myip_v1_0.sdc
check_design -unresolved
synthesize -to_mapped -effort medium

write_hdl -mapped > $PROJ/top/myip_v1_0_syn.v
write_sdc         > $PROJ/top/myip_v1_0_syn.sdc
exit
```

#### Bước 3.2 — PnR Top-level (`encounter`)

```tcl
# pnr_top.tcl (Tóm tắt các bước cốt lõi ở Top-level)
setMultiCpuUsage -localCpu 1
set init_mmmc_file $PROJ/top/mmmc_top.tcl
set init_top_cell  myip_v1_0
set init_verilog   $PROJ/top/myip_v1_0_syn.v
set init_lef_file  [list \
    $GPDK/gsclib045.lef \
    $GPDK/lef/MEM1_4096X32.lef \
    $GPDK/lef/MEM2_128X16.lef \
    $PROJ/macros/LDM_Group_v3.lef \
    $PROJ/macros/ALU_Array_v3.lef \
]
set init_pwr_net VDD
set init_gnd_net VSS
init_design

setAnalysisMode -analysisType onChipVariation -cppr both
floorPlan -site CoreSite -r 1.0 0.55 20 20 20 20

# Đặt 5 Hard Macro (dùng placeInstance theo tọa độ floorplan mục 2.3 hoặc planDesign)
planDesign
addHaloToBlock 10 10 10 10 -allBlock

# Power Plan Top-level (dùng Metal7/Metal8 cho Core Ring & Stripes)
globalNetConnect VDD -type pgpin -pin VDD -all
globalNetConnect VSS -type pgpin -pin VSS -all
applyGlobalNets
addRing -nets {VDD VSS} -type core_rings -follow core \
    -layer {top Metal7 bottom Metal7 left Metal8 right Metal8} \
    -width 4 -spacing 2 -offset 2 \
    -stacked_via_top_layer Metal8 -stacked_via_bottom_layer Metal1
addStripe -nets {VDD VSS} -layer Metal8 -direction vertical \
    -width 2 -spacing 2 -set_to_set_distance 60 -start_from left -start_x 20 \
    -stacked_via_top_layer Metal8 -stacked_via_bottom_layer Metal1
sroute -connect {blockPin corePin} -layerChangeRange {Metal1 Metal8} -nets {VDD VSS}

# Place -> CTS -> Route (cho phép tới Metal8) -> Filler
setPlaceMode -timingDriven true -congEffort medium
placeDesign
createClockTreeSpec -bufferList {CLKBUFX2 CLKBUFX4 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20} -file clock.ctstch
clockDesign -specFile clock.ctstch -outDir ./reports/cts
optDesign -postCTS -drv
optDesign -postCTS -hold

setNanoRouteMode -routeWithTimingDriven true -routeWithSiDriven true \
    -drouteFixAntenna true -routeTopRoutingLayer 8 -routeBottomRoutingLayer 1
routeDesign
optDesign -postRoute -drv
optDesign -postRoute -hold
ecoRoute
addFiller -cell {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64} -prefix TOP_FILL -markFixed
```

---

### Chặng 4: Signoff, Merge GDSII & Xuất Ảnh Báo Cáo

```tcl
# 1. Kiểm tra vật lý (Signoff Physical Verification)
verify_drc           -report ./reports/drc_final.rpt
verifyGeometry       -report ./reports/geometry_final.rpt
verifyConnectivity   -type all -report ./reports/connectivity_final.rpt
verifyProcessAntenna -report ./reports/antenna_final.rpt

# 2. Phân tích Timing 2-corner (Setup slow 125C / Hold fast 0C) & Công suất
timeDesign -postRoute       -outDir ./reports -prefix final_setup
timeDesign -postRoute -hold -outDir ./reports -prefix final_hold
report_timing        > ./reports/worst_setup.rpt
report_timing -early > ./reports/worst_hold.rpt
report_power         -outfile ./reports/power_final.rpt
summaryReport -noHtml -outfile ./reports/design_summary.rpt

# 3. Xuất bộ Deliverables cuối cùng & Merge GDSII đa tầng
saveNetlist ./output/myip_v1_0_final.v
write_sdf   ./output/myip_v1_0_final.sdf
write_sdc   ./output/myip_v1_0_final.sdc
defOut      ./output/myip_v1_0_final.def
streamOut   ./output/myip_v1_0_final.gds -libName DesignLib -units 1000 \
            -merge [list $PROJ/macros/LDM_Group_v3.gds $PROJ/macros/ALU_Array_v3.gds]
saveDesign  ./output/myip_v1_0_final.enc
```

---

## 5. Bảng Kiểm Tra Lỗi Thường Gặp trên Cadence EDI 13.10 (VM CentOS 6)

| Vấn đề gặp phải | Nguyên nhân | Cách xử lý đã kiểm chứng |
| :--- | :--- | :--- |
| `rc` bị treo khi chạy script | Command-line editor đợi TTY | Luôn chạy `rc -bg -nogui -files ... < /dev/null` |
| `encounter` crash `libQtGui.so.4` | Lỗi Qt GUI trên CentOS 6 32-bit | Chạy PnR bằng `encounter -nowin`; chỉ mở GUI cuối cùng để `restoreDesign` + `dumpToGIF` |
| Hết dung lượng ghi file tạm | Ổ đĩa ảo `/` chỉ còn 26 MB | Đặt `export TMPDIR=/mnt/hgfs/exchange/.../tmp` |
| `ERROR (NRDB-955)` ở `routeDesign` | `-routeBottomRoutingLayer 2` đụng dây clock Metal1 | Đổi sang `-routeBottomRoutingLayer 1` |
| `ERROR (ENCTCM-48)` ở `addStripe` | EDI 13.10 không hỗ trợ `-start_offset` | Dùng `-start_x <giá trị>` |
| `ERROR (ENCTCM-48)` ở `report_power` | EDI 13.10 không cho dùng dấu `>` | Dùng `report_power -outfile <file>` |
| `ERROR (ENCOAX-142)` OpenAccess | `OA_HOME` trỏ sang IC615 | Bỏ qua an toàn — không ảnh hưởng flow LEF/DEF/GDS |
| `MEM1/MEM2` chỉ có `_slow.lib` | GPDK045 EXAMPLES không có `_fast.lib` cho SRAM | Dùng `MEM1_4096X32_slow.lib` cho cả 2 view trong `mmmc.tcl` (ghi chú rõ trong báo cáo) |

---

## 6. Tiêu Chí Nghiệm Thu (Signoff Checklist)

- [ ] **Chặng 0**: `iverilog -g2001` & `tb_core_smoke.sv` **PASS** *(Đã đạt)*
- [ ] **Chặng 1**: `ALU` & `LUTRAM64_2R1W` đạt 0 DRC, 0 Connectivity, Setup/Hold MET, xuất đủ `.lef / _slow.lib / _fast.lib / .gds`
- [ ] **Chặng 2**: `ALU_Array_v3` & `LDM_Group_v3` đặt đủ 20 macro không overlap, 0 DRC, Setup/Hold MET, xuất đủ abstract & GDS
- [ ] **Chặng 3 & 4**: Top `myip_v1_0` đạt **0 DRC**, **0 Geometry**, **0 Connectivity**, **0 Antenna**, **Setup WNS ≥ 0 ns (125 °C)**, **Hold WNS ≥ 0 ns (0 °C)**, xuất đủ `myip_v1_0_final.gds` (đã merge) + ảnh GUI Encounter.
