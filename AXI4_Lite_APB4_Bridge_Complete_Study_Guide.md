# AXI4-Lite to APB4 Bridge — Final Project Study and RTL Interview Guide

> **Repository:** [metlapranathi/AXI4_Lite_APB4_Bridge](https://github.com/metlapranathi/AXI4_Lite_APB4_Bridge)  
> **Revision basis:** Final local RTL and testbench checked on **10 December 2026**. The local RTL and testbench were compared with the GitHub raw files using SHA-256 and reported `EXACT MATCH`. The latest Icarus Verilog regression completed with `ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED`; simulation finished at `1010000 (1ps)`, which is **1010 ns** at the testbench's 1 ns / 1 ps timescale.  
> **Purpose:** This is the main study reference for understanding the AXI4-Lite to APB4 bridge, tracing its RTL, explaining the testbench and APB responder, interpreting the 13 GTKWave captures, debugging transaction problems, and preparing for fresher RTL Design Engineer interviews.

> **Source of truth:** The current `rtl/axi_apb_bridge.sv` and `tb/axi_apb_bridge_tb.sv` are authoritative. This guide describes the revision that was compiled and tested on 10 December 2026. It does not replace the source files. Protocol requirements, implemented RTL behavior, behavior checked by the testbench, and future improvements are identified separately.
>
> **How to study:** First understand Sections 1–5. Then keep the RTL open while following Section 6. Read the testbench and test matrix in Sections 7–8. Use Section 9 to inspect the actual waveform evidence. Finish with the limitations, interview questions, memory sheet, and whiteboard exercises.

---

## Contents

1. Project overview and verified results
2. Protocol foundations: AMBA, AXI4-Lite, and handshakes
3. APB4 foundations
4. Architecture, interface, buffers, and FSM
5. Request acceptance, arbitration, and clock-cycle examples
6. Understanding the RTL block by block
7. Understanding the testbench and APB peripheral model
8. Directed verification matrix and actual results
9. Simulation, VCD, and GTKWave waveform review
10. Debugging method and common RTL/testbench mistakes
11. Design limitations and recommended improvements
12. RTL interview questions and model answers
13. Final revision sheet, self-test, and whiteboard practice

---

# 1. Project overview and verified results

## 1.1 What does this project do?

The project implements a compact **AXI4-Lite to APB4 bridge** in SystemVerilog. It accepts memory-mapped read and write requests from an AXI4-Lite manager, stores the request information needed across clock cycles, performs the corresponding APB transfer, waits for the peripheral to complete the transfer, and returns the result through the appropriate AXI response channel.

The key problem is that AXI4-Lite and APB4 do not use the same transaction timing model:

- AXI4-Lite has five independent channels. Each channel uses a `VALID` / `READY` handshake.
- APB4 has an ordered `SETUP` phase followed by an `ACCESS` phase.
- APB `PREADY` can extend ACCESS through wait cycles.
- AXI write address and write data can be accepted independently.
- AXI responses must remain available until the receiver accepts them.

The bridge coordinates those differences.

### Central transaction sequence

```text
AXI request
    |
    v
VALID / READY handshake
    |
    v
Capture accepted address / data / byte strobes
    |
    v
Select read or write operation
    |
    v
APB SETUP
PSEL=1, PENABLE=0
    |
    v
APB ACCESS
PSEL=1, PENABLE=1
    |
    +---- PREADY=0: remain in ACCESS and hold transfer stable
    |
    +---- PREADY=1: APB transfer completes
                         |
                         v
                 Capture PRDATA / PSLVERR
                         |
                         v
                 Generate AXI response
                         |
                         v
                 Hold response until handshake
```

A useful summary is:

**CAPTURE → TRANSLATE → WAIT → RESPOND**

## 1.2 Why a bridge is needed

A processor or AXI interconnect may need to access simple peripheral registers such as UART, GPIO, timers, and control/status registers. AXI4-Lite is useful for memory-mapped control transactions, while APB offers a simpler peripheral transfer mechanism.

The protocols cannot be connected by simply wiring similarly named signals together. The bridge must:

1. Recognize when the AXI manager has actually transferred a request.
2. Preserve the accepted address, data, and write strobes.
3. Wait until all required pieces of a write are available.
4. Generate APB SETUP and ACCESS phases in the correct order.
5. Hold the APB transfer during wait states.
6. Capture read data and error status on the APB completion edge.
7. Return the result on the correct AXI response channel.
8. Hold the response if the AXI manager is not ready.

## 1.3 Project summary

| Item | Current project |
|---|---|
| Project | AXI4-Lite to APB4 Bridge |
| RTL language | SystemVerilog |
| Main controller | Five-state finite-state machine |
| AXI side | AW, W, B, AR, and R channels |
| APB side | Address, write data, byte strobes, direction, select, enable, ready, read data, and error |
| Default address width | 32 bits |
| Default data width | 32 bits |
| Current testbench configuration | 32-bit address and 32-bit data |
| Write buffering | One-entry AW address buffer and one-entry W data/strobe buffer |
| Read buffering | One-entry AR address buffer |
| APB concurrency | One active APB transfer at a time |
| Verification style | Directed, self-checking SystemVerilog testbench |
| APB model | Programmable read-data, wait-state, and error responder |
| Simulator | Icarus Verilog (`iverilog` / `vvp`) |
| Waveform viewer | GTKWave |
| Waveform format | VCD |
| Latest verified date | 10 December 2026 |

The RTL declares `ADDR_WIDTH` and `DATA_WIDTH` parameters. The currently recorded regression verifies the 32-bit / 32-bit configuration. Parameter declarations alone do not prove that every possible width or parameter combination has been tested.

## 1.4 What the project demonstrates

- SystemVerilog RTL with sequential and combinational logic.
- A five-state FSM with explicit APB phases and AXI response states.
- AXI `VALID` / `READY` handshake detection.
- Independent write-address and write-data acceptance.
- One-entry request buffering.
- Same-cycle, AW-first, and W-first write request handling.
- Read-address capture.
- Write-priority arbitration when a complete write and read request are accepted together.
- APB SETUP and ACCESS sequencing.
- APB wait-state handling through `PREADY`.
- AXI `WSTRB` to APB `PSTRB` forwarding on writes.
- `PSTRB=0` on APB reads.
- APB error propagation to AXI `SLVERR`.
- B-channel and R-channel response retention under tested backpressure.
- Reset cancellation of a stalled APB transfer and subsequent recovery.
- Directed self-checking verification and APB transaction logging.
- Waveform generation and inspection with GTKWave.

## 1.5 Verified results from the latest run

The latest WSL regression used the active local RTL and testbench. The source files were also checked against their GitHub copies using SHA-256; both comparisons returned `EXACT MATCH`.

| Check | Latest result |
|---|---|
| RTL compile with `iverilog -g2012 -Wall` | Successful |
| Testbench compile | Successful |
| Simulation exit | Successful |
| Final testbench message | `ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED` |
| `$finish` location | `tb/axi_apb_bridge_tb.sv:705` |
| Reported finish time | `1010000 (1ps)` |
| Equivalent duration | 1010 ns |
| Current VCD | `sim_results/axi_apb_bridge_wave.vcd` |
| VCD timescale | 1 ps |
| GTKWave evidence | 13 PNG screenshots |

This PASS result means the implemented directed checks completed without reporting a failure in that run. It does **not** prove all possible AXI/APB timing combinations, every parameter configuration, or complete AMBA protocol compliance.

## 1.7 What changed from the earlier AXI study-guide revisions

The earlier, longer study guide was useful for its detailed protocol explanations and RTL walkthrough, but it described an older implementation and testbench. The shorter saved guide was based on a 3 December revision and did not include the later waveform review. This final guide is aligned with the 10 December project snapshot.

| Area | Earlier guide / older revision | Final revision described here |
|---|---|---|
| APB read strobes | The old output assignment forwarded the stored WSTRB unconditionally | PSTRB is selected from WSTRB for writes and driven low for reads |
| AXI READY logic | Earlier ARREADY depended on live AWVALID/WVALID inputs | AWREADY/WREADY/ARREADY depend on registered FSM state and buffer-valid flags |
| Read buffering | Earlier read-valid bookkeeping was not a reliable persistent pending-read flag | The final AR buffer flag retains a read accepted while a write has priority |
| AW/W arrival | Earlier bench had fewer split-channel cases | Current bench covers same-cycle, AW-first, and W-first writes |
| Partial strobes | Earlier guide did not include the final set of partial-strobe checks | Current regression includes `0101` and `1010` write strobes |
| APB wait-state checks | Earlier guide described a narrower wait-state test | Current bench checks APB phase behavior and payload stability during waits |
| Response backpressure | Earlier guide said multi-cycle response stalls were not tested | Current bench holds BREADY and RREADY low for three cycles and checks response stability |
| Reset coverage | Earlier guide did not include the final in-flight reset recovery case | Current bench checks reset during stalled ACCESS and a successful later transaction |
| VCD location | Earlier commands used `sim/` | Current testbench writes `sim_results/axi_apb_bridge_wave.vcd` |
| Simulation finish | Earlier log ended at testbench line 638 | Latest local run ended at line 705 and 1010 ns |
| Waveform evidence | Earlier guide intentionally omitted waveform inspection | Current project includes 13 GTKWave screenshots and the VCD |

The final local files were checked against the GitHub copies using SHA-256. The comparisons reported `EXACT MATCH` for both source files:

- `rtl/axi_apb_bridge.sv`: `2fc9be50837fd2ffe7115ec92e6ba53075f0c44a9c5e83e4f90212ec31a6c134`
- `tb/axi_apb_bridge_tb.sv`: `f2b9a041203fe627bef86c3c9c21d1ba5ffaf16500cf8fae7523e0b00e7ceef8`

Use this final guide for studying the current project. Keep the older study-guide copy as historical material only; do not mix its old source expressions, simulation paths, test matrix, or finish line into the final project explanation.

## 1.6 Important distinction: implemented versus verified

These terms should not be used interchangeably.

- **Implemented** means the behavior is present in the RTL.
- **Stimulated** means the testbench applied the relevant input sequence.
- **Checked** means the testbench compared an observed value or behavior against an expected result.
- **Verified in this regression** means the relevant check ran and passed in the recorded simulation.
- **Not established** means the current regression does not prove the property exhaustively or does not include a dedicated check for it.

For example, the RTL contains parameter declarations, but the current AXI bridge regression tests only the 32-bit address / 32-bit data configuration. The design is written in a synthesizable RTL style, but this project run does not include synthesis, timing, area, or power reports.

---

# 2. Protocol foundations: AMBA, AXI4-Lite, and handshakes

## 2.1 What is AMBA?

AMBA means **Advanced Microcontroller Bus Architecture**. It is a family of Arm interface and protocol specifications for communication between hardware blocks. AXI and APB are different members of the AMBA family and serve different interface needs.

- AXI is intended for memory-mapped interconnects with flexible channel timing and higher-performance transaction handling.
- APB is a simpler synchronous peripheral interface used for lower-bandwidth control and status access.

Official overview: [Arm AMBA specifications](https://www.arm.com/architecture/system-architectures/amba/amba-specifications).

## 2.2 AXI4 versus AXI4-Lite

AXI4 is a memory-mapped protocol that supports burst transactions and a richer set of transaction features. AXI4-Lite is a simplified memory-mapped subset intended primarily for simpler accesses such as peripheral registers.

Important AXI4-Lite properties:

- It retains the five-channel AXI organization.
- It retains the `VALID` / `READY` handshake model.
- Transactions are single-beat; full AXI4 burst operation is not part of AXI4-Lite.
- Standard AXI4-Lite data widths are 32 or 64 bits.
- Write strobes identify enabled byte lanes on the write data channel.
- Exclusive-access transactions are not part of AXI4-Lite.

The current bridge testbench uses a 32-bit address and 32-bit data configuration. The RTL uses parameters, but the recorded simulation does not establish 64-bit operation.

Do not call this a full AXI4 bridge. It is specifically an **AXI4-Lite to APB4** bridge.

## 2.3 The five AXI channels

AXI divides read and write activity into five independent channels.

| Channel | Full name | Purpose | VALID source | READY source |
|---|---|---|---|---|
| AW | Write Address | Transfers the write address | AXI manager/master | AXI subordinate/bridge |
| W | Write Data | Transfers write data and byte strobes | AXI manager/master | AXI subordinate/bridge |
| B | Write Response | Returns write status | AXI subordinate/bridge | AXI manager/master |
| AR | Read Address | Transfers the read address | AXI manager/master | AXI subordinate/bridge |
| R | Read Data / Response | Returns read data and status | AXI subordinate/bridge | AXI manager/master |

Memory aid:

```text
WRITE:  AW + W  ---> B
READ:   AR      ---> R
```

This is a logical transaction relationship. It does not mean all channel events must happen on the same clock edge.

## 2.4 The `VALID` / `READY` handshake

The fundamental handshake condition is:

```systemverilog
handshake = VALID && READY;
```

A transfer is accepted at the active rising clock edge where both `VALID` and `READY` are high.

Consider these cases:

| VALID | READY | Transfer accepted at this edge? | Explanation |
|---:|---:|---|---|
| 0 | 0 | No | No item is being offered and receiver is not ready |
| 0 | 1 | No | Receiver is ready, but no item is offered |
| 1 | 0 | No | Item is offered but has not been accepted |
| 1 | 1 | Yes | Both sides agree to transfer at the active edge |

If a source asserts `VALID` while `READY=0`, it must keep `VALID` asserted and keep the associated payload stable until the handshake occurs. The receiver may assert `READY` before or after seeing `VALID`.

The handshake is synchronous. It is not an asynchronous two-signal handshake; the transfer is recognized at the active clock edge.

### Example: AW handshake

```text
AWVALID:  ____/--------------------
AWREADY:  ____________/------------
                       ^
                  handshake edge
```

The address is accepted on the rising edge where AWVALID and AWREADY are both high. Seeing AWVALID rise is not sufficient evidence that the address has transferred.

## 2.5 AXI interface combinational-path rule

AXI interface design rules prohibit combinational paths from an interface input to an interface output. This avoids timing loops and difficult interface timing dependencies between connected components.

This matters when reviewing READY logic. The current RTL generates AWREADY, WREADY, and ARREADY from the registered FSM state and request-buffer valid flags. They do not depend combinationally on the live AWVALID, WVALID, or ARVALID inputs.

This is an improvement over the earlier RTL version described in the old study guide, where ARREADY depended on live AWVALID and WVALID inputs. Do not repeat the old finding as though it still describes the final revision.

## 2.6 Write address, write data, and byte strobes

The write transaction has two independent request channels:

- `AWADDR` identifies the address to be written.
- `WDATA` carries the write data value.
- `WSTRB` identifies which byte lanes of WDATA are valid.

For a 32-bit data bus, there are four byte lanes:

| Strobe bit | Enabled data byte |
|---|---|
| `WSTRB[0]` | `WDATA[7:0]` |
| `WSTRB[1]` | `WDATA[15:8]` |
| `WSTRB[2]` | `WDATA[23:16]` |
| `WSTRB[3]` | `WDATA[31:24]` |

Examples:

- `WSTRB = 4'b1111`: all four byte lanes are enabled.
- `WSTRB = 4'b0101`: byte lanes 2 and 0 are enabled.
- `WSTRB = 4'b1010`: byte lanes 3 and 1 are enabled.
- `WSTRB = 4'b0001`: only the low byte is enabled.

Strobes are transaction information. A bridge must preserve them when translating the AXI write into an APB4 write.

## 2.7 Independent AW and W channels

Do not treat an AXI write as one combined pulse. AW and W are independent channels, so a manager can transfer them in different cycles.

### Same-cycle AW and W

Both channels handshake on the same edge. The bridge captures the address, data, and strobe together and recognizes that a complete write is available.

### AW-first

The address handshakes first. The bridge stores AWADDR and marks the address buffer valid. It waits for WDATA/WSTRB. When W later handshakes, the write is complete and can start.

### W-first

The data and strobe handshake first. The bridge stores WDATA/WSTRB and marks the data buffer valid. It waits for AWADDR. When AW later handshakes, the write is complete and can start.

The general hardware pattern is:

**input handshake → capture into registers → use saved values later**

After a handshake, the AXI manager is allowed to present another request. The bridge must use the saved address, data, and strobe values for the APB transfer rather than depending on the original live AXI input signals to remain unchanged.

## 2.8 AXI read channel

A read request uses the AR channel:

1. The manager presents `ARADDR` and asserts `ARVALID`.
2. The bridge asserts `ARREADY` when it can accept a read address.
3. The read address transfers at a rising edge where `ARVALID && ARREADY` are both high.
4. The bridge stores ARADDR and performs an APB read.
5. After APB completion, the bridge presents `RDATA`, `RRESP`, and `RVALID`.
6. The manager accepts the response at a rising edge where `RVALID && RREADY` are both high.

If `RVALID=1` while `RREADY=0`, the response is pending. The bridge must keep RVALID asserted and preserve RDATA and RRESP until the handshake.

## 2.9 AXI response codes

The two-bit AXI response field has four common encodings:

| Response | Value | Meaning |
|---|---|---|
| OKAY | `2'b00` | Normal successful response |
| EXOKAY | `2'b01` | Exclusive-access response in protocols that support it |
| SLVERR | `2'b10` | Subordinate/slave error |
| DECERR | `2'b11` | Decode error |

The current bridge uses:

```text
PSLVERR = 0  →  AXI OKAY  (2'b00)
PSLVERR = 1  →  AXI SLVERR (2'b10)
```

This mapping is implemented for both B and R responses. The design does not implement a separate address-decode error path that returns DECERR.

## 2.10 AXI backpressure

Backpressure occurs when the source presents a valid item but the receiver is not ready.

For the write response:

```text
BVALID = 1
BREADY = 0
```

The bridge has a write response ready, but the manager has not accepted it. The bridge must retain BVALID and BRESP.

For the read response:

```text
RVALID = 1
RREADY = 0
```

The bridge must retain RVALID, RDATA, and RRESP.

The current RTL uses separate response FSM states and the testbench deliberately stalls B and R responses for multiple clock cycles to check retention and stability.

---

# 3. APB4 foundations

## 3.1 What is APB?

APB means **Advanced Peripheral Bus**. It is a synchronous, simple, non-pipelined peripheral interface commonly used for low-bandwidth control and status register accesses.

APB is simpler than AXI, but its phase sequencing still has strict timing rules. The bridge must generate SETUP before ACCESS and must wait for the completer to assert PREADY.

Official reference: [Arm AMBA APB Protocol Specification, IHI0024](https://support.arm.com/documentation/ihi0024/e/?sc_lang=en).

## 3.2 APB signals used by this project

| Signal | Direction at bridge | Purpose |
|---|---|---|
| `PADDR` | Output | Peripheral address |
| `PWDATA` | Output | Write data from the bridge |
| `PSTRB` | Output | APB4 byte-lane write strobes |
| `PWRITE` | Output | `1` for write, `0` for read |
| `PSEL` | Output | Selects/activates the APB transfer |
| `PENABLE` | Output | Distinguishes ACCESS from SETUP |
| `PREADY` | Input | Peripheral indicates completion |
| `PRDATA` | Input | Read data returned by the peripheral |
| `PSLVERR` | Input | APB error indication |

The bridge exposes a simplified APB4-related interface. It does not expose every optional or integration-specific APB signal. For example, this module does not have a PPROT port, and it uses the shared `clk` and active-high `rst` ports rather than exposing separate standard-named APB clock/reset ports at the module boundary.

Do not claim that the module implements every APB4 signal simply because its downstream interface is described as APB4.

## 3.3 SETUP phase

During SETUP:

```text
PSEL    = 1
PENABLE = 0
```

The bridge selects the peripheral and presents the address and control information for the upcoming access. For a write, write data and strobe information are also driven.

SETUP is not the completion phase. The next phase is ACCESS.

## 3.4 ACCESS phase

During ACCESS:

```text
PSEL    = 1
PENABLE = 1
```

The transfer completes at the rising clock edge where PREADY is high while ACCESS is active.

If PREADY is low, the transfer is extended:

- `PSEL` remains high.
- `PENABLE` remains high.
- `PADDR` remains stable.
- `PWRITE` remains stable.
- Applicable write data and strobe values remain stable.

The requester must not leave ACCESS simply because PREADY is low.

```text
IDLE → SETUP → ACCESS → completion
                    |
                    +-- PREADY=0: remain in ACCESS
                    |
                    +-- PREADY=1: complete transfer
```

The bridge implements this behavior by retaining `ST_APB_ACCESS` until PREADY is sampled high.

## 3.5 APB4 write strobes

APB4 `PSTRB` identifies the active byte lanes of PWDATA. For a 32-bit bus, PSTRB has four bits:

| PSTRB bit | PWDATA byte lane |
|---|---|
| `PSTRB[0]` | `PWDATA[7:0]` |
| `PSTRB[1]` | `PWDATA[15:8]` |
| `PSTRB[2]` | `PWDATA[23:16]` |
| `PSTRB[3]` | `PWDATA[31:24]` |

The bridge forwards the captured AXI WSTRB value to PSTRB for writes.

For an APB read, PSTRB must be low when the APB4 interface includes this signal. The final RTL implements this with a direction-controlled mux:

```systemverilog
pstrb = apb_write_reg ? wstrb_reg : '0;
```

This is an important correction from the older RTL described in the first study guide. The previous unconditional strobe assignment could expose a stale write strobe during a read. The final revision drives PSTRB low for reads, and the testbench checks the APB transfer log for zero read strobes.

## 3.6 APB errors

`PSLVERR` indicates an error on the APB transfer. It is meaningful on the final transfer cycle, when:

```text
PSEL     = 1
PENABLE  = 1
PREADY   = 1
```

The bridge samples PSLVERR when ACCESS completes and maps it to the appropriate AXI response.

An APB error does not guarantee that the peripheral made no change. The peripheral's behavior and side effects are peripheral-specific. The bridge propagates the error indication; it does not roll back peripheral state.

## 3.7 APB responder versus a full peripheral register file

The testbench contains a programmable APB response model. It can supply selected read data, assert an error, and delay PREADY for configured ACCESS cycles. It also logs completed transfers.

It is not a complete memory-mapped register file that stores writes and automatically returns the stored value on a later read. Read data is selected by the test sequence. This distinction matters when describing the verification environment in an interview.

---

# 4. Architecture, interface, buffers, and FSM

## 4.1 High-level architecture

The bridge can be divided conceptually into five cooperating functions:

1. AXI request acceptance.
2. Request storage.
3. Read/write selection and arbitration.
4. APB phase control and completion detection.
5. AXI response generation and retention.

```text
                    AXI4-Lite Manager
                           |
             +-------------+-------------+
             |                           |
          AW / W                         AR
             |                           |
             v                           v
      +-----------------------------------------+
      |       AXI Request Capture Buffers       |
      |                                         |
      |  AW address register + valid flag       |
      |  W data/strobe register + valid flag    |
      |  AR address register + valid flag       |
      +--------------------+--------------------+
                           |
                           v
      +-----------------------------------------+
      |          Read / Write Selection         |
      |       Write priority over pending read  |
      +--------------------+--------------------+
                           |
                           v
      +-----------------------------------------+
      |             Five-State FSM              |
      |                                         |
      | IDLE → APB_SETUP → APB_ACCESS           |
      |                    |                    |
      |                    +→ BRESP / RDATA     |
      +--------------------+--------------------+
                           |
                           v
                     APB4 Interface
                           |
                           v
                   APB Peripheral Model
```

## 4.2 Module parameters and ports

The module is declared with width parameters:

```systemverilog
module axi_apb_bridge #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32
)
```

- `ADDR_WIDTH` controls the width of address ports and address registers.
- `DATA_WIDTH` controls the width of read and write data.
- The write-strobe width is `DATA_WIDTH/8`, one strobe per byte.

The current regression instantiates 32-bit address and 32-bit data widths.

### AXI request and response signals

| AXI channel | Signals used |
|---|---|
| AW | `awaddr`, `awvalid`, `awready` |
| W | `wdata`, `wstrb`, `wvalid`, `wready` |
| B | `bresp`, `bvalid`, `bready` |
| AR | `araddr`, `arvalid`, `arready` |
| R | `rdata`, `rresp`, `rvalid`, `rready` |

### APB signals

| Purpose | Signals |
|---|---|
| Address | `paddr` |
| Write data and byte lanes | `pwdata`, `pstrb` |
| Direction | `pwrite` |
| Phases | `psel`, `penable` |
| Completion | `pready` |
| Read data and error | `prdata`, `pslverr` |

The module uses a single `clk` and synchronous active-high `rst` input.

## 4.3 Five-state finite-state machine

The FSM uses five named states:

| State | Encoding | Meaning | Main behavior |
|---|---:|---|---|
| `ST_IDLE` | `3'd0` | No APB transfer active | Accepts request pieces and selects a complete operation |
| `ST_APB_SETUP` | `3'd1` | APB SETUP | `PSEL=1`, `PENABLE=0` |
| `ST_APB_ACCESS` | `3'd2` | APB ACCESS | `PSEL=1`, `PENABLE=1`; waits for PREADY |
| `ST_BRESP` | `3'd3` | AXI write response | `BVALID=1` until B handshake |
| `ST_RDATA` | `3'd4` | AXI read response | `RVALID=1` until R handshake |

A three-bit state variable can represent up to eight values, so it is sufficient for five states.

The enum declaration makes the code easier to read:

```systemverilog
typedef enum logic [2:0] {
    ST_IDLE       = 3'd0,
    ST_APB_SETUP  = 3'd1,
    ST_APB_ACCESS = 3'd2,
    ST_BRESP      = 3'd3,
    ST_RDATA      = 3'd4
} state_t;
```

## 4.4 State transition summary

| Current state | Condition | Next state |
|---|---|---|
| `ST_IDLE` | Complete write available | `ST_APB_SETUP` |
| `ST_IDLE` | No complete write, read available | `ST_APB_SETUP` |
| `ST_APB_SETUP` | Next rising edge | `ST_APB_ACCESS` |
| `ST_APB_ACCESS` | `PREADY=0` | Remain in `ST_APB_ACCESS` |
| `ST_APB_ACCESS` | `PREADY=1` and write | `ST_BRESP` |
| `ST_APB_ACCESS` | `PREADY=1` and read | `ST_RDATA` |
| `ST_BRESP` | `BREADY=0` | Remain in `ST_BRESP` |
| `ST_BRESP` | `BREADY=1` at rising edge | `ST_IDLE` |
| `ST_RDATA` | `RREADY=0` | Remain in `ST_RDATA` |
| `ST_RDATA` | `RREADY=1` at rising edge | `ST_IDLE` |

The FSM performs one APB transfer at a time. It does not start another APB transaction while it is in SETUP, ACCESS, or an AXI response state.

## 4.5 Request buffers

The bridge uses one-entry buffers for the independent AXI request pieces.

| Register / flag | Purpose |
|---|---|
| `awaddr_reg` | Stores an accepted AXI write address |
| `awaddr_buf_valid` | Marks a stored AW address waiting to be paired with W data |
| `wdata_reg` | Stores accepted AXI write data |
| `wstrb_reg` | Stores accepted AXI write strobes |
| `wdata_buf_valid` | Marks stored write data/strobes waiting to be paired with AW |
| `araddr_reg` | Stores an accepted AXI read address |
| `araddr_buf_valid` | Marks a stored AR address waiting to be serviced |
| `apb_write_reg` | Records whether the active APB transfer is a write or read |
| `bresp_reg` | Stores the AXI write response code |
| `rdata_reg` | Stores APB read data for the AXI R channel |
| `rresp_reg` | Stores the AXI read response code |

A valid flag identifies whether the associated request piece is pending. The data register can retain an old value after its flag is cleared; the flag determines whether that stored value represents an unconsumed request.

## 4.6 Handshake and request-selection signals

The combinational handshake wires are:

```systemverilog
aw_fire = awvalid && awready;
w_fire  = wvalid  && wready;
ar_fire = arvalid && arready;
```

They are not storage elements. They indicate that a request channel is being accepted at the current active edge.

The write-start condition is conceptually:

```systemverilog
write_start = (state == ST_IDLE) &&
              (awaddr_buf_valid || aw_fire) &&
              (wdata_buf_valid || w_fire);
```

The read-start condition is conceptually:

```systemverilog
read_start = (state == ST_IDLE) &&
             (araddr_buf_valid || ar_fire);
```

A complete write is given priority over a pending read. If no complete write starts, an available read can start.

## 4.7 One active APB transfer, with a deferred read case

The bridge is not a general multi-outstanding transaction queue. It has one active APB transfer engine and one-entry request buffers.

However, it can accept a complete write and a read address together when the relevant buffers are empty. The write is selected first. The read address remains in its one-entry AR buffer and is serviced after the write APB transfer and its B response handshake have completed.

That is a specific **write-priority / deferred-read** behavior, not unrestricted queueing of multiple transactions.

---

# 5. Request acceptance, arbitration, and clock-cycle examples

The most important reasoning habit is:

> **Use the pre-edge state to decide which request pieces are accepted. The rising edge captures the accepted information. The post-edge state then determines what the bridge does next.**

## 5.1 READY generation

The final RTL generates request READY outputs from registered state and buffer-valid flags. Conceptually:

```systemverilog
awready = (state == ST_IDLE) && !awaddr_buf_valid;
wready  = (state == ST_IDLE) && !wdata_buf_valid;
arready = (state == ST_IDLE) && !araddr_buf_valid;
```

Important observations:

- READY is only enabled in `ST_IDLE`.
- AWREADY is low while an AW address is already buffered.
- WREADY is low while W data/strobes are already buffered.
- ARREADY is low while a read address is already buffered.
- The equations do not depend combinationally on live VALID inputs.

The bridge can collect a missing half of a split write while remaining in IDLE.

## 5.2 Same-cycle AW and W write

Assume all request buffers are empty and the FSM is in IDLE.

| Event | AW signals | W signals | Internal result |
|---|---|---|---|
| Before edge | `AWVALID=1`, `AWREADY=1` | `WVALID=1`, `WREADY=1` | Both fire conditions are true |
| Rising edge | AW address accepted | W data and strobe accepted | Address and data registers capture both payloads |
| Same edge | `aw_fire=1` | `w_fire=1` | `write_start=1` |
| After edge | AW buffer consumed for active transaction | W buffer consumed for active transaction | FSM enters `ST_APB_SETUP` |
| Following edge | — | — | FSM enters `ST_APB_ACCESS` |

The write-start logic uses both previously buffered pieces and handshakes occurring on the current edge. That is why it supports both simultaneous and split arrival.

## 5.3 AW-first write

Assume the bridge is idle and no AW address is buffered.

**Cycle A — AW arrives**

- The master asserts AWVALID and presents AWADDR.
- AWREADY is high because the state is IDLE and the AW buffer is empty.
- At the rising edge, `aw_fire=1` and AWADDR is captured in `awaddr_reg`.
- `awaddr_buf_valid` becomes one.
- W data is not yet present, so a complete write is not available.
- The bridge remains in IDLE.

**Cycle B — W arrives**

- AWREADY is now low because the AW address is already buffered.
- WREADY remains high because the W buffer is empty.
- WVALID, WDATA, and WSTRB are presented.
- At the rising edge, `w_fire=1`; WDATA and WSTRB are captured.
- The stored AW flag plus the new W handshake satisfy `write_start`.
- The FSM enters APB SETUP.

The APB transaction uses the captured AW address and captured W data/strobe.

## 5.4 W-first write

The sequence is the reverse of AW-first:

**Cycle A — W arrives**

- WVALID is asserted with WDATA and WSTRB.
- WREADY is high because the W buffer is empty.
- At the rising edge, the bridge captures WDATA and WSTRB.
- `wdata_buf_valid` becomes one.
- The bridge remains in IDLE because the address has not arrived.

**Cycle B — AW arrives**

- WREADY is now low because the W buffer already contains data.
- AWREADY remains high because the AW buffer is empty.
- AWVALID and AWADDR are presented.
- At the rising edge, AW fires and the write becomes complete.
- The FSM enters APB SETUP.

The W-first sequence is explicitly exercised by the latest testbench.

## 5.5 Normal read

1. The master asserts ARVALID and presents ARADDR.
2. The bridge asserts ARREADY when the AR buffer is empty and the FSM is idle.
3. The request is accepted on the rising edge where ARVALID and ARREADY are high.
4. The bridge saves the address and marks the AR buffer valid.
5. `read_start` selects the read if no complete write has priority.
6. The bridge sets `apb_write_reg=0` and enters `ST_APB_SETUP`.
7. It enters ACCESS and waits for PREADY.
8. When PREADY is high, it captures PRDATA and the mapped response code.
9. It enters `ST_RDATA` and asserts RVALID.
10. It holds RDATA/RRESP/RVALID until RREADY is accepted.

## 5.6 Simultaneous complete write and read request

The testbench presents AW, W, and AR so that the complete write and read address can be accepted while the FSM is idle.

At the acceptance edge:

- AW and W are captured.
- ARADDR is captured and its valid flag is set.
- `write_start` and `read_start` may both evaluate true.
- The sequential FSM checks the write-start branch first.
- The bridge selects the write and enters APB SETUP.
- The read address remains buffered.

After the write APB transfer completes:

1. The bridge enters `ST_BRESP`.
2. BVALID remains high until BREADY is accepted.
3. After the B handshake, the FSM returns to IDLE.
4. The buffered AR request makes `read_start` true.
5. The bridge starts the APB read.

This test verifies the defined write priority and deferred-read behavior. It does not demonstrate a general multi-entry transaction queue.

## 5.7 APB wait-state example

Suppose the bridge is in `ST_APB_ACCESS` and PREADY is low for two ACCESS cycles.

| ACCESS edge | PSEL | PENABLE | PREADY | FSM result |
|---:|---:|---:|---:|---|
| First | 1 | 1 | 0 | Remains in ACCESS |
| Second | 1 | 1 | 0 | Remains in ACCESS |
| Third | 1 | 1 | 1 | Transfer completes; enter response state |

The testbench's read wait-state configuration records three ACCESS cycles in that scenario. The exact value is generated by the APB model's wait-cycle counter.

## 5.8 B-channel backpressure example

After an APB write completes:

| Rising edge | BVALID | BREADY | Expected behavior |
|---:|---:|---:|---|
| First response edge | 1 | 0 | Hold BRESP and remain in `ST_BRESP` |
| Second response edge | 1 | 0 | Continue holding response |
| Third response edge | 1 | 0 | Continue holding response |
| Acceptance edge | 1 | 1 | B handshake; return to IDLE |

The testbench deliberately holds BREADY low for three clock cycles and checks response stability.

## 5.9 R-channel backpressure example

The same principle applies to the read channel:

| Rising edge | RVALID | RREADY | Expected behavior |
|---:|---:|---:|---|
| First response edge | 1 | 0 | Hold RDATA/RRESP and remain in `ST_RDATA` |
| Second response edge | 1 | 0 | Continue holding response |
| Third response edge | 1 | 0 | Continue holding response |
| Acceptance edge | 1 | 1 | R handshake; return to IDLE |

The testbench checks RVALID, RDATA, and RRESP during the configured stall.

## 5.10 APB error example

When APB completes with `PSLVERR=1`:

- A write captures `BRESP=2'b10` and enters `ST_BRESP`.
- A read captures `RRESP=2'b10`, captures PRDATA, and enters `ST_RDATA`.

The bridge reports the error through AXI `SLVERR`. It does not attempt to undo peripheral state.

## 5.11 Reset during APB ACCESS

The latest testbench asserts reset while the APB transaction is stalled in ACCESS.

At a rising edge where synchronous active-high reset is sampled:

- The FSM returns to IDLE.
- Request-buffer valid flags are cleared.
- Response state is cleared.
- The active APB transfer is cancelled by the state-driven outputs returning inactive.

The testbench then presents a new transaction after reset recovery and checks that the bridge accepts and completes it.

---

# 6. Understanding the RTL block by block

Open `rtl/axi_apb_bridge.sv` while reading this section. Follow the actual source order and identify each signal in the editor. The snippets below show the important logic; they are not a replacement for the complete file.

## 6.1 Module declaration and interface

```systemverilog
module axi_apb_bridge #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32
) (...);
```

The module parameters control the vector widths. `logic` is used for ports and internal variables. The AXI interface is the upstream side; the APB interface is the downstream side.

The module's reset is named `rst` and is active high. It is synchronous because it is checked inside the `always_ff @(posedge clk)` process.

## 6.2 FSM state declaration

```systemverilog
typedef enum logic [2:0] {
    ST_IDLE       = 3'd0,
    ST_APB_SETUP  = 3'd1,
    ST_APB_ACCESS = 3'd2,
    ST_BRESP      = 3'd3,
    ST_RDATA      = 3'd4
} state_t;

state_t state;
```

`state` stores the controller's current phase. The sequential process updates it on clock edges. The combinational block decodes it to generate APB phase outputs and AXI response VALID signals.

When inspecting `dut.state` in GTKWave, decode the values as:

| Value | State |
|---:|---|
| 0 | `ST_IDLE` |
| 1 | `ST_APB_SETUP` |
| 2 | `ST_APB_ACCESS` |
| 3 | `ST_BRESP` |
| 4 | `ST_RDATA` |

## 6.3 Request buffers and valid flags

```systemverilog
logic [ADDR_WIDTH-1:0] awaddr_reg;
logic                  awaddr_buf_valid;

logic [DATA_WIDTH-1:0]   wdata_reg;
logic [DATA_WIDTH/8-1:0] wstrb_reg;
logic                    wdata_buf_valid;

logic [ADDR_WIDTH-1:0] araddr_reg;
logic                  araddr_buf_valid;
```

Each buffer stores information accepted from an AXI channel. The corresponding valid flag indicates whether that request piece is pending.

The write address and write data are buffered separately because their AXI channels are independent. The read address has its own buffer because it may need to wait while a higher-priority write is serviced.

## 6.4 APB direction and response registers

```systemverilog
logic apb_write_reg;
logic [1:0] bresp_reg;
logic [DATA_WIDTH-1:0] rdata_reg;
logic [1:0] rresp_reg;
```

- `apb_write_reg=1` identifies an APB write.
- `apb_write_reg=0` identifies an APB read.
- `bresp_reg` stores the write response code.
- `rdata_reg` stores the APB read data for the AXI R channel.
- `rresp_reg` stores the read response code.

The response registers preserve the results while the AXI manager applies backpressure.

## 6.5 READY output generation

The final RTL computes READY from the current registered state and buffer-valid flags:

```systemverilog
awready = (state == ST_IDLE) && !awaddr_buf_valid;
wready  = (state == ST_IDLE) && !wdata_buf_valid;
arready = (state == ST_IDLE) && !araddr_buf_valid;
```

This lets AW, W, and AR be accepted independently when the bridge is idle and their respective buffers are free.

An important correction from the old study guide is that the final ARREADY expression no longer depends on live AWVALID or WVALID inputs. The READY logic is based on registered state and buffer availability.

## 6.6 AXI response VALID generation

```systemverilog
bvalid = (state == ST_BRESP);
rvalid = (state == ST_RDATA);
```

These outputs are state-decode signals. The bridge remains in the corresponding response state until the receiver is ready, so VALID remains asserted during the tested backpressure interval.

## 6.7 Response payload outputs

```systemverilog
bresp = bresp_reg;
rdata = rdata_reg;
rresp = rresp_reg;
```

The AXI response outputs are driven from stored registers. Their values do not depend on a live APB input once the APB transfer completes and the result has been captured.

## 6.8 APB output selection

The key APB output assignments are:

```systemverilog
paddr   = apb_write_reg ? awaddr_reg : araddr_reg;
pwdata  = wdata_reg;
pstrb   = apb_write_reg ? wstrb_reg : '0;
pwrite  = apb_write_reg;
psel    = (state == ST_APB_SETUP) ||
          (state == ST_APB_ACCESS);
penable = (state == ST_APB_ACCESS);
```

Understand each assignment:

- `PADDR` selects the saved AW address for writes or saved AR address for reads.
- `PWDATA` comes from the saved write-data register.
- `PSTRB` forwards saved WSTRB for writes and is all zero for reads.
- `PWRITE` follows the saved operation direction.
- `PSEL` is high during both SETUP and ACCESS.
- `PENABLE` is high only during ACCESS.

This direction-controlled PSTRB assignment is a correction from the earlier RTL. The old unconditional assignment could leave stale WSTRB visible during reads; the final code masks it to zero.

## 6.9 Handshake wires

```systemverilog
assign aw_fire = awvalid && awready;
assign w_fire  = wvalid  && wready;
assign ar_fire = arvalid && arready;
```

Each `*_fire` is a combinational indication that its channel will be accepted at the active clock edge. These wires do not store the address or data. The corresponding sequential logic performs the capture.

## 6.10 Write-start condition

```systemverilog
assign write_start = (state == ST_IDLE) &&
                     (awaddr_buf_valid || aw_fire) &&
                     (wdata_buf_valid || w_fire);
```

A write starts when the FSM is idle and both required pieces are available.

For same-cycle arrival, the `aw_fire` and `w_fire` terms allow the current handshakes to satisfy the condition. For AW-first, the stored address flag and current W handshake satisfy it. For W-first, the stored data flag and current AW handshake satisfy it.

This is the central reason the RTL can support independent AW/W timing.

## 6.11 Read-start condition

```systemverilog
assign read_start = (state == ST_IDLE) &&
                    (araddr_buf_valid || ar_fire);
```

The read starts when the FSM is idle and either a read address is already buffered or a new AR handshake is occurring on the current edge.

The expression supports a newly accepted read request and a read request that was buffered while a higher-priority write was active.

## 6.12 Synchronous reset

```systemverilog
always_ff @(posedge clk) begin
    if (rst) begin
        state            <= ST_IDLE;
        awaddr_reg       <= '0;
        awaddr_buf_valid <= 1'b0;
        wdata_reg        <= '0;
        wstrb_reg        <= '0;
        wdata_buf_valid  <= 1'b0;
        araddr_reg       <= '0;
        araddr_buf_valid <= 1'b0;
        apb_write_reg    <= 1'b0;
        bresp_reg        <= 2'b00;
        rdata_reg        <= '0;
        rresp_reg        <= 2'b00;
    end else begin
        ...
    end
end
```

This is a synchronous, active-high reset:

- Active high: `rst=1` requests reset.
- Synchronous: the reset branch is evaluated at the rising edge of `clk`.

The reset returns the FSM to IDLE and clears request-valid flags and response state. Do not call this an asynchronous reset or describe the pin as `ARESETn`.

## 6.13 `ST_IDLE`: capturing AW, W, and AR

In IDLE, the bridge checks the channel handshake wires independently.

Conceptually:

```systemverilog
if (aw_fire) begin
    awaddr_reg       <= awaddr;
    awaddr_buf_valid <= 1'b1;
end

if (w_fire) begin
    wdata_reg       <= wdata;
    wstrb_reg       <= wstrb;
    wdata_buf_valid <= 1'b1;
end

if (ar_fire) begin
    araddr_reg       <= araddr;
    araddr_buf_valid <= 1'b1;
end
```

The AW handshake captures the address. The W handshake captures both data and strobes. The AR handshake captures the read address.

The FSM then selects a transaction. The write branch is evaluated before the read branch:

```systemverilog
if (write_start) begin
    apb_write_reg    <= 1'b1;
    awaddr_buf_valid <= 1'b0;
    wdata_buf_valid  <= 1'b0;
    state            <= ST_APB_SETUP;
end else if (read_start) begin
    apb_write_reg    <= 1'b0;
    araddr_buf_valid <= 1'b0;
    state            <= ST_APB_SETUP;
end
```

This establishes write priority when both are ready to start. A read accepted on the same edge as a complete write remains buffered because the write branch is selected; it is consumed later when the FSM returns to IDLE.

The current read-buffer valid flag is meaningful. This is different from the older code described in the old guide, where the ordering of two nonblocking assignments made the read-valid flag ineffective. The final implementation preserves a read accepted while a write starts and clears that flag when the pending read is eventually selected.

## 6.14 Why nonblocking assignment order matters

The sequential logic uses nonblocking assignments (`<=`). The right-hand sides are evaluated using the values available during the current simulation event, and updates are scheduled for the end of the time step.

If a register receives multiple nonblocking assignments in one procedural execution, the last executed assignment to that register takes precedence. That is why request-capture and request-consumption ordering must be understood carefully.

In this final implementation:

- An AR request can be captured on the same edge that a complete write is selected.
- The write branch does not clear the AR valid flag.
- The pending read remains stored while the write and B response are processed.
- When the FSM returns to IDLE, `read_start` can select the buffered AR request and clear its valid flag.

This behavior is important to trace in the simultaneous read/write waveform.

## 6.15 `ST_APB_SETUP`

The SETUP state advances the FSM to ACCESS:

```systemverilog
ST_APB_SETUP: begin
    state <= ST_APB_ACCESS;
end
```

The combinational output block drives:

```text
PSEL    = 1
PENABLE = 0
```

The separate state gives the peripheral one SETUP phase before ACCESS begins.

## 6.16 `ST_APB_ACCESS`

The ACCESS state waits for PREADY. The key structure is:

```systemverilog
ST_APB_ACCESS: begin
    if (pready) begin
        if (apb_write_reg) begin
            bresp_reg <= pslverr ? 2'b10 : 2'b00;
            state     <= ST_BRESP;
        end else begin
            rdata_reg <= prdata;
            rresp_reg <= pslverr ? 2'b10 : 2'b00;
            state     <= ST_RDATA;
        end
    end
end
```

When `pready=0`, no new state is assigned, so the state register holds `ST_APB_ACCESS`. The state-decode outputs therefore keep PSEL and PENABLE high throughout wait cycles.

When PREADY is high:

- For a write, the bridge maps PSLVERR into BRESP and enters `ST_BRESP`.
- For a read, the bridge captures PRDATA, maps PSLVERR into RRESP, and enters `ST_RDATA`.

The result is sampled on the APB completion edge, not merely when ACCESS begins.

## 6.17 `ST_BRESP`

```systemverilog
ST_BRESP: begin
    if (bready)
        state <= ST_IDLE;
end
```

BVALID is high because the state is `ST_BRESP`. If BREADY is low, no state transition occurs and BVALID remains high. BRESP remains driven from `bresp_reg`.

When BREADY is sampled high at a rising edge, BVALID and BREADY complete the response handshake and the FSM returns to IDLE.

## 6.18 `ST_RDATA`

```systemverilog
ST_RDATA: begin
    if (rready)
        state <= ST_IDLE;
end
```

RVALID is high because the state is `ST_RDATA`. If RREADY is low, the FSM stays in the state and the stored RDATA/RRESP remain available. When RREADY is sampled high at a rising edge, the read response handshake completes and the FSM returns to IDLE.

## 6.19 SystemVerilog constructs used

| Construct | Meaning in this project |
|---|---|
| `logic` | Four-state variable type for ports and internal signals |
| `parameter int` | Configurable elaboration-time width value |
| `typedef enum logic [2:0]` | Readable FSM state declaration |
| `always_ff` | Sequential logic for registers and FSM state |
| `always_comb` | Combinational output and control logic |
| `assign` | Continuous assignment for handshake/start conditions |
| `<=` | Nonblocking assignment in sequential logic |
| `task automatic` | Reusable testbench procedure; it does not create synthesizable bridge hardware |

## 6.20 Reset naming and integration note

AXI interface integrations commonly use a reset convention such as active-low `ARESETn`. This project uses a local active-high synchronous input named `rst`.

That does not make the internal design automatically wrong, but an integration wrapper or interface adaptation may be needed if the target subsystem requires a standard external reset name and polarity. In an interview, describe the actual port exactly as implemented.

---

# 7. Understanding the testbench and APB peripheral model

Open `tb/axi_apb_bridge_tb.sv` while studying this section. The testbench is simulation code; it is not part of the synthesizable bridge RTL.

## 7.1 Testbench structure

The testbench:

1. Declares the AXI and APB signals connected to the DUT.
2. Instantiates `axi_apb_bridge` with 32-bit address and data widths.
3. Generates a 10 ns clock.
4. Drives synchronous reset.
5. Provides a controllable APB peripheral response model.
6. Defines reusable tasks for AW, W, AR, B, and R handshakes.
7. Records completed APB transactions in arrays.
8. Checks expected APB transaction fields and AXI responses.
9. Checks APB setup/access sequencing and payload stability during wait states.
10. Includes timeout protection for handshakes/responses.
11. Generates the VCD waveform and prints PASS/FAIL messages.

The DUT is the bridge. The APB model behaves as the APB completer/peripheral. The testbench drives AXI requests and checks what the bridge does on APB and AXI response interfaces.

## 7.2 Clock generation

The testbench uses:

```systemverilog
always #5 clk = ~clk;
```

The clock toggles every 5 ns:

- Half period = 5 ns.
- Full period = 10 ns.
- Rising edges occur every 10 ns after the initial phase.

The bridge's sequential logic updates on `posedge clk`.

## 7.3 Testbench configuration constants

The current testbench uses:

- `ADDR_WIDTH = 32`
- `DATA_WIDTH = 32`
- `STRB_WIDTH = DATA_WIDTH/8`, therefore four strobe bits
- `TIMEOUT_CYCLES = 100`
- `MAX_LOG = 64` APB transfer log entries

The testbench instantiates the DUT with those parameters.

## 7.4 APB peripheral model

The APB model controls:

- `apb_read_data`: data returned by the APB model.
- `apb_error`: whether PSLVERR is asserted.
- `apb_wait_cycles`: configured number of wait cycles before PREADY is asserted.
- `apb_access_count`: count of ACCESS cycles.
- `last_apb_access_cycles`: number of ACCESS cycles in the last completed transfer.

Its combinational logic defaults PREADY low and drives the programmed read data and error value. PREADY is asserted when the bridge is in APB ACCESS and the configured access-cycle count has reached the wait threshold.

The model can therefore demonstrate:

- Immediate APB completion.
- Delayed APB completion through wait states.
- Successful transfers.
- Read and write errors.

It is a controllable responder, not a full register file. It does not automatically store all AXI writes and return those values on later reads.

## 7.5 APB transaction logging

The testbench maintains arrays that record completed APB transfers, including:

- Address.
- Read/write direction.
- Write data.
- Write strobe.
- Read data.
- Error status.

A transfer is logged when APB ACCESS completes. The testbench has a task such as `check_apb_log_entry` to compare a recorded APB operation against the expected address, direction, write payload/strobe, returned read data, and error status.

This is stronger than checking only the final AXI response because it helps verify that the bridge generated the expected APB transaction as well as the expected AXI result.

It is still more precise to describe this as **APB transaction logging with expected-entry checks**, not as a complete APB register-model scoreboard. A full register scoreboard would model peripheral storage semantics, for example by storing writes by address and predicting subsequent read values.

## 7.6 APB SETUP and ACCESS checks

The testbench tracks whether SETUP was observed and whether the transfer is in a wait interval.

It checks the phase relationship:

- SETUP has PSEL high and PENABLE low.
- ACCESS has PSEL high and PENABLE high.
- ACCESS must follow SETUP.
- PSEL and PENABLE remain active during wait states.

## 7.7 Payload stability checks during wait states

When an APB transfer is stalled, the testbench remembers the active transaction fields and checks that they do not change during the wait interval.

Important fields include:

- PADDR.
- PWDATA.
- PSTRB.
- PWRITE.

The check ensures that a bridge does not change the request payload while the APB completer is delaying completion.

For reads, the expected PSTRB value is zero. The APB log checks also validate the read strobe value.

## 7.8 Handshake wait tasks and timeouts

The testbench uses reusable tasks to wait for the AW, W, and AR channel handshakes and for B/R responses. The tasks use a maximum cycle count (100 cycles in the current configuration) and terminate with a clear failure if the expected handshake does not occur within the allowed time.

Timeouts are important because an incorrect READY/VALID condition can otherwise leave a simulation waiting forever.

## 7.9 Write tasks

The testbench has write tasks for different channel arrival orders.

### Same-cycle AW and W write

The task presents AWVALID and WVALID together, waits for both handshakes, and then checks the write response and the completed APB log entry.

### AW-first split write

The task presents AW first, waits for the AW handshake, deasserts AWVALID, and later presents W. Once W is accepted, it checks the response and the APB log.

### W-first split write

The task presents WDATA and WSTRB first, waits for W acceptance, then presents AWADDR later. It checks the final APB write details and B response.

The split tasks are important because a same-cycle-only test would not expose an implementation that incorrectly assumes AW and W are simultaneous.

## 7.10 Read task

The read task:

1. Presents ARADDR with ARVALID.
2. Waits for ARREADY handshake.
3. Deasserts ARVALID after acceptance.
4. Waits for RVALID.
5. Checks RDATA against expected data.
6. Checks RRESP against expected response.
7. Holds RREADY low for the requested stall interval.
8. Checks that RVALID, RDATA, and RRESP remain stable during that interval.
9. Asserts RREADY to complete the response handshake.
10. Checks the corresponding APB transaction log entry.

## 7.11 B-channel response checking

The write response checker waits for BVALID, checks BRESP against the expected code, holds BREADY low for the configured stall cycles, and confirms that BVALID and BRESP remain stable. It then asserts BREADY and completes the handshake.

## 7.12 R-channel response checking

The read response checker performs the equivalent checks for RVALID, RDATA, and RRESP. It verifies that read data and response status do not change during the configured RREADY backpressure interval.

## 7.13 Reset timing in the testbench

The bridge uses synchronous reset, so the testbench must ensure reset is high at a rising edge for the DUT to sample it. The updated testbench drives reset in a controlled clock-relative manner and checks reset during an in-flight APB ACCESS scenario.

The testbench also checks that the bridge can accept a new request after reset recovery.

## 7.14 Self-checking behavior

A self-checking testbench compares expected values/conditions with observed DUT behavior and prints PASS or FAIL messages.

The current AXI testbench includes:

- Expected AXI response checks.
- Expected read-data checks.
- APB transaction logging and expected APB payload comparisons.
- SETUP/ACCESS sequence checks.
- APB payload stability checks during wait states.
- Response stability checks under backpressure.
- Timeout protection.
- Reset cancellation and recovery checks.

It is a directed testbench. It is not a UVM environment and does not implement a full peripheral register-model scoreboard or broad constrained-random traffic.

---

# 8. Directed verification matrix and actual results

The following table reflects the latest 10 December testbench and simulation output, not the earlier versions described in the first study guide.

## 8.1 Scenario matrix

| # | Scenario | Main stimulus | Key behavior checked |
|---:|---|---|---|
| 1 | Reset and idle | Reset asserted, then released | Initial state and inactive APB outputs |
| 2 | Normal write | AW and W together, full strobe | Address/data/strobe capture, APB write, AXI B response |
| 3 | Normal read | AR request | APB read, returned data, AXI R response |
| 4 | AW-first write | AW before W | Address buffering and later pairing with data |
| 5 | W-first write | W before AW, strobe `0101` | Data/strobe buffering and later pairing with address |
| 6 | APB read wait states | Delayed PREADY | ACCESS retention and read completion after wait cycles |
| 7 | APB write wait states | Delayed PREADY, strobe `1010` | Write payload/strobe stability and completion |
| 8 | B-channel backpressure | BREADY low for three cycles | BVALID/BRESP remain stable until accepted |
| 9 | R-channel backpressure | RREADY low for three cycles | RVALID/RDATA/RRESP remain stable until accepted |
| 10 | APB write error | PSLVERR asserted on write completion | BRESP becomes SLVERR |
| 11 | APB read error | PSLVERR asserted on read completion | RRESP becomes SLVERR |
| 12 | Simultaneous read/write | Complete write and AR request together | Write is serviced first; read remains pending and is serviced later |
| 13 | Reset during APB ACCESS and recovery | Reset asserted while transfer is stalled, then new request | In-flight transaction is cancelled; later transaction succeeds |

The simultaneous read/write case contains two APB transactions. The reset case includes cancellation and a later recovery transaction. Therefore the number of completed APB transfers is not the same as the number of top-level test scenarios.

## 8.2 Key directed transaction values

The following values are present in the testbench scenarios and/or the recorded APB transaction output.

| Scenario | Address | Data / expected read data | Strobe / status |
|---|---:|---:|---|
| Normal write | `0x00001000` | `0xDEADBEEF` | `WSTRB=0xF` |
| Normal read | `0x00002000` | `RDATA=0x12345678` | OKAY |
| AW-first write | `0x00002500` | `0x11223344` | `WSTRB=0xF` |
| APB read wait | `0x00002600` | `RDATA=0x87654321` | Delayed PREADY; three ACCESS cycles in the recorded read case |
| W-first write | `0x00002700` | `0x55667788` | `WSTRB=0x5` (`0101`) |
| APB write wait | `0x00002800` | `0x89ABCDEF` | `WSTRB=0xA` (`1010`) |
| B backpressure write | `0x00003000` | `0xCAFEBABE` | BREADY stalled for three cycles |
| R backpressure read | `0x00004000` | `RDATA=0x0BADF00D` | RREADY stalled for three cycles |
| Write with APB error | `0x00004100` | `0xFACECAFE` | PSLVERR=1; BRESP=SLVERR |
| Read with APB error | `0x00004200` | `RDATA=0xFEEDC0DE` | PSLVERR=1; RRESP=SLVERR |
| Simultaneous write | `0x00005100` | `0xA1B2C3D4` | Write selected before pending read |
| Simultaneous read | `0x00005200` | APB read result supplied by model | Serviced after write response |
| Post-reset recovery write | `0x00006200` | `0x1234ABCD` | `WSTRB=0xF` |

For the simultaneous read case, focus on the verified APB transaction order and the expected read completion. Do not infer an unlisted data value from the screenshot filename or from the stale value on the APB model's write-data bus during a read.

## 8.3 Partial byte-strobe checks

Two non-full strobe patterns are exercised:

### `WSTRB = 4'b0101`

Enabled lanes:
- Byte lane 2: `WDATA[23:16]`.
- Byte lane 0: `WDATA[7:0]`.

Disabled lanes:
- Byte lane 3: `WDATA[31:24]`.
- Byte lane 1: `WDATA[15:8]`.

### `WSTRB = 4'b1010`

Enabled lanes:
- Byte lane 3: `WDATA[31:24]`.
- Byte lane 1: `WDATA[15:8]`.

Disabled lanes:
- Byte lane 2: `WDATA[23:16]`.
- Byte lane 0: `WDATA[7:0]`.

The bridge forwards the stored write strobe to APB PSTRB. During reads, PSTRB is zero.

## 8.4 APB wait-state result

The APB responder can hold PREADY low for configured ACCESS cycles.

The recorded read wait-state scenario completes on the third ACCESS cycle after two initial wait cycles. The testbench tracks ACCESS-cycle count and verifies the delayed completion behavior.

The write wait-state scenario also checks that address, direction, write data, and strobe remain stable while completion is delayed.

## 8.5 Response backpressure result

The B and R response scenarios hold the corresponding READY signal low for three cycles.

The testbench checks:

- B channel: BVALID remains high and BRESP remains unchanged until BREADY is asserted.
- R channel: RVALID remains high and RDATA/RRESP remain unchanged until RREADY is asserted.

A response is not a one-cycle pulse. The VALID and payload must remain available until the response handshake.

## 8.6 Error-response result

Two APB error cases are exercised:

- Write error: PSLVERR is asserted on APB write completion, and the bridge returns `BRESP=2'b10`.
- Read error: PSLVERR is asserted on APB read completion, and the bridge returns `RRESP=2'b10`.

The testbench checks the response code and the corresponding APB transaction log entry.

## 8.7 Simultaneous read/write result

A complete write and a read-address request are presented together. The APB log shows the write at address `0x00005100` before the read at `0x00005200`.

The test demonstrates:

1. Write priority.
2. Retention of the pending read address.
3. Completion of the write and its B response.
4. Subsequent service of the buffered read.

It does not demonstrate arbitrary queue depth or unrestricted multiple outstanding AXI transactions.

## 8.8 Reset and recovery result

The testbench asserts reset while APB ACCESS is stalled. It checks that the bridge cancels the in-flight transfer and then accepts a new write after reset recovery. The post-reset recovery write uses address `0x00006200` and data `0x1234ABCD`.

## 8.9 Final simulation output

The latest simulation ended with:

```text
====================================================
 ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED
====================================================
tb/axi_apb_bridge_tb.sv:705: $finish called at 1010000 (1ps)
```

This is the result to quote when describing the 10 December regression. Do not use the older finish line (`638`) or earlier `sim/` paths from the obsolete study guide.

---

# 9. Simulation, VCD, and GTKWave waveform review

This section explains how to reproduce the simulation and how to read the 13 screenshots captured from the latest VCD.

## 9.1 Project directory

The project was developed in WSL at:

```text
/mnt/c/Users/prana/OneDrive/Desktop/RTL_Interview_Prep/AXI4_Lite_APB4_Bridge
```

The main source files are:

```text
rtl/axi_apb_bridge.sv
tb/axi_apb_bridge_tb.sv
```

The testbench writes the current VCD to:

```text
sim_results/axi_apb_bridge_wave.vcd
```

Run the simulation from the project root so the relative VCD path resolves correctly.

## 9.2 Compile the RTL and testbench

From the project root:

```bash
iverilog -g2012 -Wall -s axi_apb_bridge_tb \
  -o sim_results/axi_apb_bridge_sim \
  rtl/axi_apb_bridge.sv tb/axi_apb_bridge_tb.sv
```

Command options:

| Option | Purpose |
|---|---|
| `-g2012` | Enables SystemVerilog 2012 language support |
| `-Wall` | Enables compiler warnings |
| `-s axi_apb_bridge_tb` | Selects the testbench top module |
| `-o sim_results/axi_apb_bridge_sim` | Names the generated simulation executable |

The compile command creates a local executable. It is a generated build output and does not need to be committed to GitHub.

## 9.3 Run the simulation

```bash
vvp sim_results/axi_apb_bridge_sim
```

A successful run ends with:

```text
====================================================
 ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED
====================================================
```

The latest confirmed finish time is 1010 ns.

## 9.4 Save compile and simulation logs

The logs are useful evidence and make later debugging easier. They are optional repository additions; the PNG screenshots and VCD are already present.

Run:

```bash
set -o pipefail

iverilog -g2012 -Wall -s axi_apb_bridge_tb \
  -o sim_results/axi_apb_bridge_sim \
  rtl/axi_apb_bridge.sv tb/axi_apb_bridge_tb.sv \
  2>&1 | tee sim_results/compile.log

vvp sim_results/axi_apb_bridge_sim \
  2>&1 | tee sim_results/simulation.log
```

`set -o pipefail` ensures the pipeline reports a compile/run failure instead of allowing `tee` to hide the earlier command's exit status.

## 9.5 Open the VCD in GTKWave

On a Linux setup where GTKWave is on PATH:

```bash
gtkwave sim_results/axi_apb_bridge_wave.vcd
```

For the WSL + OSS CAD Suite environment used during this project:

```bash
GDK_BACKEND=x11 /home/prana/oss-cad-suite/bin/gtkwave \
  sim_results/axi_apb_bridge_wave.vcd
```

If the display backend needs adjustment, use:

```bash
env -u WAYLAND_DISPLAY /home/prana/oss-cad-suite/bin/gtkwave \
  sim_results/axi_apb_bridge_wave.vcd
```

The VCD is the complete time-based signal-change record. A PNG is a static image of selected signals over one chosen time range.

## 9.6 VCD details

The latest VCD has:

- File: `sim_results/axi_apb_bridge_wave.vcd`
- Timescale: 1 ps
- Testbench scope: `axi_apb_bridge_tb`
- DUT scope: `axi_apb_bridge_tb.dut`
- Total simulated duration: 1,010,000 ps = 1010 ns

The VCD is more flexible than the screenshots because it can be reopened with different signal selections, radix settings, and time ranges.

## 9.7 Recommended waveform signal groups

Keep the signal list readable. A useful common group is:

```text
clk
rst
dut.state
```

Add scenario-specific signals rather than forcing every signal into every screenshot.

### AXI write signals

```text
awaddr
awvalid
awready
wdata
wstrb
wvalid
wready
bresp
bvalid
bready
```

### AXI read signals

```text
araddr
arvalid
arready
rdata
rresp
rvalid
rready
```

### APB signals

```text
paddr
pwdata
pstrb
pwrite
psel
penable
pready
prdata
pslverr
```

### Useful internal signals

```text
dut.awaddr_buf_valid
dut.wdata_buf_valid
dut.araddr_buf_valid
dut.aw_fire
dut.w_fire
dut.ar_fire
dut.write_start
dut.read_start
dut.apb_write_reg
```

Use internal signals to understand how the FSM and request buffers behave. Port-level signals explain what a connected master or peripheral sees; internal signals explain why the bridge produces those outputs.

## 9.8 Radix recommendations

| Signal type | Suggested display |
|---|---|
| Address signals | Hexadecimal |
| Write/read data | Hexadecimal |
| Byte strobes | Binary |
| Response codes | Binary |
| FSM state | Decimal or binary, with state map nearby |
| Single-bit control signals | Binary |

Keep signal names visible. Zoom so individual clock edges and protocol transitions can be identified.

## 9.9 The 13 GTKWave screenshots

All 13 PNG screenshots are saved in `sim_results/`. The time windows below are the approximate capture windows used for the scenario screenshots. The VCD remains the authoritative source if a more exact edge position is required.

| # | Scenario | Approximate time range | Screenshot filename |
|---:|---|---|---|
| 1 | Reset and idle | 0–40 ns | `axi_01_reset_idle.png` |
| 2 | Normal AXI write | 45–85 ns | `axi_02_normal_write.png` |
| 3 | Normal AXI read | 110–145 ns | `axi_03_normal_read.png` |
| 4 | AW-first write | 185–225 ns | `axi_04_aw_first_write.png` |
| 5 | W-first write, strobe 0101 | 270–310 ns | `axi_05_w_first_write_strobe_0101.png` |
| 6 | APB read wait states | 350–390 ns | `axi_06_apb_read_wait_states.png` |
| 7 | APB write wait states, strobe 1010 | 430–470 ns | `axi_07_apb_write_wait_states_strobe_1010.png` |
| 8 | B-channel response backpressure | 490–530 ns | `axi_08_bresp_backpressure.png` |
| 9 | R-channel response backpressure | 580–620 ns | `axi_09_rresp_backpressure.png` |
| 10 | APB write error to AXI SLVERR | 670–710 ns | `axi_10_write_error_to_slverr.png` |
| 11 | APB read error to AXI SLVERR | 730–770 ns | `axi_11_apb_read_error_to_slverr.png` |
| 12 | Simultaneous read/write, write first then read | 790–875 ns | `axi_12_simultaneous_read_write_priority_first_write_then_read.png` |
| 13 | Reset during ACCESS and recovery | 885–985 ns | `axi_13_reset_access_recovery.png` |

## 9.10 How to interpret each screenshot

### Screenshot 1 — Reset and idle

File: `axi_01_reset_idle.png`

Signals include:

```text
clk, rst, dut.state,
awready, wready, arready,
psel, penable
```

Explain:

- Reset is initially asserted and later released.
- The FSM returns to `ST_IDLE`.
- No APB transfer is active in idle.
- PSEL and PENABLE are low when the bridge is idle.
- Request READY signals reflect that the request buffers are empty and available.

### Screenshot 2 — Normal AXI write

File: `axi_02_normal_write.png`

Signals include AW, W, APB write, and B-channel response signals.

Follow the transaction in order:

1. AWVALID/AWREADY handshake.
2. WVALID/WREADY handshake.
3. Capture of address, data, and strobe.
4. `ST_APB_SETUP` with PSEL high and PENABLE low.
5. `ST_APB_ACCESS` with PSEL and PENABLE high.
6. PREADY completion.
7. BVALID/BRESP response.
8. BREADY handshake.

The normal write uses address `0x00001000`, data `0xDEADBEEF`, and a full strobe `1111`.

### Screenshot 3 — Normal AXI read

File: `axi_03_normal_read.png`

Signals include AR, APB read direction, PREADY, PRDATA, and AXI R response.

Explain:

- The AR request is accepted.
- APB PWRITE is low for a read.
- PADDR carries the saved read address.
- ACCESS completes when PREADY is high.
- PRDATA is captured into the read-data register.
- RVALID is asserted with RDATA and RRESP.
- RREADY accepts the response.

The normal read uses address `0x00002000` and expected data `0x12345678`.

### Screenshot 4 — AW-first write

File: `axi_04_aw_first_write.png`

Signals include AW/W request signals, AW/W buffer-valid flags, handshake wires, APB address, and APB phase signals.

Explain:

- AW handshakes first.
- The write-address buffer-valid flag becomes set.
- The bridge stays in IDLE while W data is missing.
- W later handshakes.
- The write-start condition becomes true.
- The bridge begins APB SETUP using the saved address and data.

### Screenshot 5 — W-first write with strobe 0101

File: `axi_05_w_first_write_strobe_0101.png`

Signals include WDATA/WSTRB/WVALID/WREADY, AW signals, both valid flags, APB payload, PSTRB, and APB phases.

Explain:

- WDATA and WSTRB are accepted before AWADDR.
- The data/strobe buffer-valid flag records the pending W piece.
- The bridge waits for AW.
- Once AW handshakes, the write starts.
- PSTRB must match the saved strobe `0101`.

For `0101`, byte lanes 0 and 2 are enabled.

### Screenshot 6 — APB read wait states

File: `axi_06_apb_read_wait_states.png`

Signals include AR, PADDR, PWRITE, PSEL, PENABLE, PREADY, PRDATA, RDATA, RVALID, and RREADY.

Explain:

- APB enters ACCESS.
- PREADY remains low for the configured wait cycles.
- PSEL and PENABLE remain high throughout ACCESS.
- The address and read direction remain stable.
- Completion occurs when PREADY becomes high.
- The bridge returns the expected read data on AXI.

### Screenshot 7 — APB write wait states with strobe 1010

File: `axi_07_apb_write_wait_states_strobe_1010.png`

Signals include AW/W payloads and APB address, write data, strobe, direction, select, enable, ready, and B response.

Explain:

- APB write SETUP precedes ACCESS.
- PREADY is low during the wait interval.
- PADDR, PWDATA, PSTRB, and PWRITE remain stable.
- PSTRB is `1010`, enabling byte lanes 1 and 3.
- The write response is generated after completion.

### Screenshot 8 — B-channel response backpressure

File: `axi_08_bresp_backpressure.png`

Signals include BRESP, BVALID, BREADY, and APB completion signals.

Explain:

- The APB write has completed.
- BVALID is asserted.
- BREADY remains low for three cycles.
- BRESP and BVALID remain stable during the stall.
- The response is accepted when BREADY becomes high.

### Screenshot 9 — R-channel response backpressure

File: `axi_09_rresp_backpressure.png`

Signals include RDATA, RRESP, RVALID, RREADY, and APB completion signals.

Explain:

- The APB read has completed.
- RVALID is asserted with the returned data and response code.
- RREADY remains low for three cycles.
- RDATA, RRESP, and RVALID remain stable during the stall.
- The response is accepted when RREADY becomes high.

### Screenshot 10 — APB write error mapped to AXI SLVERR

File: `axi_10_write_error_to_slverr.png`

Signals include APB write direction, PREADY, PSLVERR, BRESP, BVALID, and BREADY.

Explain:

- The APB write completes with PSLVERR high.
- The bridge samples PSLVERR on the completion edge.
- BRESP is set to `2'b10` (SLVERR).
- The write response is held until BREADY.

### Screenshot 11 — APB read error mapped to AXI SLVERR

File: `axi_11_apb_read_error_to_slverr.png`

Signals include APB read direction, PREADY, PRDATA, PSLVERR, RDATA, RRESP, RVALID, and RREADY.

Explain:

- The APB read completes with PSLVERR high.
- PRDATA is captured.
- RRESP is set to `2'b10` (SLVERR).
- RVALID holds the response until RREADY.

### Screenshot 12 — Simultaneous read/write, write priority

File: `axi_12_simultaneous_read_write_priority_first_write_then_read.png`

Signals include AW/W/AR requests, internal write/read start signals, APB address/direction/phases, and PREADY.

Explain:

- The complete write and read-address request are accepted while idle.
- Write-start has priority in the FSM branch selection.
- APB performs the write first.
- The read address remains buffered.
- After the write response handshake, the APB read is serviced.

This screenshot demonstrates the specific write-priority/deferred-read policy.

### Screenshot 13 — Reset during ACCESS and recovery

File: `axi_13_reset_access_recovery.png`

Signals include AXI write request signals, APB address/data/phases, PREADY, BVALID/BREADY, reset, and FSM state.

Explain:

- A write transaction has entered APB ACCESS.
- The APB transfer is stalled.
- Reset is asserted and sampled at a rising edge.
- The bridge returns to IDLE and deactivates the in-flight APB transfer.
- After reset release, a new request is accepted and completed.

## 9.11 How to read a transaction at the clock edge

For every rising edge, use this sequence:

1. Identify the pre-edge FSM state.
2. Check the request VALID and READY values.
3. Determine which AXI handshakes occur.
4. Identify which request registers capture new values.
5. Observe the post-edge FSM state.
6. Check APB SETUP and ACCESS outputs.
7. Locate the edge where PREADY is high during ACCESS.
8. Check the captured read data or response code.
9. Locate the AXI B or R handshake.

Do not decide that a request was accepted just because VALID is high. The READY value and active clock edge matter.

## 9.12 VCD versus PNG

| VCD | PNG screenshot |
|---|---|
| Contains time-based signal changes | Static image of selected signals |
| Can select different signals later | Signal selection is fixed in the image |
| Can zoom to different time ranges | Time range is fixed in the image |
| Useful for debugging and detailed review | Useful for README evidence, portfolio, and interview explanation |

The VCD is the complete waveform record for the simulation. The screenshots are selected evidence from that VCD.

## 9.13 Intended public repository structure

After the study guide is uploaded under `docs/`, the clean public repository should look like this:

```text
AXI4_Lite_APB4_Bridge/
|-- README.md
|
|-- rtl/
|   `-- axi_apb_bridge.sv
|
|-- tb/
|   `-- axi_apb_bridge_tb.sv
|
|-- sim_results/
|   |-- 13 GTKWave PNG screenshots
|   `-- axi_apb_bridge_wave.vcd
|
`-- docs/
    `-- AXI4_Lite_APB4_Bridge_Complete_Study_Guide.md
```

The compiled executable `sim_results/axi_apb_bridge_sim` is a generated local build output and does not need to be committed. Older testbench backups and the `sim_old/` folder are useful local archives, but they should not be part of the clean public project tree. The current source files, README, study guide, selected waveform screenshots, and VCD are the useful portfolio materials.

---

# 10. Debugging method and common RTL/testbench mistakes

## 10.1 Find the first incorrect event

When a transaction fails, do not immediately edit the final response signal. Trace forward from the earliest request event and find the first point where actual behavior differs from expected behavior.

For a write:

1. Was AW accepted?
2. Was W accepted?
3. Were address, data, and strobes captured correctly?
4. Did `write_start` become true at the right time?
5. Did the FSM enter SETUP?
6. Did SETUP lead to ACCESS?
7. Did APB address/data/strobes remain stable?
8. Did PREADY complete the transfer?
9. Was PSLVERR mapped correctly?
10. Did BVALID/BRESP remain stable until BREADY?

For a read:

1. Was AR accepted?
2. Was ARADDR stored correctly?
3. Did the FSM select read direction?
4. Did PADDR use the saved AR address?
5. Did APB remain in ACCESS until PREADY?
6. Was PRDATA sampled on the completion edge?
7. Was PSLVERR mapped into RRESP?
8. Did RVALID/RDATA/RRESP remain stable until RREADY?

## 10.2 Common bridge mistakes

### Assuming AW and W always arrive together

A same-cycle-only test can pass even if the bridge fails for separate AW/W timing. Use separate address and data buffers and test same-cycle, AW-first, and W-first cases.

### Using live AXI payload after the handshake

Once a handshake has occurred, the master may move on to another request. The bridge must use captured address/data/strobe registers for the APB transaction.

### Leaving APB ACCESS when PREADY is low

That terminates a transfer before the completer has accepted it. The FSM must remain in ACCESS until PREADY is high.

### Changing APB payload during wait states

The peripheral may sample the transfer over multiple cycles. Address, direction, and applicable write data/strobe information must remain stable throughout the ACCESS wait interval.

### Treating BVALID or RVALID as a one-cycle pulse

The AXI response must remain pending until VALID and READY are high together at a rising edge. A low READY must not cause the bridge to drop the response.

### Forwarding a stale write strobe on a read

For APB4 reads, PSTRB must be zero when present. The final RTL uses a direction-controlled mux to drive zero during reads. The earlier unconditional assignment has been corrected.

### Creating a combinational input-to-output path in READY logic

The earlier ARREADY logic depended on live AWVALID/WVALID inputs. The final READY generation depends on FSM state and buffer-valid flags, avoiding that combinational dependency. Do not reintroduce the older expression.

### Clearing a pending read when a write has priority

If read and complete write requests are accepted together, the read address must remain buffered while the write is serviced. It should be consumed only when the read actually starts.

### Confusing a testbench transaction log with a full register scoreboard

The APB log checks completed transactions against expected values. It is not a full model of peripheral storage semantics. Do not claim that a write is stored in a reference register array and automatically checked by a later read unless that model is added.

## 10.3 Common testbench mistakes

- Driving reset at the same active edge where the DUT samples it can create a simulation race. Use a consistent clock-relative stimulus convention.
- A `wait` with no timeout can leave a simulation hanging when a handshake never occurs.
- Checking only AXI response data can miss an incorrect APB address or write strobe.
- Printing a transaction log is not equivalent to automatically comparing it with expected values.
- Holding READY low only until a response appears does not test multi-cycle backpressure. Hold it low across rising edges and check VALID/payload stability.
- Testing only full write strobes does not exercise partial-byte behavior.
- A test name does not prove the contents of the test. Read its stimulus and checks.

## 10.4 Debug checklist for a failed APB wait-state test

At the first stalled ACCESS edge, inspect:

- `dut.state` should equal `ST_APB_ACCESS`.
- PSEL should be high.
- PENABLE should be high.
- PREADY should be low.
- PADDR should remain unchanged.
- PWRITE should remain unchanged.
- PWDATA and PSTRB should remain unchanged for writes.

At the completion edge, PREADY should be high while PSEL and PENABLE remain high. After that edge, the FSM should move into the appropriate AXI response state.

## 10.5 Debug checklist for a failed response backpressure test

For B-channel:

- BVALID must remain high while BREADY is low.
- BRESP must not change during the stall.
- The FSM should remain in `ST_BRESP`.
- The FSM returns to IDLE only after the B handshake.

For R-channel:

- RVALID must remain high while RREADY is low.
- RDATA must not change during the stall.
- RRESP must not change during the stall.
- The FSM should remain in `ST_RDATA`.
- The FSM returns to IDLE only after the R handshake.

---

# 11. Design limitations and recommended improvements

A strong interview explanation includes both what the design does and what the current evidence does not establish.

## 11.1 Current implementation scope

- AXI4-Lite upstream interface and APB4-style downstream interface.
- Five-state FSM.
- One-entry AW address, W data/strobe, and AR address buffers.
- Same-cycle, AW-first, and W-first write support.
- Single active APB transfer at a time.
- Write priority over a simultaneously accepted pending read.
- APB SETUP and ACCESS phases.
- ACCESS wait-state handling until PREADY.
- Write WSTRB to APB PSTRB mapping.
- PSTRB driven low for reads.
- PSLVERR-to-SLVERR mapping for read and write.
- B and R response retention during tested three-cycle backpressure scenarios.
- Synchronous active-high reset.
- Tested cancellation of a stalled transfer and post-reset recovery.

## 11.2 What is not implemented or not established

The current project does not claim:

- Full AXI4 burst support.
- Multiple outstanding AXI transaction queues.
- A high-throughput pipelined bridge.
- General arbitration among multiple queued requests.
- UVM components or a UVM verification environment.
- Formal verification or a formal proof of protocol compliance.
- Broad constrained-random stimulus or functional coverage closure.
- A complete APB peripheral register file with write/read consistency checking.
- Exhaustive testing of all addresses, data, strobe patterns, wait-state lengths, or timing interleavings.
- Verification of every parameter combination or a 64-bit configuration.
- Synthesis, timing, area, power, or PPA results.

## 11.3 Useful future improvements

Possible next improvements, in a sensible order:

1. Add a small APB register model so a write updates a modeled register and a subsequent read checks the stored value.
2. Extend the APB transaction checker to cover additional transaction sequences and data/address combinations.
3. Add more wait-state lengths for both reads and writes.
4. Add further byte-strobe patterns, including single-byte and zero-strobe cases where permitted by the intended system requirements.
5. Add SystemVerilog Assertions for AXI VALID/payload stability, APB phase ordering, APB payload stability during wait states, and B/R response stability.
6. Add constrained-random legal request sequences with a reproducible random seed and an independent reference model.
7. Add parameter-specific regressions for supported 32-bit and 64-bit configurations.
8. Add lint checks and synthesis experiments to inspect inferred hardware and catch width/structural issues.
9. Add an automated regression script and preserve compile/simulation logs.
10. Add CI so the regression is run whenever the RTL or testbench changes.

Future improvements should be implemented and tested separately. Do not describe them as completed features until the code has been changed and the new regression has passed.

## 11.4 A realistic next technical milestone

The best next technical improvement is to add a simple APB register model and broaden the transaction-level checking. That would let a write update a register in the model and a later read verify the value, rather than using only a programmed PRDATA value.

The next verification milestone after that would be assertions and more varied legal traffic. Adding features merely to make the repository larger is not useful; each change should target a real verification or design gap.

---

# 12. RTL interview questions and model answers

Use these answers as explanations, not memorized paragraphs. Try to answer each question aloud first, then compare your explanation with the model answer. Open the RTL and point to the corresponding signal or state whenever possible.

## A. AMBA and AXI fundamentals

**1. What is AMBA?**

AMBA is Arm's family of interface and protocol specifications for communication between hardware blocks. AXI and APB are two AMBA protocols designed for different types of communication.

**2. What is AXI?**

AXI stands for Advanced eXtensible Interface. It is a memory-mapped protocol used to connect hardware blocks through defined address, data, and response channels.

**3. What is AXI4-Lite?**

AXI4-Lite is a simplified memory-mapped AXI interface commonly used for control and status register accesses. It retains the five AXI channels and VALID/READY handshakes but uses single-beat transactions rather than full AXI4 burst transactions.

**4. What is the difference between AXI4 and AXI4-Lite?**

Full AXI4 supports burst transactions and more extensive transaction features. AXI4-Lite is a simpler single-beat interface intended for register-style accesses. This project implements AXI4-Lite, not full AXI4.

**5. What are the five AXI channels?**

AW is write address, W is write data, B is write response, AR is read address, and R is read data/response.

**6. When does an AXI transfer occur?**

At a rising clock edge where that channel's VALID and READY are both high. VALID alone does not prove acceptance.

**7. Can READY be high before VALID?**

Yes. The receiver can be ready before the source presents an item. The transfer still occurs only at the rising edge where VALID and READY are both high.

**8. Why must VALID and payload remain stable while READY is low?**

The receiver has not accepted the item yet. The source must retain the item until the handshake so that the receiver does not see a withdrawn or changing request.

**9. Can AW and W arrive in different cycles?**

Yes. AW and W are independent channels. A subordinate must support the legal timing relationship implemented by its interface. This bridge captures the address and data/strobes separately.

**10. What is WSTRB?**

WSTRB selects which byte lanes of WDATA are valid. On a 32-bit bus there are four strobe bits, one for each byte.

**11. What is backpressure?**

Backpressure occurs when a source asserts VALID while the receiver holds READY low. The source must keep VALID and payload stable until the handshake. The bridge testbench checks this for B and R response channels.

**12. What are BRESP and RRESP?**

BRESP reports the result of a write transaction. RRESP reports the result of a read transaction. Both are two-bit response codes.

## B. APB fundamentals

**13. What is APB used for?**

APB is a simple synchronous peripheral bus commonly used for lower-bandwidth control and status register accesses.

**14. What are the two APB phases?**

SETUP has PSEL high and PENABLE low. ACCESS has PSEL and PENABLE high. A transfer completes when PREADY is high during ACCESS at the active edge.

**15. What does PSEL do?**

PSEL selects the peripheral transfer. In this project, one PSEL output is provided by the bridge and remains high during both SETUP and ACCESS.

**16. What does PENABLE do?**

PENABLE distinguishes ACCESS from SETUP. It is low during SETUP and high during ACCESS.

**17. What does PWRITE indicate?**

PWRITE is high for a write and low for a read.

**18. What does PREADY mean?**

PREADY is the APB completer's indication that the transfer can complete. When PREADY is low during ACCESS, the bridge remains in ACCESS and holds the transfer information stable.

**19. What is PRDATA?**

PRDATA is the read data driven by the APB peripheral. The bridge captures it when an APB read completes and presents it on the AXI R channel.

**20. What is PSLVERR?**

PSLVERR is the APB error indication. It is sampled on the final transfer cycle when PSEL, PENABLE, and PREADY are high. The bridge maps it to AXI SLVERR.

**21. What is PSTRB?**

PSTRB is the APB4 byte-lane write-strobe signal. Each bit corresponds to a byte lane of PWDATA. This bridge forwards WSTRB during writes and drives PSTRB low during reads.

**22. Does PSLVERR guarantee that a failed write did not change peripheral state?**

No. APB error reporting does not roll back peripheral side effects. The bridge propagates the error indication; the peripheral's behavior is specific to that peripheral.

## C. Bridge architecture and RTL

**23. Why is a bridge needed between AXI4-Lite and APB4?**

The protocols use different transaction timing. AXI has independent VALID/READY channels, while APB requires SETUP and ACCESS phases. The bridge stores accepted request information, sequences APB, waits for completion, and generates an AXI response.

**24. Why does the bridge need request registers?**

An AXI handshake may complete before the APB transaction begins. The AXI manager can change its input signals after acceptance, so the bridge must save the accepted address, data, and strobe values for later use.

**25. Why are AW and W stored separately?**

Because their handshakes are independent. The bridge may receive the address first or the data first. Separate buffers allow it to remember whichever piece arrived while waiting for the other.

**26. What are the five FSM states?**

`ST_IDLE`, `ST_APB_SETUP`, `ST_APB_ACCESS`, `ST_BRESP`, and `ST_RDATA`.

**27. Why is SETUP a separate FSM state?**

APB requires SETUP to precede ACCESS. A separate state makes the PSEL/PENABLE combination explicit and guarantees a setup phase before access.

**28. What happens when PREADY is low?**

The FSM remains in `ST_APB_ACCESS`. PSEL and PENABLE stay high, and the active APB request information remains stable until the completer asserts PREADY.

**29. How does the bridge know that a write is complete?**

It checks whether a write address is already buffered or handshaking in the current cycle and whether write data/strobes are already buffered or handshaking in the current cycle. When both pieces are available in IDLE, `write_start` becomes true.

**30. Does the bridge support same-cycle AW and W?**

Yes. The current AW and W handshakes can satisfy the write-start condition on the same edge, so the bridge captures both pieces and starts the APB transaction.

**31. Does the bridge support AW-first writes?**

Yes. It captures AWADDR, sets the AW buffer-valid flag, waits for W, and starts the write when W is accepted.

**32. Does the bridge support W-first writes?**

Yes. It captures WDATA and WSTRB, sets the W buffer-valid flag, waits for AW, and starts the write when AW is accepted. The latest testbench includes a W-first scenario.

**33. What happens when a complete write and read address are accepted together?**

The write-start branch has priority. The read address remains buffered while the bridge performs the write and returns its B response. After the B handshake, the bridge services the pending read.

**34. Does the bridge support multiple outstanding transactions?**

It does not implement a general multi-outstanding queue. It has one active APB transfer engine and one-entry request buffers, including the specific deferred-read case under write priority.

**35. How are APB address and direction selected?**

PADDR selects the saved AW address when `apb_write_reg` is one and the saved AR address when it is zero. PWRITE follows `apb_write_reg`.

**36. How is PSTRB handled for reads?**

The final RTL uses a direction-controlled mux: the saved WSTRB is forwarded for writes, while PSTRB is driven to zero for reads. This corrects the older unconditional strobe assignment.

**37. How is an APB error returned to AXI?**

When the APB transfer completes, PSLVERR low maps to OKAY (`2'b00`) and PSLVERR high maps to SLVERR (`2'b10`). The bridge captures the result in BRESP for a write or RRESP for a read.

**38. What reset does the bridge use?**

It uses a synchronous, active-high input named `rst`, sampled on the rising edge of clk. It is not an active-low asynchronous `ARESETn` pin.

**39. What is the difference between `always_ff` and `always_comb`?**

`always_ff` describes sequential logic that updates on a clock or event. `always_comb` describes combinational logic that responds to current inputs and state. Clocked registers normally use nonblocking assignments; combinational procedural assignments normally use blocking assignments.

**40. Why are nonblocking assignments used in clocked logic?**

They model registers updating together based on pre-update values. This avoids many simulation-order problems and matches the intended edge-triggered hardware behavior.

## D. Verification and debugging

**41. What makes this testbench self-checking?**

It compares expected response data/codes and expected APB transaction information against the actual DUT behavior. It also checks APB phase sequencing, payload stability, response stability, and timeouts, then reports PASS or terminates on failure.

**42. What does the APB model do?**

It supplies programmable read data, PREADY wait cycles, and PSLVERR. It acts as a controllable APB completer for bridge verification.

**43. Is the APB model a full peripheral register file?**

No. It supplies programmed read data and logs transactions. It does not implement a full address-indexed register store that automatically returns prior write values on later reads.

**44. What is the purpose of the APB transaction log?**

It records completed APB transfers and allows the testbench to compare address, direction, write data, strobe, read data, and error status against expected values. It helps check the downstream protocol behavior, not just the final AXI response.

**45. How does the testbench check APB wait states?**

It configures the APB model to delay PREADY, observes ACCESS cycles, and checks that PSEL/PENABLE and relevant address/control/data signals remain stable until completion.

**46. How does the testbench check response backpressure?**

It holds BREADY or RREADY low for three cycles and checks that VALID and the associated response payload remain stable until the receiver accepts the response.

**47. What does the reset test verify?**

It asserts reset during a stalled APB ACCESS transaction, verifies cancellation of that in-flight operation, and then checks that a new write can be accepted and completed after reset recovery.

**48. Does the testbench use UVM?**

No. It is a directed SystemVerilog testbench with tasks, an APB response model, transaction logging, procedural checks, and timeout protection.

**49. Is the APB transaction log a full scoreboard?**

No. It checks expected completed APB transactions, but it is not a full peripheral register reference model. A full register scoreboard would model writes by address and predict later read values.

**50. Does a passing simulation prove complete AXI/APB protocol compliance?**

No. It proves that the checks present in this directed testbench passed for the tested scenarios. It does not prove every timing combination, every parameter setting, or complete protocol compliance.

**51. What tools did you use?**

Icarus Verilog was used to compile and simulate the SystemVerilog RTL and testbench. GTKWave was used to inspect the generated VCD, and 13 scenario-specific PNG screenshots were saved as evidence.

**52. What is the difference between a VCD and a waveform screenshot?**

A VCD is a time-based record of signal changes that can be reopened with different signal selections and time ranges. A PNG is a static screenshot of selected signals over one chosen interval.

**53. What would you improve next?**

I would add a full APB register model, expand transaction-level checking, add assertions for handshake and signal-stability rules, test more wait-state and strobe combinations, broaden legal randomized traffic, and verify additional supported parameter configurations.

**54. Why is the READY logic review important?**

AXI interface rules prohibit combinational paths from interface inputs to outputs. The final READY equations depend on registered state and buffer-valid flags rather than live VALID inputs. This should be preserved in future modifications.

**55. What is the most important design challenge?**

Handling the difference between AXI's independent request channels and APB's ordered transfer phases. The bridge must store address/data pieces separately, generate the APB phases, wait for PREADY, and retain the response until accepted.

---

# 13. Final revision sheet, self-test, and whiteboard practice

## 13.1 Must-remember AXI handshakes

```systemverilog
aw_fire = awvalid && awready;
w_fire  = wvalid  && wready;
ar_fire = arvalid && arready;
```

A transfer is accepted at the rising edge when the relevant VALID and READY are both high.

## 13.2 Must-remember request selection

```systemverilog
write_start = (state == ST_IDLE) &&
              (awaddr_buf_valid || aw_fire) &&
              (wdata_buf_valid || w_fire);

read_start = (state == ST_IDLE) &&
             (araddr_buf_valid || ar_fire);
```

A complete write has priority over an available read. A pending AR request remains buffered when the write branch is selected.

## 13.3 Must-remember APB phase rules

| Phase | PSEL | PENABLE | Meaning |
|---|---:|---:|---|
| IDLE | 0 | 0 | No active transfer |
| SETUP | 1 | 0 | Select and present transfer |
| ACCESS | 1 | 1 | Transfer active; wait for PREADY |

PREADY low means remain in ACCESS. PREADY high during ACCESS means the transfer completes.

## 13.4 Must-remember response rules

```text
PSLVERR=0 → OKAY  (2'b00)
PSLVERR=1 → SLVERR (2'b10)
```

- BVALID stays high until BREADY is sampled high.
- RVALID stays high until RREADY is sampled high.
- RDATA and RRESP remain stable during read response backpressure.
- BRESP remains stable during write response backpressure.

## 13.5 One-page memory sheet

### AXI4-Lite

- AW = write address.
- W = write data and WSTRB.
- B = write response.
- AR = read address.
- R = read data and response.
- Handshake = VALID and READY high together at a rising edge.
- Write = AW + W, followed by B.
- Read = AR, followed by R.
- AW and W may arrive in different cycles.
- The source holds VALID and payload stable until handshake.

### APB4

- SETUP: PSEL=1, PENABLE=0.
- ACCESS: PSEL=1, PENABLE=1.
- PREADY=0: remain in ACCESS and hold transfer signals stable.
- PREADY=1 during ACCESS: transfer completes.
- PSTRB forwards write byte strobes and is zero for reads.
- PSLVERR is meaningful on the completion cycle.

### Bridge FSM

- `ST_IDLE`: accept request pieces and select operation.
- `ST_APB_SETUP`: APB setup phase.
- `ST_APB_ACCESS`: wait for PREADY and capture result.
- `ST_BRESP`: hold write response until BREADY.
- `ST_RDATA`: hold read response until RREADY.

### Request storage and arbitration

- AW, W, and AR are stored in separate one-entry buffers.
- Same-cycle, AW-first, and W-first write arrival are supported.
- A complete write has priority over a simultaneously accepted read.
- The pending read is serviced after the write response handshake.
- There is no general multi-outstanding transaction queue.

### Verification status

- Icarus Verilog compile: successful.
- Latest directed simulation: all tests passed.
- Finish time: 1010 ns.
- VCD: generated under `sim_results/`.
- GTKWave screenshots: 13.
- Not claimed: UVM, formal proof, broad constrained-random coverage, full register-model scoreboard, or exhaustive parameter verification.

## 13.6 Twenty-five self-test questions

Answer these aloud without looking at the guide.

1. What is the purpose of an AXI4-Lite to APB4 bridge?
2. What are the five AXI channels?
3. When is an AXI request accepted?
4. Can READY be high before VALID?
5. Why must VALID and payload remain stable while READY is low?
6. Why can AW and W arrive in different cycles?
7. What information must the bridge store for a write?
8. What is the difference between WSTRB and PSTRB?
9. What does `PSTRB=4'b0101` enable on a 32-bit data bus?
10. What are the PSEL/PENABLE values during SETUP?
11. What are the PSEL/PENABLE values during ACCESS?
12. What happens when PREADY remains low for multiple ACCESS cycles?
13. On which APB cycle is PSLVERR sampled?
14. How does PSLVERR map to BRESP and RRESP?
15. What are the five FSM states and their encodings?
16. What do `awaddr_buf_valid` and `wdata_buf_valid` represent?
17. How does `write_start` support same-cycle AW/W?
18. How does the bridge support AW-first and W-first writes?
19. What happens when a complete write and read request are accepted together?
20. When is the buffered read serviced?
21. How does the bridge hold B response under backpressure?
22. How does the bridge hold R response under backpressure?
23. What does the APB model control in the testbench?
24. What does the APB transaction log check?
25. What does the current regression not prove?

## 13.7 Whiteboard exercise — explain a write from start to finish

Without opening the RTL, draw this sequence:

```text
AXI AW/W request
      |
      v
AW and W handshakes
      |
      v
Capture address, data, strobe
      |
      v
write_start
      |
      v
ST_APB_SETUP
PSEL=1, PENABLE=0
      |
      v
ST_APB_ACCESS
PSEL=1, PENABLE=1
      |
      +---- PREADY=0: remain in ACCESS
      |
      +---- PREADY=1: capture PSLVERR result
                         |
                         v
                      ST_BRESP
                    BVALID=1
                         |
                         v
                 wait for BREADY
                         |
                         v
                      ST_IDLE
```

For every arrow, identify the relevant RTL signal, register, and FSM state.

## 13.8 Whiteboard exercise — explain a read from start to finish

```text
AXI AR request
      |
      v
ARVALID && ARREADY
      |
      v
Capture ARADDR
      |
      v
read_start
      |
      v
ST_APB_SETUP
      |
      v
ST_APB_ACCESS
      |
      +---- PREADY=0: remain in ACCESS
      |
      +---- PREADY=1: capture PRDATA and PSLVERR
                         |
                         v
                      ST_RDATA
             RVALID=1, RDATA/RRESP stored
                         |
                         v
                 wait for RREADY
                         |
                         v
                      ST_IDLE
```

Explain what makes a read different from a write, and why no AW/W pair is needed for a read.

## 13.9 Debugging drill

A waveform shows that the expected read data is wrong. Do not immediately change RDATA.

Trace backward:

1. Was ARVALID && ARREADY high at a rising edge?
2. Was the correct ARADDR captured?
3. Did the bridge select read direction?
4. Did PADDR equal the saved ARADDR?
5. Did PWRITE remain low?
6. Did ACCESS remain active until PREADY?
7. What was PRDATA on the completion edge?
8. Was PRDATA captured into the read-data register?
9. Did RVALID appear with the expected response?
10. Did RDATA/RRESP remain stable until the R handshake?

Find the first incorrect point. A bad final response is often caused by an earlier address, phase, or sampling error.

## 13.10 30–45 second project explanation

> I implemented an AXI4-Lite to APB4 bridge in SystemVerilog. The bridge captures the AXI write address and write data independently, stores the read address, and uses a five-state FSM to generate APB SETUP and ACCESS. It waits for PREADY, maps PSLVERR into the AXI response, and holds B or R responses until the AXI manager accepts them. I verified the design with a self-checking directed testbench that covers same-cycle, AW-first and W-first writes, APB wait states, partial strobes, response backpressure, read and write errors, simultaneous read/write priority, and reset recovery. The latest Icarus Verilog regression passed, and I captured 13 GTKWave screenshots for the important scenarios.

Do not add claims about UVM, formal verification, broad constrained-random coverage, or synthesis results.

## 13.11 Suggested study sequence

### First pass — protocol and architecture

1. Read Sections 1–4.
2. Explain the five AXI channels without looking.
3. Draw APB SETUP and ACCESS and state the PREADY completion rule.
4. Write the five FSM states and their output combinations from memory.

### Second pass — understand the request buffers

1. Trace same-cycle AW/W arrival.
2. Trace AW-first arrival.
3. Trace W-first arrival.
4. Explain why a complete write has priority over a simultaneously accepted read.
5. Explain how the pending read is retained until the write response handshake completes.

### Third pass — walk the RTL

1. Open the module declaration and identify all ports.
2. Identify all request/response registers and valid flags.
3. Read the READY assignments.
4. Read the handshake and start wires.
5. Trace each FSM state.
6. Explain APB address/direction/strobe selection.
7. Explain PREADY completion and PSLVERR mapping.
8. Explain response retention.

### Fourth pass — understand verification

1. Read the APB responder.
2. Read the APB transaction logger.
3. Read the handshake wait tasks and timeouts.
4. Read the same-cycle, AW-first and W-first write tasks.
5. Read the read task and B/R response checkers.
6. Recreate the test matrix from Section 8.
7. For every test, state what it checks and what it does not prove.

### Fifth pass — waveform practice

1. Open the VCD in GTKWave.
2. Start with the reset/idle capture.
3. Trace one normal write and one normal read.
4. Trace the AW-first and W-first request buffers.
5. Trace a wait-state transaction.
6. Trace B/R backpressure.
7. Trace each error case.
8. Trace the simultaneous read/write priority case.
9. Trace reset during ACCESS and recovery.

### Interview revision

1. Answer the questions in Section 12 aloud.
2. Complete the 25 self-test questions.
3. Draw the write and read paths without the guide.
4. Explain at least one known limitation and one useful future improvement.
5. Practise the 30–45 second project explanation.

You do not need to memorize every sentence. You should be able to explain each protocol rule, follow the RTL across clock edges, describe what the testbench checks, read a waveform, and be honest about what remains unverified.

---

## Official references

Use the official Arm documentation for protocol requirements. The current Arm documentation portal lists the latest AMBA AXI Protocol Specification as Issue L and the latest AMBA APB Protocol Specification as Version E. The exact specification revision relevant to an integration should be checked against the target IP and project requirements.

- [Arm AMBA specifications overview](https://www.arm.com/architecture/system-architectures/amba/amba-specifications)
- [Arm AMBA AXI Protocol Specification — latest documentation page](https://support.arm.com/documentation/ihi0022/latest/amba-axi-and-ace-protocol-specification-axi3-axi4-axi5-ace-and-ace5)
- [Arm AMBA APB Protocol Specification — Version E](https://support.arm.com/documentation/ihi0024/e/?sc_lang=en)

For protocol rules, use the specification. For implemented behavior, use the exact RTL. For verified behavior, use the testbench checks and actual simulation output. For timing interpretation, use the VCD and GTKWave evidence. Keep these sources of evidence distinct.
