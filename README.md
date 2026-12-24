# hfim-template-polarfire-zephyr-rtl

Fault injection into Zephyr running SMP on four Rocket cores, on HFIM's
RTL backend: the cores are the Verilog design itself (hfim-sim-rtl's
`rocket4`, Rocket Chip at 052ab7b, verilated), and each fault is one bit
of one integer register of one core, flipped at one clock cycle. The
program is the one of the QEMU template
[hfim-template-polarfire-zephyr-qemu](https://github.com/HI-REST/hfim-template-polarfire-zephyr-qemu),
`zephyr_pi`, from the same source on the same Zephyr (3.7.2), so a fault
list can run on both. See the
[RTL backend](https://github.com/HI-REST/hfim/blob/main/docs/backends/rtl-reference.md#several-cores-rocket4)
page.

**What this design is, and is not.** Rocket is a relative of the U54, the
application core of the Microchip PolarFire SoC (both are RV64GC in-order
cores with a five-stage pipeline), not the U54. `rocket4` has four of
them, each with a 32 KiB I-cache and a 32 KiB D-cache, the D-caches kept
coherent by a TileLink broadcast hub, and no L2: no E51 monitor core
either, and no ECC. The real U54 has ECC on its caches and sits behind an
L2, and this design has neither, so a campaign here does not estimate the
PolarFire board's reliability. It measures what a register fault does to
this program on these cores. The comparison with the PolarFire board is
pending, with no date set for it.

From a machine with hfim and Docker:

    hfim init polarfire-zephyr-rtl ~/my-rocket-campaigns
    cd ~/my-rocket-campaigns
    hfim setup
    hfim run campaigns/zephyr_pi_register.yaml

`hfim init` also takes a clone or a path of this repository in place of
the name (`hfim init ./hfim-template-polarfire-zephyr-rtl ~/my-rocket-campaigns`).

`hfim setup` installs what `hfim.yaml` pins, hfim-sim-rtl 0.9.0. The
first `hfim run` builds `zephyr_pi` (Zephyr in a Docker image this
template defines; see Build), takes the golden reference, then classifies
every injection as masked, sdc, crash or timeout. Later runs reuse both.

## What you need

This is template 0.1.0. `hfim.yaml` pins hfim `>=1.26.0,<2` and
`hfim-sim-rtl@0.9.0`, and every campaign follows it.

| Piece | How | Why |
|---|---|---|
| hfim 1.26.0 or later | `hfim update` | `num_cores: 4` on RTL, `target_core` (a core, a list, `random`, `arriving`), `injection_mode: breakpoint` with `inject_at_symbol` on RTL (the golden's arrivals) |
| hfim-sim-rtl 0.9.0 | `hfim setup` (or `hfim sim install rtl@0.9.0`) | the `rocket4` design and its testbench `hfim-rtl-rocket4`; the board `hfim-rtl-rocket4` picks it |
| Docker | your distribution | the toolchain image `zephyr_pi` is built in, and the package's docker form |

In the docker form hfim-sim-rtl runs from its image; with
`HFIM_RUNTIME=native` (as on a Server) `hfim setup` builds Verilator 5.030
and the testbenches on the host, without root (rocket4's testbench takes
about a minute of Verilator with six jobs once Verilator is built).

Each testbench holds the 256 MiB DRAM, the four cores and the golden's
checkpoints: a row's testbench started from them peaked at 1.08 to 1.09
GB of memory (four rows measured, native), and the golden, which writes
them (15 MB on disk), at 1.11 GB (hfim-sim-rtl 0.9.0's own measurement):
plan on about 1.1 GB per worker.

## Run

```sh
hfim run campaigns/zephyr_pi_register.yaml          # at an arrival at test_thread, on the arriving core
hfim run campaigns/zephyr_pi_register_window.yaml   # at a uniform cycle, on a random core, x1..x31
```

| Campaign | Instant | Core | Registers |
|---|---|---|---|
| `zephyr_pi_register` | an arrival of a core at `test_thread`, uniform over the golden's 16 (`breakpoint`, `inject_at_symbol`) | the arriving core (`target_core: arriving`) | x1, x2, x8..x15, as the board's and the QEMU template's campaigns |
| `zephyr_pi_register_window` | a clock cycle uniform over the window, `fim_init` to the end (`icount`) | drawn uniformly over the four (`random`) | x1..x31 |

Both draw 20 rows with seed 1234 on four workers. `zephyr_pi_register`
is the board's campaign (hfim-template-polarfire-zephyr-hardware,
`campaigns/zephyr_pi_register.yaml`) with `target_core: arriving` in place
of `random`; with `random` (the board's) the fault's core is drawn apart
from the arrival and is the arriving core in about one row of four.

**Measured with** hfim 1.26.0 at commit 1bfba32 (1.26.0's final head
differs from it only in the RTL replay checks, which a drawn campaign does
not use), hfim-sim-rtl 0.9.0 in both forms: native, and the docker image
`hfim-sim-rtl:0.9.0` built from the package's release commit e756fc1
(image `fe0a657051fc`); local, load 56 to 62 on 64 cores, five workers,
seed 1234, the first ten rows of each campaign's 20.

**The golden**, four of them (each campaign measures its own, in each
form), all equal: 6,107,361 cycles; `fim_init` retired by core 0 at cycle
196,818 and `fim_exit` by core 0 at the end, so the window is 5,910,543
cycles; `th_buffer` holds the first 240 digits of pi in all 16 rows;
`cpu_harts` `[0, 1, 2, 3]`; the D-cache check 1060 of 1060 lines. 16
arrivals at `test_thread`, four per core, by cycle on cores 0, 1, 3, 2 in
each of four rounds (cycles 222,275 to 4,664,286), the same in both forms.
A golden takes 375 to 415 s of one core and writes 15 MB of checkpoints.
The records of the two forms are equal; the checkpoint files are not
(native and docker run separately compiled testbench binaries), and
within one form two goldens give the same file byte for byte.

**Ten rows of each:**

| Campaign | masked | sdc | crash | timeout | the ten rows, native / docker | `hfim run` with build and golden, native / docker |
|---|---|---|---|---|---|---|
| `zephyr_pi_register` | 4 | 0 | 2 | 4 | 766 s / 741 s | 1155 s / 1158 s |
| `zephyr_pi_register_window` | 8 | 0 | 1 | 1 | 333 s / 319 s | 737 s / 737 s |

The docker form gives the same ten rows of each campaign as the native
one, every column but the times (10 of 10 rows on 23 columns, and 10 of 10
on 20). Ten rows say little about rates (Wilson 95% on 4 of 10: 17% to
69%); they show the campaigns run. Every `zephyr_pi_register` row has
`target_core` equal to `arrival_core`. A row starts from the golden's last
checkpoint before its cycle and a masked fault whose whole state is the
golden's again stops early: about 10 s for most masked rows, up to about
5 minutes (320 s). A crash takes 30 to 106 s.

**Why `hang_icount_factor: 2` and `timeout: auto`.** A
row that hangs runs to the cycle budget, `hang_icount_factor` times the
golden's cycles: 12,214,722 cycles with 2 (hfim's default on RTL, 10,
would be about 61 million, some 20 minutes a hang). Those rows are the
longest: 321 to 660 s here, about 0.8 to 1.8 times the golden's wall time,
from the checkpoint before the fault to the budget. Factor 2 is enough
for this program: the four timeout rows of `zephyr_pi_register`, run
again to 4 times the golden's cycles with a trace of every retirement,
still had not ended and were where they were at 2 times (see "What a
timeout is" below). `timeout` is only the wall-clock cap of one row: on
RTL `auto` is `timeout_factor` (1.5) times `hang_icount_factor` times 2
times the golden's wall time (hfim 1.25.2 and later), 2,252 to 2,492 s
in these runs, more than three times the longest row, and it follows the factor
and the host's speed, so the cycle budget, not the wall clock, decides a
`timeout`. A row the cap still stops is an `infrastructure_failure`, not
a `timeout`; none was stopped here.

**What a timeout is.** In those four rows no run was slow: three are
faults in Zephyr's own fault handling and one is the program waiting
forever.

- `x2` (the stack pointer) on the arriving core, twice: the core's trap
  handler traps again on its first stack access, forever, and never
  reaches `z_fatal_error`; the other cores idle.
- `x2` once more: the exception dump starts on the console (`E: `) and
  stops, the core printing it and the other three spinning on kernel
  spinlocks; `z_fatal_error` is not reached either.
- `x10` (`a0`, `test_thread`'s pointer to the shared counter): the
  thread's `atomic_dec` misses the counter, so `main` sleeps in
  `k_sleep` forever.

So a `timeout` here counts faults that break Zephyr's fault handling
before `z_fatal_error` as well as true hangs of the program; none of the
four prints `ZEPHYR FATAL ERROR`, the text QEMU's campaigns read as a
crash.

## Build

`hfim run` builds `zephyr_pi` when `build/zephyr_pi/zephyr.elf` is
missing or its sources changed since it was built (its directory, plus
the `build_inputs` in `hfim.yaml`: `benchmarks/common`, `zephyr/` and the
build files), with the command `hfim.yaml` names
(`build: tools/build.sh`). To build by hand:

    hfim build benchmarks/zephyr_pi        # into build/zephyr_pi/
    ./tools/build.sh                       # the same

`tools/build.sh` needs Zephyr 3.7.2 and the Zephyr SDK 0.16.8. It builds
them into a Docker image the first time and runs itself there:
`tools/Dockerfile.build` is the QEMU template's file byte for byte
(Zephyr `d1978d9a35e` without west modules, SDK 0.16.8's riscv64
toolchain; the xPack compiler in it is the QEMU template's HSS build's and
is not used here), so the two templates share one image, tagged by the
file's hash, and compile `zephyr_pi` with the same compiler. To use a
toolchain of your own instead, set:

    export ZEPHYR_BASE=/path/to/zephyr                  # at v3.7.2 (d1978d9a35e)
    export ZEPHYR_PYTHON=/path/to/venv/bin/python3      # west, pyelftools, pyyaml
    export ZEPHYR_SDK_INSTALL_DIR=/path/to/zephyr-sdk-0.16.8

The build is the QEMU template's Zephyr step (`tools/build_all.sh`, step
1): board `mpfs_icicle/polarfire/smp`, upstream and unchanged, and
`zephyr/smp_4cpu.conf`, with two more inputs:

- `zephyr/rocket4.overlay`, the devicetree: Rocket's harts are 0 to 3
  (PolarFire's are the E51, 0, and U54_1..4, 1 to 4), so `cpu@0` is on and
  `cpu@4` off; Zephyr's console, `uart1`, moves to rocket4's UART at
  `0x60000000` (a 16550 subset with registers 4 bytes apart, as MMUART);
  the board's other controllers (QSPI, SPI, GPIO, I2C) are off, since
  their init would take an access fault. The CLINT and the PLIC are at the
  board's addresses. The RAM node, `sram1`, 8 MiB at `0x80000000`, lies
  inside rocket4's 256 MiB DRAM and stays.
- `zephyr/rocket4.conf`: `CONFIG_RV_BOOT_HART=0` (the board says 1: hart 0
  is the E51 there), `CONFIG_GPIO=n`, `CONFIG_I2C=n`.

There is no HSS and no boot jump: rocket4's boot ROM sends every hart to
`0x80000000` with `a0` its hart id, and the board links Zephyr's reset
vector there. Hart 0 boots Zephyr; harts 1 to 3 wait in Zephyr's own
secondary-core loop until CPU 0 starts them.

**CPU i is core i.** Zephyr numbers its CPUs from the boot hart and then
the devicetree's harts in order, so with boot hart 0 Zephyr's CPU `i` runs
on hart `i`, which is the campaign's `target_core` `i`. The benchmark
publishes the map (`fim_cpu_hart`, `benchmarks/common/fim_zephyr.c`) and
the golden records it (`trace.json` `cpu_harts`, `[0, 1, 2, 3]`); hfim
warns when CPU `i` is not core `i`. On the QEMU template CPU `i` is
U54_(i+1), `target_cluster` 1, `target_core` `i`: the same number names
the same Zephyr CPU on both.

**The same code as the QEMU template.** Both ELFs link at `0x80000000`
from the same source, Zephyr and compiler; `test_thread` is at
`0x800002b4` in both. What the overlay and the conf change is which
drivers are linked (no GPIO and no I2C driver here), which moves the code
after them: `test_thread` and every function `main` reaches (65
functions: the thread creation, the scheduler, the context switch, the
IPIs, `k_sleep`, `sprintf`) have the same size and the same instructions,
up to the low 12 bits of the address constants (`addi`, `ld`, `lw`, `sd`,
`sw` after an `auipc`). The data (`th_buffer`, the kernel's structures,
the stacks) sits at other addresses.

## The machine (`board.yaml`)

`board.yaml` names `hfim-rtl-rocket4`, which makes hfim-sim-rtl run the
rocket4 design (`machines.hfim-rtl-rocket4` in its manifest): four Rocket
cores on one clock, hart ids 0 to 3, 256 MiB of DRAM at `0x80000000`, the
boot ROM at `0x10000`, the CLINT at `0x2000000` (mtime counts one tick
every 100 cycles), the PLIC at `0xc000000` (no source wired) and the UART
at `0x60000000`. `cpu.harts` names the cores `rocket0` to `rocket3`, which
`results.txt` uses in its per-core table.

The cores share one clock, so a run is deterministic: the same ELF gives
the same golden, cycle for cycle, and a seed the same rows.

## Campaign settings that differ from QEMU

- **The end of a run.** Zephyr's `fim_exit` writes no device; the run ends
  when a core retires it, with its argument as the exit code. A `crash` is
  a core retiring Zephyr's fatal handler, `z_fatal_error` (where QEMU
  reads `ZEPHYR FATAL ERROR` on the console), or trapping before Zephyr
  has a handler. A `timeout` is a run that reaches the cycle budget,
  `hang_icount_factor` times the golden's cycles (2 here: about 12.2
  million cycles), whatever its cores are doing (a fault that keeps
  Zephyr's fault handler from reaching `z_fatal_error` is one); `timeout:
  auto` is only the wall-clock cap of one row. On QEMU a timeout is a
  wall-clock limit.
- **The result.** `th_buffer` is read at the end as a load would read it:
  from the D-cache of the core that holds its line Dirty, else from the
  DRAM, with the stores still on their way laid on. The golden proves that
  reading (`dcache_check` in `trace.json`).
- **Breakpoint on RTL.** QEMU and the board stop every hart at the
  breakpoint and write the flip between two instructions; the arriving
  hart has executed nothing of `test_thread`. rocket4 does not stop: the
  bit is flipped right after the clock edge on which the arriving core
  retires `test_thread`'s first instruction (the `addi sp, sp, -N` that
  opens its frame), with up to four younger instructions of each core in
  flight. An instruction that read the register before that edge uses the
  old value; the other cores are wherever they are, mid-instruction.
- **The arrivals are the golden's.** The golden records every retirement
  of `test_thread`'s first instruction by any core from `fim_init` to the
  end (`trace.json` `rtl.arrivals`: cycle and core); arrival K of a row is
  the golden's K-th. The draw is QEMU's (the register, the bit, the
  arrival, then the core), so one seed gives the same rows on both when
  both goldens count 16 arrivals; with `target_core: arriving` no core is
  drawn and the row's core is the arrival's. On QEMU the core that takes
  arrival K changes from run to run (MTTCG), and when several cores are at
  the point HFIM draws one from the seed and the injection id, so a rerun
  that finds another set there can take another; here it is fixed.
- **Targets.** `fault: register`, x1 to x31 of a core, `single_bit_flip`:
  hfim-sim-rtl 0.9.0 has no other target on rocket4 (no flip-flops, caches,
  memory, float registers or stuck-at).
- **Results.** `injections.csv` and `report.tsv` have `target_core` on
  every row and, in breakpoint mode, `hit_instance`, `arrival_core`,
  `harts_at_pc` and `inject_symbol`. `target_pc` stays blank: the
  testbench does not report where the fault's core was.

## Layout

- `benchmarks/zephyr_pi/`: the QEMU template's `zephyr_pi` (Zephyr's
  `samples/arch/smp/pi` with `fim_init()`/`fim_exit()` and the 16 results
  in `th_buffer`), and `benchmarks/common/` with `fim_init`, `fim_exit` and
  `fim_cpu_hart`; both the QEMU template's code line for line, with three
  comments corrected for this template (prj.conf names `tools/build.sh`,
  `main.c` the 4 CPUs, `fim_zephyr.h` how a run ends on RTL).
- `campaigns/`: the two campaigns; `zephyr_pi/zephyr_pi.yaml` holds what
  they share (the benchmark, its ELF, the observable, the machine, the
  fault family, the cycle budget and the wall-clock cap).
- `zephyr/`: `smp_4cpu.conf` (the QEMU template's), `rocket4.overlay`
  and `rocket4.conf`.
- `tools/build.sh` and `tools/Dockerfile.build`: the build. The
  Dockerfile is the QEMU template's, kept byte for byte so both templates
  share its image (the tag is the file's hash); its comments name that
  template's `tools/build_all.sh`, the HSS and the xPack compiler, none of
  which this template has or uses.
- `board.yaml`: the machine.

## Licences

HFIM's files are under the MIT License (`LICENSE`); `zephyr_pi`'s
`main.c` and `CMakeLists.txt` keep Zephyr's Apache-2.0
(`THIRD_PARTY_NOTICES`).
