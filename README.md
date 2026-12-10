# AXI4-Lite to APB4 Bridge with SystemVerilog Verification

A synthesizable **AXI4-Lite to APB4 protocol bridge** implemented in SystemVerilog and verified using a directed, self-checking SystemVerilog testbench.

The project demonstrates AXI request handling, independent write-address and write-data acceptance, APB transaction sequencing, wait-state handling, byte-strobe forwarding, response generation, error propagation, response backpressure, and reset recovery.

> **Transaction flow:** Accept and store an AXI request → generate an APB transfer → wait for APB completion → return the corresponding AXI response.

---

## Project Status

- RTL and testbench compile successfully using Icarus Verilog with SystemVerilog support.
- The latest simulation completed successfully with `ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED`.
- Verification covers normal reads and writes, independent AW/W arrival, APB wait states, partial byte strobes, AXI response backpressure, APB error propagation, simultaneous read/write requests, and reset recovery.
- A fresh VCD waveform is generated under `sim_results/`.
- **13 GTKWave screenshots** document the important transaction scenarios and internal FSM behaviour.
- The current verification is directed and self-checking. It is not an exhaustive or formal proof of protocol compliance.

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Why an AXI-to-APB Bridge Is Required](#2-why-an-axi-to-apb-bridge-is-required)
3. [Project Objectives and Features](#3-project-objectives-and-features)
4. [Protocol Background](#4-protocol-background)
5. [Architecture and Transaction Flow](#5-architecture-and-transaction-flow)
6. [AXI-to-APB Signal Mapping](#6-axi-to-apb-signal-mapping)
7. [RTL Implementation](#7-rtl-implementation)
8. [Transaction Behaviour](#8-transaction-behaviour)
9. [Verification Environment](#9-verification-environment)
10. [Directed Verification Scenarios](#10-directed-verification-scenarios)
11. [GTKWave Simulation Evidence](#11-gtkwave-simulation-evidence)
12. [How to Compile and Run](#12-how-to-compile-and-run)
13. [Repository Structure](#13-repository-structure)
14. [Design Scope and Limitations](#14-design-scope-and-limitations)
15. [Potential Future Improvements](#15-potential-future-improvements)
16. [References](#16-references)

---

## 1. Project Overview

System-on-chip designs commonly contain processor cores, memory systems, interconnects, and peripheral devices. These components may use different communication protocols.

AXI4-Lite is commonly used for memory-mapped control and register accesses, while APB provides a simpler interface for peripheral communication.

The two protocols follow different transfer mechanisms:

- **AXI4-Lite** uses five independent channels. Each channel uses a `VALID`/`READY` handshake.
- **APB4** uses a two-phase transfer consisting of `SETUP` followed by `ACCESS`.
- APB transfer completion is indicated by `PREADY`.

The bridge coordinates the two protocols. It accepts and stores AXI request information, controls the APB transfer, waits for peripheral completion, captures read data or error information, and generates the corresponding AXI response.

### Project Summary

| Parameter | Description |
|---|---|
| Project | AXI4-Lite to APB4 Bridge |
| RTL language | SystemVerilog |
| Main controller | Five-state finite-state machine |
| AXI interface | AXI4-Lite read and write channels |
| Peripheral interface | APB4-style interface |
| Address width | 32 bits in the current testbench configuration |
| Data width | 32 bits in the current testbench configuration |
| Write support | Independent AW and W channel acceptance |
| Byte strobes | Four byte lanes |
| Verification | Directed, self-checking SystemVerilog testbench |
| Simulator | Icarus Verilog |
| Waveform viewer | GTKWave |
| Waveform format | VCD |

The implementation is a compact educational bridge. It is not a complete AXI4 interconnect or a production bridge supporting every optional protocol feature.

## 2. Why an AXI-to-APB Bridge Is Required

A processor or AXI interconnect may need to communicate with peripherals such as:

- UART
- GPIO
- Timers
- Control and status registers

These peripherals commonly use APB because it provides a simpler transfer mechanism than AXI.

A typical connection is:

```text
       Processor / AXI Interconnect
                   |
                   | AXI4-Lite
                   |
          +----------------------+
          |                      |
          |   AXI4-Lite to APB4  |
          |        Bridge        |
          |                      |
          +----------+-----------+
                     |
                     | APB4
                     |
          +----------------------+
          | Peripheral Interface |
          |  UART / GPIO / Timer  |
          +----------------------+
```

The protocols cannot simply be connected signal-for-signal because their request acceptance and completion mechanisms are different.

| AXI4-Lite | APB4 |
|---|---|
| Five independent channels | One ordered peripheral-transfer interface |
| Uses `VALID`/`READY` handshakes | Uses `SETUP` and `ACCESS` phases |
| AW and W can be accepted independently | A write requires address and data information |
| Separate B and R response channels | Completion through `PREADY` |
| `BRESP` and `RRESP` indicate status | `PSLVERR` indicates an APB error |

The bridge stores the accepted AXI information and generates the corresponding APB transaction.

## 3. Project Objectives and Features

The project focuses on the following RTL design and verification tasks:

1. Implement an AXI4-Lite to APB4 bridge using synthesizable SystemVerilog.
2. Accept write address and write data independently.
3. Support same-cycle, AW-first, and W-first write arrival.
4. Capture read addresses before initiating APB reads.
5. Generate APB SETUP and ACCESS phases using an FSM.
6. Hold APB ACCESS active while `PREADY` is low.
7. Forward `WSTRB` to `PSTRB` during writes.
8. Drive `PSTRB` low during APB reads.
9. Capture APB read data and error status at transfer completion.
10. Convert `PSLVERR` into the corresponding AXI `SLVERR` response.
11. Hold AXI B-channel and R-channel responses until accepted.
12. Define deterministic write priority when a complete write and a read request are accepted together.
13. Cancel an in-flight APB transfer during reset and verify recovery.
14. Verify the behaviour with a directed, self-checking SystemVerilog testbench.

### Key Implementation Features

- Five-state FSM controlling the APB transfer and AXI response phases.
- Separate one-entry storage for write-address and write-data/strobe information.
- Independent AW and W handshake detection.
- Support for same-cycle and split write requests.
- Read-address buffering.
- One APB transaction serviced at a time.
- Configurable APB peripheral-model wait-state and error responses in the testbench.
- AXI response stability checks during backpressure.
- Directed corner-case verification and GTKWave waveform inspection.

## 4. Protocol Background

### 4.1 AXI4-Lite Channels

AXI4-Lite uses five independent channels.

| Channel | Name | Purpose |
|---|---|---|
| AW | Write Address | Transfers `AWADDR` |
| W | Write Data | Transfers `WDATA` and `WSTRB` |
| B | Write Response | Returns `BRESP` |
| AR | Read Address | Transfers `ARADDR` |
| R | Read Data / Response | Returns `RDATA` and `RRESP` |

The basic relationships are:

```text
Write: AW + W → B

Read : AR     → R
```

AW and W are independent. Their handshakes do not have to occur during the same clock cycle.

Therefore, the bridge must retain whichever write component arrives first and wait for both address and data information before initiating the APB write.

### 4.2 VALID/READY Handshake

An AXI channel transfer is accepted at the active clock edge when:

```systemverilog
handshake = VALID && READY;
```

When `VALID=1` and `READY=0`, the transfer has not been accepted. The source must retain VALID and the associated payload until the handshake occurs.

The bridge uses this mechanism for AW, W, and AR request acceptance, as well as B and R response consumption.

### 4.3 AXI Response Codes

The bridge uses these response values:

| Response | Value | Meaning |
|---|---|---|
| OKAY | `2'b00` | Successful transfer |
| SLVERR | `2'b10` | Peripheral reports an error |

The implementation does not provide a separate `DECERR` response path.

### 4.4 APB Transfer Phases

An APB transfer contains two main phases.

**SETUP phase**

```text
PSEL    = 1
PENABLE = 0
```

The peripheral is selected and the transfer address and control information are presented.

**ACCESS phase**

```text
PSEL    = 1
PENABLE = 1
```

The peripheral completes the transaction when `PREADY=1`.

When `PREADY=0`, the ACCESS phase is extended by wait cycles. The bridge must keep the transfer active and maintain the required control and payload signals until completion.

### 4.5 APB Read and Write Information

For an APB write:

- `PWRITE = 1`
- `PADDR` carries the write address.
- `PWDATA` carries the write data.
- `PSTRB` carries the byte-enable information.

For an APB read:

- `PWRITE = 0`
- `PADDR` carries the read address.
- `PRDATA` provides read data when the transfer completes.
- `PSTRB` is driven low.

`PSLVERR` is sampled on the APB completion cycle and mapped to the relevant AXI response.

## 5. Architecture and Transaction Flow

The bridge can be understood as five cooperating functions:

1. **AXI request acceptance:** Detect AW, W, and AR handshakes.
2. **Request storage:** Store accepted addresses, write data, and strobes.
3. **Transaction selection:** Select a complete write or pending read.
4. **APB control:** Generate SETUP and ACCESS and wait for `PREADY`.
5. **AXI response generation:** Return response information and hold it until accepted.

### High-Level Architecture

```text
                    AXI4-Lite Manager
                           |
              +------------+------------+
              |                         |
           AW / W                      AR
              |                         |
              v                         v
       +-------------------------------------+
       |          Request Capture            |
       |                                     |
       |  Write Address Buffer               |
       |  Write Data / Strobe Buffer         |
       |  Read Address Buffer                |
       +------------------+------------------+
                          |
                          v
       +-------------------------------------+
       |          Control FSM                |
       |                                     |
       |  IDLE                               |
       |  APB_SETUP                          |
       |  APB_ACCESS                         |
       |  BRESP                              |
       |  RDATA                              |
       +------------------+------------------+
                          |
                          v
                    APB4 Interface
                          |
                          v
                      Peripheral
```

### Write Transaction Flow

```text
AW handshake ──> Store write address ──┐
                                       |
                                       v
                                Complete write
                                       ^
                                       |
W handshake ──> Store data and strobe ─┘
                                       |
                                       v
                                   APB SETUP
                                       |
                                       v
                                  APB ACCESS
                                       |
                              Wait while PREADY=0
                                       |
                              Complete when PREADY=1
                                       |
                                       v
                                  Capture status
                                       |
                                       v
                                  AXI B response
                                       |
                                Wait for B handshake
```

### Read Transaction Flow

```text
AR handshake
     |
     v
Store read address
     |
     v
  APB SETUP
     |
     v
  APB ACCESS
     |
Wait while PREADY=0
     |
Complete when PREADY=1
     |
     v
Capture PRDATA and PSLVERR
     |
     v
  AXI R response
     |
Wait for R handshake
```

## 6. AXI-to-APB Signal Mapping

| AXI information | APB signal / result | Description |
|---|---|---|
| `AWADDR` | `PADDR` | Captured write address |
| `ARADDR` | `PADDR` | Captured read address |
| `WDATA` | `PWDATA` | Captured write data |
| `WSTRB` | `PSTRB` | Forwarded write byte strobes |
| Write operation | `PWRITE=1` | APB write direction |
| Read operation | `PWRITE=0` | APB read direction |
| `PREADY` | Transfer completion | Indicates APB completion during ACCESS |
| `PRDATA` | `RDATA` | Returned AXI read data |
| `PSLVERR` | `BRESP` or `RRESP` | Converted to OKAY or SLVERR |

### Byte-Strobe Mapping

The current testbench uses a 32-bit data path with four byte lanes.

| Strobe bit | Byte lane |
|---|---|
| `WSTRB[0]` / `PSTRB[0]` | `WDATA[7:0]` |
| `WSTRB[1]` / `PSTRB[1]` | `WDATA[15:8]` |
| `WSTRB[2]` / `PSTRB[2]` | `WDATA[23:16]` |
| `WSTRB[3]` / `PSTRB[3]` | `WDATA[31:24]` |

Examples verified in the testbench:

- `4'b0101`: Enables byte lanes 0 and 2.
- `4'b1010`: Enables byte lanes 1 and 3.
- `4'b1111`: Enables all four byte lanes.
- During APB reads, `PSTRB` is driven low.

## 7. RTL Implementation

The synthesizable bridge is implemented in:

```text
rtl/axi_apb_bridge.sv
```

### 7.1 Module Interface and Parameters

The module declares address-width and data-width parameters, with 32-bit defaults.

The AXI interface includes AW, W, B, AR, and R channel signals. The APB interface includes address, write data, byte strobe, transfer direction, select, enable, ready, read data, and error signals.

The design uses:

- A shared clock.
- A synchronous, active-high reset named `rst`.
- A compact subset of AXI4-Lite and APB4 signals.

It does not expose every optional signal or feature of the complete specifications.

### 7.2 Five-State Finite-State Machine

The main controller uses five states.

| State | Function | Main behaviour |
|---|---|---|
| `ST_IDLE` | Request acceptance | Accepts and selects available AXI request information |
| `ST_APB_SETUP` | APB SETUP | `PSEL=1`, `PENABLE=0` |
| `ST_APB_ACCESS` | APB ACCESS | `PSEL=1`, `PENABLE=1`; waits for `PREADY` |
| `ST_BRESP` | Write response | Holds `BVALID` and response until accepted |
| `ST_RDATA` | Read response | Holds `RVALID`, `RDATA`, and status until accepted |

The controller services one APB transfer at a time.

### 7.3 Request Buffers

The bridge stores accepted AXI request information.

| Stored information | Purpose |
|---|---|
| Write address buffer | Holds `AWADDR` |
| Write data buffer | Holds `WDATA` |
| Write strobe buffer | Holds `WSTRB` |
| Read address buffer | Holds `ARADDR` |
| Request-valid flags | Indicate buffered request information |
| Direction register | Selects read or write operation |
| Response registers | Hold AXI response information |

The buffers allow the APB transaction to use registered request information rather than relying on the AXI source to keep driving the original payload after its handshake.

### 7.4 Independent AW and W Acceptance

The design detects AW and W handshakes independently.

```systemverilog
aw_fire = awvalid && awready;
w_fire  = wvalid  && wready;
```

The write address and write data/strobe are captured separately.

A write can start when both pieces are available, including when one piece was captured on an earlier cycle and the other is accepted in the current cycle.

This supports:

- Same-cycle AW and W arrival.
- AW-first arrival.
- W-first arrival.

### 7.5 READY Generation and Handshake Boundaries

The current implementation generates AW, W, and AR READY outputs from the IDLE state and the associated request-buffer valid flags.

The READY equations do not depend combinationally on the live AXI VALID inputs.

A request piece is considered accepted only when its channel's VALID and READY signals are both high at the active clock edge.

### 7.6 Read/Write Selection and Deferred Read Behaviour

The design uses one APB transaction engine and therefore executes one APB transfer at a time.

When a complete write and a read-address request are accepted together:

1. The write is selected first.
2. The read address is retained in its buffer.
3. The write APB transfer completes.
4. The write response path completes.
5. The pending read is serviced afterward.

This is the defined priority policy of the current implementation. It is not a multi-entry transaction queue or a general high-throughput arbiter.

### 7.7 APB Output Generation

The FSM controls the APB phase outputs.

| FSM phase | `PSEL` | `PENABLE` |
|---|---:|---:|
| IDLE | 0 | 0 |
| SETUP | 1 | 0 |
| ACCESS | 1 | 1 |
| Response | 0 | 0 |

Address, direction, write data, and strobe are driven from stored request information.

`PSTRB` is forwarded for writes and driven low for reads.

### 7.8 APB Completion and AXI Response Generation

The controller remains in `ST_APB_ACCESS` until `PREADY` is high.

At APB completion:

- For a write, the bridge captures the mapped status and enters `ST_BRESP`.
- For a read, the bridge captures `PRDATA` and mapped status and enters `ST_RDATA`.

The error mapping is:

```text
PSLVERR = 0  → AXI response = 2'b00 (OKAY)

PSLVERR = 1  → AXI response = 2'b10 (SLVERR)
```

### 7.9 Response Backpressure

The bridge holds the write response while `BREADY` is low.

Similarly, it holds the read response and read data while `RREADY` is low.

This ensures that the response information remains available until the corresponding AXI response handshake occurs.

### 7.10 Reset Behaviour

The design uses a synchronous, active-high reset.

When reset is sampled on a rising clock edge:

- The FSM returns to `ST_IDLE`.
- Request-valid flags are cleared.
- Request and response registers are reset.
- The in-flight APB transaction is cancelled.

The testbench checks reset assertion during stalled APB ACCESS and verifies that the bridge accepts a subsequent transaction after reset recovery.

## 8. Transaction Behaviour

### 8.1 Same-Cycle Write Arrival

AW and W are accepted on the same rising edge.

The bridge captures the address, write data, and strobe, recognises the complete write request, and starts the APB sequence.

### 8.2 AW-First Write

The bridge accepts and stores `AWADDR` before receiving write data.

It waits for the W-channel handshake. Once `WDATA` and `WSTRB` are available, it starts the APB write.

### 8.3 W-First Write

The bridge accepts and stores `WDATA` and `WSTRB` before receiving the address.

It waits for the AW-channel handshake. Once `AWADDR` is available, it starts the APB write.

### 8.4 Read Transaction

The bridge accepts and stores `ARADDR`, performs the APB SETUP and ACCESS phases, waits for completion, captures `PRDATA` and `PSLVERR`, and generates the AXI read response.

### 8.5 Simultaneous Read/Write Acceptance

The testbench presents a complete write and a read-address request together.

The bridge services the write first and then services the buffered read. The testbench checks the APB transaction order.

### 8.6 APB Wait States

When `PREADY=0` during ACCESS, the controller remains in `ST_APB_ACCESS`.

The testbench exercises both read and write wait-state cases and checks that the APB transaction remains active.

### 8.7 Error Response

When the APB peripheral model asserts `PSLVERR` on the completion cycle, the bridge returns `SLVERR` through the relevant AXI response channel.

Both read and write error paths are tested.

### 8.8 Reset During ACCESS

The testbench holds APB ACCESS without completion and asserts reset.

It checks that the bridge cancels the active transaction, returns to idle, and accepts a new transaction after reset recovery.

## 9. Verification Environment

The verification environment is implemented in:

```text
tb/axi_apb_bridge_tb.sv
```

It instantiates the bridge, generates the clock and reset, drives AXI requests, models APB peripheral responses, and checks the resulting behaviour.

### 9.1 Testbench Components

The testbench contains:

- AXI-side signals connected to the DUT.
- A clock generator with a 10 ns period.
- Reset sequencing.
- Transaction tasks for normal writes, split AW/W writes, and reads.
- An APB peripheral model.
- Programmable APB read data, wait cycles, and error response.
- APB access logging for transaction-order checks.
- Response checks.
- Timeout protection.
- VCD waveform dumping.

### 9.2 APB Peripheral Model

The APB model supplies:

- `PREADY`
- `PRDATA`
- `PSLVERR`

It can delay a transfer for configured ACCESS cycles, return selected read data, and assert an error for a transaction.

The testbench also monitors APB phase behaviour and selected payload-stability conditions during wait states.

### 9.3 Self-Checking Verification

The testbench checks:

- Expected read data and AXI response codes.
- AW-first and W-first write handling.
- Partial write-strobe forwarding.
- `PSTRB` being zero during APB reads.
- APB SETUP preceding ACCESS.
- APB select and enable remaining asserted during ACCESS wait states.
- APB address, direction, and write payload/strobe stability during wait states.
- B-channel and R-channel response stability during configured backpressure.
- APB error propagation to AXI `SLVERR`.
- Write-before-read ordering when read and write requests are presented together.
- Reset cancellation and post-reset transaction recovery.
- Timeouts for request handshakes and AXI responses.

The verification environment uses directed transactions and explicit checks. It is not a UVM environment and does not implement comprehensive constrained-random verification or functional coverage.

## 10. Directed Verification Scenarios

The latest simulation covers the following major test scenarios.

| # | Verification scenario | What is checked |
|---:|---|---|
| 1 | Reset and idle | Initial reset and idle behaviour |
| 2 | Normal AXI write | Write request acceptance, APB write, and AXI response |
| 3 | Normal AXI read | APB read and returned AXI data |
| 4 | AW-first write | Address captured before write data |
| 5 | W-first write | Data captured before address; strobe `0101` |
| 6 | APB read wait states | ACCESS remains active until `PREADY` |
| 7 | APB write wait states | Delayed completion and strobe `1010` |
| 8 | B-channel backpressure | Write response held while `BREADY` is low |
| 9 | R-channel backpressure | Read response held while `RREADY` is low |
| 10 | Write error propagation | APB `PSLVERR` mapped to AXI `SLVERR` |
| 11 | Read error propagation | APB `PSLVERR` mapped to AXI `SLVERR` |
| 12 | Simultaneous read/write | Write serviced before the buffered read |
| 13 | Reset during APB ACCESS | Active transaction cancelled and controller reset |
| 14 | Post-reset recovery | New transaction accepted and completed |

The testbench also exercises full and partial write strobes, including `0101` and `1010`, and checks response backpressure for both AXI response channels.

### Selected Transaction Values

| Operation | Address | Data / returned data | Strobe / status |
|---|---:|---:|---|
| Normal write | `0x00001000` | `0xDEADBEEF` | `WSTRB=0xF` |
| Normal read | `0x00002000` | `RDATA=0x12345678` | OKAY |
| AW-first write | `0x00002500` | `0x11223344` | `WSTRB=0xF` |
| W-first write | `0x00002700` | `0x55667788` | `WSTRB=0x5` |
| Read with wait states | `0x00002600` | `RDATA=0x87654321` | OKAY |
| Write with wait states | `0x00002800` | `0x89ABCDEF` | `WSTRB=0xA` |
| Write with APB error | `0x00004100` | `0xFACECAFE` | `PSLVERR=1`, SLVERR |
| Read with APB error | `0x00004200` | `RDATA=0xFEEDC0DE` | `PSLVERR=1`, SLVERR |
| Post-reset write | `0x00006200` | `0x1234ABCD` | `WSTRB=0xF` |

These values describe the directed transactions exercised by the testbench.

## 11. GTKWave Simulation Evidence

The project includes 13 screenshots captured from the fresh simulation waveform.

The screenshots are stored in `sim_results/` and provide visual evidence of the bridge's request handling, FSM transitions, APB timing, response behaviour, and reset recovery.

| # | Waveform scenario | Screenshot |
|---:|---|---|
| 1 | Reset and idle | [View waveform](sim_results/axi_01_reset_idle.png) |
| 2 | Normal AXI write | [View waveform](sim_results/axi_02_normal_write.png) |
| 3 | Normal AXI read | [View waveform](sim_results/axi_03_normal_read.png) |
| 4 | AW-first write | [View waveform](sim_results/axi_04_aw_first_write.png) |
| 5 | W-first write with strobe `0101` | [View waveform](sim_results/axi_05_w_first_write_strobe_0101.png) |
| 6 | APB read wait states | [View waveform](sim_results/axi_06_apb_read_wait_states.png) |
| 7 | APB write wait states with strobe `1010` | [View waveform](sim_results/axi_07_apb_write_wait_states_strobe_1010.png) |
| 8 | B-channel response backpressure | [View waveform](sim_results/axi_08_bresp_backpressure.png) |
| 9 | R-channel response backpressure | [View waveform](sim_results/axi_09_rresp_backpressure.png) |
| 10 | Write error mapped to SLVERR | [View waveform](sim_results/axi_10_write_error_to_slverr.png) |
| 11 | Read error mapped to SLVERR | [View waveform](sim_results/axi_11_apb_read_error_to_slverr.png) |
| 12 | Simultaneous read/write: write first, then read | [View waveform](sim_results/axi_12_simultaneous_read_write_priority_first_write_then_read.png) |
| 13 | Reset during ACCESS and recovery | [View waveform](sim_results/axi_13_reset_access_recovery.png) |

### Signals Observed

Depending on the scenario, the waveforms include:

- `clk`, `rst`, and `dut.state`.
- AXI AW, W, B, AR, and R channel signals.
- APB address, write data, byte strobe, direction, select, enable, ready, read data, and error signals.
- Internal request-buffer valid flags and transaction-selection signals.

The internal FSM state values are:

| State | Encoding |
|---|---:|
| `ST_IDLE` | 0 |
| `ST_APB_SETUP` | 1 |
| `ST_APB_ACCESS` | 2 |
| `ST_BRESP` | 3 |
| `ST_RDATA` | 4 |

The main purpose of the screenshots is to make transaction sequencing and important corner cases easier to inspect.

### Waveform File

The complete waveform dump is:

```text
sim_results/axi_apb_bridge_wave.vcd
```

It can be opened using GTKWave after generating the simulation output.

## 12. How to Compile and Run

Run the following commands from the repository root directory.

### Step 1: Compile the RTL and Testbench

```bash
iverilog -g2012 -Wall -s axi_apb_bridge_tb \
  -o sim_results/axi_apb_bridge_sim \
  rtl/axi_apb_bridge.sv tb/axi_apb_bridge_tb.sv
```

The command options are:

| Option | Purpose |
|---|---|
| `-g2012` | Enables SystemVerilog 2012 support |
| `-Wall` | Enables compiler warnings |
| `-s axi_apb_bridge_tb` | Selects the testbench as the simulation top |
| `-o` | Specifies the generated simulation executable |

### Step 2: Run the Simulation

```bash
vvp sim_results/axi_apb_bridge_sim
```

A successful run should end with:

```text
====================================================
 ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED
====================================================
```

The latest recorded simulation completed at:

```text
tb/axi_apb_bridge_tb.sv:705: $finish called at 1010000 (1ps)
```

This corresponds to a total simulated duration of 1010 ns.

### Step 3: Open the Waveform

```bash
gtkwave sim_results/axi_apb_bridge_wave.vcd
```

For WSL installations using the OSS CAD Suite, the following launch command may also be used:

```bash
GDK_BACKEND=x11 /home/prana/oss-cad-suite/bin/gtkwave \
  sim_results/axi_apb_bridge_wave.vcd
```

The waveform screenshots in `sim_results/` show selected scenarios from this simulation.

## 13. Repository Structure

The project is organised as follows:

```text
AXI4_Lite_APB4_Bridge/
|
|-- README.md
|
|-- rtl/
|   `-- axi_apb_bridge.sv
|
|-- tb/
|   `-- axi_apb_bridge_tb.sv
|
|-- sim_results/
|   |-- axi_01_reset_idle.png
|   |-- axi_02_normal_write.png
|   |-- axi_03_normal_read.png
|   |-- axi_04_aw_first_write.png
|   |-- axi_05_w_first_write_strobe_0101.png
|   |-- axi_06_apb_read_wait_states.png
|   |-- axi_07_apb_write_wait_states_strobe_1010.png
|   |-- axi_08_bresp_backpressure.png
|   |-- axi_09_rresp_backpressure.png
|   |-- axi_10_write_error_to_slverr.png
|   |-- axi_11_apb_read_error_to_slverr.png
|   |-- axi_12_simultaneous_read_write_priority_first_write_then_read.png
|   |-- axi_13_reset_access_recovery.png
|   |-- axi_apb_bridge_wave.vcd
|   `-- axi_apb_bridge_sim
|
|-- docs/
|   `-- AXI4_Lite_APB4_Bridge_Complete_Study_Guide.md
|
`-- sim_old/
    `-- Previous simulation artifacts
```

The simulation executable is generated by compilation and does not need to be committed to GitHub.

The VCD is useful for waveform inspection, while the PNG screenshots provide convenient visual references without requiring the reader to open GTKWave.

The detailed study guide in `docs/` will provide a separate learning reference for the RTL implementation, testbench, debugging, waveforms, and interview preparation.

## 14. Design Scope and Limitations

The current implementation and passing simulation demonstrate the features described in this README. The following scope boundaries are important:

- This is an **AXI4-Lite** bridge, not a full AXI4 burst-capable bridge.
- One main FSM controls the APB transaction engine.
- The bridge services one APB transfer at a time.
- Request buffers provide one-entry storage, not general multi-outstanding transaction queues.
- The design uses a synchronous, active-high reset.
- The current passing testbench uses a 32-bit address and data configuration.
- The module implements a compact subset of AXI4-Lite and APB4 signals.
- Verification is directed and does not include UVM, formal verification, constrained-random traffic, or functional coverage.
- The passing run does not establish exhaustive protocol compliance or correctness for every parameter combination.

These are design-scope boundaries, not failures of the directed tests that were executed.

## 15. Potential Future Improvements

Possible extensions for future revisions include:

1. Add a simple APB register model and verify read-after-write behaviour.
2. Expand expected-value checks for every APB transfer's address, direction, data, and strobe.
3. Test additional wait-state lengths and byte-strobe patterns.
4. Add constrained-random legal AXI request sequences with repeatable seeds.
5. Add SystemVerilog Assertions for request, response, and APB phase stability.
6. Add functional coverage for AW/W ordering, wait states, error outcomes, and response stalls.
7. Verify additional supported parameter configurations.
8. Add automated regression scripts and preserve compile and simulation logs.
9. Extend the design with additional buffering or arbitration only when the required transaction behaviour is clearly specified and verified.

Future improvements should be implemented and tested separately. Project documentation should describe only functionality that is present in the RTL and demonstrated by verification.

## 16. References

- [Arm AMBA Specifications](https://www.arm.com/architecture/system-architectures/amba/amba-specifications)
- [Arm AMBA AXI and ACE Protocol Specification — IHI0022](https://developer.arm.com/documentation/ihi0022/latest/)
- [Arm AMBA APB Protocol Specification — IHI0024](https://developer.arm.com/documentation/ihi0024/latest/)

For protocol requirements, refer to the official Arm specifications. For implementation behaviour, refer to the RTL and testbench in this repository. For the recorded verification result, refer to the simulation output and waveform evidence.

---

**Project:** AXI4-Lite to APB4 Bridge with SystemVerilog Verification  
**RTL:** SystemVerilog  
**Verification:** Icarus Verilog and GTKWave
