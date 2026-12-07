import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge

CLK_PERIOD_PS = 16_666
CLKS_PER_BIT = 521
FRAME_CYCLES = 10 * CLKS_PER_BIT
MID_D2_CYCLE = 3 * CLKS_PER_BIT + CLKS_PER_BIT // 2


async def reset_uart(dut):
    dut.ena.value = 1
    dut.rst_n.value = 0
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_PS, unit="ps").start())

    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()


async def start_frame(dut, data):
    """Return the start-bit sample on the falling clock edge that follows it."""
    await reset_uart(dut)
    await FallingEdge(dut.clk)
    assert dut.uo_out.value[0] == 1, "TX must be high before the start pulse"
    dut.ui_in.value = data
    dut.uio_in.value = 1

    # Check for the falling start edge while holding the request for one clock.
    for _ in range(CLKS_PER_BIT):
        await RisingEdge(dut.clk)
        await ReadOnly()
        pins = dut.uo_out.value
        await FallingEdge(dut.clk)
        dut.uio_in.value = 0
        if pins[0] == 0:
            return pins
    raise AssertionError(f"0x{data:02X} never started within one bit period")


def expected_frame(data):
    return "0" + f"{data:08b}"[::-1] + "1"


async def send_and_check(dut, data):
    await start_frame(dut, data)
    expected = expected_frame(data)
    samples = []
    for bit_index in range(len(expected)):
        sample_interval = CLKS_PER_BIT // 2 if bit_index == 0 else CLKS_PER_BIT
        await ClockCycles(dut.clk, sample_interval)
        await ReadOnly()
        samples.append(str(dut.uo_out.value[0]))

    actual = "".join(samples)
    dut._log.info("0x%02X frame (START, D0-D7, STOP): %s", data, actual)
    assert actual == expected, f"0x{data:02X} expected frame {expected}, got {actual}"


async def check_active_tx(dut, data):
    expected = expected_frame(data)
    # start_frame already observed TX low at cycle 0.
    for cycle in range(1, FRAME_CYCLES):
        await RisingEdge(dut.clk)
        await ReadOnly()
        bit_index = cycle // CLKS_PER_BIT
        tx = str(dut.uo_out.value[0])
        assert tx == expected[bit_index], (
            f"0x{data:02X} at cycle {cycle}, frame bit {bit_index}: "
            f"expected TX={expected[bit_index]}, got TX={tx}"
        )


@cocotb.test()
async def test_f1_reset(dut):
    await reset_uart(dut)
    pins = dut.uo_out.value
    tx, busy = pins[0], pins[1]
    assert (tx, busy) == (1, 0), f"After reset, expected TX=1 and busy=0, got TX={tx} and busy={busy}"


@cocotb.test()
async def test_f2_known_byte(dut):
    await send_and_check(dut, 0x41)


@cocotb.test()
@cocotb.parametrize(data=[0x00, 0xFF, 0x55, 0xAA, 0xA5])
async def test_f3_patterns(dut, data):
    await send_and_check(dut, data)


@cocotb.test()
async def test_f5_input_stability(dut):
    data = 0x55
    await start_frame(dut, data)
    monitor = cocotb.start_soon(check_active_tx(dut, data))

    await ClockCycles(dut.clk, MID_D2_CYCLE)
    await FallingEdge(dut.clk)
    dut.ui_in.value = 0xAA

    await monitor


@cocotb.test()
async def test_f6_busy_behavior(dut):
    start_pins = await start_frame(dut, 0x55)
    assert start_pins[1] == 1, "busy must be high when the start bit begins"

    for cycle in range(1, FRAME_CYCLES + 1):
        await RisingEdge(dut.clk)
        await ReadOnly()
        busy = dut.uo_out.value[1]
        expected_busy = int(cycle < FRAME_CYCLES)
        assert busy == expected_busy, (
            f"Cycle {cycle}: expected busy={expected_busy}, got busy={busy}"
        )


@cocotb.test()
async def test_f7_start_while_busy(dut):
    data = 0x55
    await start_frame(dut, data)
    monitor = cocotb.start_soon(check_active_tx(dut, data))

    # Present a distinct byte one clock before requesting a second transfer.
    await ClockCycles(dut.clk, MID_D2_CYCLE)
    await FallingEdge(dut.clk)
    dut.ui_in.value = 0xAA

    await FallingEdge(dut.clk)
    assert dut.uo_out.value[1] == 1, "The second request must be driven while busy"
    dut.uio_in.value = 1
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0

    await monitor
