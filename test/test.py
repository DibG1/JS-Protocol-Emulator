import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge

CLK_PERIOD_PS = 16_666
CLKS_PER_BIT = 521  # 60 MHz / 115200, rounded to the nearest clock
DATA = 0x55  # START, D0-D7, and STOP alternate on every bit boundary.


@cocotb.test()
async def test_f4_bit_timing(dut):
    dut.ena.value = 1
    dut.rst_n.value = 0
    dut.ui_in.value = DATA
    dut.uio_in.value = 0
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_PS, unit="ps").start())

    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 3)

    # Drive a one-clock start pulse with setup time before the rising edge.
    await FallingEdge(dut.clk)
    idle_tx = str(dut.uo_out.value[0])
    dut.uio_in.value = 1

    for _ in range(CLKS_PER_BIT):
        await RisingEdge(dut.clk)
        await ReadOnly()
        pins = dut.uo_out.value
        # When TX is already low, BUSY gives us a reference for diagnostics.
        if pins[0] == 0 and (idle_tx == "1" or pins[1] == 1):
            break
        await FallingEdge(dut.clk)
        dut.uio_in.value = 0
    else:
        raise AssertionError("No UART start observed within one bit period of the request")

    previous_tx = str(pins[0])
    previous_busy = pins[1]
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0

    frame_bits = [0] + [(DATA >> bit) & 1 for bit in range(8)] + [1]
    frame_clocks = len(frame_bits) * CLKS_PER_BIT
    expected_edges = [
        (bit_index * CLKS_PER_BIT, str(level))
        for bit_index, level in enumerate(frame_bits[1:], start=1)
    ]

    # Sample each clock after RTL updates. Cycle 0 is the observed start.
    # TX stays high into idle, so use BUSY falling to time the stop bit's end.
    observed_edges = []
    frame_end = None
    for cycle in range(1, frame_clocks + CLKS_PER_BIT + 1):
        await RisingEdge(dut.clk)
        await ReadOnly()
        pins = dut.uo_out.value
        tx = str(pins[0])
        busy = pins[1]
        if tx != previous_tx:
            observed_edges.append((cycle, tx))
        if frame_end is None and previous_busy == 1 and busy == 0:
            frame_end = cycle
        previous_tx = tx
        previous_busy = busy

    dut._log.info("Expected TX edges (cycle, level): %s", expected_edges)
    dut._log.info("Observed TX edges (cycle, level): %s", observed_edges)
    dut._log.info("Frame end (BUSY falling): expected %d, observed %s", frame_clocks, frame_end)

    errors = []
    if idle_tx != "1":
        errors.append(f"TX was {idle_tx} before the request, so the start edge could not be verified")
    if observed_edges != expected_edges:
        errors.append("TX transitions differ from the expected 0x55 frame timing")
    if frame_end != frame_clocks:
        errors.append(f"Expected frame end at cycle {frame_clocks}, observed {frame_end}")

    assert not errors, "\n".join(errors)
